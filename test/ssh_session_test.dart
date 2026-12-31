import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/strings.dart';
import 'package:sambung/terminal_page.dart';
import 'package:sambung/vault.dart';

import 'ssh_server.dart';

const fast = KdfParams(memory: 64, iterations: 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = TestSshServer.missing;
  late TestSshServer server;
  late Vault vault;
  late Directory dir;
  if (skip == null) {
    setUpAll(() async => server = await TestSshServer.start());
    tearDownAll(() => server.dispose());
  }
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('sambung');
    vault = await Vault.create(File('${dir.path}/v.json'), 'p', kdf: fast);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  SshSession open(Host host, {bool trust = false}) => SshSession(
    host,
    vault,
    (_, _, _) async => trust,
    (_, _, {echo = false}) async => null,
  );

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  String screen(Session s) => s.terminal.buffer.getText();

  test('tersambung, mengetik, lalu selesai dengan exit', () async {
    final s = open(server.host('a'));
    expect(s.client, isNull);
    await until(() => s.status == SessionStatus.connected);
    expect(s.client, isNotNull);
    s.type(
      'echo ha'
      'lo-\$((40+2))\r',
    );
    await until(() => screen(s).contains('halo-42'));
    s.type('exit\r');
    await until(() => s.status == SessionStatus.ended);
    expect(s.client, isNull);
    expect(s.message!(Language.en.strings), 'Session ended.');
    s.release();
  }, skip: skip);

  test('koneksi putus dibedakan dari selesai, dan bisa disambung', () async {
    final s = open(server.host('a'));
    await until(() => s.status == SessionStatus.connected);
    await server.dropConnections();
    await until(() => s.status == SessionStatus.ended);
    expect(s.message!(Language.en.strings), 'Connection lost.');
    s.reconnect();
    await until(() => s.status == SessionStatus.connected);
    s.release();
  }, skip: skip);

  test('sidik jari yang berubah ditolak dengan penjelasan', () async {
    final h = server.host('a')..fingerprint = 'SHA256:lain';
    final s = open(h, trust: true);
    await until(() => s.status == SessionStatus.failed);
    expect(s.message!(Language.en.strings), contains('identity has changed'));
    expect(s.detail!(Language.en.strings), contains(server.fingerprint));
    s.release();
  }, skip: skip);

  test('server baru yang tidak dipercaya ditolak', () async {
    final h = server.host('a')..fingerprint = '';
    final s = open(h);
    await until(() => s.status == SessionStatus.failed);
    expect(s.message!(Language.en.strings), 'This server is not trusted.');
    s.release();
  }, skip: skip);
}
