#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
source ./lib.sh

require az kubectl

log "creating resource group $RG in $LOCATION"
az group create --name "$RG" --location "$LOCATION" -o none

if az aks show --resource-group "$RG" --name "$CLUSTER" -o none 2>/dev/null; then
  log "cluster $CLUSTER already exists; skipping create (idempotent resume)"
else
  log "creating AKS cluster $CLUSTER (system pool: $SYSTEM_VM_SKU x$NODE_COUNT_SYSTEM)"
  az aks create \
    --resource-group "$RG" \
    --name "$CLUSTER" \
    --location "$LOCATION" \
    --kubernetes-version "$K8S_VERSION" \
    --nodepool-name "$SYSTEM_POOL" \
    --node-count "$NODE_COUNT_SYSTEM" \
    --node-vm-size "$SYSTEM_VM_SKU" \
    --enable-blob-driver \
    --generate-ssh-keys \
    --no-wait
fi

log "waiting for cluster provisioning to finish"
az aks wait --resource-group "$RG" --name "$CLUSTER" --created --interval 30 --timeout 1800

log "fetching kubeconfig credentials"
az aks get-credentials --resource-group "$RG" --name "$CLUSTER" --overwrite-existing

# nodepool_exists <pool-name>
nodepool_exists() {
  az aks nodepool show --resource-group "$RG" --cluster-name "$CLUSTER" --name "$1" -o none 2>/dev/null
}

# wait_cluster_idle: block until the managed cluster has no in-progress control-plane
# operation (provisioningState == Succeeded). Async addon enablement (e.g. blob CSI
# driver) can otherwise collide with nodepool adds -> OperationNotAllowed.
wait_cluster_idle() {
  local state i
  for i in $(seq 1 60); do
    state="$(az aks show --resource-group "$RG" --name "$CLUSTER" --query provisioningState -o tsv 2>/dev/null || echo Unknown)"
    [ "$state" = "Succeeded" ] && return 0
    log "cluster busy (provisioningState=$state); waiting 20s [$i/60]"
    sleep 20
  done
  die "cluster did not return to Succeeded state in time"
}

if nodepool_exists "$RUNC_POOL"; then
  log "nodepool $RUNC_POOL already exists; skipping add (idempotent resume)"
else
  wait_cluster_idle
  log "adding runc pool $RUNC_POOL ($REMOTE_VM_SKU x$NODE_COUNT_REMOTE)"
  az aks nodepool add \
    --resource-group "$RG" --cluster-name "$CLUSTER" \
    --name "$RUNC_POOL" \
    --node-count "$NODE_COUNT_REMOTE" \
    --node-vm-size "$REMOTE_VM_SKU" \
    --mode User -o none
fi

if nodepool_exists "$KATA_POOL"; then
  log "nodepool $KATA_POOL already exists; skipping add (idempotent resume)"
else
  wait_cluster_idle
  log "adding kata pool $KATA_POOL ($REMOTE_VM_SKU, AzureLinux, KataVmIsolation)"
  az aks nodepool add \
    --resource-group "$RG" --cluster-name "$CLUSTER" \
    --name "$KATA_POOL" \
    --node-count "$NODE_COUNT_REMOTE" \
    --node-vm-size "$REMOTE_VM_SKU" \
    --os-sku AzureLinux \
    --workload-runtime KataVmIsolation \
    --mode User -o none
fi

if nodepool_exists "$LOCAL_POOL"; then
  log "nodepool $LOCAL_POOL already exists; skipping add (idempotent resume)"
else
  wait_cluster_idle
  log "adding local-NVMe pool $LOCAL_POOL ($LOCAL_VM_SKU, AzureLinux, KataVmIsolation)"
  az aks nodepool add \
    --resource-group "$RG" --cluster-name "$CLUSTER" \
    --name "$LOCAL_POOL" \
    --node-count "$NODE_COUNT_LOCAL" \
    --node-vm-size "$LOCAL_VM_SKU" \
    --os-sku AzureLinux \
    --workload-runtime KataVmIsolation \
    --mode User -o none
fi

# ---------- FAIL-LOUD KATA VALIDATION ----------
log "validating Kata RuntimeClass '$KATA_RUNTIME_CLASS' exists"
if ! kubectl get runtimeclass "$KATA_RUNTIME_CLASS" >/dev/null 2>&1; then
  kubectl get runtimeclass >&2 || true
  die "RuntimeClass '$KATA_RUNTIME_CLASS' not found. Pod Sandboxing may be unsupported on $REMOTE_VM_SKU/$LOCAL_VM_SKU or the feature is not enabled. ABORTING (no silent SKU swap)."
fi

smoke() {
  # smoke <pool>
  local pool="$1"
  local pod="kata-smoke-${pool}"
  log "running Kata smoke pod on pool '$pool'"
  POD_NAME="$pod" AGENTPOOL="$pool" KATA_RUNTIME_CLASS="$KATA_RUNTIME_CLASS" \
  BENCH_IMAGE="$BENCH_IMAGE" \
    envsubst < ../manifests/pods/kata-smoke.tmpl.yaml | kubectl apply -f -
  if ! wait_ready "$pod" default 300; then
    kubectl logs "$pod" >&2 || true
    kubectl delete pod "$pod" --ignore-not-found >/dev/null 2>&1 || true
    die "Kata smoke pod failed on pool '$pool'. $REMOTE_VM_SKU/$LOCAL_VM_SKU likely lacks nested-virt support for Pod Sandboxing. ABORTING."
  fi
  kubectl logs "$pod" | grep -q KATA_SMOKE_OK \
    || die "Kata smoke pod on '$pool' did not report KATA_SMOKE_OK. ABORTING."
  kubectl delete pod "$pod" --ignore-not-found >/dev/null 2>&1 || true
  log "Kata smoke OK on pool '$pool'"
}

smoke "$KATA_POOL"
smoke "$LOCAL_POOL"

log "provisioning complete. Next: ./01-storage.sh"
