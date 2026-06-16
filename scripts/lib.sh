#!/usr/bin/env bash
# Shared helper functions. Source after env.sh.

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
die()  { printf '[FATAL] %s\n' "$*" >&2; exit 1; }

require() {
  # require <binary> [<binary> ...]
  local missing=0 b
  for b in "$@"; do
    command -v "$b" >/dev/null 2>&1 || { log "missing required tool: $b"; missing=1; }
  done
  [ "$missing" -eq 0 ] || die "install missing tools and re-run"
}

# wait_ready <pod-name> <namespace> <timeout-seconds>
wait_ready() {
  local pod="$1" ns="${2:-default}" timeout="${3:-300}"
  log "waiting for pod/$pod to be Ready (timeout ${timeout}s)"
  if ! kubectl wait --for=condition=Ready "pod/$pod" -n "$ns" --timeout="${timeout}s"; then
    log "pod/$pod did not become Ready; describe follows:"
    kubectl describe "pod/$pod" -n "$ns" >&2 || true
    return 1
  fi
}

# repo_root: cd to the kata-io-benchmark dir (parent of scripts/)
repo_root() {
  local here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  printf '%s\n' "$here"
}
