#!/usr/bin/env bash
# Verilate and run the testbench; writes quine.fst next to this script.
# Run from the sim/ directory (paths, including $readmemh's, assume it).
set -euo pipefail
cd "$(dirname "$0")"

# Packages first, mirroring buildprog.tcl
pkgs=$(find ../rtl -name '*_pkg.sv' | sort)
mods=$(find ../rtl -name '*.sv' ! -name '*_pkg.sv' | sort)

verilator --binary --timing -j 0 -Wno-fatal --trace-fst \
    --top-module quine_tb \
    $pkgs $mods quine_tb.sv

./obj_dir/Vquine_tb
echo "wrote $(pwd)/quine.fst"
