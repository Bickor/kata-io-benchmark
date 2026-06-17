#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
source ./lib.sh

require kubectl

log "applying Azure Files NFS StorageClass"
kubectl apply -f ../manifests/storageclasses/sc-azurefile-nfs.yaml

apply_pvc_if_selected() {
  # apply_pvc_if_selected <backend-key> <pvc-file>
  local key="$1" file="$2"
  case " $BACKENDS " in
    *" $key "*)
      log "applying PVC for backend '$key'"
      kubectl apply -f "$file"
      ;;
    *) log "skipping PVC for backend '$key' (not in BACKENDS)";;
  esac
}

apply_pvc_if_selected blobnfs       ../manifests/pvcs/pvc-blobnfs.yaml
apply_pvc_if_selected azurefile-nfs ../manifests/pvcs/pvc-azurefile-nfs.yaml
apply_pvc_if_selected manageddisk   ../manifests/pvcs/pvc-manageddisk.yaml

# Managed disk is RWO + Immediate-by-default; blob/file NFS bind immediately.
log "waiting for PVCs to bind (up to 180s each)"
for pvc in bench-blobnfs bench-azurefile-nfs bench-manageddisk; do
  if kubectl get pvc "$pvc" >/dev/null 2>&1; then
    kubectl wait --for=jsonpath='{.status.phase}'=Bound "pvc/$pvc" --timeout=180s \
      || log "WARN: $pvc not Bound yet (manageddisk may bind on first pod mount)"
  fi
done

log "storage ready. Next: ./02-run.sh"
