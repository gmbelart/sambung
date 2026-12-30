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
import 'package:sambung/split_pane.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

class _FakeSession extends Session {
  _FakeSession(this.name) {
    status = SessionStatus.connected;
  }

  final String name;

  @override
  String get id => name;

  @override
  String label(Strings tr) => name;

  @override
  String get subtitle => name;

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
  group('PaneNode & WorkspaceTab', () {
    test('split horizontal dan vertical membentuk pohon biner yang benar', () {
      final a = _FakeSession('a');
      final b = _FakeSession('b');
      final c = _FakeSession('c');
      addTearDown(() {
        a.close();
        b.close();
        c.close();
      });

      final ia = SessionItem(a);
      final ib = SessionItem(b);
      final ic = SessionItem(c);

      final tab = WorkspaceTab.item(ia);
      expect(tab.isSplit, isFalse);
      expect(tab.count, 1);

      tab.split(ia, Axis.horizontal, ib);
      expect(tab.isSplit, isTrue);
      expect(tab.count, 2);
      expect(tab.focused, ib);
      expect(tab.sessions, [a, b]);

      tab.split(ib, Axis.vertical, ic);
      expect(tab.count, 3);
      expect(tab.focused, ic);
      expect(tab.sessions, [a, b, c]);

      final rects = tab.root.layoutRects();
      expect(rects[ia], const Rect.fromLTWH(0, 0, 0.5, 1));
      expect(rects[ib], const Rect.fromLTWH(0.5, 0, 0.5, 0.5));
      expect(rects[ic], const Rect.fromLTWH(0.5, 0.5, 0.5, 0.5));

      // Uji insertFirst: true menempatkan node baru di sisi pertama.
      final p = PickerItem();
      addTearDown(p.dispose);
      tab.split(ia, Axis.horizontal, p, insertFirst: true);
      final afterFirst = tab.root.layoutRects();
      expect(afterFirst[p]!.right, closeTo(afterFirst[ia]!.left, 1e-9));
    });

    test(
      'preset 2, 3, dan 4 panel membentuk struktur dan fokus yang sesuai',
      () {
        final created = <_FakeSession>[];
        final pickers = <PickerItem>[];
        SessionItem nextSession() {
          final s = _FakeSession('s${created.length + 1}');
          created.add(s);
          return SessionItem(s);
        }

        PickerItem nextPicker() {
          final p = PickerItem();
          pickers.add(p);
          return p;
        }

        addTearDown(() {
          for (final s in created) {
            s.close();
          }
          for (final p in pickers) {
            p.dispose();
          }
        });

        final t2h = WorkspaceTab.item(nextSession());
        final p2h = nextPicker();
        expect(t2h.applyPreset(PanePreset.twoHorizontal, () => p2h), isTrue);
        expect(t2h.count, 2);
        expect(t2h.focused, p2h);
        final s2h = t2h.root as PaneSplit;
        expect(s2h.axis, Axis.horizontal);

        final t2v = WorkspaceTab.item(nextSession());
        expect(t2v.applyPreset(PanePreset.twoVertical, nextPicker), isTrue);
        expect(t2v.count, 2);
        expect(t2v.focused, isA<PickerItem>());
        final s2v = t2v.root as PaneSplit;
        expect(s2v.axis, Axis.vertical);

        final t3 = WorkspaceTab.item(nextSession());
        final firstAdded3 = nextPicker();
        var used3 = false;
        expect(
          t3.applyPreset(PanePreset.three, () {
            if (!used3) {
              used3 = true;
              return firstAdded3;
            }
            return nextPicker();
          }),
          isTrue,
        );
        expect(t3.count, 3);
        expect(t3.focused, firstAdded3);
        final r3 = t3.root as PaneSplit;
        expect(r3.axis, Axis.horizontal);
        expect(r3.first, isA<PaneLeaf>());
        expect((r3.second as PaneSplit).axis, Axis.vertical);

        final t4 = WorkspaceTab.item(nextSession());
        expect(t4.applyPreset(PanePreset.fourGrid, nextPicker), isTrue);
        expect(t4.count, 4);
        expect(t4.sessions, hasLength(1));
        expect(t4.items.whereType<PickerItem>(), hasLength(3));
        final r4 = t4.root as PaneSplit;
        expect(r4.axis, Axis.vertical);
        expect((r4.first as PaneSplit).axis, Axis.horizontal);
        expect((r4.second as PaneSplit).axis, Axis.horizontal);
      },
    );

    test(
      'kombinasi rekursif 5+ panel menghitung item dan area dengan tepat',
      () {
        final list = [for (var i = 0; i < 6; i++) _FakeSession('s$i')];
        addTearDown(() {
          for (final s in list) {
            s.close();
          }
        });
        final items = [for (final s in list) SessionItem(s)];

        final tab = WorkspaceTab.item(items[0]);
        tab.split(items[0], Axis.horizontal, items[1]);
        tab.split(items[1], Axis.vertical, items[2]);
        tab.split(items[2], Axis.horizontal, items[3]);
        tab.split(items[0], Axis.vertical, items[4]);
        tab.split(items[4], Axis.horizontal, items[5]);

        expect(tab.count, 6);
        expect(tab.sessions.toSet(), list.toSet());
        final rects = tab.root.layoutRects();
        expect(rects.length, 6);
        final totalArea = rects.values.fold<double>(
          0,
          (sum, r) => sum + r.width * r.height,
        );
        expect(totalArea, closeTo(1.0, 1e-9));
      },
    );

    test('resize membatasi rasio di 0.15..0.85 dan menjaga keutuhan pohon', () {
      final a = _FakeSession('a');
      final b = _FakeSession('b');
      addTearDown(() {
        a.close();
        b.close();
      });
      final ia = SessionItem(a);
      final ib = SessionItem(b);

      final tab = WorkspaceTab.item(ia)..split(ia, Axis.horizontal, ib);
      final split = tab.root as PaneSplit;

      tab.resize(split, 0.02);
      expect((tab.root as PaneSplit).ratio, 0.15);

      tab.resize(split, 0.99);
      expect((tab.root as PaneSplit).ratio, 0.85);

      tab.resize(split, 0.65);
      expect((tab.root as PaneSplit).ratio, 0.65);
    });

    test(
      'remove meruntuhkan split dan memindahkan fokus ke tetangga terdekat',
      () {
        final a = _FakeSession('a');
        final b = _FakeSession('b');
        final c = _FakeSession('c');
        addTearDown(() {
          a.close();
          b.close();
          c.close();
        });
        final ia = SessionItem(a);
        final ib = SessionItem(b);
        final ic = SessionItem(c);

        var idx = 0;
        final extras = [ib, ic];
        final tab = WorkspaceTab.item(ia);
        tab.applyPreset(PanePreset.three, () => extras[idx++]);
        tab.focused = ib;

        // Menghapus b memindahkan fokus ke c (tetangga kanan bawah terdekat).
        expect(tab.remove(ib), isFalse);
        expect(tab.count, 2);
        expect(tab.focused, ic);
        expect(tab.root, isA<PaneSplit>());

        // Menghapus c meruntuhkan split menjadi daun tunggal a.
        expect(tab.remove(ic), isFalse);
        expect(tab.isSplit, isFalse);
        expect(tab.focused, ia);

        // Menghapus panel terakhir mengembalikan true (tab kosong).
        expect(tab.remove(ia), isTrue);
      },
    );

    test('applyPreset menolak mengecilkan jika item > target dan menata ulang jika == target', () {
      final sessions = [for (var i = 0; i < 3; i++) _FakeSession('s$i')];
      addTearDown(() {
        for (final s in sessions) {
          s.close();
        }
      });
      final items = [for (final s in sessions) SessionItem(s)];

      final tab = WorkspaceTab.item(items[0])
        ..split(items[0], Axis.horizontal, items[1])
        ..split(items[1], Axis.horizontal, items[2]);

      var createCount = 0;
      PaneItem create() {
        createCount++;
        return PickerItem();
      }

      // Jumlah item 3 > target 2 -> ditolak tanpa memanggil create.
      expect(tab.applyPreset(PanePreset.twoHorizontal, create), isFalse);
      expect(tab.count, 3);
      expect(createCount, 0);

      // Jumlah item 3 == target 3 -> ditata ulang tanpa memanggil create.
      expect(tab.applyPreset(PanePreset.three, create), isTrue);
      expect(createCount, 0);
      expect(tab.sessions, sessions);
      final root = tab.root as PaneSplit;
      expect(root.axis, Axis.horizontal);
      expect((root.second as PaneSplit).axis, Axis.vertical);
    });

    test(
      'cloneTree menyalin pohon beserta rasio dengan item hasil kloning',
      () {
        final a = _FakeSession('a');
        final b = PickerItem();
        final clones = <_FakeSession>[];
        final clonedPickers = <PickerItem>[];
        addTearDown(() {
          a.close();
          b.dispose();
          for (final s in clones) {
            s.close();
          }
          for (final p in clonedPickers) {
            p.dispose();
          }
        });

        final ia = SessionItem(a);
        final tab = WorkspaceTab.item(ia)..split(ia, Axis.vertical, b);
        tab.resize(tab.root as PaneSplit, 0.35);

        final cloned = tab.cloneTree((item) {
          switch (item) {
            case SessionItem(:final session):
              final copy = _FakeSession('${session.id}_copy');
              clones.add(copy);
              return SessionItem(copy);
            case PickerItem():
              final p = PickerItem();
              clonedPickers.add(p);
              return p;
          }
        });
        final split = cloned as PaneSplit;
        expect(split.axis, Axis.vertical);
        expect(split.ratio, 0.35);
        expect(cloned.sessions.map((s) => s.id), ['a_copy']);
        expect(cloned.items.last, isA<PickerItem>());
      },
    );

    test(
      'replaceWithNode dan splitWithNode menggabung subtree dengan tepat',
      () {
        final a = _FakeSession('a');
        final b = _FakeSession('b');
        final c = _FakeSession('c');
        addTearDown(() {
          a.close();
          b.close();
          c.close();
        });

        final ia = SessionItem(a);
        final ib = SessionItem(b);
        final ic = SessionItem(c);
        final picker = PickerItem();

        final tab = WorkspaceTab.item(ia)..split(ia, Axis.horizontal, picker);
        final sub = PaneSplit(
          axis: Axis.vertical,
          first: PaneLeaf(ib),
          second: PaneLeaf(ic),
        );
        tab.replaceWithNode(picker, sub, nextFocus: ic);
        expect(tab.count, 3);
        expect(tab.focused, ic);
        expect(tab.sessions, [a, b, c]);

        final p2 = PickerItem();
        addTearDown(p2.dispose);
        tab.splitWithNode(ia, Axis.vertical, PaneLeaf(p2), insertFirst: true);
        expect(tab.count, 4);
        expect(tab.focused, p2);
      },
    );

    test(
      'neighbor menavigasi fokus ke empat arah pada grid 2x2 dan tab campuran',
      () {
        final s = [for (var i = 0; i < 4; i++) _FakeSession('s$i')];
        addTearDown(() {
          for (final item in s) {
            item.close();
          }
        });
        final items = [for (final item in s) SessionItem(item)];

        var idx = 1;
        final tab = WorkspaceTab.item(items[0])
          ..applyPreset(PanePreset.fourGrid, () => items[idx++]);
        // items[0]=TL, items[1]=TR, items[2]=BL, items[3]=BR
        tab.focused = items[0];
        expect(tab.neighbor(MoveDirection.right), items[1]);
        expect(tab.neighbor(MoveDirection.down), items[2]);
        expect(tab.neighbor(MoveDirection.left), isNull);
        expect(tab.neighbor(MoveDirection.up), isNull);

        tab.focused = items[3];
        expect(tab.neighbor(MoveDirection.left), items[2]);
        expect(tab.neighbor(MoveDirection.up), items[1]);
        expect(tab.neighbor(MoveDirection.right), isNull);
        expect(tab.neighbor(MoveDirection.down), isNull);

        // Uji tab campuran (penghapusan panel SSH menyisakan lokal).
        final local = _FakeSession('lokal');
        final ssh = _FakeSession('ssh');
        addTearDown(() {
          local.close();
          ssh.close();
        });
        final il = SessionItem(local);
        final issh = SessionItem(ssh);
        final mixed = WorkspaceTab.item(il)..split(il, Axis.horizontal, issh);
        expect(mixed.removeSession(ssh), isFalse);
        expect(mixed.isSplit, isFalse);
        expect(mixed.focused, il);
      },
    );
  });

  group('HomePage multi-panel', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sambung_split');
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

    Host makeHost(String id, String label, {String address = '127.0.0.1'}) =>
        Host(
          id: id,
          label: label,
          address: address,
          port: 1,
          username: 'root',
          password: 'x',
        );

    Future<void> openHome(
      WidgetTester tester, {
      Size size = const Size(1280, 720),
      bool light = false,
      Language language = Language.en,
      List<Host> hosts = const [],
      bool keepLocal = false,
      TargetPlatform? platform,
    }) async {
      debugDefaultTargetPlatformOverride =
          platform ??
          (size.width < 720 ? TargetPlatform.android : TargetPlatform.linux);
      tester.view.physicalSize = size;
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
      final prefsFile = File('${dir.path}/tampilan.json')
        ..writeAsStringSync('{"themeMode":"${light ? 'light' : 'dark'}"}');
      final prefs = Prefs(prefsFile)
        ..quickUnlock = false
        ..language = language;

      await tester.pumpWidget(SambungApp(vFile, prefs));
      await tester.pump();

      final tr = language.strings;
      if (size.width >= 720) {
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

      if (!keepLocal &&
          find
              .byTooltip(tr.closeNamed(tr.localTerminal))
              .evaluate()
              .isNotEmpty) {
        await tester.tap(find.byTooltip(tr.closeNamed(tr.localTerminal)));
        await tester.pump();
      }
    }

    Future<void> finish(WidgetTester tester, Strings tr) async {
      dismissFastContextMenu();
      await tester.pump();
      if (find.byTooltip(tr.lockVaultHint).evaluate().isEmpty &&
          find.byTooltip(tr.hostList).evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip(tr.hostList));
        await tester.pump();
      }
      final lock = find.byTooltip(tr.lockVaultHint);
      if (lock.evaluate().isNotEmpty) {
        await tester.tap(lock);
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }

    Future<void> openLayoutPreset(
      WidgetTester tester,
      Strings tr,
      String presetLabel,
    ) async {
      await tester.tap(find.byTooltip(tr.splitLayout));
      await tester.pump();
      await tester.tap(find.text(presetLabel));
      await tester.pump();
    }

    Future<void> sendShortcut(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = true,
    }) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    Future<void> dragTabToPoint(
      WidgetTester tester,
      String tabTitle,
      Offset target,
    ) async {
      final start = tester.getCenter(find.text(tabTitle).first);
      final gesture = await tester.startGesture(start);
      await tester.pump();
      await gesture.moveTo(start + const Offset(0, 24));
      await tester.pump();
      await gesture.moveTo(target);
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    testWidgets(
      'tombol susunan panel membelah ke 2 kanan-kiri, 2 atas-bawah, 3 panel, dan 4 panel 2x2 dengan pemilih inline',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(tester, hosts: [makeHost('a', 'Alpha')]);
        await tester.tap(find.text('Alpha'));
        await tester.pump();
        expect(find.byType(TerminalPane), findsOneWidget);

        // 2 kanan-kiri: Alpha di kiri, pemilih sesi di kanan.
        await openLayoutPreset(tester, tr, tr.layoutTwoSideBySide);
        expect(find.byType(TerminalPane), findsOneWidget);
        expect(find.text(tr.chooseSession), findsOneWidget);
        final r0 = tester.getRect(find.byType(TerminalPane));
        final r1 = tester.getRect(find.text(tr.chooseSession));
        expect(r0.right, lessThan(r1.left));

        // 2 atas-bawah: Alpha di atas, pemilih sesi di bawah.
        await openLayoutPreset(tester, tr, tr.layoutTwoTopBottom);
        expect(find.byType(TerminalPane), findsOneWidget);
        expect(find.text(tr.chooseSession), findsOneWidget);
        final v0 = tester.getRect(find.byType(TerminalPane));
        final v1 = tester.getRect(find.text(tr.chooseSession));
        expect(v0.bottom, lessThan(v1.top));

        // 3 panel (kiri penuh Alpha, kanan atas & kanan bawah pemilih).
        await openLayoutPreset(tester, tr, tr.layoutThreePanels);
        expect(find.byType(TerminalPane), findsOneWidget);
        expect(find.text(tr.chooseSession), findsNWidgets(2));
        final p0 = tester.getRect(find.byType(TerminalPane));
        final p1 = tester.getRect(find.text(tr.chooseSession).at(0));
        final p2 = tester.getRect(find.text(tr.chooseSession).at(1));
        expect(p0.right, lessThan(p1.left));
        expect(p1.bottom, lessThan(p2.top));

        // 4 panel 2x2 (1 TerminalPane + 3 pemilih).
        await openLayoutPreset(tester, tr, tr.layoutFourGrid);
        expect(find.byType(TerminalPane), findsOneWidget);
        expect(find.text(tr.chooseSession), findsNWidgets(3));
        final g0 = tester.getRect(find.byType(TerminalPane));
        final g1 = tester.getRect(find.text(tr.chooseSession).at(0));
        final g2 = tester.getRect(find.text(tr.chooseSession).at(1));
        final g3 = tester.getRect(find.text(tr.chooseSession).at(2));
        expect(g0.right, lessThan(g1.left));
        expect(g0.bottom, lessThan(g2.top));
        expect(g1.bottom, lessThan(g3.top));
        expect(g2.right, lessThan(g3.left));

        // Preset yang lebih kecil dari 4 panel dinonaktifkan.
        await tester.tap(find.byTooltip(tr.splitLayout));
        await tester.pump();
        final twoRow = tester.widget<InkWell>(
          find.ancestor(
            of: find.text(tr.layoutTwoSideBySide),
            matching: find.byType(InkWell),
          ),
        );
        expect(twoRow.onTap, isNull);
        dismissFastContextMenu();
        await tester.pump();

        await finish(tester, tr);
      },
    );

    testWidgets(
      'multi-host 4 panel (2x2) membuka 4 host berbeda A, B, C, dan D',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [
            makeHost('a', 'HostA', address: '10.0.0.1'),
            makeHost('b', 'HostB', address: '10.0.0.2'),
            makeHost('c', 'HostC', address: '10.0.0.3'),
            makeHost('d', 'HostD', address: '10.0.0.4'),
          ],
        );

        await tester.tap(find.text('HostA'));
        await tester.pump();
        await openLayoutPreset(tester, tr, tr.layoutFourGrid);

        expect(find.byType(TerminalPane), findsOneWidget);
        expect(find.text(tr.chooseSession), findsNWidgets(3));

        // Isi 3 panel pemilih dengan HostB, HostC, dan HostD.
        await tester.tap(find.text('HostB').first);
        await tester.pump();
        await tester.tap(find.text('HostC').first);
        await tester.pump();
        await tester.ensureVisible(find.text('HostD').first);
        await tester.tap(find.text('HostD').first);
        await tester.pump();

        expect(find.text(tr.chooseSession), findsNothing);
        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes, hasLength(4));
        expect(panes.map((p) => p.session.label(tr)), [
          'HostA',
          'HostB',
          'HostC',
          'HostD',
        ]);
        final rA = tester.getRect(find.byType(TerminalPane).at(0));
        final rB = tester.getRect(find.byType(TerminalPane).at(1));
        final rC = tester.getRect(find.byType(TerminalPane).at(2));
        final rD = tester.getRect(find.byType(TerminalPane).at(3));
        expect(rA.right, lessThan(rB.left));
        expect(rA.bottom, lessThan(rC.top));
        expect(rC.right, lessThan(rD.left));
        expect(rB.bottom, lessThan(rD.top));

        await finish(tester, tr);
      },
    );

    testWidgets(
      'pemilih inline bisa membuka terminal lokal dan sambung cepat user@alamat',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(tester, hosts: [makeHost('a', 'Alpha')]);
        await tester.tap(find.text('Alpha'));
        await tester.pump();

        // Belah ke kanan -> pilih Terminal lokal.
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
        expect(find.text(tr.chooseSession), findsOneWidget);
        await tester.tap(find.text(tr.localTerminal).last);
        await tester.pump();

        expect(find.byType(TerminalPane), findsNWidgets(2));
        expect(
          tester
              .widgetList<TerminalPane>(find.byType(TerminalPane))
              .map((p) => p.session.id),
          ['a', 'lokal'],
        );

        // Belah ke bawah -> ketik user@alamat untuk sambung cepat.
        await sendShortcut(tester, LogicalKeyboardKey.keyE);
        await tester.enterText(
          find.byType(EditableText).last,
          'deploy@10.0.0.99',
        );
        await tester.pump();
        expect(find.text(tr.connectTo('10.0.0.99')), findsOneWidget);
        await tester.tap(find.text(tr.connectTo('10.0.0.99')));
        await tester.pump();

        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes, hasLength(3));
        expect(panes.last.session.label(tr), '10.0.0.99');
        expect(panes.last.session.subtitle, 'deploy@10.0.0.99:22');

        await finish(tester, tr);
      },
    );

    testWidgets(
      'memindahkan tab terbuka lewat bagian Open tabs di pemilih mempertahankan koneksi',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [
            makeHost('a', 'Alpha', address: '10.0.0.1'),
            makeHost('b', 'Beta', address: '10.0.0.2'),
          ],
        );

        await tester.tap(find.text('Alpha'));
        await tester.pump();
        await tester.tap(find.text(tr.hosts).first);
        await tester.pump();
        await tester.tap(find.text('Beta'));
        await tester.pump();

        final betaPane = tester.widget<TerminalPane>(find.byType(TerminalPane));
        final betaSession = betaPane.session;
        final betaViewState = betaSession.view.currentState;
        expect(betaViewState, isNotNull);

        // Kembali ke tab Alpha lalu belah ke kanan.
        await tester.tap(find.text('Alpha').first);
        await tester.pump();
        await sendShortcut(tester, LogicalKeyboardKey.keyD);

        // Di pemilih, bagian Open tabs menampilkan Beta -> ketuk untuk memindahkan.
        expect(find.text(tr.openTabs), findsOneWidget);
        await tester.tap(find.text('Beta').at(1));
        await tester.pump();

        // Tab Beta asal hilang (tinggal 1 tab yang kini fokus di Beta dengan 2 panel).
        expect(find.byTooltip(tr.closeNamed('Alpha')), findsNothing);
        expect(find.byTooltip(tr.closeNamed('Beta')), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes, hasLength(2));
        expect(panes[1].session, same(betaSession));
        expect(betaSession.view.currentState, same(betaViewState));

        await finish(tester, tr);
      },
    );

    testWidgets(
      'drag-and-drop tab lain ke 4 sisi panel aktif menggabung tanpa memutus sesi',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [
            makeHost('a', 'Alpha', address: '10.0.0.1'),
            makeHost('b', 'Beta', address: '10.0.0.2'),
            makeHost('c', 'Gamma', address: '10.0.0.3'),
            makeHost('d', 'Delta', address: '10.0.0.4'),
          ],
        );

        for (final name in ['Alpha', 'Beta', 'Gamma', 'Delta']) {
          if (find.text(tr.hosts).evaluate().isNotEmpty &&
              find.byType(HostsPage).hitTestable().evaluate().isEmpty) {
            await tester.tap(find.text(tr.hosts).first);
            await tester.pump();
          }
          await tester.tap(find.text(name));
          await tester.pump();
        }

        // Aktifkan tab Alpha.
        await tester.tap(find.text('Alpha').first);
        await tester.pump();

        // Seret tab Beta ke tepi KANAN panel Alpha.
        final alphaRect = tester.getRect(find.byType(TerminalPane));
        await dragTabToPoint(
          tester,
          'Beta',
          Offset(alphaRect.right - 20, alphaRect.center.dy),
        );
        expect(find.byType(TerminalPane), findsNWidgets(2));
        var rA = tester.getRect(find.byType(TerminalPane).at(0));
        var rB = tester.getRect(find.byType(TerminalPane).at(1));
        expect(rA.right, lessThan(rB.left));

        // Seret tab Gamma ke tepi KIRI panel Alpha.
        rA = tester.getRect(find.byType(TerminalPane).at(0));
        await dragTabToPoint(
          tester,
          'Gamma',
          Offset(rA.left + 16, rA.center.dy),
        );
        expect(find.byType(TerminalPane), findsNWidgets(3));
        final rG = tester.getRect(find.byType(TerminalPane).at(0));
        rA = tester.getRect(find.byType(TerminalPane).at(1));
        expect(rG.right, lessThan(rA.left));

        // Seret tab Delta ke tepi BAWAH panel Beta (paling kanan).
        rB = tester.getRect(find.byType(TerminalPane).at(2));
        await dragTabToPoint(
          tester,
          'Delta',
          Offset(rB.center.dx, rB.bottom - 16),
        );
        expect(find.byType(TerminalPane), findsNWidgets(4));
        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes.map((p) => p.session.label(tr)), [
          'Gamma',
          'Alpha',
          'Beta',
          'Delta',
        ]);
        rB = tester.getRect(find.byType(TerminalPane).at(2));
        final rD = tester.getRect(find.byType(TerminalPane).at(3));
        expect(rB.bottom, lessThan(rD.top));

        // Uji sisi atas (DropSide.top) dan isi penuh pemilih (fillPicker):
        // lepas Delta ke tab baru lalu seret ke sisi atas Beta.
        await tester.tap(find.byTooltip(tr.moveToNewTab).at(3));
        await tester.pump();
        await tester.tap(find.text('3').first);
        await tester.pump();
        rB = tester.getRect(find.byType(TerminalPane).at(2));
        await dragTabToPoint(
          tester,
          'Delta',
          Offset(rB.center.dx, rB.top + 12),
        );
        expect(
          tester
              .widgetList<TerminalPane>(find.byType(TerminalPane))
              .map((p) => p.session.label(tr)),
          ['Gamma', 'Alpha', 'Delta', 'Beta'],
        );

        // Lepas Delta ke tab baru lalu jatuhkan ke panel pemilih kosong (fillPicker).
        await tester.tap(find.byTooltip(tr.moveToNewTab).at(2));
        await tester.pump();
        await tester.tap(find.text('3').first);
        await tester.pump();
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
        final pickerRect = tester.getRect(find.text(tr.chooseSession));
        await dragTabToPoint(tester, 'Delta', pickerRect.center);
        expect(find.text(tr.chooseSession), findsNothing);
        expect(find.byType(TerminalPane), findsNWidgets(4));

        await finish(tester, tr);
      },
    );

    testWidgets(
      'drag-and-drop tab yang sama ke tepi kiri atau kanan membelah dan membuka pemilih di sisi lawannya',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [
            makeHost('a', 'Alpha', address: '10.0.0.1'),
            makeHost('b', 'Beta', address: '10.0.0.2'),
          ],
        );

        await tester.tap(find.text('Alpha'));
        await tester.pump();
        final paneRect = tester.getRect(find.byType(TerminalPane));

        // Seret tab Alpha sendiri ke tepi KIRI -> Alpha di kiri, picker di kanan.
        await dragTabToPoint(
          tester,
          'Alpha',
          Offset(paneRect.left + 20, paneRect.center.dy),
        );
        expect(find.byType(TerminalPane), findsOneWidget);
        expect(find.text(tr.chooseSession), findsOneWidget);
        final leftSessionRect = tester.getRect(find.byType(TerminalPane));
        final rightPickerRect = tester.getRect(find.text(tr.chooseSession));
        expect(leftSessionRect.right, lessThan(rightPickerRect.left));

        // Tutup picker lalu uji seret tab Alpha sendiri ke tepi KANAN -> picker di kiri, Alpha di kanan.
        await tester.tap(find.byTooltip(tr.closePane).last);
        await tester.pump();
        expect(find.text(tr.chooseSession), findsNothing);

        final fullRect = tester.getRect(find.byType(TerminalPane));
        await dragTabToPoint(
          tester,
          'Alpha',
          Offset(fullRect.right - 20, fullRect.center.dy),
        );
        expect(find.byType(TerminalPane), findsOneWidget);
        expect(find.text(tr.chooseSession), findsOneWidget);
        final leftPickerRect = tester.getRect(find.text(tr.chooseSession));
        final rightSessionRect = tester.getRect(find.byType(TerminalPane));
        expect(leftPickerRect.right, lessThan(rightSessionRect.left));

        // Pilih Beta di pemilih kiri.
        await tester.tap(find.text('Beta').first);
        await tester.pump();
        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes.map((p) => p.session.label(tr)), ['Beta', 'Alpha']);

        await finish(tester, tr);
      },
    );

    testWidgets(
      'lepas panel ke tab baru memisahkan panel tanpa memutus sesi dan menutup pemilih tanpa konfirmasi',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [
            makeHost('a', 'Alpha', address: '10.0.0.1'),
            makeHost('b', 'Beta', address: '10.0.0.2'),
          ],
        );

        await tester.tap(find.text('Alpha'));
        await tester.pump();

        // Belah ke kanan -> buka pemilih, pastikan bisa ditutup tanpa dialog konfirmasi.
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
        expect(find.text(tr.chooseSession), findsOneWidget);
        await tester.tap(find.byTooltip(tr.closePane).last);
        await tester.pump();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text(tr.chooseSession), findsNothing);

        // Belah lagi dan isi dengan Beta.
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
        await tester.tap(find.text('Beta').first);
        await tester.pump();
        expect(find.byType(TerminalPane), findsNWidgets(2));

        final betaSession = tester
            .widget<TerminalPane>(find.byType(TerminalPane).at(1))
            .session;
        final betaViewState = betaSession.view.currentState;
        expect(betaViewState, isNotNull);

        // Lepas panel Beta ke tab baru lewat tombol Move to new tab.
        await tester.tap(find.byTooltip(tr.moveToNewTab).at(1));
        await tester.pump();

        // Sekarang ada 2 tab terpisah (Alpha dan Beta) dan sesi Beta tetap utuh.
        expect(find.byTooltip(tr.closeNamed('Alpha')), findsOneWidget);
        expect(find.byTooltip(tr.closeNamed('Beta')), findsOneWidget);
        final activeBeta = tester.widget<TerminalPane>(
          find.byType(TerminalPane),
        );
        expect(activeBeta.session, same(betaSession));
        expect(betaSession.view.currentState, same(betaViewState));

        await finish(tester, tr);
      },
    );

    testWidgets(
      'menu klik kanan terminal dan pintasan keyboard membelah dan memindah fokus',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [
            makeHost('a', 'Alpha', address: '10.0.0.1'),
            makeHost('b', 'Beta', address: '10.0.0.2'),
          ],
        );
        await tester.tap(find.text('Alpha'));
        await tester.pump();

        // Pemicu pintasan keyboard langsung: Ctrl+Shift+D (split right -> buka picker).
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
        expect(find.text(tr.chooseSession), findsOneWidget);
        await tester.tap(find.text('Beta').first);
        await tester.pump();
        expect(find.byType(TerminalPane), findsNWidgets(2));

        // Ctrl+Shift+E (split down) -> jadi 3 panel (panel ke-3 adalah picker terfokus).
        await sendShortcut(tester, LogicalKeyboardKey.keyE);
        expect(find.text(tr.chooseSession), findsOneWidget);

        // Pindah ke kiri dengan Ctrl+Shift+Left -> fokus kembali ke Alpha.
        await sendShortcut(tester, LogicalKeyboardKey.arrowLeft);
        final panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes[0].autofocus, isTrue);

        // Tutup SyncService dari SambungApp sebelum mengganti pohon widget.
        await tester.tap(find.byTooltip(tr.lockVaultHint));
        await tester.pump();

        // Uji menu klik kanan pada panel tersambung langsung di TerminalPane.
        final fake = _FakeSession('KlikKanan');
        addTearDown(fake.close);
        var splitRightCalled = 0;
        var splitDownCalled = 0;
        var closePaneCalled = 0;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              Strings.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: TerminalPane(
                fake,
                prefs: Prefs(File('${dir.path}/t2.json')),
                onAppKey: (_) => KeyEventResult.ignored,
                onEdit: () {},
                onClose: () {},
                onSplitRight: () => splitRightCalled++,
                onSplitDown: () => splitDownCalled++,
                onClosePane: () => closePaneCalled++,
              ),
            ),
          ),
        );
        await tester.pump();

        final g = await tester.startGesture(
          const Offset(200, 200),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        await tester.pump();
        await g.up();
        await tester.pump();

        expect(find.text(tr.splitRight), findsOneWidget);
        expect(find.text(tr.splitDown), findsOneWidget);
        expect(find.text(tr.closePane), findsOneWidget);

        await tester.tap(find.text(tr.splitRight));
        await tester.pump();
        expect(splitRightCalled, 1);

        await finish(tester, tr);
      },
    );

    testWidgets(
      'menarik pembatas mengubah rasio tanpa overflow dan ketuk ganda mereset',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(tester, hosts: [makeHost('a', 'Alpha')]);
        await tester.tap(find.text('Alpha'));
        await tester.pump();
        await openLayoutPreset(tester, tr, tr.layoutTwoSideBySide);

        final leftPane = find.byType(TerminalPane);
        final beforeLeft = tester.getRect(leftPane);
        final dividerCenter = Offset(
          beforeLeft.right + 3,
          beforeLeft.center.dy,
        );

        await tester.dragFrom(dividerCenter, const Offset(200, 0));
        await tester.pump();

        final afterLeft = tester.getRect(leftPane);
        expect(afterLeft.width, greaterThan(beforeLeft.width + 100));
        expect(tester.takeException(), isNull);

        // Ketuk ganda mereset ke 0.5.
        final newDividerCenter = Offset(
          afterLeft.right + 3,
          afterLeft.center.dy,
        );
        await tester.tapAt(newDividerCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(newDividerCenter);
        await tester.pump(const Duration(milliseconds: 300));

        final resetLeft = tester.getRect(leftPane);
        expect(resetLeft.width, closeTo(beforeLeft.width, 4));

        await finish(tester, tr);
      },
    );

    testWidgets(
      'mengklik panel lain memindahkan fokus dan Ctrl+Shift+W mempertahankan TerminalViewState saudara',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [
            makeHost('a', 'Alpha', address: '10.0.0.1'),
            makeHost('b', 'Beta', address: '10.0.0.2'),
          ],
        );
        await tester.tap(find.text('Alpha'));
        await tester.pump();

        final firstPane = tester.widget<TerminalPane>(
          find.byType(TerminalPane),
        );
        final firstSession = firstPane.session;
        final initialViewState = firstSession.view.currentState;
        expect(initialViewState, isNotNull);

        // Belah ke kanan lalu pilih Beta -> fokus di panel kanan.
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
        await tester.tap(find.text('Beta').first);
        await tester.pump();
        var panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes.length, 2);
        expect(panes[0].session, firstSession);
        expect(firstSession.view.currentState, same(initialViewState));
        expect(panes[1].autofocus, isTrue);

        // Klik panel kiri -> fokus kembali ke panel kiri.
        await tester.tapAt(tester.getCenter(find.byType(TerminalPane).at(0)));
        await tester.pump();
        panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes[0].autofocus, isTrue);

        // Klik panel kanan lalu tutup dengan Ctrl+Shift+W -> hanya panel kanan yang tertutup.
        await tester.tapAt(tester.getCenter(find.byType(TerminalPane).at(1)));
        await tester.pump();
        await sendShortcut(tester, LogicalKeyboardKey.keyW);

        expect(find.byType(TerminalPane), findsOneWidget);
        final remaining = tester.widget<TerminalPane>(
          find.byType(TerminalPane),
        );
        expect(remaining.session, firstSession);
        expect(firstSession.view.currentState, same(initialViewState));

        await finish(tester, tr);
      },
    );

    testWidgets('duplikat tab multi-panel mengkloning semua panel', (
      tester,
    ) async {
      final tr = Language.en.strings;
      await openHome(tester, hosts: [makeHost('a', 'Alpha')]);
      await tester.tap(find.text('Alpha'));
      await tester.pump();

      await openLayoutPreset(tester, tr, tr.layoutThreePanels);
      expect(find.byType(TerminalPane), findsOneWidget);
      expect(find.text(tr.chooseSession), findsNWidgets(2));
      expect(find.text('3'), findsOneWidget);

      // Klik kanan tab aktif lalu pilih Duplicate tab.
      final tabClose = find.byTooltip(tr.closeNamed('Alpha'));
      final tabRow = find.ancestor(of: tabClose, matching: find.byType(Row));
      final gesture = await tester.startGesture(
        tester.getCenter(tabRow.first),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pump();
      await gesture.up();
      await tester.pump();

      await tester.tap(find.text(tr.duplicateTab));
      await tester.pump();

      // Sekarang ada 2 tab masing-masing 3 panel (2 TerminalPane + 4 pemilih).
      expect(find.byType(TerminalPane, skipOffstage: false), findsNWidgets(2));
      expect(
        find.text(tr.chooseSession, skipOffstage: false),
        findsNWidgets(4),
      );
      expect(find.text('3'), findsNWidgets(2));

      await finish(tester, tr);
    });

    testWidgets(
      'mengunci brankas menutup sesi SSH dan mempertahankan sesi lokal yang terbelah',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(
          tester,
          hosts: [makeHost('a', 'Alpha')],
          keepLocal: true,
        );

        // Pindah ke tab lokal lalu belah jadi 2 panel dan pilih Terminal lokal.
        await tester.tap(find.text(tr.localTerminal).first);
        await tester.pump();
        await openLayoutPreset(tester, tr, tr.layoutTwoSideBySide);
        await tester.tap(find.text(tr.localTerminal).last);
        await tester.pump();
        expect(find.byType(TerminalPane), findsNWidgets(2));

        // Buka tab SSH dan belah jadi 2 panel (1 SSH + 1 pemilih).
        await tester.tap(find.text(tr.hosts).first);
        await tester.pump();
        await tester.tap(find.text('Alpha'));
        await tester.pump();
        await openLayoutPreset(tester, tr, tr.layoutTwoSideBySide);
        expect(
          find.byType(TerminalPane, skipOffstage: false),
          findsNWidgets(3),
        );

        // Kunci brankas lewat tombol gembok.
        await tester.tap(find.byTooltip(tr.lockVaultHint));
        await tester.pump();

        // Tab SSH beserta pemilihnya ditutup, tab lokal dengan 2 panel tetap bertahan.
        final remaining = tester
            .widgetList<TerminalPane>(
              find.byType(TerminalPane, skipOffstage: false),
            )
            .toList();
        expect(remaining, hasLength(2));
        expect(remaining.every((p) => p.session.id == 'lokal'), isTrue);
        expect(find.text(tr.chooseSession, skipOffstage: false), findsNothing);

        await finish(tester, tr);
      },
      skip: Platform.isWindows,
    );

    testWidgets(
      'tampilan split pane dan pemilih rapi di mode terang/gelap, kedua bahasa, dan layar HP sempit',
      (tester) async {
        for (final (light, language, size) in [
          (true, Language.en, const Size(1280, 720)),
          (false, Language.id, const Size(1280, 720)),
          (true, Language.id, const Size(360, 640)),
        ]) {
          final tr = language.strings;
          await openHome(
            tester,
            size: size,
            light: light,
            language: language,
            hosts: [
              makeHost('a', 'Alpha', address: '10.0.0.1'),
              makeHost('b', 'Beta', address: '10.0.0.2'),
            ],
          );
          await tester.tap(find.text('Alpha'));
          await tester.pump();

          if (size.width >= 720) {
            await openLayoutPreset(tester, tr, tr.layoutFourGrid);
            expect(find.byType(TerminalPane), findsOneWidget);
            expect(find.text(tr.chooseSession), findsNWidgets(3));

            // Buka pengaturan dan pastikan pintasan split muncul.
            await tester.tap(find.byTooltip(tr.settings));
            await tester.pumpAndSettle();
            expect(find.text(tr.splitRight), findsOneWidget);
            expect(find.text(tr.splitDown), findsOneWidget);
            expect(find.text(tr.switchPane), findsOneWidget);
            await tester.tap(find.text(tr.done));
            await tester.pumpAndSettle();
          } else {
            // Di HP sempit, belah lewat menu sesi lalu pastikan 3 panel tetap tanpa overflow.
            await tester.tap(find.byTooltip(tr.sessionMenu));
            await tester.pumpAndSettle();
            await tester.tap(find.text(tr.splitRight));
            await tester.pumpAndSettle();
            await tester.tap(find.byTooltip(tr.sessionMenu));
            await tester.pumpAndSettle();
            await tester.tap(find.text(tr.splitDown));
            await tester.pumpAndSettle();
            expect(find.byType(TerminalPane), findsOneWidget);
            expect(find.text(tr.chooseSession), findsNWidgets(2));
          }

          expect(tester.takeException(), isNull);
          await finish(tester, tr);
        }
      },
    );
  });
}
