import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Menerima teks dari keyboard HP dan IME untuk terminal.
///
/// Bawaan xterm mengosongkan penyangga keyboard setelah tiap huruf. Saat
/// mengetik cepat, huruf berikutnya datang sebelum pengosongan itu sampai,
/// sehingga huruf terkirim dua kali. Di sini penyangga dibiarkan terisi dan
/// hanya selisihnya yang dikirim.
class TerminalInput with TextInputClient {
  TerminalInput({
    required this.focus,
    required this.onText,
    required this.onBackspace,
    required this.onEnter,
    required this.live,
  }) {
    focus.addListener(_focusChanged);
  }

  final FocusNode focus;
  final void Function(String text) onText;
  final VoidCallback onBackspace, onEnter;

  /// Kirim teks yang masih disusun keyboard, supaya langsung tampil di HP.
  /// Bila false, teks ditahan di [composing] sampai selesai disusun.
  final bool live;

  final composing = ValueNotifier('');

  /// Spasi awal supaya tombol hapus di keyboard HP selalu punya isi.
  static final _blank = ' ' * 64;
  static const _limit = 1024;

  TextInputConnection? _connection;
  String _base = _blank;

  /// Isi sebelum penyangga dikosongkan. Keyboard bisa masih memakainya
  /// sebentar.
  String? _before;

  /// Urutan tombol yang belum tuntas: null untuk huruf yang masih di IME,
  /// selain itu tombol yang menunggu huruf sebelumnya sampai.
  final _queue = <VoidCallback?>[];
  Timer? _late;

  /// Huruf baru saja diserahkan ke IME, yang mengembalikannya belakangan.
  void expectText() {
    _queue.add(null);
    _late?.cancel();
    // IME boleh menelan huruf, misalnya aksen, jadi jangan menunggu terus.
    _late = Timer(const Duration(milliseconds: 150), _flush);
  }

  /// Menjalankan [action] setelah huruf yang diketik sebelumnya terkirim.
  /// Tanpa ini Enter bisa mendahului huruf terakhir saat mengetik cepat.
  void afterText(VoidCallback action) =>
      _queue.isEmpty ? action() : _queue.add(action);

  void _textArrived() {
    if (_queue.isEmpty) return;
    _queue.removeAt(0);
    while (_queue.isNotEmpty && _queue.first != null) {
      _queue.removeAt(0)!();
    }
    if (_queue.isEmpty) _late?.cancel();
  }

  void _flush() {
    final waiting = _queue.nonNulls.toList();
    _queue.clear();
    for (final action in waiting) {
      action();
    }
  }

  void dispose() {
    _late?.cancel();
    _queue.clear();
    focus.removeListener(_focusChanged);
    _close();
    composing.dispose();
  }

  void _focusChanged() => focus.hasFocus ? show() : _close();

  /// Membuka keyboard layar, atau memberi fokus dulu bila belum.
  void show() {
    if (!focus.hasFocus) return focus.requestFocus();
    if (_connection?.attached != true) {
      final context = focus.context;
      _base = _blank;
      _before = null;
      _connection = TextInput.attach(
        this,
        TextInputConfiguration(
          // Wajib di Windows. Tanpa ini semua ketikan ditolak.
          viewId: context == null ? null : View.maybeOf(context)?.viewId,
          inputType: TextInputType.emailAddress,
          keyboardAppearance: Brightness.dark,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
        ),
      )..setEditingState(_value(_blank));
    }
    _connection!.show();
  }

  void hide() => _close();

  void _close() {
    if (_connection?.attached == true) _connection!.close();
    _connection = null;
    composing.value = '';
  }

  /// Letak kursor, supaya jendela pilihan IME muncul di dekatnya.
  void place(Size size, Matrix4 transform, Rect caret) {
    if (_connection?.attached != true) return;
    _connection!
      ..setEditableSizeAndTransform(size, transform)
      ..setCaretRect(caret);
  }

  static TextEditingValue _value(String text) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  static int _prefix(String a, String b) {
    final n = a.length < b.length ? a.length : b.length;
    var i = 0;
    while (i < n && a.codeUnitAt(i) == b.codeUnitAt(i)) {
      i++;
    }
    return i;
  }

  static int _cost(String from, String to) =>
      from.length + to.length - 2 * _prefix(from, to);

  @override
  void updateEditingValue(TextEditingValue value) {
    // IME bisa mengirim keadaan yang sama lebih dari sekali per tombol.
    final changed = value.text != _base;
    _update(value);
    if (changed) _textArrived();
  }

  void _update(TextEditingValue value) {
    if (!live) {
      if (value.isComposingRangeValid && !value.composing.isCollapsed) {
        composing.value = value.composing.textInside(value.text);
        return;
      }
      composing.value = '';
    }
    final text = value.text;
    final before = _before;
    var from = _base;
    if (before != null && _cost(before, text) < _cost(_base, text)) {
      from = before;
      _before = text;
    } else {
      _before = null;
      _base = text;
    }
    final same = _prefix(from, text);
    for (final _ in from.substring(same).characters) {
      onBackspace();
    }
    final added = text.substring(same);
    if (added == '\n') {
      onEnter();
    } else if (added.isNotEmpty) {
      onText(added.replaceAll('\n', '\r'));
    }
    if (_before == null &&
        (_base.length < _blank.length ~/ 2 || _base.length > _limit) &&
        value.composing.isCollapsed) {
      _before = _base;
      _base = _blank;
      _connection?.setEditingState(_value(_blank));
    }
  }

  @override
  void performAction(TextInputAction action) => onEnter();

  @override
  void connectionClosed() {
    _connection?.connectionClosedReceived();
    _connection = null;
    composing.value = '';
  }

  @override
  TextEditingValue get currentTextEditingValue => _value(_base);

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}
}
