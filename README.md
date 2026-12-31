# Sambung

Terminal lokal dan klien SSH untuk Ubuntu, Windows, Mac, dan Android, dengan
brankas host terenkripsi yang disinkronkan lewat repo GitHub private milik
pengguna sendiri.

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
- Sesi SSH yang putus tersambung lagi sendiri, dengan perintah awal per host.
- File server lewat SFTP, port forwarding, dan sambungan lewat jump host.
- Perintah tersimpan di brankas, dan pencarian di keluaran terminal.

Masih dalam pengembangan. Versi Android baru diuji di emulator.

## Pasang

Unduh dari halaman [Releases](https://github.com/gmbelart/sambung/releases),
lalu ikuti [cara memasang](installer/README.md). Perubahan tiap versi ada di
[CHANGELOG.md](CHANGELOG.md).

## Membuat rilis

1. Naikkan `version` di `pubspec.yaml` dan tulis perubahannya di
   `CHANGELOG.md` dengan judul nomor versi yang sama.
2. Setelah masuk ke `main`, buat tag `v` diikuti nomor versi, misalnya
   `v1.0.0`, lalu push tag itu. Installer Mac hanya dibuat di langkah ini,
   tidak saat push ke `main`. Untuk mengujinya lebih awal, jalankan alur
   Installer dari tab Actions.
3. GitHub membuat installer, mengujinya, lalu menyiapkan rilis berstatus draf.
4. Buat APK di komputer yang menyimpan kunci rilis, tambahkan ke draf itu
   dengan nama `Sambung-Android.apk`, lalu periksa dan terbitkan.

## Build

```bash
flutter pub get
flutter test
flutter build linux --release
flutter build apk --release --target-platform android-arm64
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
