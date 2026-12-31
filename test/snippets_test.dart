import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sambung/github.dart';
import 'package:sambung/home_page.dart';
import 'package:sambung/key_bar.dart';
import 'package:sambung/local_session.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/settings_dialog.dart';
import 'package:sambung/snippets.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/sync.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/theme.dart';
import 'package:sambung/vault.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

/// Sesi tiruan yang melewati [Session.attach] dan [Session._modify] asli.
class _FakeSession extends Session {
  _FakeSession({SessionStatus initialStatus = SessionStatus.connected}) {
    status = initialStatus;
    if (initialStatus == SessionStatus.connected) {
      connect();
    }
  }

  final sent = <String>[];

  void connect() {
    attach((bytes) => sent.add(utf8.decode(bytes)), (_, _, _, _) {});
    setStatus(SessionStatus.connected);
  }

  void setStateStatus(SessionStatus next) => setStatus(next);

  @override
  String get id => 'fake';

  @override
  String label(Strings tr) => 'Fake';

  @override
  String get subtitle => 'fake@example.test';

  @override
  String statusText(Strings tr) => switch (status) {
    SessionStatus.connecting => tr.connecting,
    SessionStatus.connected => tr.connected,
    SessionStatus.waiting => tr.reconnectWaiting,
    SessionStatus.ended => tr.ended,
    SessionStatus.failed => tr.failed,
  };

  @override
  String restartText(Strings tr) => tr.openAgain;

  @override
  void reconnect() {}

  @override
  void release() {}
}

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('sambung-snippets'));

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

  Future<Vault> makeVault(
    WidgetTester tester, {
    List<Snippet> snippets = const [],
    List<Host> hosts = const [],
    String name = 'v.json',
  }) async => (await tester.runAsync(() async {
    final vault = await Vault.create(
      File('${dir.path}/$name'),
      'rahasia-panjang',
      kdf: _fast,
    );
    for (final h in hosts) {
      await vault.put(h);
    }
    for (final s in snippets) {
      await vault.putSnippet(s);
    }
    return vault;
  }))!;

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  Widget wrap(
    Widget child, {
    Language language = Language.en,
    Brightness brightness = Brightness.dark,
  }) => MaterialApp(
    locale: language.locale,
    supportedLocales: [for (final l in Language.values) l.locale],
    localizationsDelegates: const [
      Strings.delegate,
      // ignore: deprecated_member_use
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: appTheme(brightness),
    home: child,
  );

  group('runText dan pencocokan', () {
    test('runText untuk satu baris, banyak baris, CRLF, dan baris kosong', () {
      expect(runText('df -h'), 'df -h\r');
      expect(runText('df -h\n'), 'df -h\r');
      expect(runText('df -h\r\n\r\n'), 'df -h\r');
      expect(runText('cd /var/log\nls -la'), 'cd /var/log\rls -la\r');
      expect(runText('echo 1\r\necho 2\r\n\n'), 'echo 1\recho 2\r');
      expect(runText('w'), 'w\r');
    });

    test('pencarian mencocokkan nama dan isi tanpa membedakan huruf besar', () {
      final s = Snippet(
        id: '1',
        name: 'Cek Ruang Disk',
        command: 'df -h /var/log',
      );
      expect(snippetMatches(s, 'disk'), isTrue);
      expect(snippetMatches(s, 'DF /VAR'), isTrue);
      expect(snippetMatches(s, 'ruang -h'), isTrue);
      expect(snippetMatches(s, 'disk nginx'), isFalse);
    });
  });

  group('mengirim perintah ke sesi', () {
    testWidgets('ketuk baris mengirim teks tepat dan menutup panel', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final vault = await makeVault(
        tester,
        snippets: [
          Snippet(id: 'a', name: 'Disk', command: 'df -h\n'),
          Snippet(id: 'b', name: 'Log', command: 'docker logs -f ', run: false),
        ],
      );
      final session = _FakeSession();

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () =>
                    SnippetPanel.show(context, vault: vault, session: session),
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(tester.getSize(find.byType(SnippetPanel)).width, 480);

      // Ketuk baris dengan run=true mengirim runText dan menutup panel.
      await tester.tap(find.text('Disk'));
      await tester.pumpAndSettle();
      expect(session.sent, ['df -h\r']);
      expect(find.byType(SnippetPanel), findsNothing);

      // Ketuk baris dengan run=false hanya mengetikkan tanpa Enter.
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log'));
      await tester.pumpAndSettle();
      expect(session.sent, ['df -h\r', 'docker logs -f ']);
      expect(find.byType(SnippetPanel), findsNothing);

      session.close();
      await finish(tester);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'Ketik saja tidak mengirim Enter dan mendukung bracketed paste',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final vault = await makeVault(
          tester,
          snippets: [
            Snippet(id: 'a', name: 'Multi', command: 'echo 1\necho 2\n'),
          ],
        );
        final session = _FakeSession();
        // Aktifkan bracketed paste mode pada terminal.
        session.terminal.write('\x1b[?2004h');

        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => SnippetPanel.show(
                    context,
                    vault: vault,
                    session: session,
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Menu for Multi'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Type only'));
        await tester.pumpAndSettle();

        expect(session.sent, ['\x1b[200~echo 1\necho 2\x1b[201~']);
        expect(find.byType(SnippetPanel), findsNothing);

        session.close();
        await finish(tester);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets('perintah satu huruf tidak berubah saat Ctrl layar aktif', (
      tester,
    ) async {
      final session = _FakeSession();
      session.toggleCtrl();
      expect(session.ctrl, Sticky.once);

      sendSnippet(session, 'w', run: false);
      expect(session.sent, ['w']);
      expect(session.ctrl, Sticky.once);

      session.toggleCtrl(lock: true);
      sendSnippet(session, 'w', run: true);
      expect(session.sent, ['w', 'w\r']);
      expect(session.ctrl, Sticky.locked);

      session.close();
      await finish(tester);
    });

    testWidgets('sesi yang ditutup saat panel terbuka tidak mengirim apa pun', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final vault = await makeVault(
        tester,
        snippets: [Snippet(id: 'a', name: 'Uptime', command: 'uptime')],
      );
      final session = _FakeSession();

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () =>
                    SnippetPanel.show(context, vault: vault, session: session),
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();

      session.close();
      await tester.pump();

      await tester.tap(find.text('Uptime'));
      await tester.pump();
      expect(session.sent, isEmpty);

      await finish(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('kelola daftar lewat antarmuka', () {
    testWidgets(
      'buat, ubah, cari, Enter jalankan teratas, dan hapus tersimpan',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final vault = await makeVault(tester);
        final session = _FakeSession();

        var savesDone = 0;
        Object? saveError;
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => SnippetPanel.show(
                    context,
                    vault: vault,
                    session: session,
                    persist: (action) async {
                      try {
                        await action();
                        savesDone++;
                        return true;
                      } catch (e) {
                        saveError = e;
                        return false;
                      }
                    },
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        );

        // Daftar kosong menampilkan penjelasan dan tombol membuat yang pertama.
        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();
        expect(find.text('No saved commands yet'), findsOneWidget);
        await tester.tap(find.text('Add your first command'));
        await tester.pumpAndSettle();

        // Validasi kolom wajib.
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(find.text('Required'), findsNWidgets(2));

        // Buat perintah pertama.
        await tester.enterText(find.byType(TextFormField).at(0), 'Disk');
        await tester.enterText(find.byType(TextFormField).at(1), 'df -h');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(vault.snippets, hasLength(1));
        expect(vault.snippets.single.name, 'Disk');
        expect(vault.snippets.single.command, 'df -h');
        expect(vault.snippets.single.run, isTrue);

        // Buat perintah kedua dengan sakelar mati.
        await tester.tap(find.text('New command'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(0), 'Service');
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'systemctl status ',
        );
        await tester.tap(find.byType(SwitchListTile));
        await tester.pump();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(vault.snippets, hasLength(2));

        // Ubah perintah pertama.
        await tester.tap(find.byTooltip('Menu for Disk'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(1), 'df -hT');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(
          vault.snippets.firstWhere((s) => s.name == 'Disk').command,
          'df -hT',
        );

        // Cari berdasarkan isi perintah dan tekan Enter untuk menjalankan teratas.
        await tester.enterText(find.byType(TextField), 'df -ht');
        await tester.pump();
        expect(find.text('Disk'), findsOneWidget);
        expect(find.text('Service'), findsNothing);
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();
        expect(session.sent, ['df -hT\r']);
        expect(find.byType(SnippetPanel), findsNothing);

        // Buka lagi, hapus dengan konfirmasi (batal dulu, lalu hapus).
        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Menu for Disk'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(vault.snippets, hasLength(2));

        await tester.tap(find.byTooltip('Menu for Disk'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(vault.snippets, hasLength(1));
        expect(vault.snippets.single.name, 'Service');

        // Pastikan seluruh penyimpanan ke file brankas selesai.
        await until(tester, () => savesDone == 4 || saveError != null);
        expect(saveError, isNull);
        final reopened = (await tester.runAsync(
          () => Vault.unlock(vault.file, 'rahasia-panjang'),
        ))!;
        expect(reopened.snippets.map((s) => s.name), ['Service']);
        expect(reopened.snippets.single.run, isFalse);

        session.close();
        await finish(tester);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets('brankas terkunci menampilkan ajakan membuka brankas', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var unlockTapped = false;
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => SnippetPanel.show(
                  context,
                  vault: null,
                  onUnlock: () => unlockTapped = true,
                ),
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      expect(find.text('Vault is locked'), findsOneWidget);
      expect(find.text('No saved commands yet'), findsNothing);

      await tester.tap(find.text('Unlock vault'));
      await tester.pumpAndSettle();
      expect(unlockTapped, isTrue);

      await finish(tester);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'sesi belum tersambung menonaktifkan baris tetapi tetap bisa ubah',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final vault = await makeVault(
          tester,
          snippets: [Snippet(id: 'a', name: 'Uptime', command: 'uptime')],
        );
        final session = _FakeSession(initialStatus: SessionStatus.connecting);

        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => SnippetPanel.show(
                    context,
                    vault: vault,
                    session: session,
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();
        expect(
          find.text('Not connected yet. You can still manage the list.'),
          findsOneWidget,
        );

        // Mengetuk baris tidak mengirim atau menutup panel.
        await tester.tap(find.text('Uptime'));
        await tester.pump();
        expect(session.sent, isEmpty);
        expect(find.byType(SnippetPanel), findsOneWidget);

        // Mengubah tetap bisa dilakukan lewat menu.
        await tester.tap(find.byTooltip('Menu for Uptime'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(0), 'Cek Uptime');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(vault.snippets.single.name, 'Cek Uptime');

        session.close();
        await finish(tester);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'perubahan sinkronisasi memperbarui daftar yang sedang terbuka',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final vault = await makeVault(
          tester,
          snippets: [Snippet(id: 'a', name: 'Lama', command: 'echo lama')],
        );
        final session = _FakeSession();

        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => SnippetPanel.show(
                    context,
                    vault: vault,
                    session: session,
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();
        expect(find.text('Lama'), findsOneWidget);
        expect(find.text('Dari perangkat lain'), findsNothing);

        // Simulasikan hasil sinkronisasi dari perangkat lain.
        await tester.runAsync(() async {
          final exported = await vault.export();
          final remote = await vault.openRemote(exported);
          remote!.snippets['b'] = Snippet(
            id: 'b',
            name: 'Dari perangkat lain',
            command: 'uname -a',
          );
          await vault.merge(remote);
        });
        await tester.pump();
        expect(find.text('Dari perangkat lain'), findsOneWidget);

        session.close();
        await finish(tester);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  });

  group('integrasi HomePage, cara membuka, fokus, dan privasi', () {
    testWidgets(
      'desktop: pintasan, klik kanan, palet, split pane, fokus, dan tampilan.json',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final prefsFile = File('${dir.path}/tampilan.json');
        final prefs = Prefs(prefsFile);
        final vault = await makeVault(
          tester,
          snippets: [
            Snippet(
              id: 's1',
              name: 'Rahasia Perintah',
              command: 'echo halo-unik-12345',
            ),
          ],
        );
        final sync = SyncService(vault, GitHub(clientId: '', appSlug: ''));
        addTearDown(sync.stop);

        await tester.pumpWidget(
          wrap(
            HomePage(sync: sync, prefs: prefs, onLock: () {}, startLocal: true),
          ),
        );
        await tester.pump();

        LocalSession firstSession() =>
            tester
                    .widget<TerminalPane>(
                      find.byType(TerminalPane, skipOffstage: false).first,
                    )
                    .session
                as LocalSession;
        await until(
          tester,
          () => firstSession().status == SessionStatus.connected,
        );
        final local = firstSession();

        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }

        // 1. Pintasan Ctrl+Shift+S membuka dialog dan mengembalikan fokus setelah ditutup.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle();
        expect(find.byType(SnippetPanel), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await settle();
        expect(local.focus.hasFocus, isTrue);

        // 2. Klik kanan di terminal membuka menu dengan Saved commands.
        final center = tester.getCenter(find.byType(TerminalPane).first);
        final click = await tester.startGesture(
          center,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await click.up();
        await tester.pump();
        expect(find.text('Saved commands'), findsOneWidget);
        await tester.tap(find.text('Saved commands'));
        await settle();
        expect(find.byType(SnippetPanel), findsOneWidget);

        // Ketuk baris menjalankan perintah pada terminal lokal asli.
        await tester.tap(find.text('Rahasia Perintah'));
        await settle();
        await until(
          tester,
          () => '${local.terminal.buffer}'.contains('halo-unik-12345'),
        );
        expect(local.focus.hasFocus, isTrue);

        // 3. Palet perintah memuat "Saved commands" dan tiap perintah saat ada sesi aktif.
        await tester.tap(find.byTooltip('Search anything (Ctrl+Shift+K)'));
        await settle();
        expect(find.text('Saved commands'), findsOneWidget);
        expect(find.text('Rahasia Perintah'), findsOneWidget);
        // Menjalankan perintah langsung dari palet.
        await tester.tap(find.text('Rahasia Perintah'));
        await settle();
        expect(local.focus.hasFocus, isTrue);

        // Di daftar host (tanpa sesi aktif), perintah tersimpan tidak muncul di palet.
        await tester.tap(find.text('Hosts'));
        await settle();
        await tester.tap(find.byTooltip('Search anything (Ctrl+Shift+K)'));
        await settle();
        expect(find.text('Rahasia Perintah'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();

        // 4. Layar terbagi: perintah dikirim ke panel yang sedang difokus.
        await tester.tap(find.text('Local terminal'));
        await settle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle();
        await tester.tap(find.text('Local terminal').last);
        await settle();

        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes, hasLength(2));
        final second = panes[1].session as LocalSession;
        await until(tester, () => second.status == SessionStatus.connected);

        // Panel kedua yang sedang fokus menerima perintah tersimpan.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle();
        await tester.tap(find.text('Rahasia Perintah'));
        await settle();
        await until(
          tester,
          () => '${second.terminal.buffer}'.contains('halo-unik-12345'),
        );

        // 5. Isi perintah tidak pernah muncul di tampilan.json.
        await tester.runAsync(() async {
          prefs.fontSize = 16;
          await prefs.saved;
        });
        expect(prefsFile.existsSync(), isTrue);
        final content = prefsFile.readAsStringSync();
        expect(content, isNot(contains('Rahasia Perintah')));
        expect(content, isNot(contains('halo-unik-12345')));

        await finish(tester);
        debugDefaultTargetPlatformOverride = null;
      },
      skip: Platform.isWindows,
    );

    testWidgets('Mac: Cmd+S membuka daftar dan Pengaturan mencatat pintasan', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final prefs = Prefs(File('${dir.path}/tampilan.json'));
      final vault = await makeVault(tester);
      final sync = SyncService(vault, GitHub(clientId: '', appSlug: ''));
      addTearDown(sync.stop);

      await tester.pumpWidget(
        wrap(HomePage(sync: sync, prefs: prefs, onLock: () {})),
      );
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(find.byType(SnippetPanel), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // Pengaturan mencatat pintasan Cmd+S di Mac.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDialog), findsOneWidget);
      expect(find.text('Saved commands'), findsOneWidget);
      expect(find.text('Cmd+S'), findsOneWidget);

      await finish(tester);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Pengaturan Linux mencatat pintasan Ctrl+Shift+S', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final prefs = Prefs(File('${dir.path}/tampilan.json'));
      await tester.pumpWidget(wrap(SettingsDialog(prefs)));
      await tester.pumpAndSettle();
      expect(find.text('Saved commands'), findsOneWidget);
      expect(find.text('Ctrl+Shift+S'), findsOneWidget);

      await finish(tester);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'HP: tombol KeyBar, lembar bawah, satu ketuk buka & jalan, keyboard tetap tertutup',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final vault = await makeVault(
          tester,
          snippets: [Snippet(id: 'a', name: 'Disk', command: 'df -h')],
        );
        final session = _FakeSession();

        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Column(
                children: [
                  const Expanded(child: SizedBox()),
                  Builder(
                    builder: (context) => KeyBar(
                      session,
                      keyboardOpen: false,
                      onSnippets: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        SnippetPanel.show(
                          context,
                          vault: vault,
                          session: session,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        // Tombol ada di sebelah tombol tempel dan ukurannya minimal 44 px.
        final snippetsBtn = find.bySemanticsLabel('Saved commands');
        final pasteBtn = find.bySemanticsLabel('Paste');
        expect(snippetsBtn, findsOneWidget);
        expect(pasteBtn, findsOneWidget);
        final snippetsRect = tester.getRect(snippetsBtn);
        final pasteRect = tester.getRect(pasteBtn);
        expect(snippetsRect.width, greaterThanOrEqualTo(44));
        expect(snippetsRect.height, greaterThanOrEqualTo(44));
        expect(snippetsRect.right, lessThanOrEqualTo(pasteRect.left + 1));

        // Satu ketukan membuka lembar bawah, satu lagi menjalankan.
        await tester.tap(snippetsBtn);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.byType(SnippetPanel), findsOneWidget);

        await tester.tap(find.text('Disk'));
        await tester.pumpAndSettle();
        expect(session.sent, ['df -h\r']);
        expect(find.byType(SnippetPanel), findsNothing);
        // Keyboard HP yang tadinya tertutup tidak tiba-tiba muncul.
        expect(tester.testTextInput.isVisible, isFalse);

        session.close();
        await finish(tester);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets('HP: menu sesi di AppBar membuka Perintah tersimpan', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final prefs = Prefs(File('${dir.path}/tampilan.json'));
      final vault = await makeVault(
        tester,
        hosts: [
          Host(
            id: 'h1',
            label: 'Server',
            address: '127.0.0.1',
            port: 1,
            username: 'root',
            password: 'x',
          ),
        ],
        snippets: [Snippet(id: 'a', name: 'Cek', command: 'uptime')],
      );
      final sync = SyncService(vault, GitHub(clientId: '', appSlug: ''));
      addTearDown(sync.stop);

      await tester.pumpWidget(
        wrap(HomePage(sync: sync, prefs: prefs, onLock: () {})),
      );
      await tester.pump();

      await tester.tap(find.text('Server'));
      await tester.pump();

      await tester.tap(find.byTooltip('Session menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved commands'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(SnippetPanel), findsOneWidget);

      await finish(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('tampilan responsif tanpa luapan', () {
    for (final (label, size, platform, lang, brightness, scale) in [
      (
        'HP 390, EN, gelap, 1.5x',
        const Size(390, 844),
        TargetPlatform.android,
        Language.en,
        Brightness.dark,
        1.5,
      ),
      (
        'HP 390, ID, terang, 1.5x',
        const Size(390, 844),
        TargetPlatform.android,
        Language.id,
        Brightness.light,
        1.5,
      ),
      (
        'Desktop 1280, EN, terang, 1.5x',
        const Size(1280, 720),
        TargetPlatform.linux,
        Language.en,
        Brightness.light,
        1.5,
      ),
      (
        'Desktop 1280, ID, gelap, 1.5x',
        const Size(1280, 720),
        TargetPlatform.linux,
        Language.id,
        Brightness.dark,
        1.5,
      ),
    ]) {
      testWidgets('daftar dan formulir muat di $label', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);

        final vault = await makeVault(
          tester,
          snippets: [
            Snippet(
              id: '1',
              name: 'Perintah dengan nama yang sangat panjang sekali di layar',
              command: 'journalctl -u nginx --since "1 hour ago" --no-pager | tail -n 100',
            ),
            Snippet(
              id: '2',
              name: 'Perintah ketik saja',
              command: 'grep -rn ',
              run: false,
            ),
          ],
        );
        final session = _FakeSession(initialStatus: SessionStatus.connecting);

        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => SnippetPanel.show(
                    context,
                    vault: vault,
                    session: session,
                  ),
                  child: const Text('Buka'),
                ),
              ),
            ),
            language: lang,
            brightness: brightness,
          ),
        );

        await tester.tap(find.text('Buka'));
        await tester.pumpAndSettle();
        expect(find.byType(SnippetPanel), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Buka formulir perintah baru dan pastikan muat tanpa luapan.
        final newLabel = lang == Language.id ? 'Perintah baru' : 'New command';
        await tester.tap(find.text(newLabel));
        await tester.pumpAndSettle();
        expect(find.byType(SnippetDialog), findsOneWidget);
        expect(tester.takeException(), isNull);

        session.close();
        await finish(tester);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });
}
