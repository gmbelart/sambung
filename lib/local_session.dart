import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_pty2/flutter_pty2.dart';

import 'strings.dart';
import 'terminal_page.dart';

typedef Shell = ({String path, List<String> arguments});

/// Tab yang menjalankan shell di komputer ini, tanpa brankas.
class LocalSession extends Session {
  LocalSession({required this.onExit, Shell? shell})
    : shell = shell ?? defaultShell(Platform.environment) {
    // Ukuran terminal baru diketahui setelah frame pertama.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => unawaited(_start()))
      ..ensureVisualUpdate();
  }

  /// Dipanggil saat shell selesai, misalnya setelah mengetik `exit`.
  final void Function(LocalSession) onExit;
  final Shell shell;
  PtySession? _pty;

  @override
  String get id => 'lokal';

  @override
  bool get isBusy {
    final pty = _pty;
    if (status != SessionStatus.connected || pty == null) return false;
    try {
      return pty.hasForegroundProcess;
    } catch (_) {
      return false;
    }
  }

  @override
  String label(Strings tr) => tr.localTerminal;

  @override
  String get subtitle => shell.path;

  @override
  String statusText(Strings tr) => switch (status) {
    SessionStatus.connecting => tr.opening,
    SessionStatus.connected => tr.running,
    SessionStatus.waiting => tr.reconnectWaiting,
    SessionStatus.ended => tr.ended,
    SessionStatus.failed => tr.failed,
  };

  @override
  String restartText(Strings tr) => tr.openAgain;

  @override
  void reconnect() {
    if (closed || _pty != null || status == SessionStatus.connecting) return;
    controller.clearSelection();
    unawaited(_start());
  }

  @override
  void release() {
    final pty = _pty;
    _pty = null;
    if (pty != null) unawaited(pty.close());
  }

  Future<void> _start() async {
    if (closed) return;
    setStatus(SessionStatus.connecting);
    final PtySession pty;
    try {
      pty = await Pty.spawn(
        PtySpawnOptions(
          executable: shell.path,
          arguments: shell.arguments,
          workingDirectory: homeDirectory(Platform.environment),
          environment: PtyEnvironment.replace(
            shellEnvironment(Platform.environment, macOS: Platform.isMacOS),
          ),
          size: PtySize(columns: terminal.viewWidth, rows: terminal.viewHeight),
        ),
      );
    } catch (e) {
      final why = e is PtyException ? e.nativeError?.message : null;
      setStatus(
        SessionStatus.failed,
        (tr) => tr.shellFailed(shell.path),
        (_) => why ?? '$e',
      );
      return;
    }
    if (closed) {
      unawaited(pty.close());
      return;
    }
    _pty = pty;
    final running = Stopwatch()..start();
    attach(
      // Shell bisa berakhir di tengah ketikan.
      (data) => pty.input.write(Uint8List.fromList(data)).ignore(),
      (w, h, _, _) {
        if (_pty != pty || w < 1 || h < 1) return;
        try {
          pty.resize(PtySize(columns: w, rows: h));
        } on PtyException {
          // Shell baru saja berakhir.
        }
      },
    );
    pty.output
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((text) {
          if (!closed) terminal.write(text);
        }, onError: (_) {});
    setStatus(SessionStatus.connected);

    var failed = false;
    try {
      final exit = await pty.done;
      failed = exit is! PtyExitCode || exit.code != 0;
    } catch (_) {
      failed = true;
    }
    if (closed) return;
    detach();
    release();
    // Shell yang langsung gagal dibiarkan terbuka supaya pesannya terbaca.
    if (failed && running.elapsed < const Duration(seconds: 2)) {
      setStatus(SessionStatus.ended, (tr) => tr.shellStopped);
    } else {
      setStatus(SessionStatus.ended, (tr) => tr.terminalEnded);
      onExit(this);
    }
  }
}

/// Shell bawaan pengguna.
Shell defaultShell(Map<String, String> env, {String? os}) {
  switch (os ?? Platform.operatingSystem) {
    case 'windows':
      final powershell =
          '${env['SystemRoot'] ?? r'C:\Windows'}'
          r'\System32\WindowsPowerShell\v1.0\powershell.exe';
      return File(powershell).existsSync()
          ? (path: powershell, arguments: ['-NoLogo'])
          : (path: env['ComSpec'] ?? 'cmd.exe', arguments: []);
    case 'macos':
      // Aplikasi yang dibuka dari Finder hanya mendapat PATH minimal, jadi
      // shell harus membaca profil login seperti di Terminal.app.
      return (path: _shell(env) ?? '/bin/zsh', arguments: ['-l']);
    default:
      return (path: _shell(env) ?? '/bin/bash', arguments: []);
  }
}

String? _shell(Map<String, String> env) {
  final shell = env['SHELL'] ?? '';
  return shell.isEmpty ? null : shell;
}

String? homeDirectory(Map<String, String> env) {
  final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
  return home.isNotEmpty && Directory(home).existsSync() ? home : null;
}

Map<String, String> shellEnvironment(
  Map<String, String> env, {
  required bool macOS,
}) {
  final result = {...env}
    // Penanda milik terminal atau peluncur yang membuka Sambung.
    ..removeWhere(
      (key, _) =>
          key.startsWith('GNOME_TERMINAL_') ||
          key.startsWith('GIO_LAUNCHED_') ||
          const {
            'VTE_VERSION',
            'TERM_PROGRAM_VERSION',
            'TERM_SESSION_ID',
            'WINDOWID',
            'COLUMNS',
            'LINES',
          }.contains(key),
    )
    ..addAll({
      'TERM': 'xterm-256color',
      'COLORTERM': 'truecolor',
      'TERM_PROGRAM': 'Sambung',
    });
  // Aplikasi macOS tidak mendapat locale, padahal shell butuh UTF-8.
  if (macOS && !['LC_ALL', 'LC_CTYPE', 'LANG'].any(result.containsKey)) {
    result['LC_CTYPE'] = 'UTF-8';
  }
  return result;
}
