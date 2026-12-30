import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

/// Di bawah lebar ini tampilan memakai susunan HP.
const narrowWidth = 720.0;

/// Windows dan macOS tidak mengenal nama 'monospace'.
const monoFallback = ['Menlo', 'Consolas', 'Courier New'];

const _dark = ColorScheme.dark(
  primary: Color(0xFF3DD6B0),
  onPrimary: Color(0xFF00291F),
  primaryContainer: Color(0xFF14453A),
  onPrimaryContainer: Color(0xFFB5F5E3),
  secondary: Color(0xFF8FB8FF),
  onSecondary: Color(0xFF0B1F40),
  secondaryContainer: Color(0xFF14453A),
  onSecondaryContainer: Color(0xFFB5F5E3),
  error: Color(0xFFFF8A80),
  onError: Color(0xFF3B0906),
  errorContainer: Color(0xFF4A1F20),
  onErrorContainer: Color(0xFFFFD9D6),
  surface: Color(0xFF12151E),
  onSurface: Color(0xFFE8EAF0),
  onSurfaceVariant: Color(0xFFA5ACBD),
  surfaceContainerLowest: Color(0xFF0C0E15),
  surfaceContainerLow: Color(0xFF181C27),
  surfaceContainer: Color(0xFF1D2230),
  surfaceContainerHigh: Color(0xFF242A3A),
  surfaceContainerHighest: Color(0xFF2D3447),
  outline: Color(0xFF6F788D),
  outlineVariant: Color(0xFF2D3447),
);

const _light = ColorScheme.light(
  primary: Color(0xFF08705A),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFCDEFE5),
  onPrimaryContainer: Color(0xFF04392D),
  secondary: Color(0xFF2B5CB0),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFCDEFE5),
  onSecondaryContainer: Color(0xFF04392D),
  error: Color(0xFFB3261E),
  onError: Colors.white,
  errorContainer: Color(0xFFFBE0DD),
  onErrorContainer: Color(0xFF5C120D),
  surface: Color(0xFFF4F6FA),
  onSurface: Color(0xFF181C27),
  onSurfaceVariant: Color(0xFF555E72),
  surfaceContainerLowest: Color(0xFFE6EAF1),
  surfaceContainerLow: Colors.white,
  surfaceContainer: Colors.white,
  surfaceContainerHigh: Color(0xFFEBEEF5),
  surfaceContainerHighest: Color(0xFFDDE2EC),
  outline: Color(0xFF7A8398),
  outlineVariant: Color(0xFFD5DAE5),
);

ThemeData appTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? _dark : _light;
  final round = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    colorScheme: c,
    scaffoldBackgroundColor: c.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      scrolledUnderElevation: 0,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
    ),
    dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceContainerHigh,
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(c.primary, 2),
      errorBorder: border(c.error),
      focusedErrorBorder: border(c.error, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: round,
        minimumSize: const Size(48, 48),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: round,
        minimumSize: const Size(48, 48),
        side: BorderSide(color: c.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: round,
        minimumSize: const Size(48, 48),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceContainerHigh,
      shape: round,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surfaceContainer,
      showDragHandle: true,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 500),
    ),
  );
}

/// Pilihan warna terminal. Urutannya yang tampil di pengaturan. Namanya
/// tersimpan di file pengaturan, jadi tidak ikut diterjemahkan.
const terminalThemes = <String, TerminalTheme>{
  'Malam': _night,
  'Hitam': TerminalThemes.whiteOnBlack,
  'Terang': _day,
};

const _night = TerminalTheme(
  cursor: Color(0xFF3DD6B0),
  selection: Color(0x663DD6B0),
  foreground: Color(0xFFDDE1EA),
  background: Color(0xFF0C0E15),
  black: Color(0xFF1D2230),
  red: Color(0xFFFF7B72),
  green: Color(0xFF5BD69B),
  yellow: Color(0xFFF2CC60),
  blue: Color(0xFF79B0FF),
  magenta: Color(0xFFD2A8FF),
  cyan: Color(0xFF56D4DD),
  white: Color(0xFFDDE1EA),
  brightBlack: Color(0xFF7C869C),
  brightRed: Color(0xFFFFA198),
  brightGreen: Color(0xFF7EE7B4),
  brightYellow: Color(0xFFF8E08E),
  brightBlue: Color(0xFFA5CBFF),
  brightMagenta: Color(0xFFE2C5FF),
  brightCyan: Color(0xFF8CE8EE),
  brightWhite: Color(0xFFFFFFFF),
  searchHitBackground: Color(0xFFF2CC60),
  searchHitBackgroundCurrent: Color(0xFF3DD6B0),
  searchHitForeground: Color(0xFF000000),
);

const _day = TerminalTheme(
  cursor: Color(0xFF08705A),
  selection: Color(0x5508705A),
  foreground: Color(0xFF1F2430),
  background: Color(0xFFFBFCFE),
  black: Color(0xFF1F2430),
  red: Color(0xFFB3261E),
  green: Color(0xFF1B6E3C),
  yellow: Color(0xFF7A5600),
  blue: Color(0xFF1F55B5),
  magenta: Color(0xFF8033AD),
  cyan: Color(0xFF066A78),
  white: Color(0xFF6A7183),
  brightBlack: Color(0xFF6A7183),
  brightRed: Color(0xFFC9372D),
  brightGreen: Color(0xFF23804A),
  brightYellow: Color(0xFF8A6200),
  brightBlue: Color(0xFF2F68CC),
  brightMagenta: Color(0xFF9444C2),
  brightCyan: Color(0xFF087C8C),
  brightWhite: Color(0xFF3A4152),
  searchHitBackground: Color(0xFFF2CC60),
  searchHitBackgroundCurrent: Color(0xFF3DD6B0),
  searchHitForeground: Color(0xFF000000),
);

/// Kotak huruf berwarna supaya host mudah dikenali sekilas.
class HostAvatar extends StatelessWidget {
  const HostAvatar(this.label, {super.key, this.size = 40});

  final String label;
  final double size;

  static const _colors = [
    Color(0xFF1C6B58),
    Color(0xFF2A5DA8),
    Color(0xFF7A4BA8),
    Color(0xFFA1452F),
    Color(0xFF8A5A00),
    Color(0xFFA23A6B),
    Color(0xFF3C6A7D),
  ];

  @override
  Widget build(BuildContext context) {
    // hashCode bisa beda antar perangkat, jadi hitung sendiri.
    final sum = label.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xFFFFFF);
    final letter = label.trim().isEmpty
        ? '?'
        : String.fromCharCode(label.trim().runes.first).toUpperCase();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _colors[sum % _colors.length],
          borderRadius: BorderRadius.circular(size / 4),
        ),
        child: Text(
          letter,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: Colors.white,
            fontSize: size * .45,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
