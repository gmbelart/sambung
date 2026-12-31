import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/links.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:xterm/xterm.dart';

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
  group('mencari alamat', () {
    Terminal write(String text, {int width = 80}) => Terminal()
      ..resize(width, 24)
      ..write(text);

    String? find(String text, int x, {int y = 0, int width = 80}) => linkAt(
      write(text, width: width).buffer,
      CellOffset(x, y),
    )?.uri.toString();

    test('mengenali http, https, dan www', () {
      expect(
        find('buka http://localhost:3000/a', 10),
        'http://localhost:3000/a',
      );
      expect(find('https://a.com/x?y=1&z=2#q', 0), 'https://a.com/x?y=1&z=2#q');
      expect(find('lihat www.contoh.com', 8), 'https://www.contoh.com');
    });

    test('di luar alamat dan skema lain tidak dianggap link', () {
      expect(find('buka https://a.com sekarang', 2), isNull);
      expect(find('buka https://a.com sekarang', 20), isNull);
      expect(find('file:///etc/passwd', 3), isNull);
      expect(find('javascript:alert(1)', 3), isNull);
      expect(find('https://', 3), isNull);
    });

    test('tanda baca kalimat tidak ikut', () {
      expect(find('Lihat https://a.com/b.', 8), 'https://a.com/b');
      expect(find('(https://a.com/b)', 8), 'https://a.com/b');
      expect(find('[x](https://a.com/b).', 8), 'https://a.com/b');
      expect(find('"https://a.com/b"', 8), 'https://a.com/b');
      expect(find('│https://a.com/b│', 8), 'https://a.com/b');
      expect(
        find('https://id.wikipedia.org/wiki/S_(huruf)', 8),
        'https://id.wikipedia.org/wiki/S_(huruf)',
      );
    });

    test('dua alamat di satu baris', () {
      expect(find('https://a.com https://b.com', 3), 'https://a.com');
      expect(find('https://a.com https://b.com', 20), 'https://b.com');
    });

    test('alamat yang terpotong ke beberapa baris tetap utuh', () {
      const url = 'https://contoh.com/jalan/yang/panjang/sekali';
      for (var y = 0; y < 3; y++) {
        expect(find(url, 2, y: y, width: 20), url);
      }
      final link = linkAt(
        write(url, width: 20).buffer,
        const CellOffset(0, 1),
      )!;
      expect(link.parts, [(0, 0, 20), (1, 0, 20), (2, 0, 4)]);
    });

    test('baris baru memisahkan alamat', () {
      expect(find('https://a.com/\r\nlain', 2, width: 14), 'https://a.com/');
      expect(find('https://a.com/\r\nlain', 2, y: 1, width: 14), isNull);
    });

    test('huruf lebar di depan tidak menggeser letak', () {
      final buffer = write('日本 https://a.com').buffer;
      expect(linkAt(buffer, const CellOffset(4, 0)), isNull);
      expect(linkAt(buffer, const CellOffset(5, 0))!.parts, [(0, 5, 18)]);
    });
  });

  group('di layar', () {
    late Directory dir;
    late Prefs prefs;
    late _TestSession session;
    late List<String> opened;
    late List<String> output;
    String? copied;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sambung_link');
      prefs = Prefs(File('${dir.path}/tampilan.json'))..language = Language.id;
      session = _TestSession();
      opened = [];
      output = [];
      copied = null;
    });

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows menolak bila berkas sementara belum sempat dilepas.
        if (!Platform.isWindows) rethrow;
      }
    });

    Future<void> mount(WidgetTester tester, {bool canOpen = true}) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      messenger.setMockMethodCallHandler(launcher, (call) async {
        if (call.method == 'launch') {
          opened.add((call.arguments as Map)['url'] as String);
        }
        return canOpen;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(launcher, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          locale: Language.id.locale,
          supportedLocales: [for (final l in Language.values) l.locale],
          localizationsDelegates: const [
            Strings.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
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
      session.terminal.onOutput = output.add;
      session.terminal.write('Buka https://contoh.com/a sekarang');
      await tester.pump();
    }

    Offset cell(int x, [int y = 0]) {
      final box = session.view.currentState!.renderTerminal;
      return box.localToGlobal(
        box.getOffset(CellOffset(x, y)) + box.cellSize.center(Offset.zero),
      );
    }

    Future<TestGesture> hover(WidgetTester tester, Offset at) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(at);
      await tester.pump();
      return mouse;
    }

    Future<void> click(WidgetTester tester, TestGesture mouse) async {
      await mouse.down(cell(8));
      await tester.pump();
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> cleanup(WidgetTester tester) async {
      dismissFastContextMenu();
      session.close();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    const linux = TargetPlatformVariant({TargetPlatform.linux});
    const android = TargetPlatformVariant({TargetPlatform.android});

    testWidgets('Ctrl+klik membuka, klik biasa tidak', variant: linux, (
      tester,
    ) async {
      await mount(tester);
      final mouse = await hover(tester, cell(8));
      expect(find.text('Ctrl+klik untuk membuka'), findsOneWidget);

      await click(tester, mouse);
      expect(opened, isEmpty);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await click(tester, mouse);
      expect(opened, ['https://contoh.com/a']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      await mouse.moveTo(cell(2));
      await tester.pump();
      expect(find.text('Ctrl+klik untuk membuka'), findsNothing);
      await cleanup(tester);
    });

    testWidgets(
      'Cmd+klik di Mac',
      variant: const TargetPlatformVariant({TargetPlatform.macOS}),
      (tester) async {
        await mount(tester);
        final mouse = await hover(tester, cell(8));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await click(tester, mouse);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        expect(opened, ['https://contoh.com/a']);
        await cleanup(tester);
      },
    );

    testWidgets('program yang memakai mouse tidak menerima Ctrl+klik', (
      tester,
    ) async {
      await mount(tester);
      session.terminal.write('\x1b[?1000h\x1b[?1006h');
      final mouse = await hover(tester, cell(8));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      output.clear();
      await click(tester, mouse);
      expect(opened, ['https://contoh.com/a']);
      expect(output, isEmpty);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      output.clear();
      await click(tester, mouse);
      expect(output, isNotEmpty);
      expect(opened, hasLength(1));
      await cleanup(tester);
    }, variant: linux);

    testWidgets('keterangan hilang saat tulisan di bawah mouse berganti', (
      tester,
    ) async {
      await mount(tester);
      await hover(tester, cell(8));
      expect(find.text('https://contoh.com/a'), findsOneWidget);
      session.terminal.write('\x1b[2J\x1b[H');
      await tester.pump();
      await tester.pump();
      expect(find.text('https://contoh.com/a'), findsNothing);
      await cleanup(tester);
    }, variant: linux);

    testWidgets('klik kanan pada alamat menawarkan buka dan salin', (
      tester,
    ) async {
      await mount(tester);
      await tester.tapAt(
        cell(8),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(find.text('Buka link'), findsOneWidget);
      await tester.tap(find.text('Salin link'));
      await tester.pump();
      expect(copied, 'https://contoh.com/a');

      await tester.tapAt(
        cell(2),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(find.text('Salin'), findsOneWidget);
      expect(find.text('Buka link'), findsNothing);
      await cleanup(tester);
    }, variant: linux);

    testWidgets('di HP ketukan menampilkan alamat sebelum membukanya', (
      tester,
    ) async {
      await mount(tester);
      await tester.tapAt(cell(8));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('https://contoh.com/a'), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.text('Buka link'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opened, ['https://contoh.com/a']);
      expect(find.text('Buka link'), findsNothing);

      await tester.tapAt(cell(8));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Buka link'), findsOneWidget);
      await tester.tapAt(cell(2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Buka link'), findsNothing);
      await cleanup(tester);
    }, variant: android);
  });
}
