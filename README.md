# Sambung

Terminal lokal dan klien SSH untuk Ubuntu dan Android, dengan brankas host
terenkripsi yang disinkronkan lewat repo GitHub private milik pengguna sendiri.

- Brankas memakai Argon2id dan AES-256-GCM. GitHub hanya menerima data yang
  sudah terenkripsi.
- Sinkronisasi opsional. Perubahan dari beberapa perangkat digabung per host.
- Buka cepat: di Android dengan sidik jari atau kunci layar, di Linux lewat
  keyring login. Master password tetap berlaku.
- Di desktop, terminal lokal langsung terbuka saat aplikasi dimulai, tanpa
  membuka brankas. Host tersimpan tetap memerlukan brankas.
- Satu tampilan untuk desktop dan HP: daftar host dengan pencarian dan grup,
  sambung cepat lewat `user@alamat`, banyak sesi, dan baris tombol terminal di
  layar sentuh. Pintasan keyboard ada di menu Pengaturan.

Masih dalam pengembangan. Versi Android baru diuji di emulator.

## Build

```bash
flutter pub get
flutter test
flutter build linux --release
flutter build apk --release --split-per-abi
```

APK rilis ditandatangani dengan kunci di `android/key.properties`, yang tidak
ikut ke git. Tanpa berkas itu, kunci debug yang dipakai.

Sinkronisasi memakai GitHub App [Sambung Terminal](https://github.com/apps/sambung-terminal).
Untuk fork dengan GitHub App sendiri (Device Flow aktif, izin Contents read and
write), ganti identitasnya saat build:

```bash
flutter build linux --release \
  --dart-define=GITHUB_CLIENT_ID=... \
  --dart-define=GITHUB_APP_SLUG=...
```

## Lisensi

[MIT](LICENSE)
