#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
source ./lib.sh

require kubectl envsubst

mkdir -p "../$RESULTS_DIR"

# Map backend -> (agentpool-for-runtime, volume-source yaml fragment, mount subdir)
# Returns via globals: AGENTPOOL_RUNC, AGENTPOOL_KATA, VOLSRC
resolve_backend() {
  local backend="$1"
  case "$backend" in
    blobnfs)
      AGENTPOOL_RUNC="$RUNC_POOL"; AGENTPOOL_KATA="$KATA_POOL"
      VOLSRC=$'persistentVolumeClaim:\n        claimName: bench-blobnfs' ;;
    azurefile-nfs)
      AGENTPOOL_RUNC="$RUNC_POOL"; AGENTPOOL_KATA="$KATA_POOL"
      VOLSRC=$'persistentVolumeClaim:\n        claimName: bench-azurefile-nfs' ;;
    manageddisk)
      AGENTPOOL_RUNC="$RUNC_POOL"; AGENTPOOL_KATA="$KATA_POOL"
      VOLSRC=$'persistentVolumeClaim:\n        claimName: bench-manageddisk' ;;
    local)
      AGENTPOOL_RUNC="$LOCAL_POOL"; AGENTPOOL_KATA="$LOCAL_POOL"
      VOLSRC='emptyDir: {}' ;;
    *) die "unknown backend: $backend" ;;
  esac
}

render_pod() {
  # render_pod <pod-name> <runtime> <agentpool>
  local pod="$1" runtime="$2" agentpool="$3" rcl=""
  [ "$runtime" = "kata" ] && rcl="runtimeClassName: $KATA_RUNTIME_CLASS"
  POD_NAME="$pod" AGENTPOOL="$agentpool" RUNTIME_CLASS_LINE="$rcl" \
  VOLUME_SOURCE="$VOLSRC" BENCH_IMAGE="$BENCH_IMAGE" \
    envsubst < ../manifests/pods/bench-pod.tmpl.yaml
}

ensure_fio() {
  # install fio inside the pod (dd is in coreutils, already present).
  # Retries to tolerate transient `kubectl exec` stream drops (websocket 1006)
  # that occur during the package download. Returns non-zero on final failure
  # so the caller can WARN+skip the combo instead of aborting the whole run.
  local pod="$1" attempt
  for attempt in 1 2 3 4 5; do
    if kubectl exec "$pod" -- sh -c \
        'command -v fio >/dev/null 2>&1 || tdnf install -y fio >/dev/null 2>&1 || (apt-get update && apt-get install -y fio >/dev/null 2>&1)'; then
      # confirm fio is actually runnable
      if kubectl exec "$pod" -- sh -c 'command -v fio >/dev/null 2>&1'; then
        log "  fio ready in $pod (attempt $attempt)"
        return 0
      fi
    fi
    log "  WARN: fio install attempt $attempt failed in $pod; retrying in 10s"
    sleep 10
  done
  log "  ERROR: could not install fio in $pod after 5 attempts"
  return 1
}

run_dd() {
  # run_dd <pod> <tag>  -> writes dd logs. Non-fatal: a transient exec stream
  # drop logs a WARN and continues rather than aborting the whole matrix.
  local pod="$1" tag="$2" out="../$RESULTS_DIR"
  log "  dd seq-write ($tag)"
  kubectl exec "$pod" -- sh -c \
    'dd if=/dev/zero of=/mnt/data/seq-write bs=1M count=256 conv=fdatasync 2>&1' \
    | tee "$out/${tag}__dd_seqwrite.log" \
    || log "  WARN: dd seq-write failed for $tag (continuing)"
  log "  dd seq-read ($tag)"
  kubectl exec "$pod" -- sh -c \
    'sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null; dd if=/mnt/data/seq-write of=/dev/null bs=1M 2>&1' \
    | tee "$out/${tag}__dd_seqread.log" \
    || log "  WARN: dd seq-read failed for $tag (continuing)"
  kubectl exec "$pod" -- sh -c 'rm -f /mnt/data/seq-write' || true
}

run_fio() {
  # run_fio <pod> <tag>  -> sweeps jobs x bs x iodepth, writes json
  local pod="$1" tag="$2" out="../$RESULTS_DIR"
  local job bs iod
  for job in $FIO_JOBS; do
    for bs in $BLOCK_SIZES; do
      for iod in $IO_DEPTHS; do
        local name="${tag}__${job}__bs${bs}__qd${iod}"
        log "  fio $name"
        # render fio job with env, pipe into pod, run, capture json
        BS="$bs" IODEPTH="$iod" DIR=/mnt/data \
          envsubst < "../fio/jobs/${job}.fio" \
          | kubectl exec -i "$pod" -- sh -c \
              'cat > /tmp/job.fio && fio /tmp/job.fio --output-format=json' \
          > "$out/${name}.json" \
          || log "  WARN: fio failed for $name (continuing)"
        kubectl exec "$pod" -- sh -c 'rm -f /mnt/data/*fio* 2>/dev/null' || true
      done
    done
  done
}

for runtime in $RUNTIMES; do
  for backend in $BACKENDS; do
    resolve_backend "$backend"
    pool="$AGENTPOOL_RUNC"; [ "$runtime" = "kata" ] && pool="$AGENTPOOL_KATA"
    for rep in $(seq 1 "$REPS"); do
      pod="bench-${runtime}-${backend}-r${rep}"
      tag="${runtime}__${backend}__rep${rep}"
      log "=== $tag (pool=$pool) ==="
      render_pod "$pod" "$runtime" "$pool" | kubectl apply -f -
      if ! wait_ready "$pod" default 420; then
        kubectl delete pod "$pod" --ignore-not-found >/dev/null 2>&1 || true
        log "WARN: $pod not Ready; skipping this combo"
        continue
      fi
      if ! ensure_fio "$pod"; then
        kubectl delete pod "$pod" --ignore-not-found >/dev/null 2>&1 || true
        log "WARN: fio unavailable in $pod; skipping this combo"
        continue
      fi
      run_dd  "$pod" "$tag"
      run_fio "$pod" "$tag"
      kubectl delete pod "$pod" --ignore-not-found >/dev/null 2>&1 || true
    done
  done
done

log "all runs complete. Raw results in $RESULTS_DIR. Next: ./03-report.sh"
