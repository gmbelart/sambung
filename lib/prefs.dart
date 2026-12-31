import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'strings.dart';
import 'theme.dart';

/// Pengaturan tampilan perangkat ini. Tidak terenkripsi, jadi hanya boleh
/// berisi hal yang bukan rahasia. Host dicatat lewat id acaknya saja.
class Prefs extends ChangeNotifier {
  Prefs(this.file) {
    try {
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      _language = Language.values.asNameMap()[j['language']] ?? _language;
      _themeMode = ThemeMode.values.asNameMap()[j['themeMode']] ?? _themeMode;
      _fontSize = ((j['fontSize'] as num?)?.toDouble() ?? _fontSize).clamp(
        minFont,
        maxFont,
      );
      if (terminalThemes.containsKey(j['terminalTheme'])) {
        _terminalTheme = j['terminalTheme'] as String;
      }
      _quickUnlock = j['quickUnlock'] as bool? ?? _quickUnlock;
      _autoReconnect = j['autoReconnect'] as bool? ?? _autoReconnect;
      _pinned.addAll((j['pinned'] as List? ?? []).cast<String>());
      _recent.addAll((j['recent'] as List? ?? []).cast<String>());
    } catch (_) {
      // Belum ada atau rusak: pakai bawaan.
    }
  }

  static const minFont = 8.0, maxFont = 28.0, defaultFont = 14.0;

  final File file;
  Language _language = Language.en;
  ThemeMode _themeMode = ThemeMode.system;
  double _fontSize = defaultFont;
  String _terminalTheme = terminalThemes.keys.first;
  bool _quickUnlock = true;
  bool _autoReconnect = true;
  final _pinned = <String>{};
  final _recent = <String>[];
  Future<void> _pending = Future.value();

  Language get language => _language;
  ThemeMode get themeMode => _themeMode;
  double get fontSize => _fontSize;
  String get terminalTheme => _terminalTheme;
  bool get quickUnlock => _quickUnlock;
  bool get autoReconnect => _autoReconnect;
  bool isPinned(String id) => _pinned.contains(id);

  /// Id host yang terakhir dibuka, terbaru lebih dulu.
  List<String> get recent => List.unmodifiable(_recent);

  set language(Language v) => _change(() => _language = v);
  set themeMode(ThemeMode v) => _change(() => _themeMode = v);
  set terminalTheme(String v) => _change(() => _terminalTheme = v);
  set quickUnlock(bool v) => _change(() => _quickUnlock = v);
  set autoReconnect(bool v) => _change(() => _autoReconnect = v);
  set fontSize(double v) {
    final next = v.clamp(minFont, maxFont).toDouble();
    if (next != _fontSize) _change(() => _fontSize = next);
  }

  /// Selesai setelah perubahan terakhir tertulis.
  Future<void> get saved => _pending;

  void togglePin(String id) =>
      _change(() => _pinned.remove(id) || _pinned.add(id));

  void opened(String id) => _change(() {
    _recent
      ..remove(id)
      ..insert(0, id);
    if (_recent.length > 8) _recent.removeLast();
  });

  void _change(void Function() action) {
    action();
    notifyListeners();
    final text = jsonEncode({
      'language': _language.name,
      'themeMode': _themeMode.name,
      'fontSize': _fontSize,
      'terminalTheme': _terminalTheme,
      'quickUnlock': _quickUnlock,
      'autoReconnect': _autoReconnect,
      'pinned': _pinned.toList(),
      'recent': _recent,
    });
    // Gagal menyimpan pengaturan tampilan tidak perlu mengganggu pemakaian.
    _pending = _pending
        .then((_) async {
          await file.parent.create(recursive: true);
          await file.writeAsString(text);
        })
        .catchError((_) {});
  }
}
