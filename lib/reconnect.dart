import 'dart:async';
import 'dart:math';

import 'package:dartssh2/dartssh2.dart';

import 'ssh_link.dart';

/// Server meminta input pengguna (password yang tidak tersimpan atau OTP),
/// sehingga sambung ulang otomatis harus berhenti tanpa memunculkan dialog.
class InteractiveAuthRequired implements Exception {
  const InteractiveAuthRequired();
}

/// Menentukan jeda antarpercobaan sambung ulang dan kapan harus berhenti.
class ReconnectPolicy {
  ReconnectPolicy({
    this.delays = defaultDelays,
    this.maxElapsed = const Duration(minutes: 15),
    this.jitter = 0.2,
    Random? random,
  }) : _random = random ?? Random();

  static const defaultDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  final List<Duration> delays;
  final Duration maxElapsed;

  /// Tambahan acak (0 sampai [jitter] dari jeda dasar) agar banyak tab tidak
  /// menyambung serentak.
  final double jitter;
  final Random _random;

  /// Null berarti waktu mencoba sudah habis dan sambung ulang harus berhenti.
  Duration? next({required int attempt, required Duration elapsed}) {
    if (elapsed >= maxElapsed || delays.isEmpty) return null;
    final i = attempt < 0
        ? 0
        : attempt < delays.length
        ? attempt
        : delays.length - 1;
    final base = delays[i];
    final extra = jitter <= 0
        ? 0
        : (base.inMicroseconds * jitter * _random.nextDouble()).round();
    final delay = Duration(microseconds: base.inMicroseconds + extra);
    if (elapsed + delay > maxElapsed) return null;
    return delay;
  }
}

/// Apakah kegagalan ini layak dicoba lagi secara otomatis.
///
/// Login ditolak, sidik jari berubah atau tidak dipercaya, kunci tidak terbaca,
/// dan kebutuhan interaksi pengguna harus langsung berhenti.
bool canRetry(Object error) {
  // Kegagalan di host perantara dinilai dari penyebabnya.
  if (error is JumpFailed) return canRetry(error.cause);
  if (error is JumpForwardFailed) {
    final cause = error.cause;
    // Kode 1: perantara melarang penerusan.
    return !(cause is SSHChannelOpenError && cause.code == 1);
  }
  if (error is JumpMissing || error is JumpLoop || error is JumpTooDeep) {
    return false;
  }
  if (error is HostKeyChanged ||
      error is SSHHostkeyError ||
      error is SSHKeyDecodeError ||
      error is UnsupportedError ||
      error is InteractiveAuthRequired) {
    return false;
  }
  if (error is SSHAuthAbortError) {
    final reason = error.reason;
    return reason == null || canRetry(reason);
  }
  if (error is SSHAuthError) return false;
  return true;
}

/// Memeriksa apakah koneksi SSH masih hidup dengan ping berkala tanpa menumpuk.
class ConnectionMonitor {
  ConnectionMonitor({
    required this.ping,
    required this.onTimeout,
    this.interval = const Duration(seconds: 15),
    this.timeout = const Duration(seconds: 20),
  });

  final Future<void> Function() ping;
  final void Function() onTimeout;
  final Duration interval;
  final Duration timeout;

  Timer? _periodic;
  Timer? _deadline;
  DateTime? _deadlineAt;
  bool _inFlight = false;
  bool _stopped = false;

  bool get active => !_stopped && _periodic != null;
  bool get inFlight => _inFlight;

  void start() {
    if (_stopped || _periodic != null) return;
    _periodic = Timer.periodic(interval, (_) => pingNow());
  }

  /// Mengirim satu ping bila belum ada yang berjalan. Bila ping sedang
  /// menunggu dan [limit] lebih singkat dari sisa batasnya, batas diperketat
  /// tanpa mengirim ping kedua.
  void pingNow({Duration? limit}) {
    if (_stopped) return;
    final wait = limit ?? timeout;
    final nextDeadline = DateTime.now().add(wait);
    if (_inFlight) {
      if (_deadlineAt != null && nextDeadline.isBefore(_deadlineAt!)) {
        _setDeadline(wait, nextDeadline);
      }
      return;
    }
    _inFlight = true;
    _setDeadline(wait, nextDeadline);
    unawaited(_runPing());
  }

  void _setDeadline(Duration wait, DateTime at) {
    _deadline?.cancel();
    _deadlineAt = at;
    _deadline = Timer(wait, _timedOut);
  }

  Future<void> _runPing() async {
    try {
      await ping();
      if (_stopped) return;
      _clearFlight();
    } catch (_) {
      if (_stopped) return;
      _timedOut();
    }
  }

  void _timedOut() {
    if (_stopped) return;
    stop();
    onTimeout();
  }

  void _clearFlight() {
    _deadline?.cancel();
    _deadline = null;
    _deadlineAt = null;
    _inFlight = false;
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    _periodic?.cancel();
    _periodic = null;
    _clearFlight();
  }
}

/// Format jam lokal `HH:mm` untuk pemisah di terminal saat tersambung lagi.
String formatReconnectTime(DateTime time) {
  final h = time.hour.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}
