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

      final tab = WorkspaceTab(a);
      expect(tab.isSplit, isFalse);
      expect(tab.count, 1);

      tab.split(a, Axis.horizontal, b);
      expect(tab.isSplit, isTrue);
      expect(tab.count, 2);
      expect(tab.focused, b);
      expect(tab.sessions, [a, b]);

      tab.split(b, Axis.vertical, c);
      expect(tab.count, 3);
      expect(tab.focused, c);
      expect(tab.sessions, [a, b, c]);

      final rects = tab.root.layoutRects();
      expect(rects[a], const Rect.fromLTWH(0, 0, 0.5, 1));
      expect(rects[b], const Rect.fromLTWH(0.5, 0, 0.5, 0.5));
      expect(rects[c], const Rect.fromLTWH(0.5, 0.5, 0.5, 0.5));
    });

    test('preset 2, 3, dan 4 panel membentuk struktur yang sesuai', () {
      final created = <_FakeSession>[];
      _FakeSession next() {
        final s = _FakeSession('s${created.length + 1}');
        created.add(s);
        return s;
      }

      addTearDown(() {
        for (final s in created) {
          s.close();
        }
      });

      final t2h = WorkspaceTab(next());
      expect(t2h.applyPreset(PanePreset.twoHorizontal, next), isTrue);
      expect(t2h.count, 2);
      final s2h = t2h.root as PaneSplit;
      expect(s2h.axis, Axis.horizontal);

      final t2v = WorkspaceTab(next());
      expect(t2v.applyPreset(PanePreset.twoVertical, next), isTrue);
      expect(t2v.count, 2);
      final s2v = t2v.root as PaneSplit;
      expect(s2v.axis, Axis.vertical);

      final t3 = WorkspaceTab(next());
      expect(t3.applyPreset(PanePreset.three, next), isTrue);
      expect(t3.count, 3);
      final r3 = t3.root as PaneSplit;
      expect(r3.axis, Axis.horizontal);
      expect(r3.first, isA<PaneLeaf>());
      expect((r3.second as PaneSplit).axis, Axis.vertical);

      final t4 = WorkspaceTab(next());
      expect(t4.applyPreset(PanePreset.fourGrid, next), isTrue);
      expect(t4.count, 4);
      final r4 = t4.root as PaneSplit;
      expect(r4.axis, Axis.vertical);
      expect((r4.first as PaneSplit).axis, Axis.horizontal);
      expect((r4.second as PaneSplit).axis, Axis.horizontal);
    });

    test(
      'kombinasi rekursif 5+ panel menghitung sesi dan area dengan tepat',
      () {
        final list = [for (var i = 0; i < 6; i++) _FakeSession('s$i')];
        addTearDown(() {
          for (final s in list) {
            s.close();
          }
        });

        final tab = WorkspaceTab(list[0]);
        tab.split(list[0], Axis.horizontal, list[1]);
        tab.split(list[1], Axis.vertical, list[2]);
        tab.split(list[2], Axis.horizontal, list[3]);
        tab.split(list[0], Axis.vertical, list[4]);
        tab.split(list[4], Axis.horizontal, list[5]);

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

      final tab = WorkspaceTab(a)..split(a, Axis.horizontal, b);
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

        var idx = 0;
        final extras = [b, c];
        final tab = WorkspaceTab(a);
        tab.applyPreset(PanePreset.three, () => extras[idx++]);
        tab.focused = b;

        // Menghapus b memindahkan fokus ke c (tetangga kanan bawah terdekat).
        expect(tab.remove(b), isFalse);
        expect(tab.count, 2);
        expect(tab.focused, c);
        expect(tab.root, isA<PaneSplit>());

        // Menghapus c meruntuhkan split menjadi daun tunggal a.
        expect(tab.remove(c), isFalse);
        expect(tab.isSplit, isFalse);
        expect(tab.focused, a);

        // Menghapus panel terakhir mengembalikan true (tab kosong).
        expect(tab.remove(a), isTrue);
      },
    );

    test('applyPreset menolak mengecilkan jika sesi > target dan menata ulang jika == target', () {
      final sessions = [for (var i = 0; i < 3; i++) _FakeSession('s$i')];
      addTearDown(() {
        for (final s in sessions) {
          s.close();
        }
      });

      final tab = WorkspaceTab(sessions[0])
        ..split(sessions[0], Axis.horizontal, sessions[1])
        ..split(sessions[1], Axis.horizontal, sessions[2]);

      var createCount = 0;
      _FakeSession create() {
        createCount++;
        return _FakeSession('extra');
      }

      // Jumlah sesi 3 > target 2 -> ditolak tanpa memanggil create.
      expect(tab.applyPreset(PanePreset.twoHorizontal, create), isFalse);
      expect(tab.count, 3);
      expect(createCount, 0);

      // Jumlah sesi 3 == target 3 -> ditata ulang tanpa memanggil create.
      expect(tab.applyPreset(PanePreset.three, create), isTrue);
      expect(createCount, 0);
      expect(tab.sessions, sessions);
      final root = tab.root as PaneSplit;
      expect(root.axis, Axis.horizontal);
      expect((root.second as PaneSplit).axis, Axis.vertical);
    });

    test(
      'cloneTree menyalin pohon beserta rasio dengan sesi hasil kloning',
      () {
        final a = _FakeSession('a');
        final b = _FakeSession('b');
        final clones = <_FakeSession>[];
        addTearDown(() {
          a.close();
          b.close();
          for (final s in clones) {
            s.close();
          }
        });

        final tab = WorkspaceTab(a)..split(a, Axis.vertical, b);
        tab.resize(tab.root as PaneSplit, 0.35);

        final cloned = tab.cloneTree((s) {
          final copy = _FakeSession('${s.id}_copy');
          clones.add(copy);
          return copy;
        });
        final split = cloned as PaneSplit;
        expect(split.axis, Axis.vertical);
        expect(split.ratio, 0.35);
        expect(cloned.sessions.map((s) => s.id), ['a_copy', 'b_copy']);
      },
    );

    test(
      'neighbor menavigasi fokus ke empat arah pada grid 2x2 dan 3 panel',
      () {
        final s = [for (var i = 0; i < 4; i++) _FakeSession('s$i')];
        addTearDown(() {
          for (final item in s) {
            item.close();
          }
        });

        var idx = 1;
        final tab = WorkspaceTab(s[0])
          ..applyPreset(PanePreset.fourGrid, () => s[idx++]);
        // s0=TL, s1=TR, s2=BL, s3=BR
        tab.focused = s[0];
        expect(tab.neighbor(MoveDirection.right), s[1]);
        expect(tab.neighbor(MoveDirection.down), s[2]);
        expect(tab.neighbor(MoveDirection.left), isNull);
        expect(tab.neighbor(MoveDirection.up), isNull);

        tab.focused = s[3];
        expect(tab.neighbor(MoveDirection.left), s[2]);
        expect(tab.neighbor(MoveDirection.up), s[1]);
        expect(tab.neighbor(MoveDirection.right), isNull);
        expect(tab.neighbor(MoveDirection.down), isNull);

        // Uji tab campuran (simulasi penghapusan panel SSH menyisakan lokal).
        final local = _FakeSession('lokal');
        final ssh = _FakeSession('ssh');
        addTearDown(() {
          local.close();
          ssh.close();
        });
        final mixed = WorkspaceTab(local)..split(local, Axis.horizontal, ssh);
        expect(mixed.remove(ssh), isFalse);
        expect(mixed.isSplit, isFalse);
        expect(mixed.focused, local);
      },
    );
  });

  group('HomePage multi-panel', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sambung_split');
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    Host makeHost(String id, String label) => Host(
      id: id,
      label: label,
      address: '127.0.0.1',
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

    testWidgets(
      'tombol susunan panel membelah ke 2 kanan-kiri, 2 atas-bawah, 3 panel, dan 4 panel 2x2',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(tester, hosts: [makeHost('a', 'Alpha')]);
        await tester.tap(find.text('Alpha'));
        await tester.pump();
        expect(find.byType(TerminalPane), findsOneWidget);

        // 2 kanan-kiri
        await openLayoutPreset(tester, tr, tr.layoutTwoSideBySide);
        var panes = find.byType(TerminalPane);
        expect(panes, findsNWidgets(2));
        final r0 = tester.getRect(panes.at(0));
        final r1 = tester.getRect(panes.at(1));
        expect(r0.right, lessThan(r1.left));
        expect(r0.top, r1.top);

        // 2 atas-bawah
        await openLayoutPreset(tester, tr, tr.layoutTwoTopBottom);
        panes = find.byType(TerminalPane);
        expect(panes, findsNWidgets(2));
        final v0 = tester.getRect(panes.at(0));
        final v1 = tester.getRect(panes.at(1));
        expect(v0.bottom, lessThan(v1.top));
        expect(v0.left, v1.left);

        // 3 panel (kiri penuh, kanan atas & kanan bawah)
        await openLayoutPreset(tester, tr, tr.layoutThreePanels);
        panes = find.byType(TerminalPane);
        expect(panes, findsNWidgets(3));
        final p0 = tester.getRect(panes.at(0));
        final p1 = tester.getRect(panes.at(1));
        final p2 = tester.getRect(panes.at(2));
        expect(p0.right, lessThan(p1.left));
        expect(p0.height, greaterThan(p1.height));
        expect(p1.bottom, lessThan(p2.top));

        // 4 panel 2x2
        await openLayoutPreset(tester, tr, tr.layoutFourGrid);
        panes = find.byType(TerminalPane);
        expect(panes, findsNWidgets(4));
        final g0 = tester.getRect(panes.at(0));
        final g1 = tester.getRect(panes.at(1));
        final g2 = tester.getRect(panes.at(2));
        final g3 = tester.getRect(panes.at(3));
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
      'menu klik kanan terminal dan pintasan keyboard membelah dan memindah fokus',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(tester, hosts: [makeHost('a', 'Alpha')]);
        await tester.tap(find.text('Alpha'));
        await tester.pump();

        // Klik kanan pada area terminal (saat connecting masih tertutup _StatusCard,
        // jadi pemicu lewat menu susunan atau uji klik kanan pada sesi tersambung).
        // Pemicu pintasan keyboard langsung: Ctrl+Shift+D (split right).
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
        expect(find.byType(TerminalPane), findsNWidgets(2));

        // Ctrl+Shift+E (split down) -> jadi 3 panel.
        await sendShortcut(tester, LogicalKeyboardKey.keyE);
        expect(find.byType(TerminalPane), findsNWidgets(3));

        // Fokus saat ini di panel ke-3 (kanan bawah). Pindah ke kiri dengan Ctrl+Shift+Left.
        var panes = tester
            .widgetList<TerminalPane>(find.byType(TerminalPane))
            .toList();
        expect(panes[2].autofocus, isTrue);
        await sendShortcut(tester, LogicalKeyboardKey.arrowLeft);
        panes = tester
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

        final panes = find.byType(TerminalPane);
        final beforeLeft = tester.getRect(panes.at(0));
        final dividerCenter = Offset(
          beforeLeft.right + 3,
          beforeLeft.center.dy,
        );

        await tester.dragFrom(dividerCenter, const Offset(200, 0));
        await tester.pump();

        final afterLeft = tester.getRect(panes.at(0));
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

        final resetLeft = tester.getRect(panes.at(0));
        expect(resetLeft.width, closeTo(beforeLeft.width, 4));

        await finish(tester, tr);
      },
    );

    testWidgets(
      'mengklik panel lain memindahkan fokus dan Ctrl+Shift+W mempertahankan TerminalViewState saudara',
      (tester) async {
        final tr = Language.en.strings;
        await openHome(tester, hosts: [makeHost('a', 'Alpha')]);
        await tester.tap(find.text('Alpha'));
        await tester.pump();

        final firstPane = tester.widget<TerminalPane>(
          find.byType(TerminalPane),
        );
        final firstSession = firstPane.session;
        final initialViewState = firstSession.view.currentState;
        expect(initialViewState, isNotNull);

        // Belah ke kanan -> fokus berpindah ke panel baru.
        await sendShortcut(tester, LogicalKeyboardKey.keyD);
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
      expect(find.byType(TerminalPane), findsNWidgets(3));
      expect(find.text('3'), findsOneWidget);

      // Klik kanan tab aktif lalu pilih Duplicate tab.
      final tabClose = find.byTooltip(tr.closeNamed('Alpha (1)'));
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

      // Sekarang ada 2 tab masing-masing 3 panel (total 6 TerminalPane di IndexedStack).
      expect(find.byType(TerminalPane, skipOffstage: false), findsNWidgets(6));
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

        // Pindah ke tab lokal lalu belah jadi 2 panel.
        await tester.tap(find.text(tr.localTerminal).first);
        await tester.pump();
        await openLayoutPreset(tester, tr, tr.layoutTwoSideBySide);
        expect(find.byType(TerminalPane), findsNWidgets(2));

        // Buka tab SSH dan belah jadi 2 panel.
        await tester.tap(find.text(tr.hosts).first);
        await tester.pump();
        await tester.tap(find.text('Alpha'));
        await tester.pump();
        await openLayoutPreset(tester, tr, tr.layoutTwoSideBySide);
        expect(
          find.byType(TerminalPane, skipOffstage: false),
          findsNWidgets(4),
        );

        // Kunci brankas lewat tombol gembok.
        await tester.tap(find.byTooltip(tr.lockVaultHint));
        await tester.pump();

        // Tab SSH ditutup, tab lokal dengan 2 panel tetap bertahan.
        final remaining = tester
            .widgetList<TerminalPane>(
              find.byType(TerminalPane, skipOffstage: false),
            )
            .toList();
        expect(remaining, hasLength(2));
        expect(remaining.every((p) => p.session.id == 'lokal'), isTrue);

        await finish(tester, tr);
      },
      skip: Platform.isWindows,
    );

    testWidgets(
      'tampilan split pane rapi di mode terang/gelap, kedua bahasa, dan layar HP sempit',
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
            hosts: [makeHost('a', 'Alpha')],
          );
          await tester.tap(find.text('Alpha'));
          await tester.pump();

          if (size.width >= 720) {
            await openLayoutPreset(tester, tr, tr.layoutFourGrid);
            expect(find.byType(TerminalPane), findsNWidgets(4));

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
            expect(find.byType(TerminalPane), findsNWidgets(3));
          }

          expect(tester.takeException(), isNull);
          await finish(tester, tr);
        }
      },
    );
  });
}
