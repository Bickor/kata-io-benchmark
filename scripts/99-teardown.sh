#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
source ./lib.sh

require az

log "This will DELETE resource group '$RG' and everything in it."
if [ "${FORCE:-0}" != "1" ]; then
  read -r -p "Type the resource group name to confirm: " ans
  [ "$ans" = "$RG" ] || die "confirmation mismatch; aborting"
fi

log "deleting resource group $RG (no-wait)"
az group delete --name "$RG" --yes --no-wait
log "delete initiated. Verify later with: az group show -n $RG"
