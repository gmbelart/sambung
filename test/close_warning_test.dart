import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/hosts_page.dart';
import 'package:sambung/local_session.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung_close_warning');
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

  Host makeHost(String id, String label) => Host(
    id: id,
    label: label,
    // Port 1 di komputer sendiri: koneksi langsung ditolak.
    address: '127.0.0.1',
    port: 1,
    username: 'root',
    password: 'x',
  );

  Finder tabClose(String name, Strings tr) =>
      find.byTooltip(tr.closeNamed(name));

  Finder dialogButton(String label) => find.text(label).hitTestable().last;

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(done(), isTrue);
  }

  Future<void> openApp(
    WidgetTester tester, {
    List<Host> hosts = const [],
    Language language = Language.en,
    bool keepLocal = false,
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.reset();
      debugDefaultTargetPlatformOverride = null;
    });

    final vFile = File('${dir.path}/v.json');
    await tester.runAsync(() async {
      final v = await Vault.create(vFile, 'p', kdf: _fast);
      for (final h in hosts) {
        await v.put(h);
      }
    });
    // Tes tidak boleh menyentuh keyring komputer.
    final prefs = Prefs(File('${dir.path}/tampilan.json'))
      ..quickUnlock = false
      ..language = language;

    await tester.pumpWidget(SambungApp(vFile, prefs));
    await tester.pump();

    final tr = language.strings;
    await tester.tap(find.text(tr.hosts));
    await tester.pump();

    await tester.enterText(find.byType(EditableText).first, 'p');
    await tester.tap(find.text(tr.unlock));
    await tester.pump();
    await until(tester, () => find.byType(HostsPage).evaluate().isNotEmpty);

    if (!keepLocal && tabClose(tr.localTerminal, tr).evaluate().isNotEmpty) {
      await tester.tap(tabClose(tr.localTerminal, tr));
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
      if (find.text(tr.lock).evaluate().isNotEmpty) {
        await tester.tap(find.text(tr.lock));
        await tester.pump();
      }
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }

  Future<SshSession> openSshAndWaitFailed(
    WidgetTester tester,
    String name,
    Strings tr,
  ) async {
    if (find.byType(HostsPage).hitTestable().evaluate().isEmpty) {
      await tester.tap(find.text(tr.hosts).first);
      await tester.pump();
    }
    await tester.tap(find.text(name).hitTestable().last);
    await tester.pump();

    final panes = tester
        .widgetList<TerminalPane>(
          find.byType(TerminalPane, skipOffstage: false),
        )
        .toList();
    final ssh = panes.last.session as SshSession;
    await until(tester, () => ssh.status == SessionStatus.failed);
    return ssh;
  }

  Future<void> sendCloseShortcut(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  Future<void> rightClickTab(
    WidgetTester tester,
    String name,
    Strings tr,
  ) async {
    final tabRow = find.ancestor(
      of: tabClose(name, tr),
      matching: find.byType(Row),
    );
    final label = find.descendant(of: tabRow.first, matching: find.text(name));
    final gesture = await tester.startGesture(
      tester.getCenter(label),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  testWidgets('tab LocalSession idle ditutup langsung tanpa dialog', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(tester, keepLocal: true);

    final local =
        tester
                .widget<TerminalPane>(
                  find.byType(TerminalPane, skipOffstage: false),
                )
                .session
            as LocalSession;
    await until(tester, () => local.status == SessionStatus.connected);
    expect(local.isBusy, isFalse);

    await tester.tap(tabClose(tr.localTerminal, tr));
    await tester.pump();

    expect(find.text(tr.closeRunningTitle), findsNothing);
    expect(tabClose(tr.localTerminal, tr), findsNothing);

    await finish(tester, tr);
  }, skip: Platform.isWindows);

  testWidgets(
    'tab LocalSession dengan proses foreground aktif memunculkan konfirmasi tutup',
    (tester) async {
      final tr = Language.en.strings;
      await openApp(tester, keepLocal: true);

      final local =
          tester
                  .widget<TerminalPane>(
                    find.byType(TerminalPane, skipOffstage: false),
                  )
                  .session
              as LocalSession;
      await until(tester, () => local.status == SessionStatus.connected);

      local.type('sleep 30\r');
      await until(tester, () => local.isBusy);

      // Klik tombol silang: dialog muncul, Batal menjaga tab tetap terbuka.
      await tester.tap(tabClose(tr.localTerminal, tr));
      await tester.pumpAndSettle();
      expect(find.text(tr.closeRunningTitle), findsOneWidget);
      expect(
        find.text(tr.closeSessionWarning(tr.localTerminal)),
        findsOneWidget,
      );

      await tester.tap(dialogButton(tr.cancel));
      await tester.pumpAndSettle();
      expect(find.text(tr.closeRunningTitle), findsNothing);
      expect(tabClose(tr.localTerminal, tr), findsOneWidget);

      // Ulangi dan klik Tutup: tab ditutup.
      await tester.tap(tabClose(tr.localTerminal, tr));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton(tr.close));
      await tester.pumpAndSettle();
      expect(tabClose(tr.localTerminal, tr), findsNothing);

      await finish(tester, tr);
    },
    skip: Platform.isWindows,
  );

  testWidgets(
    'sesi SSH tersambung memunculkan konfirmasi sedangkan failed dan ended langsung tutup',
    (tester) async {
      final tr = Language.en.strings;
      await openApp(tester, hosts: [makeHost('a', 'Alpha')]);

      // Sesi failed langsung tutup tanpa dialog.
      await openSshAndWaitFailed(tester, 'Alpha', tr);
      await tester.tap(tabClose('Alpha', tr));
      await tester.pump();
      expect(find.text(tr.closeRunningTitle), findsNothing);
      expect(tabClose('Alpha', tr), findsNothing);

      // Sesi ended langsung tutup tanpa dialog.
      final endedSsh = await openSshAndWaitFailed(tester, 'Alpha', tr);
      endedSsh.status = SessionStatus.ended;
      await tester.tap(tabClose('Alpha', tr));
      await tester.pump();
      expect(find.text(tr.closeRunningTitle), findsNothing);
      expect(tabClose('Alpha', tr), findsNothing);

      // Sesi connected memunculkan dialog lewat tombol silang.
      final connectedSsh = await openSshAndWaitFailed(tester, 'Alpha', tr);
      connectedSsh.status = SessionStatus.connected;
      await tester.tap(tabClose('Alpha', tr));
      await tester.pumpAndSettle();
      expect(find.text(tr.closeRunningTitle), findsOneWidget);
      expect(find.text(tr.closeSessionWarning('Alpha')), findsOneWidget);
      await tester.tap(dialogButton(tr.cancel));
      await tester.pumpAndSettle();
      expect(tabClose('Alpha', tr), findsOneWidget);

      // Tutup lewat Ctrl+Shift+W juga memunculkan dialog lalu menutup saat dikonfirmasi.
      await sendCloseShortcut(tester);
      await tester.pumpAndSettle();
      expect(find.text(tr.closeRunningTitle), findsOneWidget);
      await tester.tap(dialogButton(tr.close));
      await tester.pumpAndSettle();
      expect(tabClose('Alpha', tr), findsNothing);

      // Tutup lewat Close all juga memunculkan dialog untuk 1 sesi SSH tersambung.
      final sshAll = await openSshAndWaitFailed(tester, 'Alpha', tr);
      sshAll.status = SessionStatus.connected;
      await rightClickTab(tester, 'Alpha', tr);
      await tester.tap(find.text(tr.closeAll));
      await tester.pumpAndSettle();
      expect(find.text(tr.closeRunningTitle), findsOneWidget);
      await tester.tap(dialogButton(tr.close));
      await tester.pumpAndSettle();
      expect(tabClose('Alpha', tr), findsNothing);

      await finish(tester, tr);
    },
  );

  testWidgets(
    'Close all dengan 2 sesi sibuk menampilkan satu dialog pesan jamak',
    (tester) async {
      final tr = Language.en.strings;
      await openApp(
        tester,
        hosts: [makeHost('a', 'Alpha'), makeHost('b', 'Beta')],
      );

      final s1 = await openSshAndWaitFailed(tester, 'Alpha', tr);
      final s2 = await openSshAndWaitFailed(tester, 'Beta', tr);
      s1.status = SessionStatus.connected;
      s2.status = SessionStatus.connected;

      await rightClickTab(tester, 'Alpha', tr);
      await tester.tap(find.text(tr.closeAll));
      await tester.pumpAndSettle();

      expect(find.text(tr.closeRunningTitle), findsOneWidget);
      expect(
        find.text('2 sessions still have running programs or connections.'),
        findsOneWidget,
      );

      // Batal menjaga semua tab tetap terbuka.
      await tester.tap(dialogButton(tr.cancel));
      await tester.pumpAndSettle();
      expect(tabClose('Alpha', tr), findsOneWidget);
      expect(tabClose('Beta', tr), findsOneWidget);

      // Tutup semua menutup semua tab sekaligus.
      await rightClickTab(tester, 'Alpha', tr);
      await tester.tap(find.text(tr.closeAll));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton(tr.close));
      await tester.pumpAndSettle();
      expect(tabClose('Alpha', tr), findsNothing);
      expect(tabClose('Beta', tr), findsNothing);

      await finish(tester, tr);
    },
  );

  testWidgets(
    'permintaan tutup jendela memeriksa sesi sibuk dan mencegah dialog ganda',
    (tester) async {
      final tr = Language.en.strings;
      await openApp(tester, hosts: [makeHost('a', 'Alpha')]);

      // Tanpa sesi sibuk -> langsung exit tanpa dialog.
      final idleExit = await ServicesBinding.instance.handleRequestAppExit();
      expect(idleExit, AppExitResponse.exit);
      expect(find.text(tr.closeWindowTitle), findsNothing);

      // Dengan sesi sibuk -> muncul dialog tutup jendela.
      final ssh = await openSshAndWaitFailed(tester, 'Alpha', tr);
      ssh.status = SessionStatus.connected;

      final firstRequest = ServicesBinding.instance.handleRequestAppExit();
      await tester.pumpAndSettle();
      expect(find.text(tr.closeWindowTitle), findsOneWidget);
      expect(find.text(tr.closeSessionsWarning(1)), findsOneWidget);

      // Permintaan kedua saat dialog masih terbuka langsung ditolak tanpa menumpuk dialog.
      final secondRequest = await ServicesBinding.instance
          .handleRequestAppExit();
      expect(secondRequest, AppExitResponse.cancel);
      await tester.pump();
      expect(find.text(tr.closeWindowTitle), findsOneWidget);

      // Batal menghasilkan AppExitResponse.cancel.
      await tester.tap(dialogButton(tr.cancel));
      await tester.pumpAndSettle();
      expect(await firstRequest, AppExitResponse.cancel);

      // Ulangi lalu klik Tutup menghasilkan AppExitResponse.exit.
      final confirmRequest = ServicesBinding.instance.handleRequestAppExit();
      await tester.pumpAndSettle();
      expect(find.text(tr.closeWindowTitle), findsOneWidget);
      await tester.tap(dialogButton(tr.close));
      await tester.pumpAndSettle();
      expect(await confirmRequest, AppExitResponse.exit);

      await finish(tester, tr);
    },
  );

  testWidgets('teks peringatan tutup mengikuti bahasa Indonesia', (
    tester,
  ) async {
    final tr = Language.id.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'Alpha')],
      language: Language.id,
    );

    final ssh = await openSshAndWaitFailed(tester, 'Alpha', tr);
    ssh.status = SessionStatus.connected;

    // Uji dialog tutup sesi dalam bahasa Indonesia.
    await tester.tap(tabClose('Alpha', tr));
    await tester.pumpAndSettle();
    expect(find.text('Tutup sesi yang masih berjalan?'), findsOneWidget);
    expect(
      find.text('Program atau koneksi masih berjalan di Alpha.'),
      findsOneWidget,
    );
    await tester.tap(dialogButton('Batal'));
    await tester.pumpAndSettle();

    // Uji dialog tutup jendela dalam bahasa Indonesia.
    final exitFuture = ServicesBinding.instance.handleRequestAppExit();
    await tester.pumpAndSettle();
    expect(find.text('Tutup Sambung?'), findsOneWidget);
    expect(
      find.text('1 sesi masih memiliki program atau koneksi yang berjalan.'),
      findsOneWidget,
    );
    await tester.tap(dialogButton('Batal'));
    await tester.pumpAndSettle();
    expect(await exitFuture, AppExitResponse.cancel);

    await finish(tester, tr);
  });

  testWidgets('tutup panel split dan menu HP memunculkan konfirmasi tutup', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(tester, hosts: [makeHost('a', 'Alpha')]);
    final s1 = await openSshAndWaitFailed(tester, 'Alpha', tr);
    s1.status = SessionStatus.connected;

    // Belah ke kanan dengan Ctrl+Shift+D, pilih Alpha di pemilih, lalu ubah panel kedua menjadi sibuk.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tap(find.text('Alpha').last);
    await tester.pump();
    final panes = tester
        .widgetList<TerminalPane>(
          find.byType(TerminalPane, skipOffstage: false),
        )
        .toList();
    expect(panes, hasLength(2));
    final s2 = panes[1].session as SshSession;
    await until(tester, () => s2.status == SessionStatus.failed);
    s2.status = SessionStatus.connected;

    // Klik tombol tutup panel pada _PaneHeader terakhir (panel kedua).
    await tester.tap(find.byTooltip(tr.closePane).last);
    await tester.pumpAndSettle();
    expect(find.text(tr.closeRunningTitle), findsOneWidget);
    await tester.tap(dialogButton(tr.close));
    await tester.pumpAndSettle();
    expect(find.byType(TerminalPane), findsOneWidget);

    // Uji di lebar HP: buka _switcher, tutup sesi sibuk -> Batal lalu Tutup.
    tester.view.physicalSize = const Size(360, 640);
    await tester.pump();
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(find.byTooltip(tr.closeNamed('Alpha')), findsOneWidget);

    await tester.tap(find.byTooltip(tr.closeNamed('Alpha')));
    await tester.pumpAndSettle();
    expect(find.text(tr.closeRunningTitle), findsOneWidget);
    await tester.tap(dialogButton(tr.cancel));
    await tester.pumpAndSettle();
    // Sheet switcher dan sesi tetap terbuka.
    expect(find.byTooltip(tr.closeNamed('Alpha')), findsOneWidget);

    await tester.tap(find.byTooltip(tr.closeNamed('Alpha')));
    await tester.pumpAndSettle();
    await tester.tap(dialogButton(tr.close));
    await tester.pumpAndSettle();
    expect(find.byType(TerminalPane), findsNothing);
    expect(find.byType(HostsPage), findsOneWidget);

    await finish(tester, tr);
  });
}
