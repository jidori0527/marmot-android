#!/bin/sh
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#
# The panel as a Mac application, with yamabiko in it:
#
#   sh tools/macos/panel.sh OUT [VERSION]
#
# On a Mac with Xcode, Flutter and Go, from the root of the tree. It builds
# yamabiko for both processors and joins the two (lipo), builds the panel
# (flutter build macos), puts yamabiko among the application's helpers and
# the example configuration among its resources, signs the whole to run
# locally (ad hoc: there is no developer identity behind it, so a Mac that
# downloads it asks before it opens it), and leaves OUT/Yamabiko.app and
# OUT/yamabiko-VERSION-macos-panel.zip.
set -eu
out=${1:?usage: panel.sh OUT [VERSION]}
version=${2:-dev}
cd "$(dirname "$0")/../.."
mkdir -p "$out"
out=$(cd "$out" && pwd)

# Where the version is kept: in the one tree, and in yamabiko's own.
pkg=github.com/AFK-in-RL/tsubasa/internal/version
go list "$pkg" > /dev/null 2>&1 || pkg=github.com/AFK-in-RL/tsubasa/version
for arch in arm64 amd64; do
	CGO_ENABLED=0 GOOS=darwin GOARCH=$arch go build -trimpath \
		-ldflags "-s -w -X $pkg.Version=$version" -o "$out/yamabiko-$arch" ./cmd/yamabiko
done
lipo -create -output "$out/yamabiko" "$out/yamabiko-arm64" "$out/yamabiko-amd64"
rm "$out/yamabiko-arm64" "$out/yamabiko-amd64"

(cd gui && flutter pub get && flutter build macos --release)
app="$out/Yamabiko.app"
rm -rf "$app"
cp -R gui/build/macos/Build/Products/Release/Yamabiko.app "$app"
mkdir -p "$app/Contents/Helpers"
mv "$out/yamabiko" "$app/Contents/Helpers/yamabiko"
cp yamabiko.example.toml LICENSE NOTICE "$app/Contents/Resources/"

# Inside out: the helper, then the application over it.
codesign --force --sign - "$app/Contents/Helpers/yamabiko"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"

zip="$out/yamabiko-$version-macos-panel.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
echo "panel.sh: $zip"
