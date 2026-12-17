#!/bin/bash
# Builds and runs the host-side TLS client test. Optional: LICHESS_TOKEN=... for authenticated checks.
set -e
cd "$(dirname "$0")/.."
gcc -std=gnu99 -O2 -Wall -Wno-unused-function -o /tmp/lcs-https-test tests/https_test.c lichess-client-legacy/LCSHTTPS.c lichess-client-legacy/bearssl/*.c -lpthread
/tmp/lcs-https-test lichess-client-legacy/cacert.pem
