import 'strings.dart';

class StringsId extends Strings {
  const StringsId();

  // Umum.
  @override
  String get cancel => 'Batal';
  @override
  String get save => 'Simpan';
  @override
  String get close => 'Tutup';
  @override
  String get delete => 'Hapus';
  @override
  String get copy => 'Salin';
  @override
  String get paste => 'Tempel';
  @override
  String get done => 'Selesai';
  @override
  String get gotIt => 'Mengerti';
  @override
  String get notNow => 'Nanti saja';
  @override
  String get continueNext => 'Lanjut';
  @override
  String get processing => 'Memproses...';
  @override
  String get show => 'Tampilkan';
  @override
  String get hide => 'Sembunyikan';
  @override
  String get settings => 'Pengaturan';
  @override
  String saveFailed(String why) => 'Gagal menyimpan: $why';
  @override
  String get nothingMatches => 'Tidak ada yang cocok';

  // Password dan brankas.
  @override
  String get password => 'Password';
  @override
  String get masterPassword => 'Master password';
  @override
  String get repeatMasterPassword => 'Ulangi master password';
  @override
  String get newMasterPassword => 'Master password baru';
  @override
  String get repeatNewMasterPassword => 'Ulangi master password baru';
  @override
  String get min10 => 'Minimal 10 karakter';
  @override
  String get masterPasswordMin10 => 'Master password minimal 10 karakter';
  @override
  String get passwordsDiffer => 'Password tidak sama';
  @override
  String get wrongMasterPassword => 'Master password salah';
  @override
  String get forgotMasterPassword => 'Lupa master password?';
  @override
  String get unlock => 'Buka';
  @override
  String get unlockVault => 'Buka brankas';
  @override
  String get createVault => 'Buat brankas';
  @override
  String get lockVault => 'Kunci brankas';
  @override
  String get lockVaultHint => 'Kunci brankas (memutus semua sesi SSH)';
  @override
  String get welcome => 'Selamat datang di Sambung';
  @override
  String get unlockSambung => 'Buka Sambung';
  @override
  String get createIntro =>
      'Buat satu master password untuk mengamankan semua host dan key.';
  @override
  String get githubEmpty =>
      'GitHub tersambung, tapi belum ada brankas di sana.';
  @override
  String get fromGitHub => 'Sudah punya brankas? Ambil dari GitHub';
  @override
  String openFailed(String why) => 'Brankas tidak bisa dibuka: $why';
  @override
  String readFailed(String why) => 'Brankas tidak bisa dibaca: $why';
  @override
  String restoreFailed(String why) => 'Brankas gagal dipulihkan: $why';
  @override
  String vaultSaveFailed(String why) => 'Brankas gagal disimpan: $why';
  @override
  String get badVaultSettings => 'Parameter brankas tidak wajar';
  @override
  String get unknownVaultVersion => 'Versi brankas tidak dikenal';
  @override
  String get lockAndDisconnect => 'Kunci dan putuskan?';
  @override
  String lockWarning(int n) =>
      '$n sesi SSH yang masih tersambung akan diputus.';
  @override
  String get lock => 'Kunci';

  // Buka cepat.
  @override
  String get quickPhone => 'Buka dengan sidik jari atau PIN HP';
  @override
  String get quickComputer => 'Ingat di komputer ini';
  @override
  String get quickPhoneHint =>
      'Master password tidak perlu diketik lagi di HP ini.';
  @override
  String get quickComputerHint =>
      'Siapa pun yang memakai akun komputermu bisa membuka Sambung.';
  @override
  String get useFingerprint => 'Pakai sidik jari atau PIN';
  @override
  String get fingerprintPrompt => 'Pakai sidik jari atau kunci layar';
  @override
  String get quickStale =>
      'Kunci di perangkat ini sudah tidak berlaku. Masukkan master password sekali lagi.';
  @override
  String quickFailed(String why) => '$why Masukkan master password.';
  @override
  String get quickOffTitle => 'Master password tetap diperlukan';
  @override
  String quickOff(String why) =>
      '$why Kamu bisa menyalakannya lagi di Pengaturan.';
  @override
  String get secureStorageBroken =>
      'Penyimpanan aman di HP ini tidak bisa dipakai.';
  @override
  String get needScreenLock =>
      'Aktifkan dulu kunci layar atau sidik jari di pengaturan HP.';
  @override
  String get keyringUnavailable =>
      'Penyimpanan aman di komputer ini terkunci atau tidak tersedia.';

  // Recovery key.
  @override
  String get recoveryKey => 'Recovery key';
  @override
  String get saveRecoveryKey => 'Simpan recovery key';
  @override
  String get recoveryIntro =>
      'Kode ini membuka brankasmu kalau master password lupa. Catat di kertas atau password manager, jangan hanya di perangkat ini.';
  @override
  String get copyCode => 'Salin kode';
  @override
  String get copied => 'Tersalin';
  @override
  String get recoveryReplaces => 'Kode yang lama akan diganti dengan kode ini.';
  @override
  String get recoveryWarning =>
      'Siapa pun yang punya kode ini dan salinan brankasmu bisa membukanya, jadi jangan dibagikan.';
  @override
  String get iSavedIt => 'Sudah kusimpan';
  @override
  String get activate => 'Aktifkan';
  @override
  String get wrongRecoveryKey =>
      'Recovery key salah. Periksa lagi tiap kelompoknya.';
  @override
  String get recoverTitle => 'Lupa master password';
  @override
  String get recoverIntro =>
      'Masukkan recovery key yang pernah kamu simpan, lalu buat master password baru.';
  @override
  String get noRecoveryKey =>
      'Brankas ini belum punya recovery key. Kalau ada perangkat lain yang masih bisa membukanya, buat recovery key di sana lewat Pengaturan.';
  @override
  String get restore => 'Pulihkan';
  @override
  String get recoveryActive => 'Aktif. Dipakai kalau master password lupa.';
  @override
  String get recoveryMissing =>
      'Belum ada. Tanpa ini, master password yang lupa tidak bisa dipulihkan.';
  @override
  String get replace => 'Ganti';
  @override
  String get create => 'Buat';

  // Sinkronisasi.
  @override
  String get githubSync => 'Sinkronisasi GitHub';
  @override
  String get githubDenied => 'Login GitHub ditolak. Coba lagi.';
  @override
  String githubVaultUnreadable(String why) =>
      'Brankas di GitHub tidak bisa dibaca: $why';
  @override
  String get githubUnreachable =>
      'Tidak bisa menghubungi GitHub. Periksa internetmu.';
  @override
  String get repoNotReady =>
      'Repo belum bisa diakses. Pastikan kedua langkah selesai.';
  @override
  String browserFailed(String url) =>
      'Browser tidak terbuka. Buka manual: $url';
  @override
  String get syncIntro =>
      'Host dan key disimpan di repo GitHub private milikmu. Isinya dienkripsi di perangkat ini dulu, jadi GitHub tidak bisa membacanya.';
  @override
  String get enterCode => 'Masukkan kode ini di halaman GitHub:';
  @override
  String get waitingGitHub => 'Menunggu persetujuan di GitHub...';
  @override
  String get repoIntro =>
      'Sambung hanya akan punya akses ke satu repo. Ini cukup dilakukan sekali.';
  @override
  String createRepo(String repo) => 'Buat repo $repo';
  @override
  String get createRepoHint =>
      'Nama sudah terisi. Pastikan Private, lalu klik Create. Lewati bila repo sudah ada.';
  @override
  String get grantRepo => 'Beri akses ke repo itu';
  @override
  String grantRepoHint(String repo) =>
      'Pilih "Only select repositories", lalu pilih $repo.';
  @override
  String get vaultFound => 'Brankasmu ditemukan. Masukkan master password-nya.';
  @override
  String get vaultMerge =>
      'Sudah ada brankas di GitHub. Masukkan master password brankas itu untuk menggabungkannya. Setelah ini, perangkat ini memakai master password yang sama.';
  @override
  String get signInGitHub => 'Login dengan GitHub';
  @override
  String get openGitHub => 'Buka GitHub';
  @override
  String get syncOff => 'Sinkronisasi belum aktif';
  @override
  String get syncing => 'Menyinkronkan...';
  @override
  String get synced => 'Tersinkron';
  @override
  String get syncOffline =>
      'Sedang offline. Perubahan dikirim setelah tersambung lagi.';
  @override
  String get syncLoginExpired =>
      'Login GitHub sudah tidak berlaku. Sambungkan ulang.';
  @override
  String syncFailed(String why) => 'Sinkronisasi gagal: $why';
  @override
  String repoName(String repo) => 'Repo: $repo';
  @override
  String get disconnect => 'Putuskan';
  @override
  String get signInAgain => 'Login ulang';
  @override
  String get syncNow => 'Sinkronkan sekarang';
  @override
  String repoPublic(String repo) =>
      'Repo $repo bersifat publik. Ubah menjadi private dulu.';
  @override
  String get repoGone => 'Repo brankas tidak ditemukan atau aksesnya dicabut';
  @override
  String get codeExpired => 'Kode sudah kedaluwarsa. Coba lagi.';
  @override
  String get loginCancelled => 'Login dibatalkan di GitHub.';
  @override
  String loginFailed(String why) => 'Login GitHub gagal: $why';
  @override
  String githubStatus(int status) => 'GitHub menjawab status $status';
  @override
  String githubError(int status, String? why) =>
      'GitHub menjawab $status: ${why ?? 'tanpa keterangan'}';
  @override
  String get otherVaultKey =>
      'Brankas di GitHub memakai kunci lain. Putuskan lalu sambungkan ulang untuk menggabungkannya.';
  @override
  String get githubBusy =>
      'Perangkat lain terus mengubah brankas di GitHub. Coba lagi sebentar lagi.';

  // Daftar host.
  @override
  String get hosts => 'Host';
  @override
  String get hostList => 'Daftar host';
  @override
  String get newHost => 'Host baru';
  @override
  String get searchHostsShort => 'Cari atau user@alamat';
  @override
  String get searchHosts => 'Cari host, atau ketik user@alamat lalu Enter';
  @override
  String get clearSearch => 'Hapus pencarian';
  @override
  String get all => 'Semua';
  @override
  String get noHosts => 'Belum ada host';
  @override
  String get noHostsHint =>
      'Simpan server sekali, setelah itu cukup satu ketukan untuk terhubung.';
  @override
  String get addFirstHost => 'Tambah host pertama';
  @override
  String get noMatchHint =>
      'Untuk langsung terhubung, ketik lengkap seperti root@10.0.0.5';
  @override
  String get others => 'Lainnya';
  @override
  String get pinned => 'Disematkan';
  @override
  String get recent => 'Terakhir dipakai';
  @override
  String connectTo(String address) => 'Sambungkan ke $address';
  @override
  String connectAs(String user, int port) => 'Sebagai $user, port $port';
  @override
  String userAndPort(String user, int port) => '$user, port $port';
  @override
  String get openNewSession => 'Buka sesi baru';
  @override
  String get pin => 'Sematkan';
  @override
  String get unpin => 'Lepas sematan';
  @override
  String get edit => 'Ubah';
  @override
  String get duplicate => 'Duplikat';
  @override
  String openSessions(int n) => '$n sesi terbuka';
  @override
  String menuOf(String name) => 'Menu $name';
  @override
  String copyOf(String name) => '$name (salinan)';
  @override
  String deleteHost(String name) => 'Hapus $name?';
  @override
  String deleteHostBody(String target) =>
      '$target dan password atau key-nya akan dihapus dari brankas.';

  // Formulir host.
  @override
  String get editHost => 'Ubah host';
  @override
  String get required => 'Wajib diisi';
  @override
  String get keyNeedsPassphrase => 'Key ini butuh passphrase';
  @override
  String get badPrivateKey => 'Bukan private key yang dikenali';
  @override
  String get address => 'Alamat atau IP';
  @override
  String get addressHint => '10.0.0.5 atau root@10.0.0.5:22';
  @override
  String get username => 'Username';
  @override
  String get port => 'Port';
  @override
  String get portRange => '1 sampai 65535';
  @override
  String get signInMethod => 'Cara masuk';
  @override
  String get privateKey => 'Private key';
  @override
  String get privateKeyHint => 'Tempel isi file, misalnya id_ed25519';
  @override
  String get passphrase => 'Passphrase key (bila ada)';
  @override
  String get passwordHint =>
      'Kosongkan bila ingin ditanya setiap kali terhubung.';
  @override
  String get inTheList => 'Tampilan di daftar';
  @override
  String get nameOptional => 'Nama (opsional)';
  @override
  String get nameHint => 'Misalnya Server produksi';
  @override
  String get groupOptional => 'Grup (opsional)';
  @override
  String get groupHint => 'Misalnya Kantor';
  @override
  String get serverFingerprint => 'Sidik jari server';
  @override
  String get saveAndConnect => 'Simpan & sambungkan';

  // Sesi dan tab.
  @override
  String get localTerminal => 'Terminal lokal';
  @override
  String get newLocalTerminal => 'Terminal lokal baru';
  @override
  String get newConnection => 'Sambungan baru';
  @override
  String get searchAnything => 'Cari apa saja';
  @override
  String get searchCommands => 'Cari sesi, host, atau perintah';
  @override
  String get sessionOpen => 'Sesi terbuka';
  @override
  String closeNamed(String name) => 'Tutup $name';
  @override
  String get closeSession => 'Tutup sesi';
  @override
  String get sessionMenu => 'Menu sesi';
  @override
  String get duplicateSession => 'Duplikat sesi';
  @override
  String get duplicateTab => 'Duplikat tab';
  @override
  String get splitLayout => 'Susunan panel';
  @override
  String get splitRight => 'Bagi ke kanan';
  @override
  String get splitDown => 'Bagi ke bawah';
  @override
  String get layoutTwoSideBySide => '2 panel (kanan-kiri)';
  @override
  String get layoutTwoTopBottom => '2 panel (atas-bawah)';
  @override
  String get layoutThreePanels => '3 panel';
  @override
  String get layoutFourGrid => '4 panel (2×2)';
  @override
  String get closePane => 'Tutup panel';
  @override
  String get switchPane => 'Pindah panel';
  @override
  String get chooseSession => 'Pilih sesi';
  @override
  String get openTabs => 'Tab terbuka';
  @override
  String get moveToNewTab => 'Pindah ke tab baru';
  @override
  String get unlockToSeeHosts =>
      'Buka brankas untuk menyambung ke host tersimpan.';
  @override
  String get closeOthers => 'Tutup lainnya';
  @override
  String get closeToRight => 'Tutup di sebelah kanan';
  @override
  String get closeToLeft => 'Tutup di sebelah kiri';
  @override
  String get closeAll => 'Tutup semua';
  @override
  String get closeRunningTitle => 'Tutup sesi yang masih berjalan?';
  @override
  String get closeWindowTitle => 'Tutup Sambung?';
  @override
  String closeSessionWarning(String name) =>
      'Program atau koneksi masih berjalan di $name.';
  @override
  String closeSessionsWarning(int n) =>
      '$n sesi masih memiliki program atau koneksi yang berjalan.';
  @override
  String get saveHost => 'Simpan host';
  @override
  String get backToTerminal => 'Kembali ke terminal';
  @override
  String get offerSaveHost => 'Simpan host ini untuk nanti?';
  @override
  String get dismiss => 'Tidak perlu';
  @override
  String get trustTitle => 'Percaya server ini?';
  @override
  String trustBody(String address, String key) =>
      'Pertama kali terhubung ke $address.\n\n$key\n\nCocokkan dengan sidik jari di server bila bisa.';
  @override
  String get trust => 'Percaya';
  @override
  String signInTo(String name) => 'Masuk ke $name';
  @override
  String get signIn => 'Masuk';

  // Keadaan sesi.
  @override
  String get connecting => 'Menghubungkan';
  @override
  String get connectingWait => 'Menghubungkan...';
  @override
  String get connected => 'Tersambung';
  @override
  String get ended => 'Selesai';
  @override
  String get failed => 'Gagal';
  @override
  String get opening => 'Dibuka';
  @override
  String get running => 'Berjalan';
  @override
  String get connectAgain => 'Sambung lagi';
  @override
  String get openAgain => 'Buka lagi';
  @override
  String get tryAgain => 'Coba lagi';
  @override
  String get setUpHost => 'Atur host';
  @override
  String get technicalDetails => 'Detail teknis';
  @override
  String get selectAll => 'Pilih semua';
  @override
  String get clearSelection => 'Batal pilih';
  @override
  String get openLink => 'Buka link';
  @override
  String get copyLink => 'Salin link';
  @override
  String get click => 'klik';
  @override
  String linkHint(String key) => '$key+klik untuk membuka';
  @override
  String get connectionLost => 'Koneksi terputus.';
  @override
  String get sessionEnded => 'Sesi selesai.';
  @override
  String get terminalEnded => 'Terminal selesai.';
  @override
  String get shellStopped => 'Shell langsung berhenti.';
  @override
  String shellFailed(String path) => 'Shell $path tidak bisa dijalankan.';

  // Penjelasan kegagalan koneksi.
  @override
  String get hostKeyChanged =>
      'Identitas server ini berubah. Bisa jadi ada yang menyadap koneksi. Jika server memang dipasang ulang, buka Ubah host lalu hapus sidik jarinya.';
  @override
  String hostKeyDetail(String saved, String received) =>
      'Tersimpan: $saved\nDiterima: $received';
  @override
  String get loginRejected =>
      'Login ditolak. Periksa username, password, atau private key.';
  @override
  String get notTrusted => 'Server ini tidak dipercaya.';
  @override
  String get keyUnreadable =>
      'Private key tidak bisa dibuka. Periksa key dan passphrase-nya.';
  @override
  String get serverSilent =>
      'Server tidak menjawab. Pastikan server menyala dan jaringan atau VPN sudah benar.';
  @override
  String connectionRefused(int port) =>
      'Server menolak koneksi di port $port. Pastikan SSH aktif dan port-nya benar.';
  @override
  String addressNotFound(String address) =>
      'Alamat $address tidak ditemukan. Periksa penulisannya.';
  @override
  String get serverUnreachable => 'Server tidak terjangkau dari jaringan ini.';
  @override
  String get connectionFailed => 'Koneksi ke server gagal.';
  @override
  String get connectionCut => 'Koneksi terputus sebelum terminal siap.';

  // Pengaturan.
  @override
  String get language => 'Bahasa';
  @override
  String get appTheme => 'Tema aplikasi';
  @override
  String get themeSystem => 'Ikut sistem';
  @override
  String get themeDark => 'Gelap';
  @override
  String get themeLight => 'Terang';
  @override
  String get terminalColors => 'Warna terminal';
  @override
  String get colorNight => 'Malam';
  @override
  String get colorBlack => 'Hitam';
  @override
  String get colorLight => 'Terang';
  @override
  String get fontSize => 'Ukuran huruf';
  @override
  String get smallerFont => 'Kecilkan huruf';
  @override
  String get largerFont => 'Besarkan huruf';
  @override
  String get touchHint =>
      'Di terminal, cubit dengan dua jari untuk mengubah ukuran huruf. Tekan lama untuk memilih teks. Ketuk link untuk membukanya.';
  @override
  String get keyboardShortcuts => 'Pintasan keyboard';
  @override
  String get switchSession => 'Pindah sesi';
  @override
  String get goToSession => 'Ke sesi nomor 1 sampai 9';
  @override
  String get copyAndPaste => 'Salin dan tempel';

  // Baris tombol di layar sentuh, dibaca pembaca layar.
  @override
  String get interrupt => 'Hentikan perintah, Ctrl C';
  @override
  String get arrowUp => 'Panah atas';
  @override
  String get arrowDown => 'Panah bawah';
  @override
  String get arrowLeft => 'Panah kiri';
  @override
  String get arrowRight => 'Panah kanan';
  @override
  String get closeKeyboard => 'Tutup keyboard';
  @override
  String get openKeyboard => 'Buka keyboard';
  @override
  String keyLocked(String name) => '$name, terkunci';

  // SLOT-01 sesi tahan putus
  @override
  String get reconnectWaiting => 'Menyambung lagi';
  @override
  String reconnectIn(int seconds) =>
      'Koneksi terputus. Menyambung lagi dalam $seconds detik';
  @override
  String get reconnectTrying => 'Koneksi terputus. Sedang menyambung lagi...';
  @override
  String get reconnectNow => 'Sambungkan sekarang';
  @override
  String get reconnectStop => 'Berhenti';
  @override
  String reconnectAt(String time) => 'tersambung lagi $time';
  @override
  String get reconnectNeedsInput =>
      'Koneksi terputus. Masuk lagi untuk menyambung.';
  @override
  String get reconnectAuto => 'Sambungkan ulang otomatis';
  @override
  String get reconnectAutoHint =>
      'Membuka shell baru setelah putus. Program yang berjalan hanya selamat di dalam tmux atau screen.';
  @override
  String get reconnectNotificationChannel => 'Sesi SSH aktif';
  @override
  String reconnectNotificationBody(int count) => '$count sesi terhubung';
  @override
  String get reconnectDisconnectAll => 'Putuskan semua';

  // SLOT-02 perintah saat tersambung
  @override
  String get startupCommandOptional => 'Perintah saat tersambung (opsional)';
  @override
  String get startupCommandHelper =>
      'Misalnya tmux new -A -s kerja supaya pekerjaan bisa dilanjutkan dari perangkat lain.';

  // SLOT-03 perintah tersimpan
  @override
  String get savedCommands => 'Perintah tersimpan';
  @override
  String get snippetNew => 'Perintah baru';
  @override
  String get snippetEdit => 'Ubah perintah';
  @override
  String get snippetSearch => 'Cari perintah tersimpan';
  @override
  String get snippetRun => 'Jalankan';
  @override
  String get snippetTypeOnly => 'Ketik saja';
  @override
  String get snippetName => 'Nama';
  @override
  String get snippetNameHint => 'Contoh: Cek ruang disk';
  @override
  String get snippetCommand => 'Perintah';
  @override
  String get snippetCommandHint => 'Contoh: df -h';
  @override
  String get snippetRunImmediately => 'Langsung jalankan';
  @override
  String get snippetRunImmediatelyHint =>
      'Bila mati, ketukan hanya mengetikkannya supaya bisa dilengkapi dulu.';
  @override
  String get snippetLocked => 'Brankas terkunci';
  @override
  String get snippetLockedHint =>
      'Buka brankas untuk melihat dan menjalankan perintah tersimpan.';
  @override
  String get snippetEmpty => 'Belum ada perintah tersimpan';
  @override
  String get snippetEmptyHint =>
      'Simpan perintah sekali, lalu jalankan dengan satu ketukan di semua perangkat.';
  @override
  String get snippetAddFirst => 'Buat perintah pertama';
  @override
  String get snippetNotConnected =>
      'Sesi belum tersambung. Kamu tetap bisa mengubah daftar.';
  @override
  String get snippetNoSession =>
      'Buka sesi terminal untuk menjalankan perintah. Kamu tetap bisa mengubah daftar.';
  @override
  String snippetDelete(String name) => 'Hapus $name?';
  @override
  String get snippetDeleteBody => 'Perintah ini akan dihapus dari brankas.';

  // SLOT-04 cari di terminal
  @override
  String get searchInTerminal => 'Cari di terminal';
  @override
  String get searchPrevious => 'Hasil sebelumnya';
  @override
  String get searchNext => 'Hasil berikutnya';
  @override
  String get searchMatchCase => 'Bedakan huruf besar kecil';
  @override
  String get searchNoMatch => 'Tidak ditemukan';
  @override
  String searchCount(int current, int total) => '$current dari $total';

  // SLOT-05 file di server
  @override
  String get filesTitle => 'File server';
  @override
  String get filesUp => 'Naik satu folder';
  @override
  String get filesRefresh => 'Muat ulang';
  @override
  String get filesPathHint => 'Ketik lokasi folder';
  @override
  String get filesGo => 'Buka lokasi';
  @override
  String get filesShowHidden => 'Tampilkan file tersembunyi';
  @override
  String get filesHideHidden => 'Sembunyikan file tersembunyi';
  @override
  String get filesNewFolder => 'Folder baru';
  @override
  String get filesUpload => 'Unggah';
  @override
  String get filesDownload => 'Unduh';
  @override
  String get filesRename => 'Ganti nama';
  @override
  String get filesCopyPath => 'Salin lokasi';
  @override
  String get filesPathCopied => 'Lokasi disalin';
  @override
  String get filesEmptyFolder => 'Folder ini kosong';
  @override
  String get filesLoading => 'Membuka folder...';
  @override
  String get filesBrokenLink => 'Tautan rusak';
  @override
  String get filesLink => 'Tautan';
  @override
  String get filesFolderName => 'Nama folder';
  @override
  String get filesNewName => 'Nama baru';
  @override
  String get filesInvalidName =>
      'Nama tidak boleh berisi / atau berupa . atau ..';
  @override
  String filesDeleteTitle(String name) => 'Hapus $name?';
  @override
  String get filesDeleteFileBody =>
      'File ini akan dihapus permanen dari server.';
  @override
  String get filesDeleteLinkBody =>
      'Hanya tautan ini yang dihapus. File atau folder tujuannya tetap aman.';
  @override
  String get filesDeleteEmptyFolderBody =>
      'Folder kosong ini akan dihapus dari server.';
  @override
  String filesDeleteFolderBody(int count) =>
      'Folder ini beserta $count isi di dalamnya akan dihapus permanen.';
  @override
  String get filesCounting => 'Menghitung isi folder...';
  @override
  String get filesConflictTitle => 'File sudah ada';
  @override
  String filesConflictBody(String name) =>
      '"$name" sudah ada di sini. Pilih tindakan.';
  @override
  String get filesReplace => 'Ganti';
  @override
  String get filesKeepBoth => 'Simpan keduanya';
  @override
  String get filesSkip => 'Lewati';
  @override
  String get filesTransfers => 'Transfer';
  @override
  String get filesClearDone => 'Bersihkan selesai';
  @override
  String get filesQueued => 'Mengantre';
  @override
  String get filesTransferDone => 'Selesai';
  @override
  String get filesTransferCancelled => 'Dibatalkan';
  @override
  String get filesCancelTransfer => 'Batalkan transfer';
  @override
  String get filesCloseBusyTitle => 'Transfer masih berjalan';
  @override
  String filesCloseBusyBody(int count) =>
      'Masih ada $count transfer berjalan. Menutup panel akan membatalkannya.';
  @override
  String get filesCloseAndCancel => 'Tutup dan batalkan';
  @override
  String get filesDisconnected =>
      'Koneksi putus. Sambungkan ulang sesi, lalu tekan Muat ulang.';
  @override
  String get filesPermissionDenied => 'Tidak punya izin.';
  @override
  String get filesNotFound => 'File atau folder tidak ditemukan.';
  @override
  String get filesDiskFull => 'Ruang penyimpanan penuh.';
  @override
  String get filesSftpUnsupported => 'Server tidak mendukung SFTP.';
  @override
  String get filesConnectionLost => 'Koneksi terputus.';
  @override
  String get filesAlreadyExists => 'Nama itu sudah dipakai.';
  @override
  String filesOperationFailed(String why) => 'Tindakan gagal: $why';
  @override
  String filesMoreActions(String name) => 'Tindakan untuk $name';
  @override
  String get filesEditPath => 'Ketik lokasi';
  @override
  String filesUploaded(String name) => '$name selesai diunggah';
  @override
  String filesDownloaded(String name) => '$name selesai diunduh';
  @override
  String get filesSaveFailed => 'Gagal menyimpan file.';

  // SLOT-06 port forwarding
  @override
  String get forwardsTitle => 'Port';
  @override
  String forwardsTitleCount(int n) => 'Port ($n)';
  @override
  String get forwardsEmptyHint =>
      'Buka layanan di server dari perangkat ini, atau sebaliknya.';
  @override
  String get forwardsAdd => 'Tambah port';
  @override
  String get forwardsEdit => 'Ubah port';
  @override
  String get forwardsAddTemporary => 'Tambah port sementara';
  @override
  String get forwardsTemporaryBadge => 'Sementara';
  @override
  String get forwardsTemporaryHint =>
      'Port sementara tidak disimpan ke host, dan tertutup saat tab ditutup.';
  @override
  String get forwardsNextConnectHint =>
      'Perubahan berlaku mulai sambungan berikutnya.';
  @override
  String get forwardsTypeLocal => 'Lokal';
  @override
  String get forwardsTypeRemote => 'Dari server';
  @override
  String get forwardsTypeSocks => 'Proxy SOCKS5';
  @override
  String get forwardsDescLocal => 'Buka layanan di server dari perangkat ini';
  @override
  String get forwardsDescRemote => 'Buka layanan di perangkat ini dari server';
  @override
  String get forwardsDescSocks => 'Pakai server sebagai proxy (SOCKS5)';
  @override
  String get forwardsListenPort => 'Port yang dibuka';
  @override
  String get forwardsListenPortHint => 'Contoh: 5432';
  @override
  String get forwardsTargetLocal => 'Tujuan di server';
  @override
  String get forwardsTargetRemote => 'Tujuan di perangkat ini';
  @override
  String get forwardsTargetHint => 'mis. localhost:5432';
  @override
  String get forwardsTargetHelper =>
      'Isi alamat:port, atau nomor port saja untuk localhost. Untuk IPv6, pakai [::1]:5432.';
  @override
  String get forwardsBadTarget => 'Isi alamat:port (port 1 sampai 65535)';
  @override
  String get forwardsDuplicate =>
      'Sudah ada aturan dengan sisi, alamat, dan port yang sama';
  @override
  String get forwardsLowPortNote =>
      'Port di bawah 1024 biasanya perlu izin khusus.';
  @override
  String get forwardsAdvanced => 'Lanjutan';
  @override
  String get forwardsBindHost => 'Alamat dengar';
  @override
  String get forwardsBindHostHelper =>
      'Bawaannya 127.0.0.1 (hanya perangkat ini).';
  @override
  String get forwardsPublicWarning =>
      'Perangkat lain di jaringan bisa ikut masuk lewat port ini.';
  @override
  String get forwardsStatusOpening => 'Membuka...';
  @override
  String get forwardsStatusOpen => 'Terbuka';
  @override
  String get forwardsStatusStopped => 'Berhenti';
  @override
  String get forwardsStatusFailed => 'Gagal';
  @override
  String get forwardsStop => 'Hentikan';
  @override
  String get forwardsStart => 'Buka lagi';
  @override
  String get forwardsCopyAddress => 'Salin alamat';
  @override
  String get forwardsEditRule => 'Ubah aturan';
  @override
  String get forwardsDeleteRule => 'Hapus aturan';
  @override
  String get forwardsPaletteHint => 'Lihat atau tambah port untuk sesi ini';
  @override
  String forwardsOpenCount(int n) => '$n port terbuka';
  @override
  String forwardsInUseByOther(int port) =>
      'Port $port sudah dipakai program lain.';
  @override
  String forwardsInUseBySambung(int port) =>
      'Port $port sudah dibuka sesi lain dari Sambung.';
  @override
  String get forwardsHeldByOldConnection =>
      'Server mungkin masih memegang port ini untuk koneksi yang putus. Dicoba lagi sampai 10 menit.';
  @override
  String get forwardsServerRefused =>
      'Server menolak membuka port ini. Periksa AllowTcpForwarding atau GatewayPorts di server.';
  @override
  String forwardsPermissionDenied(int port) =>
      'Tidak punya izin untuk membuka port $port.';
  @override
  String forwardsOpenFailed(String detail) => 'Gagal membuka port: $detail';
  @override
  String forwardsTargetUnreachable(String target) =>
      'Tidak bisa mencapai $target. Periksa apakah layanannya menyala.';
  @override
  String forwardsConnectionError(String detail) =>
      'Ada koneksi yang gagal: $detail';
  @override
  String get forwardsNoActiveSession =>
      'Sesi belum tersambung. Port terbuka otomatis saat tersambung.';
  @override
  String get forwardsPanelEmpty => 'Belum ada port yang dibuka di sesi ini.';

  // SLOT-07 jump host
  @override
  String get jumpConnectThrough => 'Lewat host lain';
  @override
  String get jumpDirect => 'Langsung';
  @override
  String get jumpDeletedHost => 'Host sudah dihapus';
  @override
  String jumpVia(String name) => 'lewat $name';
  @override
  String get jumpViaMissing => 'perantara terhapus';
  @override
  String jumpDeleteWarning(int n) =>
      '$n host lain tersambung lewat server ini dan tidak bisa dipakai sampai diubah.';
  @override
  String jumpFailed(String name, String reason) =>
      'Tidak bisa tersambung ke $name: $reason';
  @override
  String jumpHostKeyChanged(String name) =>
      'Identitas $name berubah. Bisa jadi ada yang menyadap koneksi. Jika server memang dipasang ulang, buka Ubah host untuk $name lalu hapus sidik jarinya.';
  @override
  String jumpForwardFailed(String jump, String target) =>
      '$jump tidak bisa menjangkau $target.';
  @override
  String jumpForwardTimeout(String jump, String target) =>
      '$jump tidak bisa menjangkau $target: tidak ada jawaban.';
  @override
  String jumpForwardDenied(String jump) =>
      '$jump tidak mengizinkan penerusan koneksi.';
  @override
  String get jumpMissing =>
      'Host perantara untuk server ini sudah dihapus. Buka Ubah host untuk memilih yang lain atau sambungkan langsung.';
  @override
  String get jumpLoop =>
      'Rangkaian host perantara membentuk lingkaran. Buka Ubah host lalu periksa Lewat host lain.';
  @override
  String get jumpTooDeep =>
      'Terlalu banyak host perantara berantai (paling banyak 5). Buka Ubah host untuk memperpendeknya.';
}
