# Kata vs runc I/O Benchmark — Results

_Generated: 2026-06-17T01:55:31Z_

Reps per combo: 3. Bandwidth in MiB/s (fio bw KiB/s ÷ 1024). Reported as median [min–max].

> Confounders: Azure Files uses **NFS v4.1** (not SMB). The `local` row is **emptyDir on Standard_D32ds_v6 local NVMe**, a different SKU than the Standard_D32s_v6 remote pools.

> ⚠️ **Authoritative write metric = the dd (fdatasync) section below.** The fio write-bandwidth table is **page-cache contaminated**: with a short `runtime=10s` + `time_based`, writes are absorbed by page cache and `fsync_on_close` drains *after* the timed window, so reported bw measures buffering, not durable storage throughput. On Kata the extra **guest-VM page-cache layer inflates fio write bw** (it can appear faster than runc — physically implausible). Use dd for the write conclusion; fio write rows are kept for completeness only.

## dd sequential write — durable throughput summary (AUTHORITATIVE)

Original 19898 repro pattern: `dd if=/dev/zero of=/mnt/data/x bs=1M count=256 conv=fdatasync`. Median [min–max] MB/s across 3 reps.

| backend | runc MB/s median [min–max] | kata MB/s median [min–max] | kata % of runc |
|---|---|---|---|
| blobnfs | 305.0 [286.0–325.0] | 13.3 [11.8–21.9] | 4.4% |
| azurefile-nfs | 815.0 [786.0–868.0] | 50.6 [45.6–55.5] | 6.2% |
| manageddisk | 156.0 [146.0–160.0] | 155.0 [153.0–160.0] | 99.4% |
| local | 1300.0 [992.0–1300.0] | 724.0 [696.0–733.0] | 55.7% |

## fio write bandwidth (MiB/s) — ⚠️ cache-contaminated, see caveat above

| backend | job | bs | qd | runc median [min–max] | kata median [min–max] | kata % of runc |
|---|---|---|---|---|---|---|
| blobnfs | seqwrite | 4k | 1 | 0.06 [0.01–0.07] | 8.36 [7.27–11.50] | 13933.3% |
| blobnfs | seqwrite | 4k | 64 | 0.31 [0.18–0.51] | 30.74 [0.00–93.29] | 9916.1% |
| blobnfs | seqwrite | 1M | 1 | 3.36 [1.83–3.65] | 254.33 [0.00–409.60] | 7569.3% |
| blobnfs | seqwrite | 1M | 64 | 95.15 [82.10–102.78] | 407.14 [0.00–427.18] | 427.9% |
| blobnfs | seqread | 4k | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| blobnfs | seqread | 4k | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| blobnfs | seqread | 1M | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| blobnfs | seqread | 1M | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| blobnfs | randrw | 4k | 1 | 0.03 [0.03–0.04] | 0.04 [0.00–0.04] | 133.3% |
| blobnfs | randrw | 4k | 64 | 0.67 [0.50–0.70] | 0.04 [0.04–0.05] | 6.0% |
| blobnfs | randrw | 1M | 1 | 7.80 [7.09–8.46] | 5.20 [4.97–5.88] | 66.7% |
| blobnfs | randrw | 1M | 64 | 148.21 [139.50–158.46] | 0.00 [0.00–6.09] | 0.0% |
| azurefile-nfs | seqwrite | 4k | 1 | 1.29 [1.19–1.34] | 17.60 [17.39–18.42] | 1364.3% |
| azurefile-nfs | seqwrite | 4k | 64 | 39.99 [17.60–45.45] | 253.47 [0.00–279.91] | 633.8% |
| azurefile-nfs | seqwrite | 1M | 1 | 55.43 [55.09–58.58] | 845.78 [728.49–849.63] | 1525.9% |
| azurefile-nfs | seqwrite | 1M | 64 | 896.82 [814.07–918.82] | 1303.85 [1254.51–1333.50] | 145.4% |
| azurefile-nfs | seqread | 4k | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| azurefile-nfs | seqread | 4k | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| azurefile-nfs | seqread | 1M | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| azurefile-nfs | seqread | 1M | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| azurefile-nfs | randrw | 4k | 1 | 0.38 [0.38–0.38] | 0.37 [0.00–0.39] | 97.4% |
| azurefile-nfs | randrw | 4k | 64 | 20.09 [19.00–22.00] | 0.31 [0.00–0.32] | 1.5% |
| azurefile-nfs | randrw | 1M | 1 | 15.38 [12.48–18.38] | 10.08 [0.00–10.28] | 65.5% |
| azurefile-nfs | randrw | 1M | 64 | 255.42 [103.50–398.27] | 10.96 [0.00–11.46] | 4.3% |
| manageddisk | seqwrite | 4k | 1 | 1.91 [1.80–2.04] | 24.38 [0.00–24.82] | 1276.4% |
| manageddisk | seqwrite | 4k | 64 | 4.48 [1.99–13.69] | 89.99 [77.48–131.51] | 2008.7% |
| manageddisk | seqwrite | 1M | 1 | 123.50 [110.00–148.82] | 63.32 [55.99–107.62] | 51.3% |
| manageddisk | seqwrite | 1M | 64 | 100.60 [100.05–102.84] | 70.60 [57.38–110.64] | 70.2% |
| manageddisk | seqread | 4k | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| manageddisk | seqread | 4k | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| manageddisk | seqread | 1M | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| manageddisk | seqread | 1M | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| manageddisk | randrw | 4k | 1 | 1.58 [1.52–1.67] | 0.45 [0.00–3.79] | 28.5% |
| manageddisk | randrw | 4k | 64 | 3.23 [3.14–5.25] | 6.98 [0.00–7.08] | 216.1% |
| manageddisk | randrw | 1M | 1 | 112.55 [97.46–126.35] | 428.36 [0.00–765.72] | 380.6% |
| manageddisk | randrw | 1M | 64 | 99.65 [98.13–140.76] | 928.31 [853.81–1000.10] | 931.6% |
| local | seqwrite | 4k | 1 | 38.72 [32.92–46.68] | 28.69 [28.42–28.84] | 74.1% |
| local | seqwrite | 4k | 64 | 505.80 [484.60–505.95] | 815.93 [802.91–835.65] | 161.3% |
| local | seqwrite | 1M | 1 | 1930.31 [1929.71–1943.61] | 2490.82 [2451.72–2535.52] | 129.0% |
| local | seqwrite | 1M | 64 | 1952.55 [1950.48–1954.99] | 4299.62 [4285.62–4423.01] | 220.2% |
| local | seqread | 4k | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| local | seqread | 4k | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| local | seqread | 1M | 1 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| local | seqread | 1M | 64 | 0.00 [0.00–0.00] | 0.00 [0.00–0.00] | NA |
| local | randrw | 4k | 1 | 8.96 [8.90–9.02] | 0.00 [0.00–0.00] | 0.0% |
| local | randrw | 4k | 64 | 172.13 [172.05–172.22] | 13.03 [0.00–13.14] | 7.6% |
| local | randrw | 1M | 1 | 539.85 [539.15–542.54] | 900.81 [894.51–911.01] | 166.9% |
| local | randrw | 1M | 64 | 578.45 [578.11–580.68] | 1222.38 [1213.98–1223.98] | 211.3% |

## dd sequential write (original repro: bs=1M count=256 conv=fdatasync)

| backend | runtime | rep | throughput (from dd) |
|---|---|---|---|
| blobnfs | runc | 1 | 305 MB/s |
| blobnfs | runc | 2 | 286 MB/s |
| blobnfs | runc | 3 | 325 MB/s |
| blobnfs | kata | 1 | 21.9 MB/s |
| blobnfs | kata | 2 | 13.3 MB/s |
| blobnfs | kata | 3 | 11.8 MB/s |
| azurefile-nfs | runc | 1 | 786 MB/s |
| azurefile-nfs | runc | 2 | 868 MB/s |
| azurefile-nfs | runc | 3 | 815 MB/s |
| azurefile-nfs | kata | 1 | 50.6 MB/s |
| azurefile-nfs | kata | 2 | 55.5 MB/s |
| azurefile-nfs | kata | 3 | 45.6 MB/s |
| manageddisk | runc | 1 | 146 MB/s |
| manageddisk | runc | 2 | 156 MB/s |
| manageddisk | runc | 3 | 160 MB/s |
| manageddisk | kata | 1 | 155 MB/s |
| manageddisk | kata | 2 | 153 MB/s |
| manageddisk | kata | 3 | 160 MB/s |
| local | runc | 1 | 992 MB/s |
| local | runc | 2 | 1.3 GB/s |
| local | runc | 3 | 1.3 GB/s |
| local | kata | 1 | 724 MB/s |
| local | kata | 2 | 733 MB/s |
| local | kata | 3 | 696 MB/s |
