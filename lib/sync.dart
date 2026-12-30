import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'github.dart';
import 'vault.dart';

enum SyncStatus { off, syncing, done, offline, loginRequired, failed }

/// Menjaga brankas tetap sama dengan salinan terenkripsi di GitHub.
class SyncService extends ChangeNotifier {
  SyncService(
    this.vault,
    this.github, {
    this.delay = const Duration(seconds: 3),
  }) {
    vault.addListener(_changed);
    _periodic = Timer.periodic(const Duration(minutes: 5), (_) => sync());
    unawaited(sync());
  }

  final Vault vault;
  final GitHub github;

  /// Jeda setelah perubahan, supaya beberapa perubahan terkirim sekaligus.
  final Duration delay;

  SyncStatus status = SyncStatus.off;
  String? error;
  DateTime? lastSync;

  late final Timer _periodic;
  Timer? _soon;
  Future<void>? _running;
  bool _again = false, _merging = false, _stopped = false;

  void _changed() {
    if (_merging || _stopped || vault.sync == null) return;
    _soon?.cancel();
    _soon = Timer(delay, sync);
  }

  /// Dipanggil saat jendela kembali aktif, yang di desktop bisa sering sekali.
  void resumed() {
    if (_running != null) return;
    final last = lastSync;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(seconds: 30)) {
      unawaited(sync());
    }
  }

  Future<void> sync() {
    if (_stopped) return Future.value();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      if (vault.sync == null) return _set(SyncStatus.off);
      _set(SyncStatus.syncing);
      try {
        await _once();
        lastSync = DateTime.now();
        _set(SyncStatus.done);
      } on LoginRequired {
        _set(SyncStatus.loginRequired);
      } on IOException {
        _set(SyncStatus.offline);
      } on TimeoutException {
        _set(SyncStatus.offline);
      } catch (e) {
        _set(SyncStatus.failed, '$e');
      }
    } while (_again && !_stopped);
  }

  void _set(SyncStatus s, [String? message]) {
    status = s;
    error = message;
    if (!_stopped) notifyListeners();
  }

  Future<SyncConfig> _refresh(SyncConfig config) async {
    final fresh = await github.refresh(config);
    await vault.setSync(fresh);
    return fresh;
  }

  Future<void> _once() async {
    var config = vault.sync!;
    if (config.expiring) config = await _refresh(config);
    try {
      await _exchange(config);
    } on LoginRequired {
      // Jam perangkat bisa salah, jadi coba perbarui token sekali.
      if (_stopped) return;
      await _exchange(await _refresh(vault.sync!));
    }
  }

  Future<void> _exchange(SyncConfig config) async {
    for (var attempt = 1; ; attempt++) {
      if (_stopped) return;
      final remote = await github.read(config);
      if (_stopped) return;
      if (remote != null) {
        final opened = await vault.openRemote(remote.text);
        if (opened == null) {
          throw const GitHubException(
            'Brankas di GitHub memakai kunci lain. Putuskan lalu sambungkan '
            'ulang untuk menggabungkannya.',
          );
        }
        _merging = true;
        final bool behind;
        try {
          behind = await vault.merge(opened);
        } finally {
          _merging = false;
        }
        if (!behind) return;
      }
      try {
        return await github.write(config, await vault.export(), remote?.sha);
      } on RemoteChanged {
        // Perangkat lain lebih dulu mengunggah: baca dan gabungkan lagi.
        if (attempt == 4) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
      }
    }
  }

  /// Memutus sinkronisasi di perangkat ini. Data lokal dan GitHub tetap ada.
  Future<void> disconnect() async {
    _soon?.cancel();
    _stopped = true;
    try {
      await _running;
      await vault.setSync(null);
    } finally {
      _stopped = false;
    }
    _set(SyncStatus.off);
  }

  /// Selesai setelah proses yang sedang berjalan tidak lagi menulis brankas.
  Future<void> stop() async {
    _stopped = true;
    _soon?.cancel();
    _periodic.cancel();
    vault.removeListener(_changed);
    await _running;
  }
}
