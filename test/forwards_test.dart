import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// Aplikasi masih memakai flutter/material sampai migrasi ke material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sambung/context_menu.dart';
import 'package:sambung/forwards.dart';
import 'package:sambung/github.dart';
import 'package:sambung/home_page.dart';
import 'package:sambung/host_dialog.dart';
import 'package:sambung/prefs.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/sync.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/theme.dart';
import 'package:sambung/vault.dart';

import 'ssh_server.dart';

const _fast = KdfParams(memory: 64, iterations: 1);

/// Mengambil port lokal bebas secara acak lalu langsung melepasnya.
Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

/// Menyalakan server echo TCP kecil di port acak untuk menguji lalu lintas data.
Future<ServerSocket> _startEchoServer() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    socket.listen(
      (data) {
        final msg = utf8.decode(data);
        socket.add(utf8.encode('echo:$msg'));
      },
      onDone: socket.close,
      onError: (_) => socket.destroy(),
    );
  });
  return server;
}

/// Membaca tepat [count] byte dari stream soket.
Future<Uint8List> _readExact(
  StreamIterator<Uint8List> reader,
  List<int> buffer,
  int count,
) async {
  while (buffer.length < count) {
    final hasMore = await reader.moveNext();
    if (!hasMore) throw StateError('koneksi ditutup sebelum $count byte');
    buffer.addAll(reader.current);
  }
  final out = Uint8List.fromList(buffer.sublist(0, count));
  buffer.removeRange(0, count);
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('model dan JSON', () {
    test('fromJson menangani bentuk benar, jenis tak dikenal, port teks, dan bukan daftar', () {
      final local = Forward.fromJson({
        'type': 'local',
        'bindHost': '127.0.0.1',
        'bindPort': 5432,
        'host': 'localhost',
        'port': 5432,
      });
      expect(local, isNotNull);
      expect(local!.type, ForwardType.local);
      expect(local.bindHost, '127.0.0.1');
      expect(local.bindPort, 5432);
      expect(local.host, 'localhost');
      expect(local.port, 5432);
      expect(local.toJson(), {
        'type': 'local',
        'bindHost': '127.0.0.1',
        'bindPort': 5432,
        'host': 'localhost',
        'port': 5432,
      });

      final remote = Forward.fromJson({
        'type': 'remote',
        'bindPort': 8080,
        'host': '[::1]',
        'port': 3000,
      });
      expect(remote, isNotNull);
      expect(remote!.type, ForwardType.remote);
      expect(remote.bindHost, '127.0.0.1');
      expect(remote.host, '::1');
      expect(remote.targetAddress, '[::1]:3000');

      final dynamicRule = Forward.fromJson({
        'type': 'dynamic',
        'bindHost': '127.0.0.1',
        'bindPort': 1080,
      });
      expect(dynamicRule, isNotNull);
      expect(dynamicRule!.type, ForwardType.socks);
      expect(dynamicRule.toJson(), {
        'type': 'dynamic',
        'bindHost': '127.0.0.1',
        'bindPort': 1080,
      });
      expect(dynamicRule.toJson().containsKey('host'), isFalse);
      expect(dynamicRule.toJson().containsKey('port'), isFalse);

      // Jenis tak dikenal, port berupa teks, port di luar rentang, atau bukan peta.
      expect(
        Forward.fromJson({
          'type': 'unix',
          'bindHost': '127.0.0.1',
          'bindPort': 8080,
          'host': 'localhost',
          'port': 80,
        }),
        isNull,
      );
      expect(
        Forward.fromJson({
          'type': 'local',
          'bindHost': '127.0.0.1',
          'bindPort': '5432',
          'host': 'localhost',
          'port': 5432,
        }),
        isNull,
      );
      expect(
        Forward.fromJson({
          'type': 'local',
          'bindHost': '127.0.0.1',
          'bindPort': 5432,
          'host': 'localhost',
          'port': '5432',
        }),
        isNull,
      );
      expect(
        Forward.fromJson({
          'type': 'local',
          'bindPort': 70000,
          'host': 'localhost',
          'port': 80,
        }),
        isNull,
      );
      expect(Forward.fromJson('bukan peta'), isNull);

      // Bukan daftar pada Host.extra['forwards'] dibaca sebagai kosong.
      final badHost = Host(
        id: 'h1',
        label: 'srv',
        address: '10.0.0.1',
        username: 'u',
        extra: {'forwards': 'bukan daftar'},
      );
      expect(badHost.forwards, isEmpty);

      // Brankas lama (extra == null) juga aman.
      final oldHost = Host(
        id: 'h2',
        label: 'srv',
        address: '10.0.0.1',
        username: 'u',
        extra: null,
      );
      expect(oldHost.forwards, isEmpty);

      // Campuran item valid dan rusak dalam daftar: hanya yang valid terbaca.
      final mixed = Forward.parseList([
        local.toJson(),
        {'type': 'aneh', 'bindPort': 1234},
        {'type': 'local', 'bindPort': '999', 'host': 'a', 'port': 1},
        dynamicRule.toJson(),
      ]);
      expect(mixed, [local, dynamicRule]);
    });

    test('pemecahan alamat tujuan termasuk IPv6 dan deteksi loopback', () {
      expect(parseTargetAddress('localhost:5432'), (
        host: 'localhost',
        port: 5432,
      ));
      expect(parseTargetAddress('5432'), (host: 'localhost', port: 5432));
      expect(parseTargetAddress('[::1]:5432'), (host: '::1', port: 5432));
      expect(parseTargetAddress('[2001:db8::1]:443'), (
        host: '2001:db8::1',
        port: 443,
      ));
      expect(parseTargetAddress('::1:5432'), isNull);
      expect(parseTargetAddress('[::1]'), isNull);
      expect(parseTargetAddress('localhost:0'), isNull);
      expect(parseTargetAddress('localhost:70000'), isNull);
      expect(parseTargetAddress(''), isNull);

      expect(isLoopbackHost('127.0.0.1'), isTrue);
      expect(isLoopbackHost('localhost'), isTrue);
      expect(isLoopbackHost('::1'), isTrue);
      expect(isLoopbackHost('[::1]'), isTrue);
      expect(isLoopbackHost(''), isTrue);
      expect(isLoopbackHost('0.0.0.0'), isFalse);
      expect(isLoopbackHost('::'), isFalse);
      expect(isLoopbackHost('192.168.1.10'), isFalse);
      expect(isLoopbackHost('*'), isFalse);

      // Bentrok sisi, alamat, dan port.
      final a = Forward(
        type: ForwardType.local,
        bindPort: 8080,
        host: 'localhost',
        port: 80,
      );
      final b = Forward(type: ForwardType.socks, bindPort: 8080);
      final c = Forward(
        type: ForwardType.remote,
        bindPort: 8080,
        host: 'localhost',
        port: 80,
      );
      expect(a.conflictsWith(b), isTrue);
      expect(a.conflictsWith(c), isFalse);
    });
  });

  group('SSH sungguhan', () {
    final skip = TestSshServer.missing;
    late TestSshServer server;
    late Vault vault;
    late Directory dir;
    if (skip == null) {
      setUpAll(() async => server = await TestSshServer.start());
      tearDownAll(() => server.dispose());
    }
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('sambung_fwd');
      vault = await Vault.create(File('${dir.path}/v.json'), 'p', kdf: _fast);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    SshSession openSession(Host host) => SshSession(
      host,
      vault,
      (_, _, _) async => false,
      (_, _, {echo = false}) async => null,
    );

    Future<void> until(
      bool Function() done, {
      String? reason,
      int maxSteps = 200,
    }) async {
      for (var i = 0; i < maxSteps && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue, reason: reason);
    }

    test('local: data bolak-balik lewat port lokal', () async {
      final echo = await _startEchoServer();
      addTearDown(echo.close);
      final localPort = await _freePort();
      final rule = Forward(
        type: ForwardType.local,
        bindHost: '127.0.0.1',
        bindPort: localPort,
        host: '127.0.0.1',
        port: echo.port,
      );
      final s = openSession(
        server.host(
          'loc',
          extra: {
            'forwards': [rule.toJson()],
          },
        ),
      );
      addTearDown(() async {
        s.release();
        await s.forwards.settled;
      });
      await until(
        () => s.forwards.openCount == 1,
        reason: 'port lokal terbuka',
      );

      final sock = await Socket.connect('127.0.0.1', localPort);
      addTearDown(sock.destroy);
      sock.add(utf8.encode('halo-lokal'));
      await sock.flush();
      final reply = utf8.decode(await sock.first);
      expect(reply, 'echo:halo-lokal');
    }, skip: skip);

    test('remote: data dari sisi server sampai ke layanan lokal', () async {
      final echo = await _startEchoServer();
      addTearDown(echo.close);
      final remotePort = await _freePort();
      final rule = Forward(
        type: ForwardType.remote,
        bindHost: '127.0.0.1',
        bindPort: remotePort,
        host: '127.0.0.1',
        port: echo.port,
      );
      final s = openSession(
        server.host(
          'rem',
          extra: {
            'forwards': [rule.toJson()],
          },
        ),
      );
      addTearDown(() async {
        s.release();
        await s.forwards.settled;
      });
      await until(
        () => s.forwards.openCount == 1,
        reason: 'port remote terbuka',
      );

      final sock = await Socket.connect('127.0.0.1', remotePort);
      addTearDown(sock.destroy);
      sock.add(utf8.encode('halo-remote'));
      await sock.flush();
      final reply = utf8.decode(await sock.first);
      expect(reply, 'echo:halo-remote');
    }, skip: skip);

    test('dynamic: jabat tangan SOCKS5 lalu data bolak-balik', () async {
      final echo = await _startEchoServer();
      addTearDown(echo.close);
      final socksPort = await _freePort();
      final rule = Forward(
        type: ForwardType.socks,
        bindHost: '127.0.0.1',
        bindPort: socksPort,
      );
      final s = openSession(
        server.host(
          'dyn',
          extra: {
            'forwards': [rule.toJson()],
          },
        ),
      );
      addTearDown(() async {
        s.release();
        await s.forwards.settled;
      });
      await until(() => s.forwards.openCount == 1, reason: 'proxy SOCKS5 buka');

      final sock = await Socket.connect('127.0.0.1', socksPort);
      addTearDown(sock.destroy);
      final reader = StreamIterator(sock);
      final buf = <int>[];

      // Salam SOCKS5: versi 5, 1 metode, tanpa autentikasi (0x00).
      sock.add([0x05, 0x01, 0x00]);
      await sock.flush();
      expect(await _readExact(reader, buf, 2), [0x05, 0x00]);

      // Permintaan CONNECT ke 127.0.0.1:<echo.port>.
      sock.add([
        0x05,
        0x01,
        0x00,
        0x01,
        127,
        0,
        0,
        1,
        (echo.port >> 8) & 0xff,
        echo.port & 0xff,
      ]);
      await sock.flush();
      final connectReply = await _readExact(reader, buf, 10);
      expect(connectReply[0], 0x05);
      expect(connectReply[1], 0x00);

      // Kirim data lewat terowongan SOCKS5.
      sock.add(utf8.encode('halo-socks'));
      await sock.flush();
      final echoed = utf8.decode(
        await _readExact(reader, buf, 'echo:halo-socks'.length),
      );
      expect(echoed, 'echo:halo-socks');
      await reader.cancel();
    }, skip: skip);

    test('port sudah dipakai: aturan itu gagal, aturan lain dan terminal tetap jalan', () async {
      final echo = await _startEchoServer();
      addTearDown(echo.close);
      // Blokir satu port dengan soket program lain.
      final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(occupied.close);
      final goodPort = await _freePort();

      final badRule = Forward(
        type: ForwardType.local,
        bindPort: occupied.port,
        host: '127.0.0.1',
        port: echo.port,
      );
      final goodRule = Forward(
        type: ForwardType.local,
        bindPort: goodPort,
        host: '127.0.0.1',
        port: echo.port,
      );

      final s = openSession(
        server.host(
          'mix',
          extra: {
            'forwards': [badRule.toJson(), goodRule.toJson()],
          },
        ),
      );
      addTearDown(() async {
        s.release();
        await s.forwards.settled;
      });

      await until(
        () =>
            s.forwards.entries.length == 2 &&
            s.forwards.entries.every(
              (e) =>
                  e.status == ForwardStatus.open ||
                  e.status == ForwardStatus.failed,
            ),
      );
      expect(s.status, SessionStatus.connected);
      expect(s.forwards.entries[0].status, ForwardStatus.failed);
      expect(
        s.forwards.entries[0].error!(Language.id.strings),
        contains('program lain'),
      );
      expect(
        s.forwards.entries[0].error!(Language.en.strings),
        contains('another program'),
      );
      expect(s.forwards.entries[1].status, ForwardStatus.open);

      // Aturan kedua tetap mengalirkan data.
      final sock = await Socket.connect('127.0.0.1', goodPort);
      addTearDown(sock.destroy);
      sock.add(utf8.encode('aman'));
      await sock.flush();
      expect(utf8.decode(await sock.first), 'echo:aman');

      // Terminal tetap jalan normal.
      s.type('echo tetap-jalan\r');
      await until(() => s.terminal.buffer.getText().contains('tetap-jalan'));
    }, skip: skip);

    test(
      'dua sesi ke host sama berebut port: sesi kedua memberi tahu tanpa crash',
      () async {
        final echo = await _startEchoServer();
        addTearDown(echo.close);
        final localPort = await _freePort();
        final rule = Forward(
          type: ForwardType.local,
          bindPort: localPort,
          host: '127.0.0.1',
          port: echo.port,
        );
        final host = server.host(
          'dup',
          extra: {
            'forwards': [rule.toJson()],
          },
        );
        final s1 = openSession(host);
        addTearDown(() async {
          s1.release();
          await s1.forwards.settled;
        });
        await until(() => s1.forwards.openCount == 1);

        final s2 = openSession(host);
        addTearDown(() async {
          s2.release();
          await s2.forwards.settled;
        });
        await until(
          () =>
              s2.forwards.entries.length == 1 &&
              s2.forwards.entries.first.status == ForwardStatus.failed,
        );
        expect(s2.status, SessionStatus.connected);
        expect(
          s2.forwards.entries.first.error!(Language.id.strings),
          contains('sesi lain dari Sambung'),
        );
        expect(
          s2.forwards.entries.first.error!(Language.en.strings),
          contains('another Sambung session'),
        );
        expect(s1.forwards.openCount, 1);
      },
      skip: skip,
    );

    test('tujuan mati: port tetap terbuka dan ada catatannya', () async {
      final localPort = await _freePort();
      final deadPort = await _freePort();
      final rule = Forward(
        type: ForwardType.local,
        bindPort: localPort,
        host: '127.0.0.1',
        port: deadPort,
      );
      final s = openSession(
        server.host(
          'dead',
          extra: {
            'forwards': [rule.toJson()],
          },
        ),
      );
      addTearDown(() async {
        s.release();
        await s.forwards.settled;
      });
      await until(() => s.forwards.openCount == 1);

      // Sambung ke port yang tujuannya mati.
      final sock = await Socket.connect('127.0.0.1', localPort);
      sock.add(utf8.encode('ping'));
      await sock.flush().catchError((_) {});
      await sock.drain<void>().catchError((_) {});
      sock.destroy();

      await until(
        () => s.forwards.entries.first.note != null,
        reason: 'catatan koneksi gagal harus muncul',
      );
      expect(s.forwards.entries.first.status, ForwardStatus.open);
      expect(
        s.forwards.entries.first.note!(Language.en.strings),
        contains('127.0.0.1:$deadPort'),
      );
      expect(s.status, SessionStatus.connected);
    }, skip: skip);

    test('setelah sesi ditutup, port bisa langsung di-bind lagi', () async {
      final echo = await _startEchoServer();
      addTearDown(echo.close);
      final localPort = await _freePort();
      final rule = Forward(
        type: ForwardType.local,
        bindPort: localPort,
        host: '127.0.0.1',
        port: echo.port,
      );
      final s = openSession(
        server.host(
          'close',
          extra: {
            'forwards': [rule.toJson()],
          },
        ),
      );
      await until(() => s.forwards.openCount == 1);

      s.release();
      await s.forwards.settled;
      expect(s.forwards.openCount, 0);

      // Port langsung bisa dipakai lagi tanpa EADDRINUSE.
      final rebound = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        localPort,
      );
      await rebound.close();
    }, skip: skip);

    test('setelah dropConnections() dan reconnect(), port tersimpan dan sementara terbuka lagi', () async {
      final echo = await _startEchoServer();
      addTearDown(echo.close);
      final savedPort = await _freePort();
      final tempPort = await _freePort();
      final savedRule = Forward(
        type: ForwardType.local,
        bindPort: savedPort,
        host: '127.0.0.1',
        port: echo.port,
      );
      final tempRule = Forward(
        type: ForwardType.local,
        bindPort: tempPort,
        host: '127.0.0.1',
        port: echo.port,
      );
      final s = openSession(
        server.host(
          'rec',
          extra: {
            'forwards': [savedRule.toJson()],
          },
        ),
      );
      addTearDown(() async {
        s.release();
        await s.forwards.settled;
      });
      await until(() => s.forwards.openCount == 1);

      // Tambah port sementara di sesi aktif.
      await s.forwards.addTemporary(tempRule);
      await until(() => s.forwards.openCount == 2);

      // Putus koneksi, pastikan port berhenti.
      await server.dropConnections();
      await until(() => s.status == SessionStatus.ended);
      await s.forwards.settled;
      expect(s.forwards.openCount, 0);

      // Sambung ulang: kedua port (tersimpan & sementara) terbuka lagi.
      s.reconnect();
      await until(() => s.status == SessionStatus.connected);
      await until(
        () => s.forwards.openCount == 2,
        reason: 'kedua port harus terbuka lagi saat sambung ulang',
      );

      for (final port in [savedPort, tempPort]) {
        final sock = await Socket.connect('127.0.0.1', port);
        sock.add(utf8.encode('lagi-$port'));
        await sock.flush();
        expect(utf8.decode(await sock.first), 'echo:lagi-$port');
        sock.destroy();
      }
    }, skip: skip);

    test('server menolak remote forward menampilkan pesan AllowTcpForwarding / GatewayPorts', () async {
      final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(occupied.close);
      final rule = Forward(
        type: ForwardType.remote,
        bindHost: '127.0.0.1',
        bindPort: occupied.port,
        host: '127.0.0.1',
        port: 8080,
      );
      final s = openSession(
        server.host(
          'refused',
          extra: {
            'forwards': [rule.toJson()],
          },
        ),
      );
      addTearDown(() async {
        s.release();
        await s.forwards.settled;
      });
      await until(
        () =>
            s.forwards.entries.length == 1 &&
            s.forwards.entries.first.status == ForwardStatus.failed,
      );
      expect(s.status, SessionStatus.connected);
      expect(
        s.forwards.entries.first.error!(Language.id.strings),
        allOf(contains('AllowTcpForwarding'), contains('GatewayPorts')),
      );
      expect(
        s.forwards.entries.first.error!(Language.en.strings),
        allOf(contains('AllowTcpForwarding'), contains('GatewayPorts')),
      );
    }, skip: skip);

    test(
      'setelah sesi berakhir lewat exit, port bisa langsung di-bind lagi',
      () async {
        final echo = await _startEchoServer();
        addTearDown(echo.close);
        final localPort = await _freePort();
        final rule = Forward(
          type: ForwardType.local,
          bindPort: localPort,
          host: '127.0.0.1',
          port: echo.port,
        );
        final s = openSession(
          server.host(
            'exit',
            extra: {
              'forwards': [rule.toJson()],
            },
          ),
        );
        addTearDown(() async {
          s.release();
          await s.forwards.settled;
        });
        await until(() => s.forwards.openCount == 1);

        s.type('exit\r');
        await until(() => s.status == SessionStatus.ended);
        await until(() => s.forwards.openCount == 0);
        await s.forwards.settled;

        final rebound = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          localPort,
        );
        await rebound.close();
      },
      skip: skip,
    );

    test(
      'stop() saat open() belum selesai tidak menyisakan port terbuka',
      () async {
        final echo = await _startEchoServer();
        addTearDown(echo.close);
        final localPort = await _freePort();
        final s = openSession(server.host('race'));
        addTearDown(() async {
          s.release();
          await s.forwards.settled;
        });
        await until(() => s.status == SessionStatus.connected);

        final rule = Forward(
          type: ForwardType.local,
          bindPort: localPort,
          host: '127.0.0.1',
          port: echo.port,
        );
        final opening = s.forwards.open(s.client!, [rule]);
        final stopping = s.forwards.stop();
        await Future.wait([opening, stopping]);
        await s.forwards.settled;

        expect(s.forwards.openCount, 0);
        final rebound = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          localPort,
        );
        await rebound.close();
      },
      skip: skip,
    );
  });

  group('formulir dan panel tampilan', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('sambung_fwd_ui');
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

    Future<void> pumpDialogHost(
      WidgetTester tester, {
      required Size size,
      required Brightness brightness,
      required Language language,
      double textScale = 1,
      Host? host,
      required ValueChanged<HostResult?> onResult,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(brightness),
          locale: language.locale,
          localizationsDelegates: const [
            Strings.delegate,
            // ignore: deprecated_member_use
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            // ignore: deprecated_member_use
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [for (final l in Language.values) l.locale],
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  onResult(await HostDialog.show(context, host: host));
                },
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'formulir: tambah, ubah, hapus, validasi, peringatan alamat terbuka, dan extra lain tetap ada',
      (tester) async {
        final tr = Language.id.strings;
        HostResult? saved;
        final initial = Host(
          id: 'h-1',
          label: 'Web',
          address: '10.0.0.5',
          username: 'admin',
          extra: const {'startup': 'ls', 'lain': 42},
        );
        await pumpDialogHost(
          tester,
          size: const Size(1280, 900),
          brightness: Brightness.dark,
          language: Language.id,
          host: initial,
          onResult: (r) => saved = r,
        );

        // Bagian Port tertutup bila kosong.
        final portSectionTitle = find.descendant(
          of: find.byType(ForwardsSection),
          matching: find.text(tr.forwardsTitle),
        );
        expect(portSectionTitle, findsOneWidget);
        expect(find.text(tr.forwardsAdd), findsNothing);

        // Buka bagian Port lalu klik Tambah port.
        await tester.ensureVisible(portSectionTitle);
        await tester.tap(portSectionTitle);
        await tester.pumpAndSettle();
        expect(find.text(tr.forwardsAdd), findsOneWidget);

        await tester.ensureVisible(find.text(tr.forwardsAdd));
        await tester.tap(find.text(tr.forwardsAdd));
        await tester.pumpAndSettle();

        // Penjelasan ketiga jenis tampil dengan kalimat biasa.
        expect(find.text(tr.forwardsDescLocal), findsOneWidget);
        expect(find.text(tr.forwardsDescRemote), findsOneWidget);
        expect(find.text(tr.forwardsDescSocks), findsOneWidget);

        // Validasi port di luar rentang & tujuan tidak valid.
        final portField = find.widgetWithText(
          TextFormField,
          tr.forwardsListenPort,
        );
        final targetField = find.widgetWithText(
          TextFormField,
          tr.forwardsTargetLocal,
        );
        await tester.enterText(portField, '70000');
        await tester.enterText(targetField, 'salah');
        await tester.tap(find.text(tr.save).last);
        await tester.pumpAndSettle();
        expect(find.text(tr.portRange), findsOneWidget);
        expect(find.text(tr.forwardsBadTarget), findsOneWidget);

        // Port di bawah 1024 menampilkan catatan izin khusus.
        await tester.enterText(portField, '80');
        await tester.pumpAndSettle();
        expect(find.text(tr.forwardsLowPortNote), findsOneWidget);

        // Buka Lanjutan, ubah alamat dengar ke 0.0.0.0 -> peringatan jaringan muncul.
        await tester.ensureVisible(find.text(tr.forwardsAdvanced));
        await tester.tap(find.text(tr.forwardsAdvanced));
        await tester.pumpAndSettle();
        final bindField = find.widgetWithText(
          TextFormField,
          tr.forwardsBindHost,
        );
        expect(
          tester.widget<TextFormField>(bindField).controller?.text,
          '127.0.0.1',
        );
        await tester.enterText(bindField, '0.0.0.0');
        await tester.pumpAndSettle();
        expect(find.text(tr.forwardsPublicWarning), findsOneWidget);

        // Kembalikan ke 127.0.0.1, pakai port 5432 dan tujuan IPv6 [::1]:5432.
        await tester.enterText(bindField, '127.0.0.1');
        await tester.enterText(portField, '5432');
        await tester.enterText(targetField, '[::1]:5432');
        await tester.pumpAndSettle();
        expect(find.text(tr.forwardsPublicWarning), findsNothing);
        await tester.tap(find.text(tr.save).last);
        await tester.pumpAndSettle();

        expect(find.text('127.0.0.1:5432 → [::1]:5432'), findsOneWidget);

        // Tambah aturan kedua dengan sisi, alamat, dan port sama -> ditolak validasi.
        await tester.ensureVisible(find.text(tr.forwardsAdd));
        await tester.tap(find.text(tr.forwardsAdd));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, tr.forwardsListenPort),
          '5432',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, tr.forwardsTargetLocal),
          'localhost:9999',
        );
        await tester.tap(find.text(tr.save).last);
        await tester.pumpAndSettle();
        expect(find.text(tr.forwardsDuplicate), findsOneWidget);

        // Ganti ke SOCKS5 dengan port berbeda 1080 lalu simpan.
        await tester.tap(find.text(tr.forwardsTypeSocks));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, tr.forwardsListenPort),
          '1080',
        );
        await tester.tap(find.text(tr.save).last);
        await tester.pumpAndSettle();
        expect(find.text('127.0.0.1:1080'), findsOneWidget);

        // Ubah aturan pertama ke port 5433.
        await tester.tap(find.byTooltip(tr.forwardsEditRule).first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, tr.forwardsListenPort),
          '5433',
        );
        await tester.tap(find.text(tr.save).last);
        await tester.pumpAndSettle();
        expect(find.text('127.0.0.1:5433 → [::1]:5432'), findsOneWidget);

        // Hapus aturan kedua (SOCKS5).
        await tester.tap(find.byTooltip(tr.forwardsDeleteRule).last);
        await tester.pumpAndSettle();
        expect(find.text('127.0.0.1:1080'), findsNothing);

        // Simpan formulir host dan pastikan kunci lain di extra tetap ada.
        await tester.tap(find.text(tr.save).first);
        await tester.pumpAndSettle();
        expect(saved, isNotNull);
        expect(saved!.host.extra?['startup'], 'ls');
        expect(saved!.host.extra?['lain'], 42);
        expect(saved!.host.forwards, [
          Forward(
            type: ForwardType.local,
            bindHost: '127.0.0.1',
            bindPort: 5433,
            host: '::1',
            port: 5432,
          ),
        ]);
      },
    );

    testWidgets('menghapus semua aturan menghapus kunci forwards dari extra', (
      tester,
    ) async {
      final tr = Language.en.strings;
      HostResult? saved;
      final initial = Host(
        id: 'h-2',
        label: 'DB',
        address: '10.0.0.6',
        username: 'admin',
        extra: {
          'startup': 'pwd',
          'forwards': [
            Forward(type: ForwardType.socks, bindPort: 1080).toJson(),
          ],
        },
      );
      await pumpDialogHost(
        tester,
        size: const Size(1280, 900),
        brightness: Brightness.light,
        language: Language.en,
        host: initial,
        onResult: (r) => saved = r,
      );

      // Sudah terbuka otomatis karena ada aturan.
      expect(find.text('127.0.0.1:1080'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip(tr.forwardsDeleteRule));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.forwardsDeleteRule));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.save));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.host.extra?.containsKey('forwards'), isFalse);
      expect(saved!.host.extra?['startup'], 'pwd');
    });

    for (final config in [
      (size: const Size(1280, 800), lang: Language.en, bright: Brightness.dark),
      (size: const Size(390, 844), lang: Language.id, bright: Brightness.light),
    ]) {
      testWidgets(
        'tampilan formulir rapi pada ${config.size.width.toInt()}px, ${config.lang.name}, ${config.bright.name}, teks 1.5x',
        (tester) async {
          final tr = config.lang.strings;
          final host = Host(
            id: 'h-scale',
            label: 'Server',
            address: '10.0.0.9',
            username: 'u',
            extra: {
              'forwards': [
                Forward(
                  type: ForwardType.local,
                  bindHost: '0.0.0.0',
                  bindPort: 80,
                  host: 'localhost',
                  port: 8080,
                ).toJson(),
              ],
            },
          );
          await pumpDialogHost(
            tester,
            size: config.size,
            brightness: config.bright,
            language: config.lang,
            textScale: 1.5,
            host: host,
            onResult: (_) {},
          );
          expect(tester.takeException(), isNull);
          expect(find.text(tr.forwardsPublicWarning), findsOneWidget);

          await tester.ensureVisible(find.text(tr.forwardsAdd));
          await tester.tap(find.text(tr.forwardsAdd));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text(tr.forwardsDescLocal), findsOneWidget);
          expect(find.text(tr.forwardsDescRemote), findsOneWidget);
          expect(find.text(tr.forwardsDescSocks), findsOneWidget);
        },
      );
    }

    testWidgets(
      'panel Port dibuka dari menu tab dan palet di desktop, menu di HP, hanya untuk SSH',
      (tester) async {
        final skip = TestSshServer.missing;
        if (skip != null) return;
        late TestSshServer server;
        late ServerSocket echo;
        late int localPort;
        await tester.runAsync(() async {
          server = await TestSshServer.start();
          echo = await _startEchoServer();
          localPort = await _freePort();
        });
        addTearDown(() => echo.close());

        final rule = Forward(
          type: ForwardType.local,
          bindPort: localPort,
          host: '127.0.0.1',
          port: echo.port,
        );
        final host = server.host(
          'app',
          extra: {
            'forwards': [rule.toJson()],
          },
        );

        Future<void> runFor({
          required Size size,
          required Language language,
          required Brightness brightness,
        }) async {
          final tr = language.strings;
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final prefs = Prefs(File('${dir.path}/p_${language.name}.json'))
            ..quickUnlock = false
            ..language = language;
          final vault = (await tester.runAsync(() async {
            final v = await Vault.create(
              File('${dir.path}/v_${language.name}.json'),
              'p',
              kdf: _fast,
            );
            await v.put(host);
            return v;
          }))!;
          final sync = SyncService(vault, GitHub(clientId: '', appSlug: ''));
          addTearDown(sync.stop);

          await tester.pumpWidget(
            MaterialApp(
              theme: appTheme(brightness),
              locale: language.locale,
              localizationsDelegates: const [
                Strings.delegate,
                // ignore: deprecated_member_use
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                // ignore: deprecated_member_use
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: [for (final l in Language.values) l.locale],
              home: HomePage(sync: sync, prefs: prefs, onLock: () {}),
            ),
          );
          await tester.pumpAndSettle();

          // Buka sesi SSH dari daftar host.
          await tester.tap(find.text('app').hitTestable().first);
          await tester.pump();
          await tester.runAsync(() async {
            for (var i = 0; i < 100; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 50));
              await tester.pump();
              if (size.width >= narrowWidth) {
                final tips = tester
                    .widgetList<Tooltip>(find.byType(Tooltip))
                    .map((t) => t.message ?? '')
                    .toList();
                if (tips.any((m) => m.contains(tr.forwardsOpenCount(1)))) {
                  break;
                }
              } else if (i > 20) {
                break;
              }
            }
          });
          await tester.pump();

          if (size.width >= narrowWidth) {
            // Tooltip tab menampilkan jumlah port terbuka.
            final tips = tester
                .widgetList<Tooltip>(find.byType(Tooltip))
                .map((t) => t.message ?? '')
                .toList();
            expect(
              tips.any((m) => m.contains(tr.forwardsOpenCount(1))),
              isTrue,
              reason: 'tooltip tab harus menyebut jumlah port terbuka: $tips',
            );

            // Buka dari menu klik kanan tab.
            final closeBtn = find.byTooltip(tr.closeNamed('app'));
            final tabRow = find.ancestor(
              of: closeBtn,
              matching: find.byType(Row),
            );
            final tabLabel = find.descendant(
              of: tabRow.first,
              matching: find.text('app'),
            );
            final g = await tester.startGesture(
              tester.getCenter(tabLabel),
              kind: PointerDeviceKind.mouse,
              buttons: kSecondaryButton,
            );
            await tester.pump();
            await g.up();
            await tester.pump();
            expect(find.text(tr.forwardsTitle), findsOneWidget);
            await tester.tap(find.text(tr.forwardsTitle));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));

            // Panel menampilkan aturan terbuka, tombol hentikan, salin alamat, tambah sementara.
            expect(find.text(tr.forwardsStatusOpen), findsOneWidget);
            expect(find.text(tr.forwardsStop), findsOneWidget);
            expect(find.text(tr.forwardsCopyAddress), findsOneWidget);
            expect(find.text(tr.forwardsAddTemporary), findsOneWidget);

            // Salin alamat dan cek umpan balik.
            String? copied;
            tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
              SystemChannels.platform,
              (call) async {
                if (call.method == 'Clipboard.setData') {
                  copied = (call.arguments as Map)['text'] as String?;
                }
                return null;
              },
            );
            addTearDown(
              () => tester.binding.defaultBinaryMessenger
                  .setMockMethodCallHandler(SystemChannels.platform, null),
            );
            await tester.tap(find.text(tr.forwardsCopyAddress));
            await tester.pump();
            expect(copied, '127.0.0.1:$localPort');
            expect(find.text(tr.copied), findsOneWidget);

            // Tambah port sementara dari panel dan pastikan tidak tersimpan di host.
            final tempPort = (await tester.runAsync(_freePort))!;
            await tester.tap(find.text(tr.forwardsAddTemporary));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(find.text(tr.forwardsTypeSocks));
            await tester.pump();
            await tester.enterText(
              find.widgetWithText(TextFormField, tr.forwardsListenPort),
              '$tempPort',
            );
            await tester.tap(find.text(tr.save));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 250)),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(find.text(tr.forwardsTemporaryBadge), findsOneWidget);
            expect(vault.hosts.first.forwards, hasLength(1));

            // Hentikan lalu buka lagi.
            await tester.tap(find.text(tr.forwardsStop).first);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(find.text(tr.forwardsStatusStopped), findsOneWidget);
            expect(find.text(tr.forwardsStart), findsOneWidget);

            await tester.tap(find.text(tr.forwardsStart));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 250)),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(find.text(tr.forwardsStatusOpen), findsNWidgets(2));

            // Tutup panel lalu cek palet perintah.
            await tester.tap(find.text(tr.close));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));

            await tester.tap(
              find.byTooltip('${tr.searchAnything} (${appKeys}K)'),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            // Daftarnya bisa lebih panjang dari layar, jadi disaring dulu.
            await tester.enterText(
              find.byType(TextField).last,
              tr.forwardsTitle,
            );
            await tester.pump();
            expect(
              find.widgetWithText(ListTile, tr.forwardsTitle),
              findsOneWidget,
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));

            // Buka terminal lokal: menu Port TIDAK boleh ada di palet.
            await tester.tap(
              find.byTooltip('${tr.newLocalTerminal} (${appKeys}T)'),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(
              find.byTooltip('${tr.searchAnything} (${appKeys}K)'),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            expect(find.text(tr.forwardsTitle), findsNothing);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
          } else {
            // HP: buka dari menu sesi di AppBar.
            await tester.tap(find.byTooltip(tr.sessionMenu));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            expect(find.text(tr.forwardsTitle), findsOneWidget);
            await tester.tap(find.text(tr.forwardsTitle));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            expect(tester.takeException(), isNull);
            expect(find.text(tr.forwardsAddTemporary), findsOneWidget);
            await tester.tap(find.byTooltip(tr.close));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
          }

          dismissFastContextMenu();
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          debugDefaultTargetPlatformOverride = null;
        }

        try {
          await runFor(
            size: const Size(1280, 800),
            language: Language.en,
            brightness: Brightness.dark,
          );
          await runFor(
            size: const Size(390, 844),
            language: Language.id,
            brightness: Brightness.light,
          );
        } finally {
          await tester.runAsync(() => server.dispose());
        }
      },
    );
  });
}
