import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'strings.dart';

/// Mengabarkan jumlah sesi SSH aktif ke layanan latar belakang Android.
/// Tidak melakukan apa pun di platform lain.
class BackgroundSessions {
  static const channel = MethodChannel('sambung/sesi');

  static int _lastCount = 0;
  static String _lastBody = '';
  static String _lastDisconnect = '';
  static bool _handlerReady = false;
  static VoidCallback? _onDisconnectAll;

  /// Dipanggil saat pengguna menekan aksi "Putuskan semua" di pemberitahuan.
  static VoidCallback? get onDisconnectAll => _onDisconnectAll;
  static set onDisconnectAll(VoidCallback? callback) {
    _onDisconnectAll = callback;
    if (callback != null) _ensureHandler();
  }

  static void _ensureHandler() {
    if (_handlerReady) return;
    _handlerReady = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'disconnectAll') {
        _onDisconnectAll?.call();
      }
    });
  }

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Menyalakan, memperbarui, atau mematikan layanan latar belakang sesuai
  /// jumlah sesi SSH yang tersambung atau sedang menunggu sambung ulang.
  /// Hanya mengirim ke Android bila jumlah atau teks pemberitahuannya berubah.
  /// [again] mengirim ulang walau sama, karena Android bisa menolak memulai
  /// layanan selama aplikasi di latar belakang.
  static Future<void> update(
    int count, [
    Strings? tr,
    bool again = false,
  ]) async {
    if (!_supported) return;
    final next = count < 0 ? 0 : count;
    final strings = tr ?? Language.en.strings;
    final body = next > 0 ? strings.reconnectNotificationBody(next) : '';
    final disconnect = next > 0 ? strings.reconnectDisconnectAll : '';
    if (!(again && next > 0) &&
        next == _lastCount &&
        body == _lastBody &&
        disconnect == _lastDisconnect) {
      return;
    }
    _lastCount = next;
    _lastBody = body;
    _lastDisconnect = disconnect;
    try {
      await channel.invokeMethod<void>('update', {
        'count': next,
        'body': body,
        'disconnectLabel': disconnect,
        'channelName': strings.reconnectNotificationChannel,
      });
    } catch (_) {
      // Kegagalan memulai layanan tidak boleh memutus sesi atau menutup aplikasi.
    }
  }

  @visibleForTesting
  static void reset() {
    _lastCount = 0;
    _lastBody = '';
    _lastDisconnect = '';
    _onDisconnectAll = null;
    _handlerReady = false;
  }
}
