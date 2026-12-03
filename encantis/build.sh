#!/bin/sh
# Builds the generator: dist/core.wasm, which the web game loads, and c/, the same
# program as C for the native apps (flutter/hook/build.dart). First the Journey
# table from web/grid-journey.js, then the modules' inline tests.
#   ENCANTIS (default: encantis) is the compiler's command. c/ needs wabt's wasm2c
#   (brew install wabt), on the PATH or named by WASM2C. Both must be the versions in
#   ./versions, so that the output is the same wherever it is built.
set -e
cd "$(dirname "$0")"
. ./versions
ENCANTIS=${ENCANTIS:-encantis}
WASM2C=${WASM2C:-wasm2c}
have=$($ENCANTIS --version 2>/dev/null | awk '{print $2}')
[ "$have" = "$ENCANTIS_VERSION" ] || { echo "build.sh: needs encantis $ENCANTIS_VERSION (versions), found ${have:-none} at $ENCANTIS" >&2; exit 1; }
have=$($WASM2C --version 2>/dev/null) || true
[ "$have" = "$WABT_VERSION" ] || { echo "build.sh: needs wabt $WABT_VERSION's wasm2c (versions), found ${have:-none} at $WASM2C" >&2; exit 1; }
export WASM2C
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
