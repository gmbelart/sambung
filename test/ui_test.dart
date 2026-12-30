import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/github.dart';
import 'package:sambung/home_page.dart';
import 'package:sambung/hosts_page.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/sync.dart';
import 'package:sambung/target.dart';
import 'package:sambung/terminal_input.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/theme.dart';
import 'package:sambung/vault.dart';

const fast = KdfParams(memory: 64, iterations: 1);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('sambung'));
  tearDown(() => dir.deleteSync(recursive: true));

  Host host(String id, String label, {String group = ''}) => Host(
    id: id,
    label: label,
    // Port 1 di komputer sendiri: koneksi langsung ditolak.
    address: '127.0.0.1',
    port: 1,
    username: 'root',
    password: 'x',
    group: group,
  );

  Future<(Vault, Prefs)> open(
    WidgetTester tester,
    Size size, {
    List<Host> hosts = const [],
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final prefs = Prefs(File('${dir.path}/tampilan.json'));
    final vault = (await tester.runAsync(() async {
      final v = await Vault.create(File('${dir.path}/v.json'), 'p', kdf: fast);
      for (final h in hosts) {
        await v.put(h);
      }
      return v;
    }))!;
    final sync = SyncService(vault, GitHub(clientId: '', appSlug: ''));
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.dark),
        home: HomePage(sync: sync, prefs: prefs, onLock: () {}),
      ),
    );
    await tester.pump();
    addTearDown(sync.stop);
    return (vault, prefs);
  }

  /// Menutup halaman supaya timer dan sesi berhenti sebelum tes berakhir.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    // Lebih lama dari batas waktu koneksi 15 detik.
    await tester.pump(const Duration(seconds: 16));
  }

  test('mengenali tujuan yang diketik langsung', () {
    void check(String text, String user, String address, int port) {
      final t = Target.parse(text)!;
      expect((t.username, t.address, t.port), (user, address, port));
    }

    check('root@10.0.0.5', 'root', '10.0.0.5', 22);
    check(' ani@web.id:2222 ', 'ani', 'web.id', 2222);
    check('ssh -p 2200 ani@web.id', 'ani', 'web.id', 2200);
    check('ssh ani@web.id -p 2200', 'ani', 'web.id', 2200);
    check('ani@[fe80::1]:23', 'ani', 'fe80::1', 23);
    for (final bad in ['', 'web', '10.0.0.5', 'a@', 'a@b:99999', 'a b@c']) {
      expect(Target.parse(bad), isNull, reason: bad);
    }
  });

  test('Ctrl dan Alt dari layar', () {
    String mod(String s, {bool ctrl = false, bool alt = false}) =>
        Session.applyModifiers(s, ctrl: ctrl, alt: alt);
    expect(mod('c', ctrl: true), '\x03');
    expect(mod('C', ctrl: true), '\x03');
    expect(mod('[', ctrl: true), '\x1b');
    expect(mod(' ', ctrl: true), '\x00');
    expect(mod('b', alt: true), '\x1bb');
    expect(mod('1', ctrl: true), '1');
  });

  group('teks dari keyboard', () {
    final blank = ' ' * 64;
    late StringBuffer sent;
    TerminalInput input({bool live = true}) {
      sent = StringBuffer();
      return TerminalInput(
        focus: FocusNode(),
        live: live,
        onText: sent.write,
        onBackspace: () => sent.write('<'),
        onEnter: () => sent.write('!'),
      );
    }

    TextEditingValue value(String t, [TextRange c = TextRange.empty]) =>
        TextEditingValue(text: '$blank$t', composing: c);

    testWidgets('mengetik cepat tidak menggandakan huruf', (_) async {
      final i = input();
      for (final t in ['h', 'ha', 'hal', 'halo', 'halo ']) {
        i.updateEditingValue(value(t));
      }
      expect(sent.toString(), 'halo ');
    });

    testWidgets('Windows butuh id jendela untuk menerima ketikan', (
      tester,
    ) async {
      final i = input();
      await tester.pumpWidget(
        Focus(focusNode: i.focus, child: const SizedBox()),
      );
      i.show();
      await tester.pump();
      expect(tester.testTextInput.setClientArgs?['viewId'], tester.view.viewId);
      i.dispose();
    });

    testWidgets('hapus dan ganti kata', (_) async {
      final i = input();
      i.updateEditingValue(value('teh'));
      i.updateEditingValue(value('the'));
      i.updateEditingValue(value('the\n'));
      expect(sent.toString(), 'teh<<he!');
    });

    testWidgets('hapus terus melewati pengosongan penyangga', (_) async {
      final i = input();
      // Keyboard belum menerima isi baru, jadi terus memendekkan yang lama.
      for (var n = 63; n >= 20; n--) {
        i.updateEditingValue(TextEditingValue(text: ' ' * n));
      }
      expect(sent.toString(), '<' * 44);
    });

    testWidgets('teks panjang melewati pengosongan penyangga', (_) async {
      final i = input();
      var typed = '';
      for (var n = 0; n < 1200; n++) {
        typed += String.fromCharCode(97 + n % 26);
        i.updateEditingValue(value(typed));
      }
      expect(sent.toString(), typed);
    });

    testWidgets('Enter tidak mendahului huruf yang masih di IME', (
      tester,
    ) async {
      final i = input(live: false);
      void enter() => i.afterText(() => sent.write('!'));
      i
        ..expectText()
        ..expectText();
      enter();
      i
        ..expectText()
        ..updateEditingValue(value('l'));
      expect(sent.toString(), 'l');
      i.updateEditingValue(value('ls'));
      expect(sent.toString(), 'ls!');
      i.updateEditingValue(value('lsx'));
      enter();
      expect(sent.toString(), 'ls!x!');
      // Huruf yang ditelan IME tidak menahan tombol selamanya.
      i.expectText();
      enter();
      await tester.pump(const Duration(milliseconds: 200));
      expect(sent.toString(), 'ls!x!!');
    });

    testWidgets('IME desktop menahan teks sampai selesai', (_) async {
      final i = input(live: false);
      i.updateEditingValue(value('´', const TextRange(start: 64, end: 65)));
      expect(i.composing.value, '´');
      expect(sent.toString(), '');
      i.updateEditingValue(value('é'));
      expect(sent.toString(), 'é');
      expect(i.composing.value, '');
    });
  });

  test('pencarian mencocokkan semua kata', () {
    final h = host('a', 'Web Produksi', group: 'Kantor');
    expect(hostMatches(h, 'kantor web'), isTrue);
    expect(hostMatches(h, 'root@127'), isTrue);
    expect(hostMatches(h, 'web rumah'), isFalse);
  });

  test('host lama tanpa grup tetap terbaca', () {
    final json = Map<String, dynamic>.from(host('a', 'web').toJson())
      ..remove('group');
    expect(Host.fromJson(json).group, '');
  });

  test('pengaturan tersimpan, dan file rusak tidak menggagalkan', () async {
    final file = File('${dir.path}/tampilan.json');
    final p = Prefs(file)
      ..fontSize = 99
      ..togglePin('a')
      ..opened('b');
    await p.saved;
    final again = Prefs(file);
    expect(again.fontSize, Prefs.maxFont);
    expect(again.isPinned('a'), isTrue);
    expect(again.recent, ['b']);
    file.writeAsStringSync('{rusak');
    expect(Prefs(file).fontSize, Prefs.defaultFont);
  });

  for (final (name, size, scale) in [
    ('HP kecil', const Size(320, 568), 1.0),
    ('HP, huruf besar', const Size(390, 844), 2.0),
    ('HP mendatar', const Size(844, 390), 1.0),
    ('desktop', const Size(1280, 720), 1.0),
  ]) {
    testWidgets('alur utama muat di $name', (tester) async {
      debugDefaultTargetPlatformOverride = size.width < 900
          ? TargetPlatform.android
          : TargetPlatform.linux;
      await open(
        tester,
        size,
        textScale: scale,
        hosts: [
          host('a', 'Web dengan nama yang panjang sekali', group: 'Kantor'),
          host('b', 'Basis data', group: 'Rumah'),
        ],
      );
      expect(find.text('Basis data'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'web');
      await tester.pump();
      expect(find.text('Basis data'), findsNothing);

      final refused = find.textContaining('refused the connection on port 1');
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pump();
        // Windows baru menyerah setelah beberapa kali mencoba.
        for (var i = 0; i < 100 && refused.evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      });
      expect(refused, findsOneWidget);

      await tester.ensureVisible(find.text('Edit host'));
      await tester.tap(find.text('Edit host'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Save & connect'), findsOneWidget);
      await finish(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('formulir tetap terlihat saat keyboard HP terbuka', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await open(tester, const Size(390, 844));
    await tester.tap(find.text('New host'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final save = tester.getRect(find.text('Save & connect'));
    expect(save.bottom, inInclusiveRange(844 - 340 - 60, 844 - 340));
    await finish(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('kembali di HP tidak menutup sesi', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await open(tester, const Size(390, 844), hosts: [host('a', 'web')]);
    await tester.tap(find.text('web'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('New host'), findsOneWidget);
    expect(find.text('Back to terminal'), findsOneWidget);
    await finish(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('cubit mengubah ukuran huruf', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final (_, prefs) = await open(
      tester,
      const Size(390, 844),
      hosts: [host('a', 'web')],
    );
    final pane = SshSession(
      host('b', 'x'),
      (await tester.runAsync(
        () => Vault.create(File('${dir.path}/w.json'), 'p', kdf: fast),
      ))!,
      (_, _, _) async => false,
      (_, _, {echo = false}) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalPane(
            pane..status = SessionStatus.connected,
            prefs: prefs,
            onAppKey: (_) => KeyEventResult.ignored,
            onEdit: () {},
            onClose: () {},
          ),
        ),
      ),
    );
    final a = await tester.startGesture(const Offset(150, 300), pointer: 1);
    final b = await tester.startGesture(const Offset(250, 300), pointer: 2);
    await b.moveTo(const Offset(300, 300));
    await tester.pump();
    expect(prefs.fontSize, Prefs.defaultFont * 1.5);
    await a.up();
    await b.up();
    pane.close();
    await finish(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('pintasan membuka palet dan menutup tab', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await open(tester, const Size(1280, 720), hosts: [host('a', 'web')]);
    Future<void> combo(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await combo(LogicalKeyboardKey.keyK);
    expect(find.text('Search sessions, hosts, or commands'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'web');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Close web'), findsOneWidget);
    await combo(LogicalKeyboardKey.keyW);
    expect(find.byTooltip('Close web'), findsNothing);
    await finish(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('menghapus host selalu bertanya dulu', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final (vault, _) = await open(
      tester,
      const Size(1280, 720),
      hosts: [host('a', 'web')],
    );
    await tester.tap(find.byTooltip('Menu for web'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(vault.hosts, hasLength(1));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(vault.hosts, isEmpty);
    await finish(tester);
    debugDefaultTargetPlatformOverride = null;
  });
}
