import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sambung/hosts_page.dart';
import 'package:sambung/main.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/ssh_link.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

import 'ssh_server.dart';

const fast = KdfParams(memory: 64, iterations: 1);

Host _host(
  String id, {
  String? label,
  String address = '10.0.0.1',
  String username = 'root',
  int port = 22,
  Map<String, dynamic>? extra = const {},
}) => Host(
  id: id,
  label: label ?? id,
  address: address,
  username: username,
  port: port,
  extra: extra,
);

Future<int> _unusedPort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('jumpChain dan helper', () {
    test(
      'jumpId membaca dengan toleran dan setJumpId menghapus saat kosong',
      () {
        expect(_host('a', extra: null).jumpId, '');
        expect(_host('a', extra: const {}).jumpId, '');
        expect(_host('a', extra: const {'jump': 123}).jumpId, '');
        expect(
          _host(
            'a',
            extra: const {
              'jump': ['x'],
            },
          ).jumpId,
          '',
        );
        expect(_host('a', extra: const {'jump': 'bastion'}).jumpId, 'bastion');

        final extra = <String, dynamic>{'startup': 'ls'};
        setJumpId(extra, 'bastion');
        expect(extra, {'startup': 'ls', 'jump': 'bastion'});
        setJumpId(extra, '');
        expect(extra, {'startup': 'ls'});
        expect(extra.containsKey('jump'), isFalse);
      },
    );

    test('langsung, satu, berantai, hilang, lingkaran, lebih dari 5', () {
      final b1 = _host('b1', label: 'Bastion 1');
      final b2 = _host('b2', label: 'Bastion 2', extra: const {'jump': 'b1'});
      final app = _host('app', label: 'App', extra: const {'jump': 'b2'});

      expect(jumpChain(b1, [b1, b2, app]), isEmpty);
      expect(jumpChain(b2, [b1, b2, app]).map((h) => h.id), ['b1']);
      expect(jumpChain(app, [b1, b2, app]).map((h) => h.id), ['b1', 'b2']);

      // Perantara hilang.
      final orphan = _host('o', extra: const {'jump': 'hilang'});
      expect(
        () => jumpChain(orphan, [b1, orphan]),
        throwsA(isA<JumpMissing>()),
      );

      // Lingkaran langsung dan bertingkat.
      final selfLoop = _host('s', extra: const {'jump': 's'});
      expect(() => jumpChain(selfLoop, [selfLoop]), throwsA(isA<JumpLoop>()));

      final loopA = _host('la', extra: const {'jump': 'lb'});
      final loopB = _host('lb', extra: const {'jump': 'la'});
      expect(() => jumpChain(loopA, [loopA, loopB]), throwsA(isA<JumpLoop>()));

      // Tepat 5 perantara diperbolehkan, 6 ditolak.
      final chain5 = [
        _host('h1'),
        _host('h2', extra: const {'jump': 'h1'}),
        _host('h3', extra: const {'jump': 'h2'}),
        _host('h4', extra: const {'jump': 'h3'}),
        _host('h5', extra: const {'jump': 'h4'}),
      ];
      final ok5 = _host('t5', extra: const {'jump': 'h5'});
      expect(jumpChain(ok5, [...chain5, ok5]).map((h) => h.id), [
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
      ]);

      final h6 = _host('h6', extra: const {'jump': 'h5'});
      final tooDeep = _host('t6', extra: const {'jump': 'h6'});
      expect(
        () => jumpChain(tooDeep, [...chain5, h6, tooDeep]),
        throwsA(isA<JumpTooDeep>()),
      );
    });

    test(
      'jumpCandidates urut nama dan menolak diri sendiri atau lingkaran',
      () {
        final a = _host('a', label: 'Alpha');
        final b = _host('b', label: 'beta', extra: const {'jump': 'a'});
        final c = _host('c', label: 'Charlie', extra: const {'jump': 'b'});
        final d = _host('d', label: 'Delta');
        final all = [d, c, a, b];

        // Untuk a: b dan c melewati a, jadi keduanya membentuk lingkaran.
        expect(jumpCandidates(a, all).map((h) => h.id), ['d']);
        // Untuk b: c melewati b, jadi hanya a dan d yang aman.
        expect(jumpCandidates(b, all).map((h) => h.id), ['a', 'd']);
        // Untuk c: semua host lain aman dan urut nama.
        expect(jumpCandidates(c, all).map((h) => h.id), ['a', 'b', 'd']);
        // Untuk host baru: semua host aman dan urut nama.
        expect(jumpCandidates(null, all).map((h) => h.id), [
          'a',
          'b',
          'c',
          'd',
        ]);
      },
    );

    test('jumpDependentCount menghitung pemakai langsung dan berantai', () {
      final b1 = _host('b1');
      final b2 = _host('b2', extra: const {'jump': 'b1'});
      final app = _host('app', extra: const {'jump': 'b2'});
      final other = _host('other');
      final all = [b1, b2, app, other];

      expect(jumpDependentCount(b1, all), 2);
      expect(jumpDependentCount(b2, all), 1);
      expect(jumpDependentCount(app, all), 0);
      expect(jumpDependentCount(other, all), 0);
    });
  });

  group('sambungan SSH sungguhan lewat perantara', () {
    final skip = TestSshServer.missing;
    late TestSshServer bastion1, bastion2, targetServer;
    late Vault vault;
    late Directory dir;

    if (skip == null) {
      setUpAll(() async {
        bastion1 = await TestSshServer.start();
        bastion2 = await TestSshServer.start();
        targetServer = await TestSshServer.start();
      });
      tearDownAll(() async {
        await targetServer.dispose();
        await bastion2.dispose();
        await bastion1.dispose();
      });
    }

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('sambung_jump');
      vault = await Vault.create(File('${dir.path}/v.json'), 'p', kdf: fast);
    });

    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> until(bool Function() done, {int steps = 200}) async {
      for (var i = 0; i < steps && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue);
    }

    String screen(Session s) => s.terminal.buffer.getText();

    Host namedHost(
      TestSshServer srv,
      String id,
      String label, {
      Map<String, dynamic>? extra = const {},
      String? privateKey,
      String? fingerprint,
      String password = '',
    }) => Host(
      id: id,
      label: label,
      address: '127.0.0.1',
      port: srv.port,
      username: Platform.environment['USER'] ?? 'root',
      password: password,
      privateKey: privateKey ?? srv.privateKey,
      fingerprint: fingerprint ?? srv.fingerprint,
      extra: extra,
    );

    test('tersambung lewat satu perantara, perintah jalan, dan putus saat perantara diputus', () async {
      final j = namedHost(bastion1, 'j1', 'Bastion');
      final t = namedHost(
        targetServer,
        'app',
        'App',
        extra: const {'jump': 'j1'},
      );
      await vault.put(j);
      await vault.put(t);

      final s = SshSession(
        t,
        vault,
        (_, _, _) async => false,
        (_, _, {echo = false}) async => null,
      );
      await until(() => s.status == SessionStatus.connected);
      s.type(
        'echo ju'
        'mp-\$((20+22))\r',
      );
      await until(() => screen(s).contains('jump-42'));

      // Memutus koneksi di perantara harus memutus sesi tujuan.
      await bastion1.dropConnections();
      await until(() => s.status == SessionStatus.ended);
      expect(s.message!(Language.en.strings), 'Connection lost.');
      s.release();
    }, skip: skip);

    test(
      'tersambung lewat dua perantara berantai dan perintah jalan',
      () async {
        final j1 = namedHost(bastion1, 'j1', 'Outer');
        final j2 = namedHost(
          bastion2,
          'j2',
          'Inner',
          extra: const {'jump': 'j1'},
        );
        final t = namedHost(
          targetServer,
          'app',
          'App',
          extra: const {'jump': 'j2'},
        );
        await vault.put(j1);
        await vault.put(j2);
        await vault.put(t);

        final s = SshSession(
          t,
          vault,
          (_, _, _) async => false,
          (_, _, {echo = false}) async => null,
        );
        await until(() => s.status == SessionStatus.connected);
        s.type(
          'echo ch'
          'ain-\$((3+4))\r',
        );
        await until(() => screen(s).contains('chain-7'));

        // Memutus perantara pertama memutus seluruh rangkaian.
        await bastion1.dropConnections();
        await until(() => s.status == SessionStatus.ended);
        s.release();
      },
      skip: skip,
    );

    test('sidik jari perantara baru ditanyakan atas namanya dan tersimpan di host perantara', () async {
      final j = namedHost(bastion1, 'j1', 'Bastion', fingerprint: '');
      final t = namedHost(
        targetServer,
        'app',
        'App',
        extra: const {'jump': 'j1'},
      );
      await vault.put(j);
      await vault.put(t);

      final asked = <(String id, String label, String print)>[];
      final s = SshSession(t, vault, (host, _, print) async {
        asked.add((host.id, host.label, print));
        return true;
      }, (_, _, {echo = false}) async => null);
      await until(() => s.status == SessionStatus.connected);

      expect(asked, hasLength(1));
      expect(asked.first.$1, 'j1');
      expect(asked.first.$2, 'Bastion');
      expect(asked.first.$3, bastion1.fingerprint);

      final savedJump = vault.hosts.firstWhere((h) => h.id == 'j1');
      final savedTarget = vault.hosts.firstWhere((h) => h.id == 'app');
      expect(savedJump.fingerprint, bastion1.fingerprint);
      expect(savedTarget.fingerprint, targetServer.fingerprint);
      s.release();
    }, skip: skip);

    test('sidik jari perantara berubah ditolak dengan menyebut perantara dan kedua sidik jari', () async {
      final j = namedHost(
        bastion1,
        'j1',
        'Bastion',
        fingerprint: 'SHA256:lama',
      );
      final t = namedHost(
        targetServer,
        'app',
        'App',
        extra: const {'jump': 'j1'},
      );
      await vault.put(j);
      await vault.put(t);

      final s = SshSession(
        t,
        vault,
        (_, _, _) async => true,
        (_, _, {echo = false}) async => null,
      );
      await until(() => s.status == SessionStatus.failed);
      expect(s.message!(Language.en.strings), contains('Bastion'));
      expect(s.message!(Language.en.strings), contains('identity has changed'));
      expect(s.message!(Language.id.strings), contains('Bastion'));
      expect(s.message!(Language.id.strings), contains('Identitas'));
      expect(s.detail!(Language.en.strings), contains('SHA256:lama'));
      expect(s.detail!(Language.en.strings), contains(bastion1.fingerprint));
      s.release();
    }, skip: skip);

    test('perantara mati, login perantara ditolak, dan tujuan tidak terjangkau memberi tiga pesan berbeda', () async {
      final deadPort = await _unusedPort();

      // 1. Perantara mati.
      final deadJump = Host(
        id: 'dead',
        label: 'Bastion',
        address: '127.0.0.1',
        port: deadPort,
        username: 'root',
        privateKey: bastion1.privateKey,
        fingerprint: bastion1.fingerprint,
      );
      final appViaDead = namedHost(
        targetServer,
        'app1',
        'App',
        extra: const {'jump': 'dead'},
      );
      await vault.put(deadJump);
      await vault.put(appViaDead);

      final s1 = SshSession(
        appViaDead,
        vault,
        (_, _, _) async => false,
        (_, _, {echo = false}) async => null,
      );
      await until(() => s1.status == SessionStatus.failed);
      final m1En = s1.message!(Language.en.strings);
      final m1Id = s1.message!(Language.id.strings);
      expect(m1En, contains('Bastion'));
      expect(m1Id, contains('Bastion'));
      s1.release();

      // 2. Login perantara ditolak (memakai kunci milik server lain).
      final wrongKeyJump = namedHost(
        bastion1,
        'wrong',
        'Bastion',
        privateKey: targetServer.privateKey,
      );
      final appViaWrong = namedHost(
        targetServer,
        'app2',
        'App',
        extra: const {'jump': 'wrong'},
      );
      await vault.put(wrongKeyJump);
      await vault.put(appViaWrong);

      final s2 = SshSession(
        appViaWrong,
        vault,
        (_, _, _) async => false,
        (_, _, {echo = false}) async => null,
      );
      await until(() => s2.status == SessionStatus.failed);
      final m2En = s2.message!(Language.en.strings);
      final m2Id = s2.message!(Language.id.strings);
      expect(m2En, contains('Bastion'));
      expect(m2En, contains('Sign-in rejected'));
      expect(m2Id, contains('Bastion'));
      expect(m2Id, contains('Login ditolak'));
      s2.release();

      // 3. Perantara sehat, tetapi tujuan tidak terjangkau dari perantara.
      final okJump = namedHost(bastion1, 'ok', 'Bastion');
      final deadTarget = Host(
        id: 'app3',
        label: 'App',
        address: '127.0.0.1',
        port: deadPort,
        username: 'root',
        privateKey: targetServer.privateKey,
        fingerprint: targetServer.fingerprint,
        extra: const {'jump': 'ok'},
      );
      await vault.put(okJump);
      await vault.put(deadTarget);

      final s3 = SshSession(
        deadTarget,
        vault,
        (_, _, _) async => false,
        (_, _, {echo = false}) async => null,
      );
      await until(() => s3.status == SessionStatus.failed);
      final m3En = s3.message!(Language.en.strings);
      final m3Id = s3.message!(Language.id.strings);
      expect(m3En, contains('Bastion'));
      expect(m3En, contains('App'));
      expect(m3Id, contains('Bastion'));
      expect(m3Id, contains('App'));
      s3.release();

      expect({m1En, m2En, m3En}, hasLength(3));
      expect({m1Id, m2Id, m3Id}, hasLength(3));
    }, skip: skip);

    test(
      'perantara dihapus gagal dan tidak pernah menyambung langsung ke tujuan',
      () async {
        var directHits = 0;
        final spy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(spy.close);
        spy.listen((socket) {
          directHits++;
          socket.destroy();
        });

        final t = Host(
          id: 'app',
          label: 'App',
          address: '127.0.0.1',
          port: spy.port,
          username: 'root',
          extra: const {'jump': 'sudah-dihapus'},
        );
        await vault.put(t);

        final s = SshSession(
          t,
          vault,
          (_, _, _) async => false,
          (_, _, {echo = false}) async => null,
        );
        await until(() => s.status == SessionStatus.failed);
        expect(directHits, 0);
        expect(s.message!(Language.en.strings), contains('deleted'));
        expect(s.message!(Language.id.strings), contains('dihapus'));
        s.release();
      },
      skip: skip,
    );

    test('askSecret dipanggil dengan host yang benar dan password tidak pernah tertukar', () async {
      // Kasus A: perantara tanpa kunci/password, tujuan punya password tersimpan.
      // Password tujuan tidak boleh dikirim ke perantara.
      final jumpNoKey = namedHost(
        bastion1,
        'j-pw',
        'Bastion',
        privateKey: '',
        password: '',
      );
      final appWithPw = namedHost(
        targetServer,
        'app-pw',
        'App',
        password: 'rahasia-tujuan',
        extra: const {'jump': 'j-pw'},
      );
      await vault.put(jumpNoKey);
      await vault.put(appWithPw);

      final askedJump = <String>[];
      final s1 = SshSession(appWithPw, vault, (_, _, _) async => false, (
        host,
        _, {
        echo = false,
      }) async {
        askedJump.add(host.id);
        return 'salah-perantara';
      });
      await until(() => s1.status == SessionStatus.failed);
      expect(askedJump, ['j-pw']);
      s1.release();

      // Kasus B: perantara masuk dengan kunci (dan punya password tersimpan),
      // tujuan tanpa kunci/password. Password perantara tidak boleh dikirim ke tujuan.
      final jumpWithKeyAndPw = namedHost(
        bastion1,
        'j-ok',
        'Bastion',
        password: 'rahasia-perantara',
      );
      final appNoKey = namedHost(
        targetServer,
        'app-nokey',
        'App',
        privateKey: '',
        password: '',
        extra: const {'jump': 'j-ok'},
      );
      await vault.put(jumpWithKeyAndPw);
      await vault.put(appNoKey);

      final askedTarget = <String>[];
      final s2 = SshSession(appNoKey, vault, (_, _, _) async => false, (
        host,
        _, {
        echo = false,
      }) async {
        askedTarget.add(host.id);
        return 'salah-tujuan';
      });
      await until(() => s2.status == SessionStatus.failed);
      expect(askedTarget, ['app-nokey']);
      s2.release();
    }, skip: skip);

    test(
      'menutup saat masih menyambung tidak menyisakan koneksi terbuka',
      () async {
        // Server tiruan yang menerima koneksi lalu diam, sehingga handshake
        // berhenti setelah perantara sudah tersambung dan meneruskan saluran.
        final accepted = Completer<Socket>();
        final socketClosed = Completer<void>();
        final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(silent.close);
        silent.listen((socket) {
          if (!accepted.isCompleted) accepted.complete(socket);
          socket.listen(
            (_) {},
            onDone: () {
              if (!socketClosed.isCompleted) socketClosed.complete();
            },
            onError: (_) {
              if (!socketClosed.isCompleted) socketClosed.complete();
            },
          );
        });

        final j = namedHost(bastion1, 'j1', 'Bastion');
        final t = Host(
          id: 'silent',
          label: 'Silent',
          address: '127.0.0.1',
          port: silent.port,
          username: 'root',
          extra: const {'jump': 'j1'},
        );
        await vault.put(j);
        await vault.put(t);

        final link = SshLink(
          t,
          vault,
          confirmHostKey: (_, _, _) async => false,
          password: (_) async => null,
          userInfo: (_, _) async => null,
        );
        final opening = link.open();
        await accepted.future.timeout(const Duration(seconds: 5));
        link.close();

        expect(await opening, isNull);
        await socketClosed.future.timeout(const Duration(seconds: 5));
      },
      skip: skip,
    );

    test(
      'kontrak JumpFailed.cause mempertahankan galat otentikasi dan sidik jari',
      () async {
        final badKeyJump = namedHost(
          bastion1,
          'j-auth',
          'Bastion',
          privateKey: targetServer.privateKey,
        );
        final app = namedHost(
          targetServer,
          'app-c',
          'App',
          extra: const {'jump': 'j-auth'},
        );
        await vault.put(badKeyJump);
        await vault.put(app);

        final link1 = SshLink(
          app,
          vault,
          confirmHostKey: (_, _, _) async => false,
          password: (_) async => null,
          userInfo: (_, _) async => null,
        );
        await expectLater(
          link1.open(),
          throwsA(
            isA<JumpFailed>()
                .having((e) => e.jump.id, 'jump', 'j-auth')
                .having((e) => e.cause, 'cause', isA<SSHAuthError>()),
          ),
        );

        final badPrintJump = namedHost(
          bastion1,
          'j-fp',
          'Bastion',
          fingerprint: 'SHA256:palsu',
        );
        final app2 = namedHost(
          targetServer,
          'app-fp',
          'App',
          extra: const {'jump': 'j-fp'},
        );
        await vault.put(badPrintJump);
        await vault.put(app2);

        final link2 = SshLink(
          app2,
          vault,
          confirmHostKey: (_, _, _) async => true,
          password: (_) async => null,
          userInfo: (_, _) async => null,
        );
        await expectLater(
          link2.open(),
          throwsA(
            isA<JumpFailed>()
                .having((e) => e.jump.id, 'jump', 'j-fp')
                .having((e) => e.cause, 'cause', isA<HostKeyChanged>()),
          ),
        );
      },
      skip: skip,
    );

    test(
      'sambung ulang membaca perubahan host perantara terbaru dari brankas',
      () async {
        final deadPort = await _unusedPort();
        final staleJump = Host(
          id: 'j-sync',
          label: 'Bastion',
          address: '127.0.0.1',
          port: deadPort,
          username: Platform.environment['USER'] ?? 'root',
          privateKey: bastion1.privateKey,
          fingerprint: bastion1.fingerprint,
        );
        final app = namedHost(
          targetServer,
          'app-sync',
          'App',
          extra: const {'jump': 'j-sync'},
        );
        await vault.put(staleJump);
        await vault.put(app);

        final s = SshSession(
          app,
          vault,
          (_, _, _) async => false,
          (_, _, {echo = false}) async => null,
        );
        await until(() => s.status == SessionStatus.failed);

        // Perantara diperbarui di brankas (misalnya lewat sinkronisasi).
        await vault.put(namedHost(bastion1, 'j-sync', 'Bastion'));
        s.reconnect();
        await until(() => s.status == SessionStatus.connected);
        s.release();
      },
      skip: skip,
    );
  });

  group('antarmuka formulir dan daftar host', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('sambung_jump_ui'));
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

    Future<Vault> openHome(
      WidgetTester tester,
      Size size, {
      required List<Host> hosts,
      Language language = Language.en,
      Brightness brightness = Brightness.dark,
      double textScale = 1.0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final vFile = File('${dir.path}/v.json');
      final vault = (await tester.runAsync(() async {
        final v = await Vault.create(vFile, 'p', kdf: fast);
        for (final h in hosts) {
          await v.put(h);
        }
        return v;
      }))!;
      final prefs = Prefs(File('${dir.path}/tampilan.json'))
        ..quickUnlock = false
        ..language = language;
      await tester.pumpWidget(SambungApp(vFile, prefs));
      await tester.pump();
      final tr = language.strings;
      if (find.text(tr.hosts).evaluate().isNotEmpty) {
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
      return vault;
    }

    Future<void> finish(WidgetTester tester, Strings tr) async {
      await tester.pump();
      final lock = find.byTooltip(tr.lockVaultHint);
      if (lock.evaluate().isNotEmpty) {
        await tester.tap(lock);
        await tester.pump();
        final confirm = find.text(tr.lock);
        if (confirm.evaluate().isNotEmpty) {
          await tester.tap(confirm.last);
          await tester.pump();
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }

    testWidgets(
      'formulir menyembunyikan pilihan bila belum ada host lain, mencegah lingkaran, dan menjaga kunci extra lain',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        // Belum ada host lain: pilihan tidak tampil.
        await openHome(tester, const Size(1280, 900), hosts: const []);
        await tester.tap(find.text('New host'));
        await tester.pumpAndSettle();
        expect(find.text('Connect through'), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await finish(tester, Language.en.strings);

        // Ada host lain: diri sendiri dan lingkaran tidak ditawarkan.
        final bastion = _host(
          'b',
          label: 'Bastion',
          address: '10.0.0.1',
          username: 'ops',
        );
        final app = _host(
          'a',
          label: 'App',
          address: '10.0.0.2',
          username: 'deploy',
          extra: const {'jump': 'b', 'startup': 'tmux', 'other': 1},
        );
        final leaf = _host(
          'c',
          label: 'Other',
          address: '10.0.0.3',
          username: 'admin',
        );

        // Edit Bastion: App memakai Bastion jadi tidak boleh ditawarkan.
        await openHome(
          tester,
          const Size(1280, 900),
          hosts: [bastion, app, leaf],
        );
        await tester.tap(find.byTooltip('Menu for Bastion'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Connect through'), findsOneWidget);
        await tester.ensureVisible(find.text('Direct'));
        await tester.tap(find.text('Direct'));
        await tester.pumpAndSettle();
        expect(find.text('Other'), findsWidgets);
        // Di kartu host (1) + di menu dropdown (1) = 2.
        expect(find.text('admin@10.0.0.3'), findsNWidgets(2));
        // App dan Bastion tidak boleh muncul di dalam menu dropdown
        // (masing-masing hanya 1 di kartu host di belakang dialog).
        expect(find.text('deploy@10.0.0.2'), findsNothing);
        expect(find.text('ops@10.0.0.1'), findsOneWidget);
        await tester.tap(find.text('Direct').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await finish(tester, Language.en.strings);

        // Edit App dalam bahasa Indonesia: kembalikan ke Langsung, kunci 'jump'
        // terhapus, kunci lain tetap ada di brankas.
        await openHome(
          tester,
          const Size(1280, 900),
          hosts: [bastion, app, leaf],
          language: Language.id,
        );
        await tester.tap(find.byTooltip('Menu App'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ubah'));
        await tester.pumpAndSettle();
        expect(find.text('Lewat host lain'), findsOneWidget);
        await tester.ensureVisible(find.text('Bastion (ops@10.0.0.1)'));
        await tester.tap(find.text('Bastion (ops@10.0.0.1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Langsung').last);
        await tester.pumpAndSettle();
        expect(find.text('Langsung'), findsOneWidget);
        await tester.tap(find.text('Simpan'));
        await tester.pumpAndSettle();
        expect(find.text('Simpan'), findsNothing);

        // Tunggu penyimpanan brankas ke berkas selesai.
        late Host savedApp;
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          final reloaded = (await tester.runAsync(
            () => Vault.unlock(File('${dir.path}/v.json'), 'p'),
          ))!;
          savedApp = reloaded.hosts.firstWhere((h) => h.id == 'a');
          if (!savedApp.extra!.containsKey('jump')) break;
        }
        expect(savedApp.extra!.containsKey('jump'), isFalse);
        expect(savedApp.extra!['startup'], 'tmux');
        expect(savedApp.extra!['other'], 1);
        await finish(tester, Language.id.strings);
      },
    );

    testWidgets(
      'konfirmasi hapus menyebut jumlah host yang memakainya sebagai perantara',
      (tester) async {
        final bastion = _host('b', label: 'Bastion', address: '10.0.0.1');
        final app1 = _host(
          'a1',
          label: 'App 1',
          address: '10.0.0.2',
          extra: const {'jump': 'b'},
        );
        final app2 = _host(
          'a2',
          label: 'App 2',
          address: '10.0.0.3',
          extra: const {'jump': 'b'},
        );
        await openHome(
          tester,
          const Size(1280, 800),
          hosts: [bastion, app1, app2],
          language: Language.id,
        );

        expect(find.textContaining('lewat Bastion'), findsNWidgets(2));

        await tester.tap(find.byTooltip('Menu Bastion'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();

        expect(find.textContaining('2 host lain'), findsOneWidget);
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        await finish(tester, Language.id.strings);
      },
    );

    testWidgets(
      'tampilan HP dan desktop, terang dan gelap, dua bahasa, teks 1.5x muat tanpa terpotong',
      (tester) async {
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final bastion = _host(
          'b',
          label: 'Bastion Utama',
          address: '10.0.0.1',
          username: 'ops',
        );
        final app = _host(
          'a',
          label: 'Server Produksi',
          address: '10.0.0.2',
          username: 'deploy',
          extra: const {'jump': 'b'},
        );

        for (final (size, platform, lang, brightness, scale) in [
          (
            const Size(1280, 800),
            TargetPlatform.linux,
            Language.en,
            Brightness.dark,
            1.0,
          ),
          (
            const Size(390, 844),
            TargetPlatform.android,
            Language.en,
            Brightness.light,
            1.5,
          ),
          (
            const Size(1280, 800),
            TargetPlatform.linux,
            Language.id,
            Brightness.light,
            1.5,
          ),
          (
            const Size(390, 844),
            TargetPlatform.android,
            Language.id,
            Brightness.dark,
            1.5,
          ),
        ]) {
          debugDefaultTargetPlatformOverride = platform;
          await openHome(
            tester,
            size,
            hosts: [bastion, app],
            language: lang,
            brightness: brightness,
            textScale: scale,
          );

          final expectedVia = lang == Language.en
              ? 'via Bastion Utama'
              : 'lewat Bastion Utama';
          expect(find.textContaining(expectedVia), findsOneWidget);
          expect(
            find.byTooltip('deploy@10.0.0.2 · $expectedVia'),
            findsOneWidget,
          );

          // Buka formulir ubah host untuk memeriksa dropdown perantara.
          final menuTooltip = lang == Language.en
              ? 'Menu for Server Produksi'
              : 'Menu Server Produksi';
          await tester.tap(find.byTooltip(menuTooltip));
          await tester.pumpAndSettle();
          await tester.tap(find.text(lang == Language.en ? 'Edit' : 'Ubah'));
          await tester.pumpAndSettle();

          final fieldLabel = lang == Language.en
              ? 'Connect through'
              : 'Lewat host lain';
          expect(find.text(fieldLabel), findsOneWidget);
          final fieldBox = tester.getSize(find.byType(JumpHostField));
          expect(fieldBox.height, greaterThanOrEqualTo(44));

          await tester.tap(
            platform == TargetPlatform.android
                ? find.byTooltip(lang == Language.en ? 'Cancel' : 'Batal')
                : find.text(lang == Language.en ? 'Cancel' : 'Batal'),
          );
          await tester.pumpAndSettle();
          await finish(tester, lang.strings);
        }
      },
    );

    testWidgets(
      'perantara terhapus menampilkan penjelasan dan tombol Edit host',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final app = _host(
          'a',
          label: 'App',
          address: '10.0.0.2',
          extra: const {'jump': 'hilang'},
        );
        await openHome(tester, const Size(1280, 800), hosts: [app]);

        await tester.tap(find.text('App'));
        await tester.pumpAndSettle();

        expect(find.textContaining('was deleted'), findsOneWidget);
        expect(find.text('Edit host'), findsOneWidget);

        await tester.tap(find.text('Edit host'));
        await tester.pumpAndSettle();
        expect(find.text('Deleted host'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await finish(tester, Language.en.strings);
      },
    );

    testWidgets(
      'dialog kepercayaan menyebut nama host perantara lalu menyimpan sidik jari di host perantara',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final bastionSrv = (await tester.runAsync(TestSshServer.start))!;
        final targetSrv = (await tester.runAsync(TestSshServer.start))!;
        try {
          final bastion = Host(
            id: 'j1',
            label: 'Bastion Kantor',
            address: '127.0.0.1',
            port: bastionSrv.port,
            username: Platform.environment['USER'] ?? 'root',
            privateKey: bastionSrv.privateKey,
            fingerprint: '',
          );
          final app = Host(
            id: 'app',
            label: 'App Produksi',
            address: '127.0.0.1',
            port: targetSrv.port,
            username: Platform.environment['USER'] ?? 'root',
            privateKey: targetSrv.privateKey,
            fingerprint: targetSrv.fingerprint,
            extra: const {'jump': 'j1'},
          );
          await openHome(
            tester,
            const Size(1280, 800),
            hosts: [bastion, app],
            language: Language.id,
          );

          await tester.tap(find.text('App Produksi'));
          await tester.pump();

          // Tunggu dialog kepercayaan muncul untuk Bastion Kantor.
          await tester.runAsync(() async {
            for (
              var i = 0;
              i < 100 && find.text('Percaya server ini?').evaluate().isEmpty;
              i++
            ) {
              await Future<void>.delayed(const Duration(milliseconds: 50));
              await tester.pump();
            }
          });
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Percaya server ini?'), findsOneWidget);
          expect(find.textContaining('Bastion Kantor'), findsWidgets);
          expect(find.textContaining(bastionSrv.fingerprint), findsOneWidget);

          await tester.tap(find.text('Percaya'));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Percaya server ini?'), findsNothing);

          // Tunggu brankas menyimpan sidik jari di host perantara.
          late Vault reloaded;
          for (var i = 0; i < 40; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 100));
            reloaded = (await tester.runAsync(
              () => Vault.unlock(File('${dir.path}/v.json'), 'p'),
            ))!;
            final j = reloaded.hosts.firstWhere((h) => h.id == 'j1');
            if (j.fingerprint == bastionSrv.fingerprint) break;
          }
          final savedBastion = reloaded.hosts.firstWhere((h) => h.id == 'j1');
          final savedApp = reloaded.hosts.firstWhere((h) => h.id == 'app');
          expect(savedBastion.fingerprint, bastionSrv.fingerprint);
          expect(savedApp.fingerprint, targetSrv.fingerprint);
          await finish(tester, Language.id.strings);
        } finally {
          await tester.runAsync(() async {
            await targetSrv.dispose();
            await bastionSrv.dispose();
          });
        }
      },
      skip: TestSshServer.missing != null,
    );
  });
}
