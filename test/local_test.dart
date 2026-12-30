import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/local_session.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/strings_en.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

void main() {
  test('shell bawaan tiap sistem', () {
    expect(defaultShell({'SHELL': '/bin/fish'}, os: 'linux').path, '/bin/fish');
    expect(defaultShell({}, os: 'linux').path, '/bin/bash');
    final mac = defaultShell({}, os: 'macos');
    expect((mac.path, mac.arguments.single), ('/bin/zsh', '-l'));
    expect(
      defaultShell({
        'ComSpec': r'D:\cmd.exe',
        'SystemRoot': 'Z:',
      }, os: 'windows').path,
      r'D:\cmd.exe',
    );
  });

  test('lingkungan shell tidak membawa penanda terminal lain', () {
    final env = shellEnvironment({
      'PATH': '/bin',
      'VTE_VERSION': '7600',
      'TERM': 'dumb',
    }, macOS: true);
    expect(env['PATH'], '/bin');
    expect(env['TERM'], 'xterm-256color');
    expect(env.containsKey('VTE_VERSION'), isFalse);
    expect(env['LC_CTYPE'], 'UTF-8');
  });

  group('shell sungguhan', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sambung'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> until(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
    }

    testWidgets('terbuka tanpa brankas dan bertahan saat dikunci', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final file = File('${dir.path}/v.json');
      await tester.runAsync(
        () => Vault.create(
          file,
          'rahasia',
          kdf: const KdfParams(memory: 64, iterations: 1),
        ),
      );
      await tester.pumpWidget(
        SambungApp(
          file,
          // Tes tidak boleh menyentuh keyring komputer.
          Prefs(File('${dir.path}/tampilan.json'))..quickUnlock = false,
        ),
      );
      LocalSession local() =>
          tester
                  .widget<TerminalPane>(
                    find.byType(TerminalPane, skipOffstage: false),
                  )
                  .session
              as LocalSession;
      await until(tester, () => local().status == SessionStatus.connected);
      final first = local();
      expect(first.focus.hasFocus, isTrue);
      first.type('echo ha\$((40+2))lo\r');
      await until(tester, () => '${first.terminal.buffer}'.contains('ha42lo'));

      // Pengaturan juga bisa dibuka saat brankas terkunci.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Buka brankas dari tab Host.
      await tester.tap(find.text('Hosts'));
      await tester.pump();
      await tester.pump();
      tester.testTextInput.enterText('rahasia');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await until(
        tester,
        () => find.text('No hosts yet').evaluate().isNotEmpty,
      );
      expect(local(), first);

      await tester.tap(
        find.byTooltip('Lock vault (disconnects all SSH sessions)'),
      );
      await until(
        tester,
        () => find.text('Unlock Sambung').evaluate().isNotEmpty,
      );
      expect(local(), first);
      expect(first.status, SessionStatus.connected);

      // Mengetik exit menutup tab.
      first.type('exit\r');
      await until(
        tester,
        () => find.byType(TerminalPane, skipOffstage: false).evaluate().isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    }, skip: Platform.isWindows);

    testWidgets('shell yang tidak ada menampilkan pesan', (tester) async {
      final s = LocalSession(
        onExit: (_) {},
        shell: (path: '/tidak/ada', arguments: []),
      );
      await tester.pump();
      await until(tester, () => s.status == SessionStatus.failed);
      expect(s.message!(const StringsEn()), contains('/tidak/ada'));
      s.close();
      await tester.pump();
    });
  });
}
