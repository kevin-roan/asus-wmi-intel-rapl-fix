#!/bin/bash
# Pin a single P-core to verify single-thread turbo (~4.3-4.5 GHz expected).
set -e
sudo -v

taskset -c 0 stress --cpu 1 --timeout 10 &
sleep 2
sudo turbostat --quiet --show CPU,Bzy_MHz --interval 1 --num_iterations 3
wait
