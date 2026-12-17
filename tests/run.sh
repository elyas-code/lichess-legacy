#!/bin/bash
# Compile and run the host-side chess engine tests (perft vs. known node counts).
set -e
cd "$(dirname "$0")"
gcc -std=c99 -O2 -Wall -Wextra -o /tmp/lcs-perft perft.c
/tmp/lcs-perft
