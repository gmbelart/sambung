import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/terminal_search.dart';
import 'package:sambung/theme.dart';
import 'package:xterm/xterm.dart';

class _TestSession extends Session {
  _TestSession({int maxLines = 10000})
    : _terminal = Terminal(maxLines: maxLines) {
    status = SessionStatus.connected;
  }

  final Terminal _terminal;

  @override
  Terminal get terminal => _terminal;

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
  group('findAll', () {
    Terminal make(String text, {int width = 80, int height = 24}) => Terminal()
      ..resize(width, height)
      ..write(text);

    test('beberapa hasil dalam satu baris', () {
      final buf = make('err satu err dua ERR tiga').buffer;
      final hits = findAll(buf, 'err');
      expect(hits, [
        const SearchMatch([(0, 0, 3)]),
        const SearchMatch([(0, 9, 12)]),
        const SearchMatch([(0, 17, 20)]),
      ]);
    });

    test('terpotong dua dan tiga baris', () {
      final two = make('abcdefghij123456', width: 10).buffer;
      expect(findAll(two, 'hij123'), [
        const SearchMatch([(0, 7, 10), (1, 0, 3)]),
      ]);

      final three = make('aaaaabbbbbccccc', width: 5).buffer;
      expect(findAll(three, 'aabbbbbcc'), [
        const SearchMatch([(0, 3, 5), (1, 0, 5), (2, 0, 2)]),
      ]);
    });

    test('baris yang memang terpisah tidak digabung', () {
      final buf = make('hello\r\nworld', width: 5).buffer;
      expect(findAll(buf, 'oworld'), isEmpty);
      expect(findAll(buf, 'hello'), [
        const SearchMatch([(0, 0, 5)]),
      ]);
      expect(findAll(buf, 'world'), [
        const SearchMatch([(1, 0, 5)]),
      ]);
    });

    test('huruf lebar (漢字), aksen, dan emoji', () {
      final wide = make('漢字 ok 漢字').buffer;
      expect(findAll(wide, 'ok'), [
        const SearchMatch([(0, 5, 7)]),
      ]);
      expect(findAll(wide, '漢字'), [
        const SearchMatch([(0, 0, 4)]),
        const SearchMatch([(0, 8, 12)]),
      ]);

      final accent = make('café CAFÉ résumé').buffer;
      expect(findAll(accent, 'café'), [
        const SearchMatch([(0, 0, 4)]),
        const SearchMatch([(0, 5, 9)]),
      ]);
      expect(findAll(accent, 'café', matchCase: true), [
        const SearchMatch([(0, 0, 4)]),
      ]);

      final emoji = make('hi 😀 ok 😀!').buffer;
      expect(findAll(emoji, 'ok'), [
        const SearchMatch([(0, 6, 8)]),
      ]);
      expect(findAll(emoji, '😀'), [
        const SearchMatch([(0, 3, 5)]),
        const SearchMatch([(0, 9, 11)]),
      ]);
    });

    test('bedakan huruf besar kecil', () {
      final buf = make('Error error ERROR').buffer;
      expect(findAll(buf, 'error'), hasLength(3));
      expect(findAll(buf, 'error', matchCase: true), [
        const SearchMatch([(0, 6, 11)]),
      ]);
    });

    test('titik dan bintang dicari apa adanya, bukan regex', () {
      final buf = make('a.b axxb a*b aaab [test](1+2)').buffer;
      expect(findAll(buf, 'a.b'), [
        const SearchMatch([(0, 0, 3)]),
      ]);
      expect(findAll(buf, 'a*b'), [
        const SearchMatch([(0, 9, 12)]),
      ]);
      expect(findAll(buf, '[test](1+2)'), [
        const SearchMatch([(0, 18, 29)]),
      ]);
    });

    test('sel kosong di tengah baris dihitung spasi', () {
      final buf = make('kiri\x1b[2Ckanan').buffer;
      expect(findAll(buf, 'kiri  kanan'), [
        const SearchMatch([(0, 0, 11)]),
      ]);
    });

    test('teks kosong dan buffer kosong', () {
      final filled = make('isi terminal').buffer;
      expect(findAll(filled, ''), isEmpty);

      final empty = Terminal().buffer;
      expect(findAll(empty, 'apa'), isEmpty);
      expect(findAll(empty, ' '), isEmpty);
    });
  });

  group('logika TerminalSearch', () {
    testWidgets(
      'hasil terpilih tetap sama setelah keluaran baru dan setelah baris lama terbuang',
      (tester) async {
        final terminal = Terminal(maxLines: 30)..resize(40, 5);
        final controller = TerminalController();
        final scroll = ScrollController();
        final view = GlobalKey<TerminalViewState>();
        final focus = FocusNode();
        final search = TerminalSearch(
          terminal: terminal,
          controller: controller,
          scroll: scroll,
          view: view,
          terminalFocus: focus,
        );
        addTearDown(() {
          search.dispose();
          focus.dispose();
          scroll.dispose();
          controller.dispose();
        });

        for (var i = 0; i < 16; i++) {
          terminal.write('baris $i token\r\n');
        }

        search.open();
        search.text.text = 'token';
        await tester.pump(const Duration(milliseconds: 200));
        expect(search.matches, hasLength(16));
        // Pindah ke hasil pada baris ke-12 ("baris 12 token").
        while (search.current!.startRow != 12) {
          search.previous();
        }
        expect(search.index, 12);

        // Keluaran baru masuk (belum memenuhi batas maxLines = 30).
        terminal.write('baris 16 token\r\n');
        terminal.write('baris 17 token\r\n');
        await tester.pump(const Duration(milliseconds: 200));
        expect(search.matches, hasLength(18));
        // Hasil terpilih tetap baris 12, tidak berpindah ke keluaran terbaru.
        expect(search.index, 12);
        expect(search.current!.startRow, 12);
        expect(
          terminal.buffer.lines[search.current!.startRow].getText(),
          contains('baris 12 token'),
        );

        // Tulis banyak baris baru hingga baris-baris awal terbuang (evicted).
        for (var i = 18; i < 38; i++) {
          terminal.write('baris $i token\r\n');
        }
        await tester.pump(const Duration(milliseconds: 200));

        // Nomor baris sudah bergeser turun, tetapi hasil terpilih tetap
        // baris "baris 12 token" lewat anchor!
        final selectedRow = search.current!.startRow;
        expect(selectedRow, lessThan(12));
        expect(
          terminal.buffer.lines[selectedRow].getText(),
          contains('baris 12 token'),
        );

        search.close();
        expect(controller.highlights, isEmpty);
        // Semua anchor pada semua baris ikut dibersihkan.
        for (var y = 0; y < terminal.buffer.lines.length; y++) {
          expect(terminal.buffer.lines[y].anchors, isEmpty);
        }
      },
    );

    testWidgets('berputar di kedua ujung dan menunda keluaran terus-menerus', (
      tester,
    ) async {
      final terminal = Terminal(maxLines: 100)..resize(40, 10);
      final controller = TerminalController();
      final scroll = ScrollController();
      final view = GlobalKey<TerminalViewState>();
      final focus = FocusNode();
      final search = TerminalSearch(
        terminal: terminal,
        controller: controller,
        scroll: scroll,
        view: view,
        terminalFocus: focus,
      );
      addTearDown(() {
        search.dispose();
        focus.dispose();
        scroll.dispose();
        controller.dispose();
      });

      terminal.write('satu\r\ndua\r\nsatu\r\ntiga\r\nsatu');
      search.open();
      search.text.text = 'satu';
      await tester.pump(const Duration(milliseconds: 200));
      expect(search.matches, hasLength(3));
      // Paling bawah yang terlihat terpilih dulu: hasil ke-3 (indeks 2).
      expect(search.index, 2);

      // Next dari ujung bawah berputar ke indeks 0.
      search.next();
      expect(search.index, 0);
      // Previous dari ujung atas berputar ke indeks 2.
      search.previous();
      expect(search.index, 2);
      search.previous();
      expect(search.index, 1);

      // Keluaran mengalir terus tiap 100 ms: tidak menghitung ulang sebelum
      // batas throttle 500 ms.
      for (var i = 0; i < 4; i++) {
        terminal.write('\r\nsatu $i');
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(search.matches, hasLength(3));
      await tester.pump(const Duration(milliseconds: 150));
      expect(search.matches, hasLength(7));
    });
  });

  group('di layar', () {
    late Directory dir;
    late Prefs prefs;
    late _TestSession session;
    late List<String> output;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sambung_search');
      prefs = Prefs(File('${dir.path}/tampilan.json'))..language = Language.id;
      session = _TestSession();
      output = [];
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
    });

    Future<void> mountPane(
      WidgetTester tester, {
      Size size = const Size(1280, 720),
      Language language = Language.id,
      ThemeMode themeMode = ThemeMode.dark,
      double textScale = 1.0,
      String terminalTheme = 'Malam',
    }) async {
      prefs.language = language;
      prefs.terminalTheme = terminalTheme;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          locale: language.locale,
          supportedLocales: [for (final l in Language.values) l.locale],
          localizationsDelegates: const [
            Strings.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: themeMode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: TerminalPane(
              session,
              prefs: prefs,
              onAppKey: (event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.keyF) {
                  final keys = HardwareKeyboard.instance;
                  final isFind = isMac
                      ? keys.isMetaPressed &&
                            !keys.isShiftPressed &&
                            !keys.isAltPressed
                      : keys.isControlPressed &&
                            keys.isShiftPressed &&
                            !keys.isAltPressed;
                  if (isFind) {
                    session.search.open();
                    return KeyEventResult.handled;
                  }
                }
                return KeyEventResult.ignored;
              },
              onEdit: () {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      session.terminal.onOutput = output.add;
    }

    Future<void> cleanup(WidgetTester tester) async {
      dismissFastContextMenu();
      session.close();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    const linux = TargetPlatformVariant({TargetPlatform.linux});
    const macos = TargetPlatformVariant({TargetPlatform.macOS});
    const android = TargetPlatformVariant({TargetPlatform.android});

    testWidgets(
      'pintasan Ctrl+Shift+F, Enter, Shift+Enter, Esc, fokus kembali, dan tidak mengirim ke shell',
      variant: linux,
      (tester) async {
        await mountPane(tester);
        for (var i = 0; i < 60; i++) {
          session.terminal.write(
            'baris $i: ${i % 10 == 0 ? 'GALAT' : 'ok'}\r\n',
          );
        }
        await tester.pump();
        session.toBottom();
        await tester.pump();

        // Ctrl+F tanpa Shift tetap milik shell, tidak membuka kotak cari.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(session.search.isOpen, isFalse);
        expect(output, isNotEmpty);

        // Ctrl+Shift+F membuka kotak cari.
        output.clear();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await tester.pump();

        expect(session.search.isOpen, isTrue);
        expect(session.search.focus.hasFocus, isTrue);
        expect(session.focus.hasFocus, isFalse);

        // Mengetik di kotak cari tidak mengirim apa pun ke shell.
        await tester.enterText(find.byType(TextField), 'galat');
        await tester.pump(const Duration(milliseconds: 200));
        expect(output, isEmpty);
        expect(find.text('6 dari 6'), findsOneWidget);
        expect(session.controller.highlights, isNotEmpty);

        // Warna sorotan memakai tema terminal dan berbeda untuk yang terpilih.
        final colors = session.controller.highlights
            .map((h) => h.color)
            .toSet();
        expect(colors, hasLength(2));
        final theme = terminalThemes['Malam']!;
        expect(
          colors.any(
            (c) =>
                c.r == theme.searchHitBackgroundCurrent.r &&
                c.g == theme.searchHitBackgroundCurrent.g &&
                c.b == theme.searchHitBackgroundCurrent.b &&
                c.a < 1.0,
          ),
          isTrue,
        );

        // Membuka lagi saat sudah terbuka memilih semua teks.
        session.search.text.selection = const TextSelection.collapsed(
          offset: 2,
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(
          session.search.text.selection,
          const TextSelection(baseOffset: 0, extentOffset: 5),
        );

        // Enter ke hasil sebelumnya (ke atas): tidak melompat bila sudah
        // terlihat, lalu menggulir otomatis saat pindah ke hasil di luar layar.
        final beforeOffset = session.scroll.offset;
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.text('5 dari 6'), findsOneWidget);
        expect(session.scroll.offset, beforeOffset);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.text('4 dari 6'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.text('3 dari 6'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.text('2 dari 6'), findsOneWidget);
        expect(session.scroll.offset, lessThan(beforeOffset));

        // Keluaran baru saat digulir ke atas: jumlah naik, terpilih & gulir tetap.
        final scrolledOffset = session.scroll.offset;
        final selectedBefore = session.search.current;
        session.terminal.write('baris 60: GALAT\r\n');
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('2 dari 7'), findsOneWidget);
        expect(session.search.current, selectedBefore);
        expect(session.scroll.offset, scrolledOffset);

        // Shift+Enter ke hasil berikutnya (ke bawah).
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(find.text('3 dari 7'), findsOneWidget);

        // Sakelar Aa: 'galat' huruf kecil tidak cocok dengan 'GALAT'.
        await tester.tap(find.text('Aa'));
        await tester.pump();
        expect(find.text('Tidak ditemukan'), findsOneWidget);
        expect(find.text('0 dari 0'), findsNothing);
        expect(session.controller.highlights, isEmpty);

        // Esc menutup dan mengembalikan fokus ke terminal; nol sorotan.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(session.search.isOpen, isFalse);
        expect(session.controller.highlights, isEmpty);
        expect(session.focus.hasFocus, isTrue);
        expect(output, isEmpty);

        // Sesi sudah berakhir tetap bisa dicari.
        session.status = SessionStatus.ended;
        session.search.open();
        await tester.pump();
        await tester.pump();
        expect(session.search.isOpen, isTrue);
        await tester.tap(find.text('Aa'));
        await tester.pump();
        expect(session.search.matches, hasLength(7));
        expect(find.textContaining('dari 7'), findsOneWidget);
        session.search.close();
        await tester.pump();
        expect(session.controller.highlights, isEmpty);

        await cleanup(tester);
      },
    );

    testWidgets('Cmd+F membuka kotak cari di Mac', variant: macos, (
      tester,
    ) async {
      await mountPane(tester, language: Language.en);
      session.terminal.write('alpha beta alpha');
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      await tester.pump();

      expect(session.search.isOpen, isTrue);
      await tester.enterText(find.byType(TextField), 'alpha');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('2 of 2'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'tidakada');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Not found'), findsOneWidget);

      await cleanup(tester);
    });

    testWidgets('membuka lewat klik kanan di terminal', variant: linux, (
      tester,
    ) async {
      await mountPane(tester);
      session.terminal.write('pesan penting');
      await tester.pump();

      final box = tester.getCenter(find.byType(TerminalView));
      await tester.tapAt(
        box,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(find.text('Cari di terminal'), findsOneWidget);
      await tester.tap(find.text('Cari di terminal'));
      await tester.pump();
      await tester.pump();

      expect(session.search.isOpen, isTrue);
      expect(session.search.focus.hasFocus, isTrue);
      await cleanup(tester);
    });

    testWidgets(
      'sorotan hanya dibuat untuk baris terlihat dan cadangan, bukan semua 10.000 baris',
      variant: linux,
      (tester) async {
        await mountPane(tester);
        final buf = StringBuffer();
        for (var i = 0; i < 400; i++) {
          buf.writeln('baris $i cocok\r');
        }
        session.terminal.write(buf.toString());
        await tester.pump();
        session.toBottom();
        await tester.pump();

        session.search.open();
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'cocok');
        await tester.pump(const Duration(milliseconds: 200));

        expect(session.search.matches.length, 400);
        // Jauh lebih sedikit dari 400 karena hanya baris terlihat + cadangan.
        expect(session.controller.highlights.length, lessThan(120));
        expect(session.controller.highlights.length, greaterThan(0));

        session.search.close();
        await tester.pump();
        expect(session.controller.highlights, isEmpty);
        await cleanup(tester);
      },
    );

    testWidgets(
      'tampilan HP selebar layar, tombol minimal 44 px, skala teks 1,5x tanpa terpotong',
      variant: android,
      (tester) async {
        for (final lang in Language.values) {
          for (final mode in [ThemeMode.light, ThemeMode.dark]) {
            await mountPane(
              tester,
              size: const Size(390, 844),
              language: lang,
              themeMode: mode,
              textScale: 1.5,
              terminalTheme: mode == ThemeMode.light ? 'Terang' : 'Malam',
            );
            session.search.open();
            await tester.pump();
            await tester.pump();
            await tester.enterText(find.byType(TextField), 'kosong');
            await tester.pump(const Duration(milliseconds: 200));

            expect(tester.takeException(), isNull);
            final expectedEmpty = lang == Language.id
                ? 'Tidak ditemukan'
                : 'Not found';
            expect(find.text(expectedEmpty), findsOneWidget);

            // Kotak cari selebar layar (dikurangi margin 16 px).
            final barBox = tester.getSize(
              find
                  .descendant(
                    of: find.byType(TerminalSearchBar),
                    matching: find.byType(Material),
                  )
                  .first,
            );
            expect(barBox.width, closeTo(390 - 16, 2));

            // Semua tombol sentuh minimal 44 px.
            for (final icon in [
              Icons.keyboard_arrow_up,
              Icons.keyboard_arrow_down,
              Icons.close,
            ]) {
              final s = tester.getSize(
                find.ancestor(
                  of: find.byIcon(icon),
                  matching: find.byType(IconButton),
                ),
              );
              expect(s.width, greaterThanOrEqualTo(44));
              expect(s.height, greaterThanOrEqualTo(44));
            }
            final aaSize = tester.getSize(
              find.ancestor(
                of: find.text('Aa'),
                matching: find.byType(InkWell),
              ),
            );
            expect(aaSize.width, greaterThanOrEqualTo(44));
            expect(aaSize.height, greaterThanOrEqualTo(44));

            session.search.close();
            await tester.pump();
          }
        }
        await cleanup(tester);
      },
    );

    testWidgets(
      'tampilan desktop 1280 terang/gelap, dua bahasa, skala teks 1,5x tanpa terpotong',
      variant: linux,
      (tester) async {
        for (final lang in Language.values) {
          for (final mode in [ThemeMode.light, ThemeMode.dark]) {
            await mountPane(
              tester,
              size: const Size(1280, 720),
              language: lang,
              themeMode: mode,
              textScale: 1.5,
            );
            session.search.open();
            await tester.pump();
            await tester.pump();
            await tester.enterText(find.byType(TextField), 'tidakada');
            await tester.pump(const Duration(milliseconds: 200));
            expect(tester.takeException(), isNull);
            final expected = lang == Language.id
                ? 'Tidak ditemukan'
                : 'Not found';
            expect(find.text(expected), findsOneWidget);
            session.search.close();
            await tester.pump();
          }
        }
        await cleanup(tester);
      },
    );

    testWidgets(
      'pintasan cari tercatat di Pengaturan untuk Linux dan Mac',
      variant: const TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }),
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          SambungApp(File('${dir.path}/v.json'), prefs..quickUnlock = false),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Pengaturan'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Cari di terminal'), findsOneWidget);
        expect(find.text(isMac ? 'Cmd+F' : 'Ctrl+Shift+F'), findsOneWidget);
        await tester.tap(find.text('Selesai'));
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      },
    );
  });

  group('layar terbagi, palet perintah, dan menu HP', () {
    late Directory dir;
    late Prefs prefs;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sambung_search_home');
      prefs = Prefs(File('${dir.path}/tampilan.json'))..language = Language.id;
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
    });

    testWidgets(
      'layar terbagi: mencari di satu panel tidak memengaruhi panel lain, fokus kotak cari tidak direbut, palet bekerja',
      variant: const TargetPlatformVariant({TargetPlatform.linux}),
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          SambungApp(File('${dir.path}/v.json'), prefs..quickUnlock = false),
        );
        await tester.pump();

        // Bagi ke kanan, lalu buka terminal lokal kedua di panel baru.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        await tester.tap(find.text('Terminal lokal').last);
        await tester.pump();
        await tester.pump();

        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes, hasLength(2));
        final left = panes[0].session;
        final right = panes[1].session;
        left.terminal.write('kiri_unik alpha\r\n');
        right.terminal.write('kanan_unik alpha\r\n');
        await tester.pump();

        // Buka cari lewat palet perintah pada panel aktif (kanan).
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await tester.pump();
        await tester.enterText(find.byType(EditableText).last, 'cari di');
        await tester.pump();

        expect(find.text('Cari di terminal'), findsOneWidget);
        await tester.tap(find.text('Cari di terminal'));
        await tester.pump();
        await tester.pump();

        expect(right.search.isOpen, isTrue);
        expect(left.search.isOpen, isFalse);
        expect(right.search.focus.hasFocus, isTrue);

        // Klik di kotak cari dan tombol Aa pada panel kanan tidak merebut fokus.
        await tester.tap(find.byType(TextField));
        await tester.pump();
        expect(right.search.focus.hasFocus, isTrue);

        await tester.enterText(find.byType(TextField), 'kanan_unik');
        await tester.pump(const Duration(milliseconds: 200));
        expect(right.search.matches, hasLength(1));
        expect(right.controller.highlights, isNotEmpty);
        expect(left.search.matches, isEmpty);
        expect(left.controller.highlights, isEmpty);

        // Tutup kotak cari kanan, bersihkan.
        await tester.tap(find.byIcon(Icons.close).last);
        await tester.pump();
        expect(right.search.isOpen, isFalse);
        expect(right.controller.highlights, isEmpty);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      },
    );

    testWidgets(
      'menu sesi di layar sempit (HP) membuka kotak cari',
      variant: const TargetPlatformVariant({TargetPlatform.linux}),
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          SambungApp(File('${dir.path}/v.json'), prefs..quickUnlock = false),
        );
        await tester.pump();

        await tester.tap(find.byTooltip('Menu sesi'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Cari di terminal'), findsOneWidget);
        await tester.tap(find.text('Cari di terminal'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final pane = tester.widget<TerminalPane>(find.byType(TerminalPane));
        expect(pane.session.search.isOpen, isTrue);
        expect(pane.session.search.focus.hasFocus, isTrue);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      },
    );
  });
}
