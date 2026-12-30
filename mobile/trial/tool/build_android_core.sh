#!/usr/bin/env bash
# Build the gomobile-bound Go core for Android into the plugin's libs dir.
#
# Run from anywhere; the script cd's to the repository root itself. Needs Go
# 1.27.3 and the Android SDK (platform 34+, build-tools); with CGO_ENABLED=0
# no NDK is needed.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
out="$(cd "$here/.." && pwd)/packages/yamabiko_core/android/libs/yamabiko.aar"

cd "$root"

go get golang.org/x/mobile/bind@latest
gomobile init
mkdir -p "$(dirname "$out")"
CGO_ENABLED=0 gomobile bind -target=android -androidapi 24 -o "$out" ./mobile

echo "built: $out"
