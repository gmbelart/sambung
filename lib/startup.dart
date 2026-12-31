import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'vault.dart';

const _startupKey = 'startup';
const startupFieldKey = ValueKey('startupCommand');
final _newlines = RegExp(r'[\r\n]+');

/// Merapikan perintah awal menjadi satu baris. Baris baru diganti spasi,
/// spasi di awal dan akhir dibuang.
String cleanStartup(String text) => text.replaceAll(_newlines, ' ').trim();

extension HostStartup on Host {
  /// Kosong bila tidak ada, atau bila isinya bukan teks.
  String get startup {
    final value = extra?[_startupKey];
    return value is String ? cleanStartup(value) : '';
  }
}

/// Menulis perintah awal ke [extra], atau menghapus kuncinya bila kosong.
void writeStartup(Map<String, dynamic> extra, String text) {
  final cleaned = cleanStartup(text);
  if (cleaned.isEmpty) {
    extra.remove(_startupKey);
  } else {
    extra[_startupKey] = cleaned;
  }
}

/// Mengirim perintah awal sekali ke [shell] bila host memilikinya.
void sendStartup(SSHSession shell, Host host) {
  final command = host.startup;
  if (command.isEmpty) return;
  shell.write(Uint8List.fromList(utf8.encode('$command\r')));
}

/// Mengganti baris baru dengan spasi saat teks ditempel ke kolom satu baris.
final List<TextInputFormatter> startupFormatters = [
  TextInputFormatter.withFunction(_replaceNewlines),
];

TextEditingValue _replaceNewlines(
  TextEditingValue oldValue,
  TextEditingValue newValue,
) {
  if (!newValue.text.contains('\n') && !newValue.text.contains('\r')) {
    return newValue;
  }
  final text = newValue.text.replaceAll(_newlines, ' ');
  final end = newValue.selection.extentOffset;
  final offset = end < 0
      ? -1
      : newValue.text
            .substring(0, end.clamp(0, newValue.text.length))
            .replaceAll(_newlines, ' ')
            .length;
  return newValue.copyWith(
    text: text,
    selection: offset < 0
        ? const TextSelection.collapsed(offset: -1)
        : TextSelection.collapsed(offset: offset.clamp(0, text.length)),
    composing: TextRange.empty,
  );
}
