#!/usr/bin/env bash
# Membungkus hasil `flutter build linux --release` menjadi paket .deb.
set -euo pipefail
cd "$(dirname "$0")/../.."

id=dev.sambung.sambung
version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)
arch=$(dpkg --print-architecture)
bundle=$(echo build/linux/*/release/bundle)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root=$work/debian/sambung
app=$root/usr/lib/sambung

install -d "$app" "$root/usr/bin" "$root/DEBIAN"
cp -r "$bundle/." "$app/"
# Hanya dipakai di Android, dan di desktop malah menuntut Java.
rm -f "$app/lib/libdartjni.so"
find "$root" -type d -exec chmod 755 {} +
find "$root" -type f -exec chmod 644 {} +
chmod 755 "$app/sambung"
# Buang jejak folder build dari pustaka plugin.
for lib in "$app"/lib/*.so; do
  case $lib in
    */libapp.so) ;;
    *) patchelf --set-rpath '$ORIGIN' "$lib" ;;
  esac
done
strip --strip-unneeded "$app/sambung"
ln -s ../lib/sambung/sambung "$root/usr/bin/sambung"
install -Dm644 LICENSE "$root/usr/share/doc/sambung/copyright"
install -Dm644 "installer/linux/$id.desktop" "$root/usr/share/applications/$id.desktop"
install -Dm644 assets/ikon/sambung.svg "$root/usr/share/icons/hicolor/scalable/apps/$id.svg"
install -Dm644 assets/ikon/sambung.png "$root/usr/share/icons/hicolor/512x512/apps/$id.png"

# Daftar paket pendukung dihitung dari pustaka yang benar-benar dipakai.
printf 'Source: sambung\n\nPackage: sambung\nArchitecture: any\n' > "$work/debian/control"
mapfile -t libs < <(find "$app/lib" -name '*.so*' ! -name libapp.so)
depends=$(cd "$work" && dpkg-shlibdeps -O -l"$app/lib" \
  "$app/sambung" "${libs[@]}" | sed -n 's/^shlibs:Depends=//p')
[ -n "$depends" ]
# Dimuat lewat dlopen, jadi tidak terbaca otomatis.
depends="$depends, libegl1, libgles2"

cat > "$root/DEBIAN/control" <<EOF
Package: sambung
Version: $version
Architecture: $arch
Section: net
Priority: optional
Maintainer: gmbelart <6649334+gmbelart@users.noreply.github.com>
Homepage: https://github.com/gmbelart/sambung
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Depends: $depends
Description: Klien SSH dengan brankas terenkripsi
 Menyimpan daftar host SSH di brankas terenkripsi, membuka banyak sesi
 terminal, dan bisa disinkronkan lewat repo GitHub private milik sendiri.
EOF

mkdir -p dist
out=dist/sambung_${version}_$arch.deb
dpkg-deb --root-owner-group -Zxz --build "$root" "$out"
