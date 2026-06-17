#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
source ./lib.sh

require jq

RAW="../$RESULTS_DIR"
OUT="../$REPORT_FILE"
mkdir -p "$(dirname "$OUT")"

# median of stdin numbers (one per line)
median() {
  sort -n | awk '{a[NR]=$1} END{
    if(NR==0){print "NA"; exit}
    if(NR%2){print a[(NR+1)/2]} else {printf "%.2f",(a[NR/2]+a[NR/2+1])/2}
  }'
}
minv() { sort -n | head -1; }
maxv() { sort -n | tail -1; }

# Extract write+read bandwidth (KiB/s) from a fio json file -> "wbw rbw"
extract_bw() {
  # tolerate empty/truncated json (e.g. a fio run that died mid-write) -> treat as 0 0
  local out
  out="$(jq -r '(.jobs[0].write.bw // 0) , (.jobs[0].read.bw // 0)' "$1" 2>/dev/null | paste -sd' ' -)"
  [ -n "$out" ] && echo "$out" || echo "0 0"
}

{
  echo "# Kata vs runc I/O Benchmark — Results"
  echo
  echo "_Generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)_"
  echo
  echo "Reps per combo: $REPS. Bandwidth in MiB/s (fio bw KiB/s ÷ 1024). Reported as median [min–max]."
  echo
   echo "> Confounders: Azure Files uses **NFS v4.1** (not SMB). The \`local\` row is **emptyDir on $LOCAL_VM_SKU local NVMe**, a different SKU than the $REMOTE_VM_SKU remote pools."
   echo
   echo "> ⚠️ **Authoritative write metric = the dd (fdatasync) section below.** The fio write-bandwidth table is **page-cache contaminated**: with a short \`runtime=10s\` + \`time_based\`, writes are absorbed by page cache and \`fsync_on_close\` drains *after* the timed window, so reported bw measures buffering, not durable storage throughput. On Kata the extra **guest-VM page-cache layer inflates fio write bw** (it can appear faster than runc — physically implausible). Use dd for the write conclusion; fio write rows are kept for completeness only."
   echo
   echo "## dd sequential write — durable throughput summary (AUTHORITATIVE)"
   echo
   echo "Original 19898 repro pattern: \`dd if=/dev/zero of=/mnt/data/x bs=1M count=256 conv=fdatasync\`. Median [min–max] MB/s across $REPS reps."
   echo
   echo "| backend | runc MB/s median [min–max] | kata MB/s median [min–max] | kata % of runc |"
   echo "|---|---|---|---|"
   for backend in $BACKENDS; do
     declare -A dm=()
     for runtime in runc kata; do
       vals=()
       for rep in $(seq 1 "$REPS"); do
         lf="$RAW/${runtime}__${backend}__rep${rep}__dd_seqwrite.log"
         [ -f "$lf" ] || continue
         # dd reports e.g. "305 MB/s" or "1.3 GB/s" or "21.9 MB/s" (decimal units) -> normalize to MB/s
         mb="$(grep -Eo '[0-9.]+ [GMk]?B/s' "$lf" | tail -1 | awk '{u=$2; v=$1; if(u=="GB/s")v*=1000; else if(u=="kB/s")v/=1000; printf "%.1f", v}')"
         [ -n "$mb" ] && vals+=("$mb")
       done
       if [ "${#vals[@]}" -eq 0 ]; then dm[$runtime]="NA"; dm[${runtime}_lo]="NA"; dm[${runtime}_hi]="NA"
       else dm[$runtime]="$(printf '%s\n' "${vals[@]}"|median)"; dm[${runtime}_lo]="$(printf '%s\n' "${vals[@]}"|minv)"; dm[${runtime}_hi]="$(printf '%s\n' "${vals[@]}"|maxv)"; fi
     done
     dpct="NA"
     if [ "${dm[runc]}" != "NA" ] && [ "${dm[kata]}" != "NA" ]; then
       dpct="$(awk -v k="${dm[kata]}" -v r="${dm[runc]}" 'BEGIN{if(r>0)printf "%.1f%%",100*k/r; else print "NA"}')"
     fi
     printf '| %s | %s [%s–%s] | %s [%s–%s] | %s |\n' "$backend" \
       "${dm[runc]}" "${dm[runc_lo]}" "${dm[runc_hi]}" \
       "${dm[kata]}" "${dm[kata_lo]}" "${dm[kata_hi]}" "$dpct"
   done
   echo
   echo "## fio write bandwidth (MiB/s) — ⚠️ cache-contaminated, see caveat above"
  echo
  echo "| backend | job | bs | qd | runc median [min–max] | kata median [min–max] | kata % of runc |"
  echo "|---|---|---|---|---|---|---|"
} > "$OUT"

for backend in $BACKENDS; do
  for job in $FIO_JOBS; do
    for bs in $BLOCK_SIZES; do
      for iod in $IO_DEPTHS; do
        # gather per-runtime write bw across reps
        declare -A med
        for runtime in runc kata; do
          vals=()
          for rep in $(seq 1 "$REPS"); do
            f="$RAW/${runtime}__${backend}__rep${rep}__${job}__bs${bs}__qd${iod}.json"
            [ -f "$f" ] || continue
            wbw="$(extract_bw "$f" | awk '{print $1}')"
            # KiB/s -> MiB/s
            vals+=("$(awk -v v="$wbw" 'BEGIN{printf "%.2f", v/1024}')")
          done
          if [ "${#vals[@]}" -eq 0 ]; then
            med[$runtime]="NA"; med[${runtime}_lo]="NA"; med[${runtime}_hi]="NA"
          else
            med[$runtime]="$(printf '%s\n' "${vals[@]}" | median)"
            med[${runtime}_lo]="$(printf '%s\n' "${vals[@]}" | minv)"
            med[${runtime}_hi]="$(printf '%s\n' "${vals[@]}" | maxv)"
          fi
        done
        # skip rows where both runtimes have no data
        [ "${med[runc]}" = "NA" ] && [ "${med[kata]}" = "NA" ] && continue
        pct="NA"
        if [ "${med[runc]}" != "NA" ] && [ "${med[kata]}" != "NA" ]; then
          pct="$(awk -v k="${med[kata]}" -v r="${med[runc]}" 'BEGIN{ if(r>0) printf "%.1f%%", 100*k/r; else print "NA"}')"
        fi
        printf '| %s | %s | %s | %s | %s [%s–%s] | %s [%s–%s] | %s |\n' \
          "$backend" "$job" "$bs" "$iod" \
          "${med[runc]}" "${med[runc_lo]}" "${med[runc_hi]}" \
          "${med[kata]}" "${med[kata_lo]}" "${med[kata_hi]}" \
          "$pct" >> "$OUT"
      done
    done
  done
done

# dd headline (seq write throughput from dd logs, MB/s as dd reports)
{
  echo
  echo "## dd sequential write (original repro: bs=1M count=256 conv=fdatasync)"
  echo
  echo "| backend | runtime | rep | throughput (from dd) |"
  echo "|---|---|---|---|"
} >> "$OUT"

for backend in $BACKENDS; do
  for runtime in runc kata; do
    for rep in $(seq 1 "$REPS"); do
      log_f="$RAW/${runtime}__${backend}__rep${rep}__dd_seqwrite.log"
      [ -f "$log_f" ] || continue
      tput="$(grep -Eo '[0-9.]+ [GMk]?B/s' "$log_f" | tail -1 || echo 'NA')"
      printf '| %s | %s | %s | %s |\n' "$backend" "$runtime" "$rep" "$tput" >> "$OUT"
    done
  done
done

log "report written to $REPORT_FILE"
