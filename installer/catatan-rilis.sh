#!/usr/bin/env bash
# Mencetak catatan rilis untuk versi di pubspec.yaml: isi CHANGELOG.md untuk
# versi itu, lalu cara memasang. Gagal bila versinya belum ada di CHANGELOG.md.
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)
notes=$(awk -v h="## $version" '$0 == h {on = 1; next} /^## / {on = 0} on' CHANGELOG.md)
[ -n "${notes//[[:space:]]/}" ] || {
  echo "CHANGELOG.md belum berisi versi $version" >&2
  exit 1
}
printf '## Yang baru\n%s\n\n' "$notes"
sed "s/<versi>/$version/g" installer/README.md
