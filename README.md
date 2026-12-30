# Sambung

Klien SSH untuk Ubuntu dan Android, dengan brankas host terenkripsi yang
disinkronkan lewat repo GitHub private milik pengguna sendiri.

- Brankas memakai Argon2id dan AES-256-GCM. GitHub hanya menerima data yang
  sudah terenkripsi.
- Sinkronisasi opsional. Perubahan dari beberapa perangkat digabung per host.

- Satu tampilan untuk desktop dan HP: daftar host dengan pencarian dan grup,
  sambung cepat lewat `user@alamat`, banyak sesi, dan baris tombol terminal di
  layar sentuh. Pintasan keyboard ada di menu Tampilan.

Masih dalam pengembangan. Versi Android baru diuji di emulator.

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
