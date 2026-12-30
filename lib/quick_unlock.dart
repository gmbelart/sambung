import 'dart:convert';
import 'dart:io';

import 'prefs.dart';
import 'secret_store.dart';
import 'vault.dart';

class QuickUnlockCancelled implements Exception {}

/// Kunci yang tersimpan sudah tidak cocok dengan brankas.
class QuickUnlockStale implements Exception {}

class QuickUnlockFailed implements Exception {
  QuickUnlockFailed(this.message);
  final String message;
}

/// Membuka brankas tanpa mengetik master password di perangkat ini. Yang
/// disimpan adalah kunci brankas, bukan master password-nya.
class QuickUnlock {
  QuickUnlock(this.prefs, {SecretStore? store, bool? asksUser})
    : _store = store ?? SecretStore.forPlatform(),
      asksUser = asksUser ?? Platform.isAndroid;

  final Prefs prefs;
  final SecretStore? _store;

  bool get supported => _store != null;

  /// Sistem meminta sidik jari atau PIN setiap kali kunci dipakai.
  final bool asksUser;

  /// Bawaannya menyala, tapi baru berlaku setelah master password dimasukkan.
  bool get enabled => supported && prefs.quickUnlock;

  String get label =>
      asksUser ? 'Buka dengan sidik jari atau PIN HP' : 'Ingat di komputer ini';

  String get explanation => asksUser
      ? 'Master password tidak perlu diketik lagi di HP ini.'
      : 'Siapa pun yang memakai akun komputermu bisa membuka Sambung.';

  /// Null bila belum ada kunci yang tersimpan.
  Future<Vault?> open(File file) => _guard((store) async {
    try {
      final text = await store.exists() ? await store.read() : null;
      if (text == null) return null;
      return await Vault.unlockWithKey(file, base64.decode(text));
    } on SecretBroken {
      await store.clear();
      throw QuickUnlockStale();
    } on WrongPassword {
      await store.clear();
      throw QuickUnlockStale();
    }
  });

  /// Menyimpan kunci bila belum ada, sesudah master password terbukti benar.
  Future<void> enable(Vault vault) => _guard((store) async {
    if (!await store.exists()) {
      await store.write(base64.encode(vault.deviceKey));
    }
    prefs.quickUnlock = true;
  });

  Future<void> disable() => _guard((store) async {
    await store.clear();
    prefs.quickUnlock = false;
  });

  /// Tombol Kunci. Di komputer tidak ada pemeriksaan sidik jari, jadi kuncinya
  /// dihapus supaya master password benar-benar diminta lagi.
  Future<void> locked() async {
    if (!asksUser && enabled) await _guard((store) => store.clear());
  }

  Future<T> _guard<T>(Future<T> Function(SecretStore) action) async {
    try {
      return await action(_store!);
    } on SecretCancelled {
      throw QuickUnlockCancelled();
    } on SecretBroken {
      throw QuickUnlockFailed('Penyimpanan aman di HP ini tidak bisa dipakai.');
    } on SecretUnavailable {
      throw QuickUnlockFailed(
        asksUser
            ? 'Aktifkan dulu kunci layar atau sidik jari di pengaturan HP.'
            : 'Keyring komputer ini terkunci atau tidak tersedia.',
      );
    }
  }
}
