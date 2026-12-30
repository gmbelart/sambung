# Sambung

Klien SSH untuk Ubuntu, Windows, Mac, dan Android, dengan brankas host terenkripsi yang
disinkronkan lewat repo GitHub private milik pengguna sendiri.

- Brankas memakai Argon2id dan AES-256-GCM. GitHub hanya menerima data yang
  sudah terenkripsi.
- Sinkronisasi opsional. Perubahan dari beberapa perangkat digabung per host.

- Satu tampilan untuk desktop dan HP: daftar host dengan pencarian dan grup,
  sambung cepat lewat `user@alamat`, banyak sesi, dan baris tombol terminal di
  layar sentuh. Pintasan keyboard ada di menu Tampilan.

Masih dalam pengembangan. Versi Android baru diuji di emulator.

## Pasang

Unduh dari halaman [Releases](https://github.com/gmbelart/sambung/releases),
lalu ikuti [cara memasang](installer/README.md). Perubahan tiap versi ada di
[CHANGELOG.md](CHANGELOG.md).

## Membuat rilis

1. Naikkan `version` di `pubspec.yaml` dan tulis perubahannya di
   `CHANGELOG.md` dengan judul nomor versi yang sama.
2. Setelah masuk ke `main`, buat tag `v` diikuti nomor versi, misalnya
   `v1.0.0`, lalu push tag itu.
3. GitHub membuat installer, mengujinya, lalu menyiapkan rilis berstatus draf.
   Periksa draf itu, lalu terbitkan.

## Build

```bash
flutter pub get
flutter test
flutter build linux --release
```

Sinkronisasi membutuhkan GitHub App dengan Device Flow aktif dan izin
Contents (read and write):

```bash
flutter build linux --release \
  --dart-define=GITHUB_CLIENT_ID=... \
  --dart-define=GITHUB_APP_SLUG=...
```
