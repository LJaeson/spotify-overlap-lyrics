#!/usr/bin/env bash
# Runs the test suite. With only the Command Line Tools installed (no Xcode),
# `swift test` can't find Swift Testing on its own, so point it there.
set -euo pipefail
cd "$(dirname "$0")/.."

DEV_DIR="$(xcode-select -p)"
if [[ "$DEV_DIR" == *CommandLineTools* ]]; then
  FRAMEWORKS="$DEV_DIR/Library/Developer/Frameworks"
  exec swift test \
    -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
    -Xswiftc -plugin-path -Xswiftc "$DEV_DIR/usr/lib/swift/host/plugins/testing" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$DEV_DIR/Library/Developer/usr/lib" \
    "$@"
fi
exec swift test "$@"
