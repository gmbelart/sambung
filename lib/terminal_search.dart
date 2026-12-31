import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import 'strings.dart';
import 'terminal_page.dart';
import 'theme.dart';

/// Satu hasil pencarian di terminal, bisa mencakup beberapa baris terpotong.
class SearchMatch {
  const SearchMatch(this.parts);

  /// Potongan per baris: nomor baris, kolom awal, kolom setelah akhir.
  final List<(int, int, int)> parts;

  int get startRow => parts.first.$1;
  int get startCol => parts.first.$2;
  int get endRow => parts.last.$1;
  int get endCol => parts.last.$3;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SearchMatch || other.parts.length != parts.length) {
      return false;
    }
    for (var i = 0; i < parts.length; i++) {
      if (other.parts[i] != parts[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(parts);

  @override
  String toString() => 'SearchMatch($parts)';
}

int _trimmedLength(BufferLine line) {
  final len = line.length;
  final data = line.data;
  for (var x = len - 1; x >= 0; x--) {
    final content = data[(x << 2) + 3];
    final code = content & CellContent.codepointMask;
    if (code != 0) {
      final wide = (content >> CellContent.widthShift) == 2;
      return wide && x + 1 < len ? x + 2 : x + 1;
    }
  }
  return 0;
}

bool _isOrphanWideTrail(Buffer buffer, int row, int first, int x, int code) {
  if (x != 0 || row <= first || code != 0) return false;
  final prev = buffer.lines[row - 1];
  return prev.length > 0 && prev.getWidth(prev.length - 1) == 2;
}

List<(int, int, int)> _buildCells(Buffer buffer, int first, int last) {
  final lines = buffer.lines;
  final cells = <(int, int, int)>[];
  for (var row = first; row <= last; row++) {
    final line = lines[row];
    final limit = row < last ? line.length : _trimmedLength(line);
    final data = line.data;
    for (var x = 0; x < limit; x++) {
      final content = data[(x << 2) + 3];
      final code = content & CellContent.codepointMask;
      if (_isOrphanWideTrail(buffer, row, first, x, code)) continue;
      final wide = code != 0 && (content >> CellContent.widthShift) == 2;
      final to = wide && x + 1 < line.length ? x + 2 : x + 1;
      final units = code > 0xFFFF ? 2 : 1;
      for (var i = 0; i < units; i++) {
        cells.add((row, x, to));
      }
      if (wide) x++;
    }
  }
  return cells;
}

SearchMatch _matchFromCells(List<(int, int, int)> cells, int start, int end) {
  final parts = <(int, int, int)>[];
  for (var i = start; i < end; i++) {
    final (y, from, to) = cells[i];
    if (parts.isNotEmpty && parts.last.$1 == y) {
      parts.last = (y, parts.last.$2, to);
    } else {
      parts.add((y, from, to));
    }
  }
  return SearchMatch(parts);
}

/// Mencari semua kemunculan [text] di seluruh isi [buffer].
///
/// Baris yang terpotong karena lebar layar digabung kembali, sedangkan baris
/// yang terpisah tidak digabung. Sel kosong dihitung spasi.
List<SearchMatch> findAll(
  Buffer buffer,
  String text, {
  bool matchCase = false,
}) {
  final lines = buffer.lines;
  final lineCount = lines.length;
  if (text.isEmpty || lineCount == 0) return const [];

  final pattern = matchCase
      ? null
      : RegExp(RegExp.escape(text), caseSensitive: false);
  final queryLen = text.length;
  final results = <SearchMatch>[];
  final sb = StringBuffer();
  var scratch = Uint16List(256);

  var y = 0;
  while (y < lineCount) {
    final first = y;
    y++;
    while (y < lineCount && lines[y].isWrapped) {
      y++;
    }
    final last = y - 1;

    String lineText;
    var hasSpecial = first != last;

    if (!hasSpecial) {
      final line = lines[first];
      final limit = _trimmedLength(line);
      if (limit == 0) continue;
      if (limit > scratch.length) {
        scratch = Uint16List(limit * 2);
      }
      final data = line.data;
      var fast = true;
      for (var x = 0; x < limit; x++) {
        final content = data[(x << 2) + 3];
        final code = content & CellContent.codepointMask;
        final width = content >> CellContent.widthShift;
        if (code == 0) {
          scratch[x] = 0x20;
        } else if (width == 2 || code > 0xFFFF) {
          fast = false;
          hasSpecial = true;
          break;
        } else {
          scratch[x] = code;
        }
      }
      if (fast) {
        lineText = String.fromCharCodes(scratch, 0, limit);
      } else {
        sb.clear();
        for (var x = 0; x < limit; x++) {
          final content = data[(x << 2) + 3];
          final code = content & CellContent.codepointMask;
          final wide = code != 0 && (content >> CellContent.widthShift) == 2;
          sb.writeCharCode(code == 0 ? 0x20 : code);
          if (wide) x++;
        }
        lineText = sb.toString();
      }
    } else {
      sb.clear();
      for (var row = first; row <= last; row++) {
        final line = lines[row];
        final limit = row < last ? line.length : _trimmedLength(line);
        final data = line.data;
        for (var x = 0; x < limit; x++) {
          final content = data[(x << 2) + 3];
          final code = content & CellContent.codepointMask;
          if (_isOrphanWideTrail(buffer, row, first, x, code)) continue;
          final wide = code != 0 && (content >> CellContent.widthShift) == 2;
          sb.writeCharCode(code == 0 ? 0x20 : code);
          if (wide) x++;
        }
      }
      if (sb.isEmpty) continue;
      lineText = sb.toString();
    }

    if (matchCase) {
      var pos = lineText.indexOf(text);
      if (pos < 0) continue;
      if (!hasSpecial) {
        while (pos >= 0) {
          results.add(SearchMatch([(first, pos, pos + queryLen)]));
          pos = lineText.indexOf(text, pos + queryLen);
        }
      } else {
        final cells = _buildCells(buffer, first, last);
        while (pos >= 0) {
          results.add(_matchFromCells(cells, pos, pos + queryLen));
          pos = lineText.indexOf(text, pos + queryLen);
        }
      }
    } else {
      final iter = pattern!.allMatches(lineText).iterator;
      if (!iter.moveNext()) continue;
      if (!hasSpecial) {
        do {
          final m = iter.current;
          results.add(SearchMatch([(first, m.start, m.end)]));
        } while (iter.moveNext());
      } else {
        final cells = _buildCells(buffer, first, last);
        do {
          final m = iter.current;
          results.add(_matchFromCells(cells, m.start, m.end));
        } while (iter.moveNext());
      }
    }
  }

  return results;
}

/// Keadaan pencarian untuk satu sesi terminal.
class TerminalSearch extends ChangeNotifier {
  TerminalSearch({
    required this.terminal,
    required this.controller,
    required this.scroll,
    required this.view,
    required this.terminalFocus,
  }) {
    focus = FocusNode(onKeyEvent: _onKey);
    text.addListener(_onTextChanged);
    terminal.addListener(_onTerminalChanged);
    scroll.addListener(_onScroll);
  }

  static const _debounceDuration = Duration(milliseconds: 150);
  static const _throttleDuration = Duration(milliseconds: 500);
  static const _highlightMargin = 20;
  static const _scrollRebuildMargin = 5;

  /// Sorotan xterm digambar di atas teks, jadi dibuat tembus pandang agar
  /// tulisan tetap terbaca di ketiga tema terminal.
  static const _hitAlpha = 0.30;
  static const _currentAlpha = 0.40;

  final Terminal terminal;
  final TerminalController controller;
  final ScrollController scroll;
  final GlobalKey<TerminalViewState> view;
  final FocusNode terminalFocus;

  final text = TextEditingController();
  late final FocusNode focus;

  TerminalTheme _theme = terminalThemes.values.first;
  bool _open = false;
  bool _matchCase = false;
  bool _disposed = false;
  String _query = '';
  List<SearchMatch> _matches = const [];
  int _index = -1;

  CellAnchor? _currentAnchor;
  final _highlights = <TerminalHighlight>[];
  int _hlMinRow = -1;
  int _hlMaxRow = -1;

  Timer? _inputDebounce;
  Timer? _outputDebounce;
  Timer? _outputThrottle;

  bool get isOpen => _open;
  bool get matchCase => _matchCase;
  String get query => _query;
  List<SearchMatch> get matches => _matches;
  int get index => _index;
  int get currentNumber => _index < 0 ? 0 : _index + 1;
  SearchMatch? get current =>
      _index >= 0 && _index < _matches.length ? _matches[_index] : null;

  set theme(TerminalTheme value) {
    if (_theme == value) return;
    _theme = value;
    if (_open && _matches.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && _open) _syncHighlights(force: true);
      });
    }
  }

  /// Membuka kotak cari, atau memilih seluruh teks bila sudah terbuka.
  void open() {
    if (_disposed) return;
    final wasOpen = _open;
    _open = true;
    final snapshot = text.text;
    if (!wasOpen && snapshot.isNotEmpty) {
      _query = snapshot;
      _executeSearch(preserveCurrent: false, scrollToCurrent: true);
    }
    if (wasOpen) {
      focus.requestFocus();
      if (snapshot.isNotEmpty) {
        text.selection = TextSelection(
          baseOffset: 0,
          extentOffset: snapshot.length,
        );
      }
    }
    notifyListeners();
    // Tunggu satu frame supaya kotak cari sudah terpasang dan dialog/menu
    // yang baru ditutup tidak merebut fokus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !_open) return;
      focus.requestFocus();
      if (text.text == snapshot && snapshot.isNotEmpty) {
        text.selection = TextSelection(
          baseOffset: 0,
          extentOffset: snapshot.length,
        );
      }
    });
  }

  void close({bool restoreFocus = true}) {
    if (!_open) return;
    _open = false;
    _cancelTimers();
    _clearHighlights();
    _disposeCurrentAnchor();
    _matches = const [];
    _index = -1;
    _hlMinRow = -1;
    _hlMaxRow = -1;
    notifyListeners();
    if (restoreFocus && !_disposed) {
      terminalFocus.requestFocus();
    }
  }

  void toggleMatchCase() {
    if (_disposed) return;
    _matchCase = !_matchCase;
    if (_open && _query.isNotEmpty) {
      _cancelTimers();
      _executeSearch(preserveCurrent: false, scrollToCurrent: true);
    } else {
      notifyListeners();
    }
  }

  /// Pindah ke hasil sebelumnya (ke atas), berputar di ujung.
  void previous() {
    if (_disposed || !_open) return;
    if (_flushPendingInput()) return;
    if (_matches.isEmpty) return;
    _selectIndex(
      (_index - 1 + _matches.length) % _matches.length,
      scroll: true,
    );
  }

  /// Pindah ke hasil berikutnya (ke bawah), berputar di ujung.
  void next() {
    if (_disposed || !_open) return;
    if (_flushPendingInput()) return;
    if (_matches.isEmpty) return;
    _selectIndex((_index + 1) % _matches.length, scroll: true);
  }

  bool _flushPendingInput() {
    if (_inputDebounce?.isActive != true) return false;
    _cancelTimers();
    _executeSearch(preserveCurrent: false, scrollToCurrent: true);
    return true;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyF) {
      final keys = HardwareKeyboard.instance;
      final isFind = isMac
          ? keys.isMetaPressed && !keys.isShiftPressed && !keys.isAltPressed
          : keys.isControlPressed && keys.isShiftPressed && !keys.isAltPressed;
      if (isFind) {
        open();
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final k = event.logicalKey;
      if (k == LogicalKeyboardKey.escape) {
        if (event is KeyDownEvent) close();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter) {
        if (HardwareKeyboard.instance.isShiftPressed) {
          next();
        } else {
          previous();
        }
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _onTextChanged() {
    if (_disposed || !_open) return;
    final nextQuery = text.text;
    if (nextQuery == _query) return;
    _query = nextQuery;
    _cancelTimers();
    if (_query.isEmpty) {
      _clearHighlights();
      _disposeCurrentAnchor();
      _matches = const [];
      _index = -1;
      notifyListeners();
      return;
    }
    _inputDebounce = Timer(_debounceDuration, () {
      if (_disposed || !_open) return;
      _executeSearch(preserveCurrent: false, scrollToCurrent: true);
    });
  }

  void _onTerminalChanged() {
    if (_disposed || !_open || _query.isEmpty) return;
    _outputDebounce?.cancel();
    _outputDebounce = Timer(_debounceDuration, _runOutputSearch);
    _outputThrottle ??= Timer(_throttleDuration, _runOutputSearch);
  }

  void _runOutputSearch() {
    _outputDebounce?.cancel();
    _outputDebounce = null;
    _outputThrottle?.cancel();
    _outputThrottle = null;
    if (_disposed || !_open || _query.isEmpty) return;
    _executeSearch(preserveCurrent: true, scrollToCurrent: false);
  }

  void _onScroll() {
    if (_disposed || !_open || _matches.isEmpty) return;
    _syncHighlights(force: false);
  }

  void _executeSearch({
    required bool preserveCurrent,
    required bool scrollToCurrent,
  }) {
    final buffer = terminal.buffer;
    final found = findAll(buffer, _query, matchCase: _matchCase);
    _matches = found;

    if (found.isEmpty) {
      _index = -1;
      _disposeCurrentAnchor();
      _clearHighlights();
      notifyListeners();
      return;
    }

    int targetIndex;
    if (preserveCurrent) {
      final tracked = _findTrackedMatch(buffer, found);
      if (tracked != null) {
        targetIndex = tracked;
      } else if (_index >= 0) {
        targetIndex = _index.clamp(0, found.length - 1);
      } else {
        targetIndex = _pickInitialIndex(buffer, found);
      }
    } else {
      targetIndex = _pickInitialIndex(buffer, found);
    }

    _selectIndex(targetIndex, scroll: scrollToCurrent);
  }

  int? _findTrackedMatch(Buffer buffer, List<SearchMatch> found) {
    final anchor = _currentAnchor;
    if (anchor == null || !anchor.attached) return null;
    final y = anchor.y;
    if (y < 0 || y >= buffer.lines.length) return null;
    // Pastikan anchor masih milik buffer yang aktif, bukan layar lain.
    if (!identical(anchor.line, buffer.lines[y])) return null;
    final x = anchor.x;
    for (var i = 0; i < found.length; i++) {
      final m = found[i];
      if (m.startRow == y && m.startCol == x) return i;
    }
    return null;
  }

  /// Memilih hasil paling bawah yang terlihat, atau yang terdekat di atasnya.
  int _pickInitialIndex(Buffer buffer, List<SearchMatch> found) {
    final (_, lastVisible) = _visibleRows(buffer);
    for (var i = found.length - 1; i >= 0; i--) {
      if (found[i].startRow <= lastVisible) return i;
    }
    return 0;
  }

  void _selectIndex(int index, {required bool scroll}) {
    _index = index;
    final match = _matches[index];
    _trackMatch(terminal.buffer, match);
    if (scroll) _scrollToMatch(match);
    _syncHighlights(force: true);
    notifyListeners();
  }

  void _trackMatch(Buffer buffer, SearchMatch match) {
    _disposeCurrentAnchor();
    final row = match.startRow;
    if (row < 0 || row >= buffer.lines.length) return;
    final col = match.startCol.clamp(0, buffer.lines[row].length);
    _currentAnchor = buffer.createAnchor(col, row);
  }

  void _disposeCurrentAnchor() {
    _currentAnchor?.dispose();
    _currentAnchor = null;
  }

  (int, int) _visibleRows(Buffer buffer) {
    final maxRow = math.max(0, buffer.lines.length - 1);
    final box = view.currentState?.renderTerminal;
    if (box != null && box.hasSize && scroll.hasClients) {
      final lineHeight = box.lineHeight;
      if (lineHeight > 0) {
        final offset = scroll.offset;
        final viewport = scroll.position.viewportDimension;
        final first = (offset / lineHeight).floor().clamp(0, maxRow);
        final last = ((offset + viewport - 0.001) / lineHeight).floor().clamp(
          0,
          maxRow,
        );
        return (first, last);
      }
    }
    final first = math.max(0, buffer.lines.length - buffer.viewHeight);
    return (first, maxRow);
  }

  void _scrollToMatch(SearchMatch match) {
    final box = view.currentState?.renderTerminal;
    if (box == null || !box.hasSize || !scroll.hasClients) return;
    final lineHeight = box.lineHeight;
    if (lineHeight <= 0) return;

    final offset = scroll.offset;
    final viewport = scroll.position.viewportDimension;
    final maxExtent = scroll.position.maxScrollExtent;
    final top = match.startRow * lineHeight;
    final bottom = (match.endRow + 1) * lineHeight;

    if (top >= offset && bottom <= offset + viewport) return;

    final target = ((top + bottom) / 2 - viewport / 2).clamp(0.0, maxExtent);
    scroll.jumpTo(target);
  }

  void _syncHighlights({required bool force}) {
    final buffer = terminal.buffer;
    final lineCount = buffer.lines.length;
    if (!_open || _matches.isEmpty || lineCount == 0) {
      if (_highlights.isNotEmpty) _clearHighlights();
      return;
    }

    final (firstVisible, lastVisible) = _visibleRows(buffer);
    if (!force &&
        _hlMinRow >= 0 &&
        firstVisible >= _hlMinRow + _scrollRebuildMargin &&
        lastVisible <= _hlMaxRow - _scrollRebuildMargin) {
      return;
    }

    final minRow = math.max(0, firstVisible - _highlightMargin);
    final maxRow = math.min(lineCount - 1, lastVisible + _highlightMargin);
    _hlMinRow = minRow;
    _hlMaxRow = maxRow;

    _clearHighlights();

    final hitColor = _theme.searchHitBackground.withValues(
      alpha: _theme.searchHitBackground.a * _hitAlpha,
    );
    final currentColor = _theme.searchHitBackgroundCurrent.withValues(
      alpha: _theme.searchHitBackgroundCurrent.a * _currentAlpha,
    );

    // Cari indeks pertama yang masih menyentuh rentang terlihat.
    var lo = 0;
    var hi = _matches.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_matches[mid].endRow < minRow) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }

    for (var i = lo; i < _matches.length; i++) {
      final m = _matches[i];
      if (m.startRow > maxRow) break;
      final color = i == _index ? currentColor : hitColor;
      for (final (row, from, to) in m.parts) {
        if (row < minRow || row > maxRow || row >= lineCount) continue;
        final len = buffer.lines[row].length;
        final p1 = buffer.createAnchor(from.clamp(0, len), row);
        final p2 = buffer.createAnchor(to.clamp(0, len), row);
        _highlights.add(controller.highlight(p1: p1, p2: p2, color: color));
      }
    }
  }

  void _clearHighlights() {
    for (final h in _highlights) {
      h.dispose();
      h.p1.dispose();
      h.p2.dispose();
    }
    _highlights.clear();
  }

  void _cancelTimers() {
    _inputDebounce?.cancel();
    _inputDebounce = null;
    _outputDebounce?.cancel();
    _outputDebounce = null;
    _outputThrottle?.cancel();
    _outputThrottle = null;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelTimers();
    text.removeListener(_onTextChanged);
    terminal.removeListener(_onTerminalChanged);
    scroll.removeListener(_onScroll);
    _clearHighlights();
    _disposeCurrentAnchor();
    text.dispose();
    focus.dispose();
    super.dispose();
  }
}

ThemeData _resolveSearchTheme(BuildContext context) {
  if (context.findAncestorWidgetOfExactType<Theme>() != null) {
    return Theme.of(context);
  }
  // Aplikasi utama masih memakai Theme dari flutter/material.dart.
  final fg =
      DefaultTextStyle.of(context).style.color ?? IconTheme.of(context).color;
  final isDark = fg != null
      ? fg.computeLuminance() > 0.5
      : MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  return ThemeData(
    colorScheme: isDark
        ? const ColorScheme.dark(
            primary: Color(0xFF3DD6B0),
            onPrimary: Color(0xFF00291F),
            primaryContainer: Color(0xFF14453A),
            onPrimaryContainer: Color(0xFFB5F5E3),
            error: Color(0xFFFF8A80),
            onSurface: Color(0xFFE8EAF0),
            onSurfaceVariant: Color(0xFFA5ACBD),
            surfaceContainerHigh: Color(0xFF242A3A),
            surfaceContainerHighest: Color(0xFF2D3447),
            outlineVariant: Color(0xFF2D3447),
          )
        : const ColorScheme.light(
            primary: Color(0xFF08705A),
            onPrimary: Colors.white,
            primaryContainer: Color(0xFFCDEFE5),
            onPrimaryContainer: Color(0xFF04392D),
            error: Color(0xFFB3261E),
            onSurface: Color(0xFF181C27),
            onSurfaceVariant: Color(0xFF555E72),
            surfaceContainerHigh: Color(0xFFEBEEF5),
            surfaceContainerHighest: Color(0xFFDDE2EC),
            outlineVariant: Color(0xFFD5DAE5),
          ),
  );
}

/// Kotak pencarian yang melayang di atas panel terminal.
class TerminalSearchBar extends StatelessWidget {
  const TerminalSearchBar(this.search, {super.key, this.theme});

  final TerminalSearch search;
  final TerminalTheme? theme;

  @override
  Widget build(BuildContext context) {
    if (theme case final t?) search.theme = t;
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) {
        if (!search.isOpen) return const SizedBox.shrink();
        Widget bar = _SearchBarBody(search);
        if (context.findAncestorWidgetOfExactType<Theme>() == null) {
          bar = Theme(data: _resolveSearchTheme(context), child: bar);
        }
        if (Localizations.of<MaterialLocalizations>(
              context,
              MaterialLocalizations,
            ) ==
            null) {
          bar = Localizations.override(
            context: context,
            delegates: GlobalMaterialLocalizations.delegates,
            child: bar,
          );
        }
        return bar;
      },
    );
  }
}

class _SearchBarBody extends StatelessWidget {
  const _SearchBarBody(this.search);

  final TerminalSearch search;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final tr = context.tr;
    final touch = isTouch;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final fullWidth = touch || screenWidth < narrowWidth;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final btnSize = touch ? 44.0 : 32.0;

    final hasQuery = search.query.isNotEmpty;
    final hasMatches = search.matches.isNotEmpty;
    final statusText = !hasQuery
        ? ''
        : hasMatches
        ? tr.searchCount(search.currentNumber, search.matches.length)
        : tr.searchNoMatch;

    final buttonStyle = IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
      minimumSize: Size(btnSize, btnSize),
      fixedSize: Size(btnSize, btnSize),
    );

    final field = Listener(
      // Fokus kotak cari lebih dulu agar onFocus panel tidak merebutnya.
      onPointerDown: (_) => search.focus.requestFocus(),
      child: TextField(
        groupId: search,
        controller: search.text,
        focusNode: search.focus,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) {
          search.previous();
          search.focus.requestFocus();
        },
        style: TextStyle(color: c.onSurface, fontSize: 14),
        decoration: InputDecoration(
          hintText: tr.searchInTerminal,
          hintStyle: TextStyle(color: c.onSurfaceVariant),
          isDense: true,
          filled: true,
          fillColor: c.surfaceContainerHighest,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: c.primary, width: 1.5),
          ),
        ),
      ),
    );

    final statusWidget = statusText.isEmpty
        ? const SizedBox.shrink()
        : Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                statusText,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12,
                  color: hasMatches ? c.onSurfaceVariant : c.error,
                ),
              ),
            ),
          );

    final caseButton = Semantics(
      toggled: search.matchCase,
      button: true,
      label: tr.searchMatchCase,
      child: Tooltip(
        message: tr.searchMatchCase,
        child: Material(
          color: search.matchCase ? c.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(6),
            onTap: search.toggleMatchCase,
            child: SizedBox(
              width: btnSize,
              height: btnSize,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Aa',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: search.matchCase
                          ? c.onPrimaryContainer
                          : c.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final prevButton = IconButton(
      tooltip: touch ? tr.searchPrevious : '${tr.searchPrevious} (Enter)',
      style: buttonStyle,
      iconSize: 20,
      icon: const Icon(Icons.keyboard_arrow_up),
      onPressed: hasMatches ? search.previous : null,
    );

    final nextButton = IconButton(
      tooltip: touch ? tr.searchNext : '${tr.searchNext} (Shift+Enter)',
      style: buttonStyle,
      iconSize: 20,
      icon: const Icon(Icons.keyboard_arrow_down),
      onPressed: hasMatches ? search.next : null,
    );

    final closeButton = IconButton(
      tooltip: touch ? tr.close : '${tr.close} (Esc)',
      style: buttonStyle,
      iconSize: 18,
      icon: const Icon(Icons.close),
      onPressed: search.close,
    );

    return Align(
      alignment: fullWidth ? Alignment.topCenter : Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = fullWidth
                ? constraints.maxWidth
                : math.min(460.0, constraints.maxWidth);
            final stacked = fullWidth || maxWidth < 420 || scale > 1.25;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                minWidth: fullWidth ? maxWidth : 0,
              ),
              child: TapRegion(
                groupId: search,
                child: Material(
                  elevation: 6,
                  color: c.surfaceContainerHigh,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: c.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: stacked
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              Row(
                                spacing: 4,
                                children: [
                                  Expanded(child: field),
                                  ExcludeFocus(child: closeButton),
                                ],
                              ),
                              Row(
                                children: [
                                  Expanded(child: statusWidget),
                                  ExcludeFocus(
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        caseButton,
                                        prevButton,
                                        nextButton,
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Row(
                            spacing: 2,
                            children: [
                              Expanded(child: field),
                              statusWidget,
                              ExcludeFocus(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    caseButton,
                                    prevButton,
                                    nextButton,
                                    closeButton,
                                  ],
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
