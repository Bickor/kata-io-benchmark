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

---

## Task 6 — Teardown script (`99-teardown.sh`)

**Steps**
- Wrote `scripts/99-teardown.sh`: sources env/lib, `require az`, confirms by typing the RG
  name (`FORCE=1` skips confirm), then `az group delete --yes --no-wait`.
- Validated: `bash -n` (OK); `shellcheck` (only SC1091 info for unfollowed sourced files —
  benign); `shellcheck -x` run from `scripts/` → clean exit 0. `chmod +x` applied.

**Outcome**
- Syntax OK; shellcheck clean (SC1091 is informational only); executable bit set. ✅

---

## Task 7 — Provisioning script (`00-provision.sh`)

**Steps**
- Wrote `scripts/00-provision.sh`: creates RG + AKS system pool with blob/file/disk CSI
  drivers, waits, gets credentials, adds 3 user pools (runc D32s_v6; kata D32s_v6
  AzureLinux+KataVmIsolation; local D32ds_v6 AzureLinux+KataVmIsolation), then runs
  fail-loud Kata validation: aborts if `runtimeclass kata-vm-isolation` missing, and runs
  a smoke pod on kata + local pools requiring `KATA_SMOKE_OK` (no silent SKU swap).
- Validated: `bash -n` OK; `shellcheck -x` clean; `chmod +x`.

**Outcome**
- Syntax OK; shellcheck clean; executable. ✅

---

## Task 8 — Storage apply script (`01-storage.sh`)

**Steps**
- Wrote `scripts/01-storage.sh`: applies Azure Files NFS SC, then applies only the PVCs
  whose backend keys are in `$BACKENDS` (via `case` membership test), then waits each
  existing PVC for `phase=Bound` (180s; warns instead of failing for manageddisk RWO).
- Validated: `bash -n` OK; `shellcheck -x` clean; `chmod +x`.

**Outcome**
- Syntax OK; shellcheck clean; executable. ✅

---

## Task 9 — Matrix run driver (`02-run.sh`)

**Steps**
- Wrote `scripts/02-run.sh`: nested loop runtime × backend × rep. Per combo: `resolve_backend`
  picks pool + volume-source fragment, `render_pod` envsubst's the template, waits Ready
  (420s), `ensure_fio` (tdnf→apt fallback), `run_dd` (original repro: bs=1M count=256
  conv=fdatasync + drop_caches read), `run_fio` sweeps 5 jobs × {4k,64k,1M} × {1,16,64}
  capturing JSON to `results/raw/`, deletes pod between combos (keeps RWO managed-disk safe).
- Validated: `bash -n` OK; `shellcheck -x` clean (predicted SC2034 for `AGENTPOOL_*` did
  NOT fire — clean); `chmod +x`; offline backend check printed `local -> emptyDir path OK`.

**Outcome**
- Syntax OK; shellcheck clean; executable; offline logic check passed. ✅

---

## Task 10 — Reporter (`03-report.sh`)

**Steps**
- Wrote `scripts/03-report.sh`: `require jq`; helpers `median`/`minv`/`maxv` (awk/sort);
  `extract_bw` pulls `(.jobs[0].write.bw // 0),(.jobs[0].read.bw // 0)` via jq. Outer loop
  backend × job × bs × qd gathers per-runtime write bw across reps, converts KiB/s→MiB/s
  (÷1024), emits `median [min–max]` per runtime plus a `kata % of runc` column; skips rows
  where both runtimes are NA. Appends a second table parsing dd seq-write logs
  (`grep -Eo '[0-9.]+ [GMk]?B/s' | tail -1`). Writes `results/report.md`. All knobs
  (REPS/BACKENDS/FIO_JOBS/BLOCK_SIZES/IO_DEPTHS) honored from env.
- Validated: `bash -n` OK; `shellcheck -x` clean.
- Functional test (no cloud): created synthetic fio JSON for blobnfs/seqwrite/bs1M/qd1
  (runc bw=200000, kata bw=24000), ran `REPS=1 BACKENDS=blobnfs FIO_JOBS=seqwrite
  BLOCK_SIZES=1M IO_DEPTHS=1 ./scripts/03-report.sh`.
- Cleaned up synthetic fixtures + generated `results/report.md` (Step 4); `.gitkeep` retained.

**Outcome**
- Syntax OK; shellcheck clean; executable. Synthetic test rendered the expected row:
  runc `195.31 [195.31–195.31]`, kata `23.44 [23.44–23.44]`, `kata % of runc = 12.0%`
  — matching the ~88% write-throughput regression shape. Fixtures removed. ✅

---

## Task 11 — README runbook

**Steps**
- Wrote `README.md`: what-it-measures (runtimes/backends/workloads/reps), prerequisites,
  cost warning + node-pool table (systempool D4s_v5; runcpool/katapool D32s_v6; localpool
  D32ds_v6), quick-start (`00`→`01`→`02`→`03`→`99-teardown`), configuration/env overrides,
  outputs (raw JSON + `report.md`), how Kata is enabled (`--workload-runtime
  KataVmIsolation --os-sku AzureLinux` → `kata-vm-isolation` RuntimeClass), caveats
  (Azure Files = NFS v4.1; local = D32ds_v6 NVMe floor; D32s_v6 has no temp disk), and
  troubleshooting.
- Validated: `grep -c '```' README.md` → **4** (even — all fences balanced).

**Outcome**
- README written; fence count even (no broken code blocks). ✅

---

## Task 12 — Live run on Azure (authorized, full spend)

**Status:** COMPLETE ✅ — user authorized a full live run into subscription
`AKS Long Running Things` (`359833f5-8592-40b6-8175-edc664e2196a`), region `eastus2`,
RG `kata-io-bench-rg`, cluster `kata-io-bench` (k8s 1.33). "Headline" speed profile chosen.

**Speed profile (Headline)**
- Overrides vs design defaults: fio `runtime` 30→10, `ramp_time` 5→2;
  `FIO_JOBS="seqwrite seqread randrw"`, `BLOCK_SIZES="4k 1M"`, `IO_DEPTHS="1 64"`, `REPS=3`.
- Matrix size: 8 runtime×backend combos (runc|kata × blobnfs|azurefile-nfs|manageddisk|local)
  × 36 cells = **288 fio runs + 48 dd runs**. Wall time ≈ 2h.

**12.1 Provision** — `00-provision.sh` brought up the cluster + 4 node pools: systempool
(D4s_v5), runcpool (D32s_v6), katapool (D32s_v6, `--workload-runtime KataVmIsolation
--os-sku AzureLinux`), localpool (D32ds_v6, real NVMe baseline). Idempotent re-runs +
`wait_cluster_idle()` guard worked.

**12.2 Storage** — `01-storage.sh` provisioned the 4 backends (Blob NFS, Azure Files NFS
v4.1 premium, Azure Managed Disk, local emptyDir NVMe) and bound PVCs.

**12.3 Matrix run** — `02-run.sh` produced **288/288 fio JSON + 48/48 dd logs** in
`results/raw/`. One WARN: `kata__local__rep1__seqread__bs1M__qd64.json` = 0-byte fio file
(tolerated by `extract_bw()`; harness continued). Old `runtime=30` results archived to
`results/raw_oldtiming_archive/` (68 JSON, excluded from report).

**12.4 Report** — `03-report.sh` reran cleanly and wrote `results/report.md`. The
AUTHORITATIVE metric is **dd with `conv=fdatasync`** (durable write). dd median-summary
table (MB/s, median [min–max], kata as % of runc):

| backend         | runc median        | kata median        | kata % of runc |
|-----------------|--------------------|--------------------|----------------|
| blobnfs         | 305.0 [286–325]    | 13.3 [11.8–21.9]   | **4.4%**       |
| azurefile-nfs   | 815.0 [786–868]    | 50.6 [45.6–55.5]   | **6.2%**       |
| manageddisk     | 156.0 [146–160]    | 155.0 [153–160]    | 99.4%          |
| local (NVMe)    | 1300.0 [992–1300]  | 724.0 [696–733]    | 55.7%          |

**12.5 Teardown** — `99-teardown.sh FORCE=1` deleted RG `--no-wait`; provisioning state
confirmed `Deleting` (billing winding down).

**Outcome — reproduces work item 19898**
- The ~88% Kata write-throughput regression **reproduces strongly and is specific to
  file/NFS-backed storage routed through virtio-fs**: Kata achieves only 4.4% (Blob NFS)
  and 6.2% (Azure Files NFS) of runc's durable write throughput.
- **Block storage (Azure Managed Disk) is unaffected** (99.4%) — confirms the bottleneck is
  the virtio-fs file path, not VM isolation per se.
- **Local emptyDir NVMe** shows a moderate virtio-fs hit (~44% loss; kata 55.7% of runc).
- **fio write-bandwidth table is INVALID as a durable metric** and is flagged
  "⚠️ cache-contaminated" in the report: short `runtime=10` + `time_based` +
  `fsync_on_close` + Kata guest page-cache make Kata appear implausibly faster. Only dd
  (`conv=fdatasync`) is authoritative for durable write throughput.

**Live bugs fixed during the run**
- Removed invalid `--enable-file-driver` / `--enable-disk-driver` flags.
- `K8S_VERSION` default → 1.33.
- Detached long-running launches via `setsid` (redirect all fds) to survive tool timeouts.
- Provision idempotency + `wait_cluster_idle()`.
- `set -u` split-local smoke fix; `ensure_fio` 5× retry with WARN/skip; `run_dd` made
  non-fatal; tolerant `extract_bw()` for 0-byte JSON.

---

## Task 13 — Finalize & teardown confirmation

**Status:** COMPLETE — teardown fully confirmed.

- `az group show -n kata-io-bench-rg` now returns `ResourceGroupNotFound` — the resource
  group is gone.
- `az group list --query "[?contains(name,'kata-io-bench')]"` returns empty — no leftover
  groups, including the AKS-managed node resource group (`MC_*`). All cluster nodes, disks,
  blob/file shares, public IPs, and the cluster itself are deleted.
- Billing for all benchmark resources has stopped.

### Final deliverables
- `results/report.md` — generated report; authoritative dd table (durable-write, conv=fdatasync);
  fio write-bandwidth table flagged NOT AUTHORITATIVE (page-cache contaminated).
- `results/report.html` — self-contained human-readable report (KPI cards, dd table with bars +
  raw per-rep, collapsible fio matrix, confounders, reproduce guide).
- `results/raw/` — 288 fio JSON + 48 dd logs (1 known 0-byte WARN file).
- `scripts/`, `manifests/`, `fio/`, `README.md` — packaged, reusable provisioning + run + report
  + teardown pipeline.

### Headline result (reproduces work item 19898)
- **blobnfs:** runc 305 MB/s vs kata 13.3 MB/s → **4.4%** (≈95.6% regression).
- **azurefile-nfs:** runc 815 MB/s vs kata 50.6 MB/s → **6.2%**.
- **manageddisk (block):** runc 156 vs kata 155 MB/s → **99.4%** (no regression).
- **local (emptyDir NVMe):** runc 1300 vs kata 724 MB/s → **55.7%**.
- Conclusion: the severe Kata write-throughput regression is specific to file/NFS-backed remote
  storage routed through virtio-fs; block storage (managed disk) is unaffected.
