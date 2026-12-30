import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import 'vault.dart';

/// Satu tab koneksi. Tetap hidup selama tab belum ditutup.
class Session {
  Session(this.host, this.vault, this.confirmHostKey) {
    _connect();
  }

  final Host host;
  final Vault vault;
  final Future<bool> Function(Host host, String type, String fingerprint)
  confirmHostKey;
  final terminal = Terminal(maxLines: 10000);
  final controller = TerminalController();
  final key = UniqueKey();
  SSHClient? _client;
  bool _closed = false;

  Future<void> _connect() async {
    var rejected = '';
    terminal.write('Menghubungkan ke ${host.address}:${host.port}...\r\n');
    try {
      final identities = host.privateKey.isEmpty
          ? null
          : SSHKeyPair.fromPem(
              host.privateKey,
              host.passphrase.isEmpty ? null : host.passphrase,
            );
      final socket = await SSHSocket.connect(
        host.address,
        host.port,
        timeout: const Duration(seconds: 15),
      );
      if (_closed) return socket.destroy();
      final client = _client = SSHClient(
        socket,
        username: host.username,
        identities: identities,
        onVerifyHostKey: (type, bytes) async {
          final print = utf8.decode(bytes);
          if (host.fingerprint == print) return true;
          if (host.fingerprint.isNotEmpty) {
            rejected =
                'PERINGATAN: host key server BERUBAH. Bisa jadi ada yang '
                'menyadap koneksi.\r\nTersimpan: ${host.fingerprint}\r\n'
                'Diterima : $print\r\nJika server memang dipasang ulang, '
                'hapus sidik jari lewat menu Ubah host.';
            return false;
          }
          if (!await confirmHostKey(host, type, print)) return false;
          host.fingerprint = print;
          await vault.trust(host, print);
          return true;
        },
        onPasswordRequest: host.password.isEmpty ? null : () => host.password,
        onUserInfoRequest: host.password.isEmpty
            ? null
            : (request) {
                final p = request.prompts;
                if (p.isEmpty) return <String>[];
                return p.length == 1 && !p.first.echo ? [host.password] : null;
              },
      );
      final shell = await client.shell(
        pty: SSHPtyConfig(
          type: 'xterm-256color',
          width: terminal.viewWidth,
          height: terminal.viewHeight,
        ),
      );
      terminal.buffer.clear();
      terminal.buffer.setCursor(0, 0);
      terminal.onOutput = (data) => shell.write(utf8.encode(data));
      terminal.onResize = (w, h, pw, ph) => shell.resizeTerminal(w, h, pw, ph);
      shell.resizeTerminal(terminal.viewWidth, terminal.viewHeight);
      for (final stream in [shell.stdout, shell.stderr]) {
        stream
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true))
            .listen(terminal.write, onError: (_) {});
      }
      await shell.done;
      _end('Sesi selesai.');
    } catch (e) {
      _end(rejected.isNotEmpty ? rejected : 'Gagal: $e');
    }
  }

  void _end(String message) {
    if (_closed) return;
    terminal.onOutput = null;
    terminal.onResize = null;
    terminal.write('\r\n$message\r\n');
    _client?.close();
  }

  void close() {
    _closed = true;
    _client?.close();
  }

  Future<void> copy() async {
    final selection = controller.selection;
    if (selection == null) return;
    await Clipboard.setData(
      ClipboardData(text: terminal.buffer.getText(selection)),
    );
  }

  Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) terminal.paste(data!.text!);
  }
}

class TerminalPane extends StatelessWidget {
  const TerminalPane(this.session, {super.key});

  final Session session;

  @override
  Widget build(BuildContext context) {
    return TerminalView(
      session.terminal,
      controller: session.controller,
      autofocus: true,
      padding: const EdgeInsets.all(8),
      textStyle: const TerminalStyle(fontFamily: 'monospace'),
      // Bawaan xterm mengambil Ctrl+A dan Ctrl+V, padahal dipakai di shell.
      shortcuts: const {},
      onKeyEvent: (node, event) {
        final keys = HardwareKeyboard.instance;
        if (event is! KeyDownEvent ||
            !keys.isControlPressed ||
            !keys.isShiftPressed) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyC) {
          unawaited(session.copy());
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyV) {
          unawaited(session.paste());
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
  }
}
