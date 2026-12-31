import 'package:flutter/widgets.dart';
import 'package:xterm/xterm.dart';

/// Alamat web yang tertulis di terminal, dan sel yang ditempatinya.
class TerminalLink {
  const TerminalLink(this.uri, this.start, this.parts);

  final Uri uri;

  /// Sel pertama, untuk memeriksa apakah alamatnya masih tertulis di sana.
  final CellOffset start;

  /// Potongan per baris: nomor baris, kolom awal, dan kolom setelah akhir.
  final List<(int, int, int)> parts;

  bool sameAs(TerminalLink? other) =>
      other != null && other.uri == uri && other.start == start;
}

/// Hanya alamat web. Isi terminal bisa datang dari mana saja, jadi skema lain
/// yang bisa membuka berkas atau aplikasi sengaja tidak dikenali.
final _pattern = RegExp(
  r'(?:https?://|(?<![\w.@/-])www\.)'
  // Spasi, tanda kutip, garis bingkai, dan tanda baca lebar mengakhiri alamat.
  r'''[^\s<>"'`{}|\\^\x00-\x1f\x7f\u2500-\u259f\u3000-\u3002\uff08\uff09\uff0c]+''',
  caseSensitive: false,
);

/// Alamat panjang terpotong ke beberapa baris. Dibatasi supaya keluaran tanpa
/// baris baru tidak dibaca seluruhnya setiap mouse bergerak.
const _maxRows = 40;

/// Mencari alamat web di sel [at], juga bila terpotong ke baris berikutnya.
TerminalLink? linkAt(Buffer buffer, CellOffset at) {
  final lines = buffer.lines;
  if (at.y < 0 || at.y >= lines.length) return null;
  var first = at.y, last = at.y;
  while (first > 0 && at.y - first < _maxRows && lines[first].isWrapped) {
    first--;
  }
  while (last + 1 < lines.length &&
      last - at.y < _maxRows &&
      lines[last + 1].isWrapped) {
    last++;
  }

  final text = StringBuffer();
  // Sel asal setiap huruf di teks gabungan.
  final cells = <(int, int, int)>[];
  int? target;
  for (var y = first; y <= last; y++) {
    final line = lines[y];
    for (var x = 0; x < line.length; x++) {
      final code = line.getCodePoint(x);
      // Huruf lebar menempati dua sel, dan yang kedua kosong.
      final wide = code != 0 && line.getWidth(x) == 2;
      final char = code == 0 ? ' ' : String.fromCharCode(code);
      if (y == at.y && (x == at.x || wide && x + 1 == at.x)) {
        target = cells.length;
      }
      text.write(char);
      for (var i = 0; i < char.length; i++) {
        cells.add((y, x, wide ? x + 2 : x + 1));
      }
      if (wide) x++;
    }
  }
  if (target == null) return null;

  for (final match in _pattern.allMatches('$text')) {
    if (match.start > target) return null;
    final address = _trim(match[0]!);
    final end = match.start + address.length;
    if (target >= end) continue;
    final uri = Uri.tryParse(
      address.toLowerCase().startsWith('www.') ? 'https://$address' : address,
    );
    if (uri == null || uri.host.isEmpty) return null;
    final parts = <(int, int, int)>[];
    for (final (y, from, to) in cells.sublist(match.start, end)) {
      if (parts.isNotEmpty && parts.last.$1 == y) {
        parts.last = (y, parts.last.$2, to);
      } else {
        parts.add((y, from, to));
      }
    }
    return TerminalLink(uri, CellOffset(parts.first.$2, parts.first.$1), parts);
  }
  return null;
}

/// Membuang tanda baca kalimat di akhir. Kurung tutup hanya dibuang bila tidak
/// punya pasangan, karena alamat Wikipedia sering memakainya.
String _trim(String text) {
  int count(String char) => char.allMatches(text).length;
  while (text.isNotEmpty) {
    final end = text[text.length - 1];
    final extra = switch (end) {
      ')' => count(')') > count('('),
      ']' => count(']') > count('['),
      _ => '.,;:!?*'.contains(end),
    };
    if (!extra) break;
    text = text.substring(0, text.length - 1);
  }
  return text;
}

/// Garis bawah pada alamat yang ditunjuk. Hilang sendiri bila tulisannya sudah
/// berganti.
class LinkUnderline extends CustomPainter {
  LinkUnderline({
    required this.link,
    required this.terminal,
    required this.view,
    required this.color,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final TerminalLink link;
  final Terminal terminal;
  final GlobalKey<TerminalViewState> view;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = view.currentState?.renderTerminal;
    if (box == null || !box.hasSize) return;
    if (!link.sameAs(linkAt(terminal.buffer, link.start))) return;
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (final (y, from, to) in link.parts) {
      final bottom = box.cellSize.height - 1;
      canvas.drawLine(
        box.getOffset(CellOffset(from, y)).translate(0, bottom),
        box.getOffset(CellOffset(to, y)).translate(0, bottom),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(LinkUnderline old) =>
      !link.sameAs(old.link) || color != old.color;
}
