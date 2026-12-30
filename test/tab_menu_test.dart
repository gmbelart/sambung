import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/hosts_page.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/vault.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung_tab_menu');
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

  Future<void> openApp(
    WidgetTester tester, {
    List<Host> hosts = const [],
    Language language = Language.en,
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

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

    if (tabClose(tr.localTerminal, tr).evaluate().isNotEmpty) {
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
    }
    await tester.pumpWidget(const SizedBox());
    // Lebih lama dari batas waktu koneksi 15 detik.
    await tester.pump(const Duration(seconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    debugDefaultTargetPlatformOverride = null;
  }

  Future<void> openThreeTabs(WidgetTester tester, Strings tr) async {
    for (final name in ['A', 'B', 'C']) {
      if (find.byType(HostsPage).hitTestable().evaluate().isEmpty) {
        await tester.tap(find.text(tr.hosts).first);
        await tester.pump();
      }
      await tester.tap(find.text(name).hitTestable().last);
      await tester.pump();
    }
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

  InkWell rowInkWell(WidgetTester tester, String label) =>
      tester.widget<InkWell>(
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      );

  bool isTabSelected(WidgetTester tester, String name, Strings tr) {
    final sem = find.ancestor(
      of: tabClose(name, tr),
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.selected != null,
      ),
    );
    return tester.widget<Semantics>(sem.first).properties.selected == true;
  }

  testWidgets(
    'klik kanan tab tengah menampilkan semua opsi dalam keadaan aktif',
    (tester) async {
      final tr = Language.en.strings;
      await openApp(
        tester,
        hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
      );
      await openThreeTabs(tester, tr);

      await rightClickTab(tester, 'B', tr);

      for (final label in [
        tr.duplicateTab,
        tr.editHost,
        tr.close,
        tr.closeOthers,
        tr.closeToRight,
        tr.closeToLeft,
        tr.closeAll,
      ]) {
        expect(find.text(label), findsOneWidget);
        expect(rowInkWell(tester, label).onTap, isNotNull, reason: label);
      }

      await finish(tester, tr);
    },
  );

  testWidgets('duplikat tab menambah tab baru dengan nomor urut', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
    );
    await openThreeTabs(tester, tr);

    await rightClickTab(tester, 'B', tr);
    await tester.tap(find.text(tr.duplicateTab));
    await tester.pump();

    expect(tabClose('B (1)', tr), findsOneWidget);
    expect(tabClose('B (2)', tr), findsOneWidget);
    expect(isTabSelected(tester, 'B (2)', tr), isTrue);

    await finish(tester, tr);
  });

  testWidgets('tutup di sebelah kanan hanya menutup tab di kanan target', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
    );
    await openThreeTabs(tester, tr);

    await rightClickTab(tester, 'B', tr);
    await tester.tap(find.text(tr.closeToRight));
    await tester.pump();

    expect(tabClose('A', tr), findsOneWidget);
    expect(tabClose('B', tr), findsOneWidget);
    expect(tabClose('C', tr), findsNothing);
    expect(isTabSelected(tester, 'B', tr), isTrue);

    await finish(tester, tr);
  });

  testWidgets('tutup di sebelah kiri hanya menutup tab di kiri target', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
    );
    await openThreeTabs(tester, tr);

    await rightClickTab(tester, 'B', tr);
    await tester.tap(find.text(tr.closeToLeft));
    await tester.pump();

    expect(tabClose('A', tr), findsNothing);
    expect(tabClose('B', tr), findsOneWidget);
    expect(tabClose('C', tr), findsOneWidget);

    await finish(tester, tr);
  });

  testWidgets('tutup lainnya menyisakan tab target dan menjadikannya aktif', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
    );
    await openThreeTabs(tester, tr);
    // Saat ini tab C yang aktif.
    expect(isTabSelected(tester, 'C', tr), isTrue);

    await rightClickTab(tester, 'B', tr);
    await tester.tap(find.text(tr.closeOthers));
    await tester.pump();

    expect(tabClose('A', tr), findsNothing);
    expect(tabClose('B', tr), findsOneWidget);
    expect(tabClose('C', tr), findsNothing);
    expect(isTabSelected(tester, 'B', tr), isTrue);

    await finish(tester, tr);
  });

  testWidgets('tutup semua menutup semua tab dan kembali ke daftar host', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
    );
    await openThreeTabs(tester, tr);
    expect(find.byType(HostsPage).hitTestable(), findsNothing);

    await rightClickTab(tester, 'B', tr);
    await tester.tap(find.text(tr.closeAll));
    await tester.pump();

    expect(tabClose('A', tr), findsNothing);
    expect(tabClose('B', tr), findsNothing);
    expect(tabClose('C', tr), findsNothing);
    expect(find.byType(HostsPage).hitTestable(), findsOneWidget);

    await finish(tester, tr);
  });

  testWidgets('pilihan tutup kiri, kanan, dan lainnya nonaktif sesuai posisi', (
    tester,
  ) async {
    final tr = Language.en.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
    );
    await openThreeTabs(tester, tr);

    // Tab pertama: Tutup di sebelah kiri nonaktif.
    await rightClickTab(tester, 'A', tr);
    expect(rowInkWell(tester, tr.closeToLeft).onTap, isNull);
    expect(rowInkWell(tester, tr.closeToRight).onTap, isNotNull);
    expect(rowInkWell(tester, tr.closeOthers).onTap, isNotNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    // Tab terakhir: Tutup di sebelah kanan nonaktif.
    await rightClickTab(tester, 'C', tr);
    expect(rowInkWell(tester, tr.closeToRight).onTap, isNull);
    expect(rowInkWell(tester, tr.closeToLeft).onTap, isNotNull);
    expect(rowInkWell(tester, tr.closeOthers).onTap, isNotNull);

    // Sisakan 1 tab: Tutup lainnya, kiri, dan kanan nonaktif.
    await tester.tap(find.text(tr.closeOthers));
    await tester.pump();
    await rightClickTab(tester, 'C', tr);
    expect(rowInkWell(tester, tr.closeOthers).onTap, isNull);
    expect(rowInkWell(tester, tr.closeToLeft).onTap, isNull);
    expect(rowInkWell(tester, tr.closeToRight).onTap, isNull);
    expect(rowInkWell(tester, tr.duplicateTab).onTap, isNotNull);
    expect(rowInkWell(tester, tr.close).onTap, isNotNull);
    expect(rowInkWell(tester, tr.closeAll).onTap, isNotNull);

    await finish(tester, tr);
  });

  testWidgets('menu klik kanan tab mengikuti bahasa Indonesia', (tester) async {
    final tr = Language.id.strings;
    await openApp(
      tester,
      hosts: [makeHost('a', 'A'), makeHost('b', 'B'), makeHost('c', 'C')],
      language: Language.id,
    );
    await openThreeTabs(tester, tr);

    await rightClickTab(tester, 'B', tr);

    for (final label in [
      'Duplikat tab',
      'Tutup lainnya',
      'Tutup di sebelah kanan',
      'Tutup di sebelah kiri',
      'Tutup semua',
    ]) {
      expect(find.text(label), findsOneWidget);
      expect(rowInkWell(tester, label).onTap, isNotNull, reason: label);
    }

    await finish(tester, tr);
  });
}
