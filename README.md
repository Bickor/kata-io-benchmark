# Kata vs runc I/O Benchmark on AKS

Reproducible benchmark comparing **runc** and **Kata Containers (AKS Pod Sandboxing)**
sequential/random I/O across remote storage backends, to characterize the
write-throughput regression tracked in mariner-org WI 19898 (~88% seq-write loss).

See `../docs/superpowers/specs/2026-06-16-kata-io-benchmark-design.md` for the design.

## What it measures

- **Runtimes:** runc vs `kata-vm-isolation`.
- **Backends:** Blob NFS (primary), Azure Files (NFS v4.1), Managed Disk (Premium SSD),
  local NVMe baseline (emptyDir on D32ds_v6).
- **Workloads:** `dd` seq write/read (original repro) + fio {seqwrite, seqread,
  randwrite, randread, randrw 70/30} swept over bs {4k,64k,1M} × iodepth {1,16,64}.
- **Reps:** 3 per combo; report shows median [min–max].

## Prerequisites

- Azure CLI ≥ 2.80, logged in (`az login`) with the target subscription selected
  (`az account set --subscription <id>`).
- `kubectl`, `jq`, `envsubst` (gettext) installed locally.
- Quota for the node pools below in your chosen region.

## Cost warning

This creates **three user node pools** on large SKUs plus premium storage — real spend.
Run the **entire matrix in one session** and tear down immediately after.

| Pool | SKU | Purpose |
|---|---|---|
| systempool | Standard_D4s_v5 ×1 | AKS system |
| runcpool | Standard_D32s_v6 ×1 | runc remote-storage runs |
| katapool | Standard_D32s_v6 ×1 | Kata remote-storage runs |
| localpool | Standard_D32ds_v6 ×1 | local-NVMe baseline (both runtimes) |

## Quick start

```bash
cd kata-io-benchmark/scripts

# 1. Provision RG + AKS + 3 pools. ABORTS LOUDLY if Kata/Pod-Sandboxing
#    is unsupported on the chosen SKUs (no silent SKU swap).
./00-provision.sh

# 2. Create StorageClasses + PVCs for the selected backends.
./01-storage.sh

# 3. Run the full matrix (runtime × backend × rep). Long-running.
./02-run.sh

# 4. Aggregate raw fio/dd output into results/report.md.
./03-report.sh

# 5. ALWAYS tear down to stop billing (deletes the resource group).
FORCE=1 ./99-teardown.sh    # or run without FORCE for interactive confirm
```

## Configuration

All knobs live in `scripts/env.sh` and can be overridden via environment:

```bash
LOCATION=westus3 REPS=3 BACKENDS="blobnfs local" ./02-run.sh
```

Key variables: `RG`, `LOCATION`, `CLUSTER`, `K8S_VERSION`, `REMOTE_VM_SKU`,
`LOCAL_VM_SKU`, `REPS`, `BLOCK_SIZES`, `IO_DEPTHS`, `FIO_JOBS`, `BACKENDS`,
`RUNTIMES`, `BENCH_IMAGE`.

## Outputs

- `results/raw/` — per-combo fio JSON (`<runtime>__<backend>__rep<N>__<job>__bs<bs>__qd<qd>.json`)
  and dd logs (`..._dd_seqwrite.log`, `..._dd_seqread.log`).
- `results/report.md` — median [min–max] write-bandwidth table with a
  **kata % of runc** column (the regression headline) plus a dd seq-write table.

## How Kata is enabled

The `katapool` and `localpool` are created with
`--workload-runtime KataVmIsolation --os-sku AzureLinux`. AKS then exposes the
`kata-vm-isolation` RuntimeClass; benchmark pods opt in via
`runtimeClassName: kata-vm-isolation`. `00-provision.sh` verifies the RuntimeClass
exists and runs a smoke pod on each Kata pool before proceeding.

## Caveats / confounders

- **Azure Files** is benchmarked over **NFS v4.1**, not SMB, for an apples-to-apples
  comparison with Blob NFS. Real-world SMB results may differ.
- The **local baseline** runs on **D32ds_v6** (true local NVMe), a different SKU than
  the D32s_v6 remote pools. Treat it as a hardware floor, not a like-for-like row.
- `D32s_v6` has no local temp disk; that is *why* the local baseline uses `D32ds_v6`.
- fio `size=1G`, `runtime=30s time_based` bound cost; raise them for steadier numbers.

## Troubleshooting

- **`00-provision.sh` aborts at RuntimeClass check:** the SKU/region/feature doesn't
  support Pod Sandboxing. Confirm `Standard_D32s_v6` availability and that the
  Pod Sandboxing preview/feature is enabled for your subscription; do **not** silently
  switch SKUs — update `env.sh` deliberately.
- **PVC stuck Pending:** check `kubectl describe pvc <name>`; managed disk binds on
  first pod mount (`WaitForFirstConsumer`-like behavior depending on SC).
- **fio install fails in pod:** override `BENCH_IMAGE` with an image that ships fio.
