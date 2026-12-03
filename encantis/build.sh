#!/bin/sh
# Builds the generator: dist/core.wasm, which the web game loads, and c/, the same
# program as C for the native apps (flutter/hook/build.dart). First the Journey
# table from web/grid-journey.js, then the modules' inline tests.
#   ENCANTIS (default: encantis) is the compiler's command. c/ needs wabt's wasm2c
#   (brew install wabt), on the PATH or named by WASM2C.
set -e
cd "$(dirname "$0")"
ENCANTIS=${ENCANTIS:-encantis}
node scripts/journey.cjs
for f in src/*.ents src/lib/*.ents; do
  if grep -q '^test ' "$f"; then
    out=$($ENCANTIS test "$f" 2>&1) || { echo "$out"; exit 1; }
    echo "$f: $(echo "$out" | tail -1)"
  fi
done
$ENCANTIS wasm src/core.ents --release -o dist/core.wasm
# From the same release build as dist/core.wasm. Bounds checks, not guard pages:
# an app's signal handlers are its own (c/README.md).
$ENCANTIS lib src/core.ents -o c --checks bounds --release
