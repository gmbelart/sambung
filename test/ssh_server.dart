import 'dart:convert';
import 'dart:io';

import 'package:sambung/vault.dart';

/// sshd asli di komputer ini, di port acak, hanya untuk tes. Loginnya memakai
/// kunci sementara, jadi tidak menyentuh setelan ssh milik pengguna.
class TestSshServer {
  TestSshServer._(this.dir, this.port, this.privateKey, this.fingerprint);

  static const _sshd = '/usr/sbin/sshd';

  /// Alasan melewati tes, atau null bila sshd tersedia.
  static String? get missing =>
      File(_sshd).existsSync() ? null : 'perlu paket openssh-server';

  final Directory dir;
  final int port;
  final String privateKey, fingerprint;
  late Process _process;

  static Future<TestSshServer> start() async {
    final dir = Directory.systemTemp.createTempSync('sambung_sshd');
    for (final name in ['host', 'user']) {
      await _run('ssh-keygen', [
        '-q',
        ...['-t', 'ed25519', '-N', '', '-f', '${dir.path}/$name'],
      ]);
    }
    File('${dir.path}/user.pub').copySync('${dir.path}/authorized_keys');
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    File('${dir.path}/config').writeAsStringSync('''
Port $port
ListenAddress 127.0.0.1
HostKey ${dir.path}/host
PidFile ${dir.path}/pid
AuthorizedKeysFile ${dir.path}/authorized_keys
StrictModes no
UsePAM no
PasswordAuthentication no
KbdInteractiveAuthentication no
AllowTcpForwarding yes
Subsystem sftp internal-sftp
''');
    final print = await _run('ssh-keygen', ['-lf', '${dir.path}/host.pub']);
    final server = TestSshServer._(
      dir,
      port,
      File('${dir.path}/user').readAsStringSync(),
      print.split(' ')[1],
    );
    await server.resume();
    return server;
  }

  static Future<String> _run(String command, List<String> args) async {
    final r = await Process.run(command, args);
    if (r.exitCode != 0) throw StateError('$command: ${r.stderr}');
    return r.stdout as String;
  }

  /// Menyalakan server, juga setelah [stop].
  Future<void> resume() async {
    _process = await Process.start(_sshd, [
      ...['-D', '-e', '-f', '${dir.path}/config'],
    ]);
    _process.stdout.drain<void>().ignore();
    final log = StringBuffer();
    _process.stderr.transform(utf8.decoder).listen(log.write);
    for (var i = 0; i < 100; i++) {
      try {
        (await Socket.connect('127.0.0.1', port)).destroy();
        return;
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    throw StateError('sshd tidak menyala: $log');
  }

  /// Memutus semua koneksi yang sedang terbuka. Server tetap menyala.
  Future<void> dropConnections() async {
    // Tiap koneksi punya beberapa proses bertingkat, dan yang di bawah tetap
    // hidup bila hanya induknya yang dimatikan.
    Future<List<int>> below(int pid) async {
      final r = await Process.run('pgrep', ['-P', '$pid']);
      final direct = LineSplitter.split(r.stdout as String).map(int.parse);
      return [
        for (final child in direct) ...[child, ...await below(child)],
      ];
    }

    for (final pid in await below(_process.pid)) {
      Process.killPid(pid, ProcessSignal.sigkill);
    }
  }

  /// Mematikan server dan semua koneksinya.
  Future<void> stop() async {
    await dropConnections();
    _process.kill();
    await _process.exitCode;
  }

  Future<void> dispose() async {
    await stop();
    dir.deleteSync(recursive: true);
  }

  Host host(String id, {Map<String, dynamic>? extra = const {}}) => Host(
    id: id,
    label: id,
    address: '127.0.0.1',
    port: port,
    username: Platform.environment['USER'] ?? 'root',
    privateKey: privateKey,
    fingerprint: fingerprint,
    extra: extra,
  );
}
