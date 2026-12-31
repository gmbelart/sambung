import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';

import 'terminal_page.dart';
import 'vault.dart';

/// Sidik jari server berbeda dari yang tersimpan.
class HostKeyChanged implements Exception {
  const HostKeyChanged(this.saved, this.received);
  final String saved, received;
}

/// Satu koneksi SSH ke [host], dari membuka soket sampai login diterima.
class SshLink {
  SshLink(
    this.host,
    this.vault, {
    required this.confirmHostKey,
    required this.password,
    required this.userInfo,
  });

  final Host host;
  final Vault vault;
  final ConfirmHostKey confirmHostKey;
  final Future<String?> Function() password;
  final Future<List<String>?> Function(SSHUserInfoRequest request) userInfo;

  SSHClient? _client;
  bool _closed = false;

  /// Null bila [close] dipanggil sebelum koneksi selesai dibuka.
  Future<SSHClient?> open() async {
    final identities = host.privateKey.isEmpty
        ? null
        : SSHKeyPair.fromPem(
            host.privateKey,
            host.passphrase.isEmpty ? null : host.passphrase,
          );
    // SLOT-07 soket lewat jump host
    final socket = await SSHSocket.connect(
      host.address,
      host.port,
      timeout: const Duration(seconds: 15),
    );
    if (_closed) {
      socket.destroy();
      return null;
    }
    HostKeyChanged? changed;
    final client = _client = SSHClient(
      socket,
      username: host.username,
      identities: identities,
      onVerifyHostKey: (type, bytes) async {
        final print = utf8.decode(bytes);
        if (host.fingerprint == print) return true;
        if (host.fingerprint.isNotEmpty) {
          changed = HostKeyChanged(host.fingerprint, print);
          return false;
        }
        if (!await confirmHostKey(host, type, print)) return false;
        host.fingerprint = print;
        await vault.trust(host, print);
        return true;
      },
      // Dengan private key, password hanya dipakai bila memang disimpan.
      onPasswordRequest: host.password.isEmpty && identities != null
          ? null
          : password,
      onUserInfoRequest: userInfo,
    );
    try {
      await client.authenticated;
    } catch (_) {
      if (changed case final changed?) throw changed;
      rethrow;
    }
    return _closed ? null : client;
  }

  void close() {
    _closed = true;
    _client?.close();
    // SLOT-07 tutup jump host
  }
}
