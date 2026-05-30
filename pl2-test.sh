#!/bin/bash
# Capture CPU package power across a 25-second stress run.
# Shows PL2 burst (first ~2-4 s) then decay to PL1 sustained (~45 W).
set -e

sudo -v
LOG=$(mktemp)
echo "Sampling 30s @ 1s. PL2 burst is the first ~20s, then settles to PL1."
echo

sudo turbostat --quiet --show PkgWatt,Bzy_MHz,PkgTmp --interval 1 --num_iterations 30 > "$LOG" 2>&1 &
TS_PID=$!

sleep 1
echo ">>> stress --cpu 12 for 25s"
stress --cpu 12 --timeout 25
echo ">>> stress done, waiting for turbostat"

wait $TS_PID

echo
echo "=== turbostat output ==="
cat "$LOG"
rm -f "$LOG"
