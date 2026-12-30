#!/usr/bin/env bash
# Membungkus hasil `flutter build macos --release` menjadi .dmg berisi
# Sambung.app dan pintasan ke folder Applications.
set -euo pipefail
cd "$(dirname "$0")/../.."

version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)
app=build/macos/Build/Products/Release/Sambung.app
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

codesign --verify --deep --strict "$app"
ditto "$app" "$work/Sambung.app"
ln -s /Applications "$work/Applications"
mkdir -p dist
# Di mesin GitHub, hdiutil kadang gagal sesaat dengan "Resource busy".
for attempt in 1 2 3 4 5; do
  hdiutil create -volname Sambung -srcfolder "$work" -fs HFS+ -format UDZO -ov \
    "dist/Sambung-$version-Mac.dmg" && exit 0
  sleep $((attempt * 5))
done
echo "File .dmg gagal dibuat" >&2
exit 1
