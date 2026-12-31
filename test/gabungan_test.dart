import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/forwards.dart';
import 'package:sambung/reconnect.dart';
import 'package:sambung/remote_files.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

import 'ssh_server.dart';

void main() {
  final skip = TestSshServer.missing;
  late TestSshServer a, b;
  late Vault vault;
  late Directory dir;
  final sessions = <SshSession>[];

  if (skip == null) {
    setUpAll(() async {
      a = await TestSshServer.start();
      b = await TestSshServer.start();
    });
    tearDownAll(() async {
      await a.dispose();
      await b.dispose();
    });
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('sambung_gabung');
    vault = await Vault.create(
      File('${dir.path}/v.json'),
      'p',
      kdf: const KdfParams(memory: 64, iterations: 1),
    );
  });
  tearDown(() {
    for (final s in sessions) {
      s.release();
    }
    sessions.clear();
    dir.deleteSync(recursive: true);
  });

  Future<void> until(bool Function() done, [String why = '']) async {
    final stop = DateTime.now().add(const Duration(seconds: 6));
    while (!done() && DateTime.now().isBefore(stop)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: why);
  }

  Future<int> freePort() async {
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final p = s.port;
    await s.close();
    return p;
  }

  Future<SshSession> open(Host host, {Duration? ping}) async {
    final s = SshSession(
      host,
      vault,
      (_, _, _) async => false,
      (_, _, {echo = false}) async => null,
    );
    s.configureReconnect(
      enabled: () => true,
      pingInterval: ping,
      pingTimeout: ping,
      policy: ReconnectPolicy(
        delays: const [Duration(milliseconds: 100)],
        maxElapsed: const Duration(seconds: 30),
        jitter: 0,
      ),
    );
    sessions.add(s);
    await until(() => s.status == SessionStatus.connected, '$s');
    return s;
  }

  Future<Host> put(Host h) async {
    await vault.put(h);
    return h;
  }

  Host copy(Host h, String id, {Map<String, dynamic>? extra, String? print}) =>
      Host(
        id: id,
        label: id,
        address: h.address,
        port: h.port,
        username: h.username,
        privateKey: h.privateKey,
        fingerprint: print ?? h.fingerprint,
        extra: extra,
      );

  Future<String> echo(int port) async {
    final sock = await Socket.connect('127.0.0.1', port);
    sock.add(utf8.encode('halo'));
    final got = await sock.cast<List<int>>().transform(utf8.decoder).first;
    sock.destroy();
    return got;
  }

  test('jump + perintah awal + port, putus lalu tersambung sendiri', () async {
    final target = await ServerSocket.bind('127.0.0.1', 0);
    target.listen((s) => s.listen(s.add, onError: (_) {}));
    final local = await freePort(), remote = await freePort();
    final log = File('${dir.path}/awal');
    await put(copy(a.host('x'), 'jump'));
    final h = await put(
      copy(
        b.host('x'),
        'tujuan',
        extra: {
          'jump': 'jump',
          'startup': 'echo jalan >> ${log.path}',
          'forwards': [
            for (final (t, p) in [('local', local), ('remote', remote)])
              {
                'type': t,
                'bindHost': '127.0.0.1',
                'bindPort': p,
                'host': '127.0.0.1',
                'port': target.port,
              },
          ],
        },
      ),
    );
    final s = await open(h);
    int runs() => log.existsSync() ? log.readAsLinesSync().length : 0;
    await until(() => runs() == 1 && s.forwards.openCount == 2, 'awal');
    for (var i = 2; i <= 3; i++) {
      await (i == 2 ? a : b).dropConnections();
      await until(() => s.status == SessionStatus.waiting, 'menunggu');
      await until(() => s.status == SessionStatus.connected, 'lagi');
      await until(() => runs() == i, 'perintah awal ke-$i');
      await until(() => s.forwards.openCount == 2, 'port ke-$i');
      expect(await echo(local), 'halo');
      expect(await echo(remote), 'halo');
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(runs(), 3);
    s.release();
    await s.forwards.settled;
    await (await ServerSocket.bind('127.0.0.1', local)).close();
    await target.close();
  }, skip: skip);

  for (final (name, print, key) in <(String, String, String)>[
    ('sidik jari jump berubah', 'SHA256:lain', 'sama'),
    ('login jump ditolak', '', ''),
  ]) {
    test('$name saat menunggu: berhenti dan menyebut jump', () async {
      final j = await put(copy(a.host('x'), 'jump'));
      final h = await put(copy(b.host('x'), 'tujuan', extra: {'jump': 'jump'}));
      final s = await open(h);
      await a.stop();
      await until(() => s.status == SessionStatus.waiting);
      await vault.put(
        Host(
          id: 'jump',
          label: 'jump',
          address: j.address,
          port: j.port,
          username: j.username,
          password: 'salah',
          privateKey: key.isEmpty ? '' : j.privateKey,
          fingerprint: print.isEmpty ? j.fingerprint : print,
        ),
      );
      await a.resume();
      await until(() => s.status == SessionStatus.failed, '${s.status}');
      expect(s.message!(Language.id.strings), contains('jump'));
      expect(s.hasActiveTimer, isFalse);
    }, skip: skip);
  }

  test('jump dihapus saat menunggu: berhenti dan menjelaskan', () async {
    await put(copy(a.host('x'), 'jump'));
    final h = await put(copy(b.host('x'), 'tujuan', extra: {'jump': 'jump'}));
    final s = await open(h);
    await a.stop();
    await until(() => s.status == SessionStatus.waiting);
    await vault.remove('jump');
    await a.resume();
    await until(() => s.status == SessionStatus.failed, '${s.status}');
  }, skip: skip);

  test('jaringan hilang diam-diam: port remote terbuka lagi', () async {
    final delays = PortForwards.retryDelays;
    PortForwards.retryDelays = const [Duration(milliseconds: 300)];
    addTearDown(() => PortForwards.retryDelays = delays);
    final remote = await freePort();
    final target = await ServerSocket.bind('127.0.0.1', 0);
    target.listen((s) => s.listen(s.add, onError: (_) {}));
    final h = await put(
      copy(
        a.host('x'),
        'diam',
        extra: {
          'forwards': [
            {
              'type': 'remote',
              'bindHost': '127.0.0.1',
              'bindPort': remote,
              'host': '127.0.0.1',
              'port': target.port,
            },
          ],
        },
      ),
    );
    final s = await open(h, ping: const Duration(milliseconds: 300));
    await until(() => s.forwards.openCount == 1);
    // Proses server dibekukan: soket tetap ada, tetapi tidak menjawab.
    final frozen = <int>[];
    final all = await Process.run('ps', ['-eo', 'pid,args']);
    for (final line in LineSplitter.split(all.stdout as String)) {
      if (RegExp(r'sshd(-session)?: ').hasMatch(line) &&
          !line.contains('listener') &&
          !line.contains('priv')) {
        final pid = int.parse(line.trim().split(' ').first);
        if (Process.killPid(pid, ProcessSignal.sigstop)) frozen.add(pid);
      }
    }
    expect(frozen, isNotEmpty);
    try {
      await until(() => s.status == SessionStatus.waiting, 'terdeteksi');
      await until(() => s.status == SessionStatus.connected, 'tersambung');
      await until(
        () => s.forwards.entries.single.status == ForwardStatus.failed,
      );
      expect(
        s.forwards.entries.single.error!(Language.id.strings),
        Language.id.strings.forwardsHeldByOldConnection,
      );
    } finally {
      for (final pid in frozen) {
        Process.killPid(pid, ProcessSignal.sigcont);
      }
    }
    await until(() => s.forwards.openCount == 1, 'port remote pulih');
    await target.close();
  }, skip: skip);

  test('unggah Ganti menjaga izin berkas lama', () async {
    final s = await open(await put(copy(a.host('x'), 'izin')));
    final files = await SftpRemoteFiles.open(s.client!);
    final old = File('${dir.path}/deploy.sh')..writeAsStringSync('lama');
    await Process.run('chmod', ['700', old.path]);
    final src = File('${dir.path}/baru')..writeAsStringSync('baru');
    await files.upload(src, old.path, onProgress: (_, _) {});
    expect(old.readAsStringSync(), 'baru');
    expect((old.statSync().mode & 0x1ff).toRadixString(8), '700');
  }, skip: skip);

  test('unggah Ganti pada tautan simbolis mengisi tujuannya', () async {
    final s = await open(await put(copy(a.host('x'), 'taut')));
    final files = await SftpRemoteFiles.open(s.client!);
    final real = File('${dir.path}/asli.conf')..writeAsStringSync('lama');
    final link = Link('${dir.path}/taut.conf')..createSync(real.path);
    final src = File('${dir.path}/baru')..writeAsStringSync('baru');
    await files.upload(src, link.path, onProgress: (_, _) {});
    expect(FileSystemEntity.isLinkSync(link.path), isTrue);
    expect(real.readAsStringSync(), 'baru');
  }, skip: skip);

  test('nama yang sudah dipesan antrean dianggap bentrok', () async {
    final s = await open(await put(copy(a.host('x'), 'pesan')));
    final files = await SftpRemoteFiles.open(s.client!);
    var asked = 0;
    final path = await resolveUploadTarget(files, dir.path, 'baru.txt', (
      _,
    ) async {
      asked++;
      return ConflictChoice.keepBoth;
    }, taken: (p) => p == '${dir.path}/baru.txt');
    expect(asked, 1);
    expect(path, '${dir.path}/baru (2).txt');
  }, skip: skip);

  test('file baru biasa dan tautan rusak tetap bisa diunggah', () async {
    final s = await open(await put(copy(a.host('x'), 'biasa')));
    final files = await SftpRemoteFiles.open(s.client!);
    final src = File('${dir.path}/baru')..writeAsStringSync('baru');
    Link('${dir.path}/rusak').createSync('${dir.path}/tidak-ada');
    for (final name in ['belum-ada', 'rusak']) {
      await files.upload(src, '${dir.path}/$name', onProgress: (_, _) {});
      expect(File('${dir.path}/$name').readAsStringSync(), 'baru');
    }
  }, skip: skip);

  for (final how in ['putus', 'tab ditutup', 'dibatalkan']) {
    test('unduh $how di tengah: berhenti, tanpa sisa', () async {
      final s = await open(await put(copy(a.host('x'), 'unduh')));
      final files = await SftpRemoteFiles.open(s.client!);
      final big = File('${dir.path}/besar');
      final raf = big.openSync(mode: FileMode.write)
        ..truncateSync(300 * 1024 * 1024);
      raf.closeSync();
      final out = Directory('${dir.path}/unduhan')..createSync();
      final cancel = CancelToken();
      final started = Completer<void>();
      final job = files.download(
        big.path,
        File('${out.path}/besar'),
        cancel: cancel,
        onProgress: (n, _) {
          if (n > 1 << 20 && !started.isCompleted) started.complete();
        },
      );
      final failed = expectLater(job, throwsA(anything));
      await started.future;
      switch (how) {
        case 'putus':
          await a.dropConnections();
        case 'tab ditutup':
          s.release();
        default:
          cancel.cancel();
      }
      await failed.timeout(const Duration(seconds: 5));
      expect(out.listSync(), isEmpty);
    }, skip: skip);
  }
}
