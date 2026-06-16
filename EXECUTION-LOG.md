# Execution Log — Kata vs runc I/O Benchmark

This log records, per task, the **steps taken** and their **outcomes** so the build is
reproducible. Plan: `../docs/superpowers/plans/2026-06-16-kata-io-benchmark.md`.
Design: `../docs/superpowers/specs/2026-06-16-kata-io-benchmark-design.md`.

**Execution mode:** files built directly in this folder (no per-task commit ceremony per
user request); a contained git repo lives in `kata-io-benchmark/` purely so the tree can be
snapshotted/zipped. Each task's plan-defined validation commands (`bash -n`, `shellcheck`,
`kubectl --dry-run=client --validate=false`, synthetic functional tests) serve as the
quality gate. Tasks 0–11 are local/free; **Task 12 is the only Azure-spending step and is
gated on explicit user go-ahead.**

**Local tooling verified present:** git, bash, shellcheck, kubectl, envsubst, jq, az.

---

## Task 0 — Scaffold directory tree

**Steps**
- `mkdir -p` the six dirs: `scripts/`, `manifests/{storageclasses,pvcs,pods}/`, `fio/jobs/`, `results/raw/`.
- Created `results/raw/.gitkeep` (empty) so the dir is tracked while empty.
- `git init` inside `kata-io-benchmark/` (contained repo; not home dir, per user decision).
- `find kata-io-benchmark -type d | sort` to verify.

**Outcome**
- All six directories created and verified. Contained git repo initialized at
  `/home/mheberling/kata-io-benchmark`. `.gitkeep` in place. ✅

---

## Task 1 — fio job definitions

**Steps**
- Wrote 5 fio jobs under `fio/jobs/`: `seqwrite.fio` (rw=write, fsync_on_close),
  `seqread.fio` (rw=read), `randwrite.fio`, `randread.fio`, `randrw.fio` (rwmixread=70).
- Each shares a `[global]` block parameterized by `${DIR}`, `${BS}`, `${IODEPTH}` for the
  02-run.sh sweep; `size=1G`, `runtime=30 time_based`, `ramp_time=5` to bound cost.
- Verified with `ls` and an `envsubst` render of `seqwrite.fio` (BS=4k IODEPTH=16 DIR=/mnt/data).

**Outcome**
- All five files present; envsubst expands `directory/bs/iodepth` correctly. ✅

---

## Task 2 — Shared config (`scripts/env.sh`)

**Steps**
- Wrote `scripts/env.sh`: cluster identity (RG/LOCATION/CLUSTER/K8S_VERSION), pool names &
  SKUs (`REMOTE_VM_SKU=Standard_D32s_v6`, `LOCAL_VM_SKU=Standard_D32ds_v6`), sweep knobs
  (`REPS=3`, `BLOCK_SIZES="4k 64k 1M"`, `IO_DEPTHS="1 16 64"`, 5 `FIO_JOBS`),
  `BACKENDS="blobnfs azurefile-nfs manageddisk local"`, `RUNTIMES="runc kata"`, paths, and
  `BENCH_IMAGE` (Mariner core 2.0). All values overridable via environment.
- Validated: `bash -n scripts/env.sh`, `shellcheck scripts/env.sh`.

**Outcome**
- Syntax OK; shellcheck clean (no warnings). ✅

---

## Task 3 — Shared helpers (`scripts/lib.sh`)

**Steps**
- Wrote `scripts/lib.sh` with `log`, `die`, `require <bins...>`, `wait_ready <pod> <ns> <timeout>`
  (describes pod on failure), and `repo_root`.
- Validated: `bash -n`, `shellcheck`, and a functional smoke
  `source scripts/lib.sh; require bash; echo OK`.

**Outcome**
- Syntax OK; shellcheck clean; smoke printed `OK`. ✅

---

## Task 4 — StorageClass manifest (Azure Files NFS)

**Steps**
- Wrote `manifests/storageclasses/sc-azurefile-nfs.yaml`: provisioner `file.csi.azure.com`,
  `protocol: nfs`, `skuName: Premium_LRS`, `allowVolumeExpansion: true`,
  `reclaimPolicy: Delete`, `volumeBindingMode: Immediate`, `mountOptions: [nconnect=4]`.
- Validated: `kubectl apply --dry-run=client --validate=false`.

**Outcome**
- `storageclass.storage.k8s.io/azurefile-nfs-premium created (dry run)`; exit 0. ✅
- Note: blobnfs (`azureblob-nfs-premium`) and managed disk (`managed-csi-premium`) use
  built-in SCs from their CSI drivers — no manifest needed.

---

## Task 5 — PVCs and pod templates

**Steps**
- Wrote 3 PVCs: `pvc-blobnfs.yaml` (RWX, `azureblob-nfs-premium`, 100Gi),
  `pvc-azurefile-nfs.yaml` (RWX, `azurefile-nfs-premium`, 100Gi),
  `pvc-manageddisk.yaml` (RWO, `managed-csi-premium`, 100Gi).
- Wrote `pods/bench-pod.tmpl.yaml` (envsubst template; placeholders `${POD_NAME}`,
  `${AGENTPOOL}`, `${RUNTIME_CLASS_LINE}`, `${VOLUME_SOURCE}`, `${BENCH_IMAGE}`;
  CPU req 4/limit 8, Mem req 8Gi/limit 16Gi; mount `/mnt/data`).
- Wrote `pods/kata-smoke.tmpl.yaml` (tiny Kata validation pod).
- Validated: all 3 PVCs via `kubectl apply --dry-run=client --validate=false` (all `ok:`);
  bench-pod render with runc/emptyDir → `pod/t created (dry run)`;
  kata-smoke render → `pod/s created (dry run)`;
  realistic kata+PVC render (RUNTIME_CLASS_LINE + multi-line VOLUME_SOURCE) →
  `pod/bench-kata created (dry run)` with correct 6-space `claimName` indentation.

**Outcome**
- All dry-runs passed; both empty and populated `${RUNTIME_CLASS_LINE}` / `${VOLUME_SOURCE}`
  paths produce valid YAML. ✅
