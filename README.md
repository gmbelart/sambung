# Sambung

Klien SSH untuk Ubuntu dan Android, dengan brankas host terenkripsi yang
disinkronkan lewat repo GitHub private milik pengguna sendiri.

- Brankas memakai Argon2id dan AES-256-GCM. GitHub hanya menerima data yang
  sudah terenkripsi.
- Sinkronisasi opsional. Perubahan dari beberapa perangkat digabung per host.

Masih dalam pengembangan. Versi Android belum diuji.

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
