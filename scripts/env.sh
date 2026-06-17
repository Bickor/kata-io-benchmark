#!/usr/bin/env bash
# Shared configuration for the kata-io-benchmark scripts.
# Override any value via environment before invoking a script, e.g.:
#   RG=my-rg LOCATION=westus2 ./scripts/00-provision.sh

# --- Azure / cluster identity ---
export RG="${RG:-kata-io-bench-rg}"
export LOCATION="${LOCATION:-eastus2}"
export CLUSTER="${CLUSTER:-kata-io-bench}"
export K8S_VERSION="${K8S_VERSION:-1.33}"

# --- Node pools ---
export SYSTEM_POOL="systempool"
export RUNC_POOL="runcpool"
export KATA_POOL="katapool"
export LOCAL_POOL="localpool"

export SYSTEM_VM_SKU="${SYSTEM_VM_SKU:-Standard_D4s_v5}"
export REMOTE_VM_SKU="${REMOTE_VM_SKU:-Standard_D32s_v6}"   # runc + kata remote pools
export LOCAL_VM_SKU="${LOCAL_VM_SKU:-Standard_D32ds_v6}"    # local NVMe baseline pool

export NODE_COUNT_SYSTEM="${NODE_COUNT_SYSTEM:-1}"
export NODE_COUNT_REMOTE="${NODE_COUNT_REMOTE:-1}"
export NODE_COUNT_LOCAL="${NODE_COUNT_LOCAL:-1}"

# --- Runtime / runtimeclass ---
export KATA_RUNTIME_CLASS="${KATA_RUNTIME_CLASS:-kata-vm-isolation}"

# --- Benchmark sweep ---
export REPS="${REPS:-3}"
export BLOCK_SIZES="${BLOCK_SIZES:-4k 64k 1M}"
export IO_DEPTHS="${IO_DEPTHS:-1 16 64}"
export FIO_JOBS="${FIO_JOBS:-seqwrite seqread randwrite randread randrw}"

# Backends to run. local == emptyDir on the D32ds_v6 pool.
export BACKENDS="${BACKENDS:-blobnfs azurefile-nfs manageddisk local}"

# Runtimes to run.
export RUNTIMES="${RUNTIMES:-runc kata}"

# --- Paths (relative to repo root kata-io-benchmark/) ---
export RESULTS_DIR="${RESULTS_DIR:-results/raw}"
export REPORT_FILE="${REPORT_FILE:-results/report.md}"

# --- Container image used for the workload pod (must contain fio + dd + bash) ---
export BENCH_IMAGE="${BENCH_IMAGE:-mcr.microsoft.com/cbl-mariner/base/core:2.0}"
