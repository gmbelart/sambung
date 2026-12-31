import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';

import 'jump.dart';
import 'terminal_page.dart';
import 'vault.dart';

export 'jump.dart';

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
    this.timeout = const Duration(seconds: 15),
  });

  final Host host;
  final Vault vault;
  final ConfirmHostKey confirmHostKey;
  final Future<String?> Function(Host host) password;
  final Future<List<String>?> Function(Host host, SSHUserInfoRequest request)
  userInfo;
  final Duration timeout;

  final _hops = <SSHClient>[];
  SSHClient? _client;
  bool _closed = false;

  List<SSHKeyPair>? _identities(Host target) => target.privateKey.isEmpty
      ? null
      : SSHKeyPair.fromPem(
          target.privateKey,
          target.passphrase.isEmpty ? null : target.passphrase,
        );

  Future<SSHSocket?> _connectSocket(Host target, {Host? jump}) async {
    try {
      final socket = await SSHSocket.connect(
        target.address,
        target.port,
        timeout: timeout,
      );
      if (_closed) {
        socket.destroy();
        return null;
      }
      return socket;
    } catch (e) {
      if (_closed) return null;
      if (jump != null) throw JumpFailed(jump, e);
      rethrow;
    }
  }

  Future<SSHSocket?> _forward(SSHClient via, Host jump, Host target) async {
    final future = via.forwardLocal(target.address, target.port);
    final SSHForwardChannel channel;
    try {
      channel = await future.timeout(timeout);
    } on TimeoutException catch (e) {
      // Tutup saluran bila datang setelah batas waktu.
      unawaited(future.then((c) => c.destroy(), onError: (_) {}));
      if (_closed) return null;
      throw JumpForwardFailed(jump, target, e);
    } catch (e) {
      if (_closed) return null;
      throw JumpForwardFailed(jump, target, e);
    }
    if (_closed) {
      channel.destroy();
      return null;
    }
    return channel;
  }

  Future<SSHClient?> _authenticate(
    Host target,
    SSHSocket socket,
    List<SSHKeyPair>? identities, {
    required bool isJump,
  }) async {
    if (_closed) {
      socket.destroy();
      return null;
    }
    HostKeyChanged? changed;
    final client = SSHClient(
      socket,
      username: target.username,
      identities: identities,
      onVerifyHostKey: (type, bytes) async {
        final print = utf8.decode(bytes);
        if (target.fingerprint == print) return true;
        if (target.fingerprint.isNotEmpty) {
          changed = HostKeyChanged(target.fingerprint, print);
          return false;
        }
        if (_closed) return false;
        if (!await confirmHostKey(target, type, print)) return false;
        if (_closed) return false;
        target.fingerprint = print;
        await vault.trust(target, print);
        return true;
      },
      // Dengan private key, password hanya dipakai bila memang disimpan.
      onPasswordRequest: target.password.isEmpty && identities != null
          ? null
          : () => _closed ? Future.value() : password(target),
      onUserInfoRequest: (req) =>
          _closed ? Future.value() : userInfo(target, req),
    );
    if (isJump) {
      _hops.add(client);
    } else {
      _client = client;
    }
    try {
      await client.authenticated;
    } catch (e) {
      if (_closed) return null;
      final error = changed ?? e;
      if (isJump) throw JumpFailed(target, error);
      throw error;
    }
    if (_closed) {
      client.close();
      return null;
    }
    return client;
  }

  /// Null bila [close] dipanggil sebelum koneksi selesai dibuka.
  Future<SSHClient?> open() async {
    try {
      // SLOT-07 soket lewat jump host
      final hops = jumpChain(host, vault.hosts);
      SSHClient? previous;
      Host? previousHost;
      for (final hop in hops) {
        if (_closed) return null;
        final List<SSHKeyPair>? identities;
        try {
          identities = _identities(hop);
        } catch (e) {
          throw JumpFailed(hop, e);
        }
        final socket = previous == null
            ? await _connectSocket(hop, jump: hop)
            : await _forward(previous, previousHost!, hop);
        if (socket == null || _closed) {
          socket?.destroy();
          return null;
        }
        final client = await _authenticate(
          hop,
          socket,
          identities,
          isJump: true,
        );
        if (client == null || _closed) return null;
        previous = client;
        previousHost = hop;
      }

      if (_closed) return null;
      final identities = _identities(host);
      final socket = previous == null
          ? await _connectSocket(host)
          : await _forward(previous, previousHost!, host);
      if (socket == null || _closed) {
        socket?.destroy();
        return null;
      }
      return await _authenticate(host, socket, identities, isJump: false);
    } catch (_) {
      close();
      rethrow;
    }
  }

  void close() {
    _closed = true;
    _client?.close();
    _client = null;
    // SLOT-07 tutup jump host
    for (final hop in _hops.reversed) {
      hop.close();
    }
    _hops.clear();
  }
}
