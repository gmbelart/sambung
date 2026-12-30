import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';

class _TestSession extends Session {
  _TestSession() {
    status = SessionStatus.connected;
  }

  @override
  String get id => 'test';

  @override
  String label(Strings tr) => 'Test';

  @override
  String get subtitle => 'test';

  @override
  String statusText(Strings tr) => tr.connected;

  @override
  String restartText(Strings tr) => tr.openAgain;

  @override
  void reconnect() {}

  @override
  void release() {}
}

void main() {
  late Directory dir;
  late Prefs prefs;
  late _TestSession session;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung_menu');
    prefs = Prefs(File('${dir.path}/tampilan.json'));
    session = _TestSession();
  });

  tearDown(() {
    for (var i = 0; i < 5; i++) {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (!Platform.isWindows) rethrow;
        sleep(const Duration(milliseconds: 50));
      }
    }
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows menolak bila berkas sementara belum sempat dilepas.
      if (!Platform.isWindows) rethrow;
    }
  });

  Future<void> mount(
    WidgetTester tester, {
    Brightness brightness = Brightness.dark,
    Language language = Language.en,
  }) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    prefs.language = language;
    await tester.pumpWidget(
      MaterialApp(
        locale: language.locale,
        supportedLocales: [for (final l in Language.values) l.locale],
        localizationsDelegates: const [
          Strings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(
          colorScheme: brightness == Brightness.dark
              ? const ColorScheme.dark(
                  error: Color(0xFFFF8A80),
                  onSurface: Color(0xFFE8EAF0),
                  onSurfaceVariant: Color(0xFFA5ACBD),
                  surfaceContainerHigh: Color(0xFF242A3A),
                  outlineVariant: Color(0xFF2D3447),
                )
              : const ColorScheme.light(
                  error: Color(0xFFB3261E),
                  onSurface: Color(0xFF181C27),
                  onSurfaceVariant: Color(0xFF555E72),
                  surfaceContainerHigh: Color(0xFFEBEEF5),
                  outlineVariant: Color(0xFFD5DAE5),
                ),
        ),
        home: Scaffold(
          body: TerminalPane(
            session,
            prefs: prefs,
            onAppKey: (_) => KeyEventResult.ignored,
            onEdit: () {},
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> cleanup(WidgetTester tester) async {
    dismissFastContextMenu();
    session.close();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  InkWell rowInkWell(WidgetTester tester, String label) =>
      tester.widget<InkWell>(
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      );

  testWidgets('klik kanan langsung memunculkan menu saat pointer down', (
    tester,
  ) async {
    await mount(tester);
    expect(session.focus.hasFocus, isTrue);

    final gesture = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();

    // Muncul seketika sebelum tombol dilepas.
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    expect(session.focus.hasFocus, isTrue);

    await gesture.up();
    await tester.pump();
    expect(find.text('Copy'), findsOneWidget);
    expect(session.focus.hasFocus, isTrue);

    await cleanup(tester);
  });

  testWidgets('Escape dan klik di luar menutup menu tanpa melepas fokus', (
    tester,
  ) async {
    await mount(tester);

    // Tutup dengan Escape.
    final right1 = await tester.startGesture(
      const Offset(240, 240),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await right1.up();
    await tester.pump();
    expect(find.text('Select all'), findsOneWidget);
    expect(session.focus.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Select all'), findsNothing);
    expect(session.focus.hasFocus, isTrue);

    // Buka lagi, lalu tutup dengan klik di luar saat pointer down.
    final right2 = await tester.startGesture(
      const Offset(240, 240),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await right2.up();
    await tester.pump();
    expect(find.text('Select all'), findsOneWidget);

    final outside = await tester.startGesture(
      const Offset(20, 20),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.text('Select all'), findsNothing);
    expect(session.focus.hasFocus, isTrue);
    await outside.up();
    await tester.pump();
    expect(session.focus.hasFocus, isTrue);

    await cleanup(tester);
  });

  testWidgets('memilih Select all mengaktifkan Copy di klik kanan berikutnya', (
    tester,
  ) async {
    await mount(tester);
    session.terminal.write('halo sambung');
    await tester.pump();

    final g1 = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await g1.up();
    await tester.pump();

    expect(rowInkWell(tester, 'Copy').onTap, isNull);
    await tester.tap(find.text('Select all'));
    await tester.pump();

    expect(find.text('Select all'), findsNothing);
    expect(session.controller.selection, isNotNull);
    expect(session.focus.hasFocus, isTrue);

    final g2 = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await g2.up();
    await tester.pump();

    expect(rowInkWell(tester, 'Copy').onTap, isNotNull);

    await cleanup(tester);
  });

  testWidgets('menu tampil rapi di mode terang/gelap dan kedua bahasa', (
    tester,
  ) async {
    for (final (brightness, language, labels) in [
      (Brightness.light, Language.en, ['Copy', 'Paste', 'Select all']),
      (Brightness.dark, Language.id, ['Salin', 'Tempel', 'Pilih semua']),
    ]) {
      await mount(tester, brightness: brightness, language: language);

      // Dekat tepi kanan bawah agar posisi terjepit rapi di dalam layar.
      final gesture = await tester.startGesture(
        const Offset(1270, 710),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pump();
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));

      for (final label in labels) {
        expect(find.text(label), findsOneWidget);
        final rect = tester.getRect(find.text(label));
        expect(rect.left, greaterThanOrEqualTo(8));
        expect(rect.right, lessThanOrEqualTo(1280 - 8));
        expect(rect.top, greaterThanOrEqualTo(8));
        expect(rect.bottom, lessThanOrEqualTo(720 - 8));
      }

      dismissFastContextMenu();
      await tester.pump();
    }

    await cleanup(tester);
  });

  testWidgets('navigasi panah dan Enter menjalankan pilihan aktif', (
    tester,
  ) async {
    await mount(tester);

    final gesture = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();

    // Copy belum aktif, jadi ArrowDown pertama menyorot Paste, lalu Select all.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(find.text('Select all'), findsNothing);
    expect(session.controller.selection, isNotNull);
    expect(session.focus.hasFocus, isTrue);

    await cleanup(tester);
  });

  testWidgets('pembatas, pilihan danger, dan ganti menu lama berfungsi', (
    tester,
  ) async {
    await mount(tester, brightness: Brightness.dark);
    final ctx = tester.element(find.byType(TerminalPane));
    var deleted = false;

    showFastContextMenu(
      context: ctx,
      position: const Offset(100, 100),
      items: const [ContextMenuItem(label: 'Awal')],
    );
    await tester.pump();
    expect(find.text('Awal'), findsOneWidget);

    showFastContextMenu(
      context: ctx,
      position: const Offset(120, 120),
      items: [
        const ContextMenuItem(label: 'Salin', icon: Icons.copy),
        const ContextMenuDivider(),
        ContextMenuItem(
          label: 'Hapus',
          icon: Icons.delete,
          danger: true,
          onTap: () => deleted = true,
        ),
      ],
    );
    await tester.pump();

    expect(find.text('Awal'), findsNothing);
    expect(find.byType(Divider), findsOneWidget);
    final dangerText = tester.widget<Text>(find.text('Hapus'));
    expect(dangerText.style?.color, const Color(0xFFFF8A80));

    await tester.tap(find.text('Hapus'));
    await tester.pump();
    expect(deleted, isTrue);
    expect(find.text('Hapus'), findsNothing);

    await cleanup(tester);
  });

  testWidgets('menutup TerminalPane saat menu terbuka tidak bermasalah', (
    tester,
  ) async {
    await mount(tester);

    final gesture = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(find.text('Select all'), findsOneWidget);

    session.close();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(find.text('Select all'), findsNothing);
  });
}
