#!/bin/sh
# Builds dist/core.wasm, the generator the web game loads: the Journey table from
# web/grid-journey.js, the modules' inline tests, then the release build.
#   ENCANTIS (default: encantis) is the compiler's command.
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
