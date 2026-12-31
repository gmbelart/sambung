import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/host_dialog.dart';
import 'package:sambung/hosts_page.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/startup.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

import 'ssh_server.dart';

const fast = KdfParams(memory: 64, iterations: 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = TestSshServer.missing;
  late TestSshServer server;
  late Directory dir;
  late Vault vault;

  if (skip == null) {
    setUpAll(() async => server = await TestSshServer.start());
    tearDownAll(() => server.dispose());
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung_startup');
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
      if (!Platform.isWindows) rethrow;
    }
  });

  group('cleanStartup dan Host.startup', () {
    test('cleanStartup merapikan baris baru, spasi, kosong, dan non-ASCII', () {
      expect(cleanStartup(''), '');
      expect(cleanStartup('   \t\n\r\n  '), '');
      expect(cleanStartup('  tmux new -A -s kerja  '), 'tmux new -A -s kerja');
      expect(cleanStartup('cd ~/project\nls -la'), 'cd ~/project ls -la');
      expect(cleanStartup('satu\r\ndua\rtiga'), 'satu dua tiga');
      expect(cleanStartup('awal\n\nakhir'), 'awal akhir');
      expect(cleanStartup('echo "a  b"'), 'echo "a  b"');
      expect(cleanStartup('  echo kafé-日本語-🚀\n  '), 'echo kafé-日本語-🚀');
    });

    test(
      'Host.startup toleran terhadap extra null, kosong, atau bukan teks',
      () {
        Host make(Map<String, dynamic>? extra) => Host(
          id: 'h',
          label: 'srv',
          address: '127.0.0.1',
          username: 'user',
          extra: extra,
        );

        expect(make(null).startup, '');
        expect(make(const {}).startup, '');
        expect(make({'startup': 5}).startup, '');
        expect(make({'startup': null}).startup, '');
        expect(
          make({
            'startup': ['tmux'],
          }).startup,
          '',
        );
        expect(make({'startup': '   \n '}).startup, '');
        expect(
          make({'startup': '  tmux new -A -s kerja\n'}).startup,
          'tmux new -A -s kerja',
        );
      },
    );

    test('startupFormatters mengganti baris baru dengan spasi', () {
      final formatter = startupFormatters.single;
      final out = formatter.formatEditUpdate(
        const TextEditingValue(text: 'cd '),
        const TextEditingValue(
          text: 'cd ~/proj\r\nls',
          selection: TextSelection.collapsed(offset: 13),
        ),
      );
      expect(out.text, 'cd ~/proj ls');
      expect(out.selection.extentOffset, 12);
    });
  });

  group('perintah awal di sesi SSH', () {
    setUp(() async {
      vault = await Vault.create(File('${dir.path}/v.json'), 'p', kdf: fast);
    });

    SshSession open(Host host) => SshSession(
      host,
      vault,
      (_, _, _) async => false,
      (_, _, {echo = false}) async => null,
    );

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue);
    }

    String screen(Session s) => s.terminal.buffer.getText();

    test('jalan sekali saat tersambung dan jalan lagi setelah putus lalu sambung ulang', () async {
      final h = server.host('a', extra: {'startup': r'echo mulai-$((40+2))'});
      await vault.put(h);
      final s = open(h);
      await until(() => s.status == SessionStatus.connected);
      await until(() => screen(s).contains('mulai-42'));
      // Pastikan masih berada di shell dan perintah tidak berjalan dua kali.
      s.type('echo lanjut-\$((1+1))\r');
      await until(() => screen(s).contains('lanjut-2'));
      expect(RegExp('mulai-42').allMatches(screen(s)).length, 1);

      await server.dropConnections();
      await until(() => s.status == SessionStatus.ended);

      s.reconnect();
      await until(() => s.status == SessionStatus.connected);
      await until(() => screen(s).contains('mulai-42'));
      s.type('echo ulang-\$((2+2))\r');
      await until(() => screen(s).contains('ulang-4'));
      expect(RegExp('mulai-42').allMatches(screen(s)).length, 1);

      s.release();
    }, skip: skip);

    test('mengirim huruf non-ASCII dengan UTF-8', () async {
      final h = server.host('utf8', extra: {'startup': 'echo kafé-αβγ'});
      await vault.put(h);
      final s = open(h);
      await until(() => s.status == SessionStatus.connected);
      await until(() => screen(s).contains('kafé-αβγ'));
      s.release();
    }, skip: skip);

    test('host tanpa perintah awal tidak mengirim perintah tambahan', () async {
      final h = server.host('kosong');
      final s = open(h);
      await until(() => s.status == SessionStatus.connected);
      s.type('echo cek-\$((3+4))\r');
      await until(() => screen(s).contains('cek-7'));
      expect(screen(s), isNot(contains('mulai-42')));
      s.release();
    }, skip: skip);

    test('mengubah perintah di vault tidak menjalankannya di sesi yang sedang terbuka', () async {
      final h = server.host('ubah');
      await vault.put(h);
      final s = open(h);
      await until(() => s.status == SessionStatus.connected);

      // Simpan perintah baru di brankas saat sesi masih terbuka.
      await vault.put(h.withExtra({'startup': r'echo baru-$((5+5))'}));
      s.type('echo cek-\$((2+3))\r');
      await until(() => screen(s).contains('cek-5'));
      expect(screen(s), isNot(contains('baru-10')));

      // Baru berjalan pada sambungan berikutnya.
      s.reconnect();
      await until(() => s.status == SessionStatus.connected);
      await until(() => screen(s).contains('baru-10'));
      s.release();
    }, skip: skip);
  });

  group('formulir host dan duplikasi', () {
    Future<void> openApp(
      WidgetTester tester, {
      List<Host> hosts = const [],
      Language language = Language.en,
      bool light = false,
      Size size = const Size(1280, 900),
      double textScale = 1.0,
      TargetPlatform platform = TargetPlatform.linux,
    }) async {
      debugDefaultTargetPlatformOverride = platform;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final vFile = File('${dir.path}/v.json');
      await tester.runAsync(() async {
        final v = await Vault.create(vFile, 'p', kdf: fast);
        for (final h in hosts) {
          await v.put(h);
        }
      });
      final prefsFile = File('${dir.path}/tampilan.json')
        ..writeAsStringSync(
          '{"themeMode":"${light ? 'light' : 'dark'}",'
          '"language":"${language.name}","quickUnlock":false}',
        );
      final prefs = Prefs(prefsFile);

      await tester.pumpWidget(SambungApp(vFile, prefs));
      await tester.pump();

      final tr = language.strings;
      if (platform == TargetPlatform.linux) {
        await tester.tap(find.text(tr.hosts));
        await tester.pump();
      }

      await tester.enterText(find.byType(EditableText).first, 'p');
      await tester.tap(find.text(tr.unlock));
      await tester.pump();
      await tester.runAsync(() async {
        for (
          var i = 0;
          i < 100 && find.byType(HostsPage).evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(find.byType(HostsPage), findsOneWidget);

      final closeLocal = find.byTooltip(tr.closeNamed(tr.localTerminal));
      if (closeLocal.evaluate().isNotEmpty) {
        await tester.tap(closeLocal);
        await tester.pump();
      }
    }

    Future<void> finish(WidgetTester tester, Strings tr) async {
      dismissFastContextMenu();
      await tester.pump();
      final lock = find.byTooltip(tr.lockVaultHint);
      if (lock.evaluate().isNotEmpty) {
        await tester.tap(lock);
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    String startupText(WidgetTester tester) => tester
        .widget<EditableText>(
          find.descendant(
            of: find.byKey(startupFieldKey),
            matching: find.byType(EditableText),
          ),
        )
        .controller
        .text;

    testWidgets(
      'formulir: isi, simpan, buka lagi, kosongkan, simpan menjaga kunci extra lain',
      (tester) async {
        const lang = Language.id;
        final tr = lang.strings;
        await openApp(
          tester,
          language: lang,
          hosts: [
            Host(
              id: 'h1',
              label: 'Web',
              address: '10.0.0.5',
              username: 'admin',
              extra: {
                'startup': 5,
                'jump': 'bastion-1',
                'futureKey': {'v': 1},
              },
            ),
          ],
        );

        Future<void> openEdit() async {
          await tester.tap(find.byTooltip(tr.menuOf('Web')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(tr.edit));
          await tester.pumpAndSettle();
        }

        // Buka pertama: nilai startup lama yang bukan teks dianggap kosong.
        await openEdit();
        final field = find.byKey(startupFieldKey);
        expect(field, findsOneWidget);
        expect(startupText(tester), isEmpty);

        // Isi perintah dengan baris baru dan spasi berlebih, lalu simpan.
        await tester.ensureVisible(field);
        await tester.enterText(field, '  tmux new -A -s kerja\nls  ');
        await tester.pump();
        await tester.tap(find.text(tr.save));
        await tester.pumpAndSettle();

        final v = tester.widget<HostsPage>(find.byType(HostsPage)).vault;
        var h = v.hosts.single;
        expect(h.startup, 'tmux new -A -s kerja ls');
        expect(h.extra, {
          'startup': 'tmux new -A -s kerja ls',
          'jump': 'bastion-1',
          'futureKey': {'v': 1},
        });

        // Buka lagi: perintah sebelumnya terisi.
        await openEdit();
        expect(startupText(tester), 'tmux new -A -s kerja ls');

        // Kosongkan lalu simpan: kunci startup hilang, kunci lain tetap ada.
        await tester.ensureVisible(field);
        await tester.enterText(field, '   ');
        await tester.pump();
        await tester.tap(find.text(tr.save));
        await tester.pumpAndSettle();

        h = v.hosts.single;
        expect(h.startup, '');
        expect(h.extra!.containsKey('startup'), isFalse);
        expect(h.extra, {
          'jump': 'bastion-1',
          'futureKey': {'v': 1},
        });

        await finish(tester, tr);
      },
    );

    testWidgets('menduplikat host ikut membawa perintah awalnya', (
      tester,
    ) async {
      const lang = Language.en;
      final tr = lang.strings;
      await openApp(
        tester,
        language: lang,
        hosts: [
          Host(
            id: 'asal',
            label: 'Produksi',
            address: '10.0.0.9',
            username: 'deploy',
            extra: {'startup': 'tmux new -A -s kerja', 'jump': 'b1'},
          ),
        ],
      );

      await tester.tap(find.byTooltip(tr.menuOf('Produksi')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.duplicate));
      await tester.pumpAndSettle();

      expect(startupText(tester), 'tmux new -A -s kerja');

      await tester.tap(find.text(tr.save));
      await tester.pumpAndSettle();
      expect(find.byType(HostDialog), findsNothing);
      expect(find.text(tr.copyOf('Produksi')), findsOneWidget);

      final v = tester.widget<HostsPage>(find.byType(HostsPage)).vault;
      expect(v.hosts, hasLength(2));
      final copy = v.hosts.firstWhere((h) => h.id != 'asal');
      expect(copy.startup, 'tmux new -A -s kerja');
      expect(copy.extra, {'startup': 'tmux new -A -s kerja', 'jump': 'b1'});

      await finish(tester, tr);
    });

    for (final (name, size, scale, light, lang, platform) in [
      (
        'desktop gelap EN',
        const Size(1280, 720),
        1.0,
        false,
        Language.en,
        TargetPlatform.linux,
      ),
      (
        'desktop terang ID 1.5x',
        const Size(1280, 720),
        1.5,
        true,
        Language.id,
        TargetPlatform.linux,
      ),
      (
        'HP gelap EN 1.5x',
        const Size(390, 844),
        1.5,
        false,
        Language.en,
        TargetPlatform.android,
      ),
      (
        'HP terang ID 1.5x',
        const Size(390, 844),
        1.5,
        true,
        Language.id,
        TargetPlatform.android,
      ),
    ]) {
      testWidgets('kolom perintah awal tampil baik di $name', (tester) async {
        final tr = lang.strings;
        await openApp(
          tester,
          language: lang,
          light: light,
          size: size,
          textScale: scale,
          platform: platform,
        );
        await tester.tap(find.text(tr.newHost));
        await tester.pumpAndSettle();

        final field = find.byKey(startupFieldKey);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();

        expect(find.text(tr.startupCommandOptional), findsOneWidget);
        expect(find.text(tr.startupCommandHelper), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(
          platform == TargetPlatform.android
              ? find.byTooltip(tr.cancel)
              : find.text(tr.cancel),
        );
        await tester.pumpAndSettle();
        await finish(tester, tr);
      });
    }
  });
}
