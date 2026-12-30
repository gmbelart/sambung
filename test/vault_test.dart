import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/vault.dart';

const fast = KdfParams(memory: 64, iterations: 1);

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sambung');
    file = File('${dir.path}/vault.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Host host([String id = 'a']) => Host(
    id: id,
    label: 'Server rahasia',
    address: '10.0.0.5',
    username: 'root',
    password: 'sandi-server',
  );

  test('tersimpan terenkripsi dan bisa dibuka lagi', () async {
    final vault = await Vault.create(file, 'master-password', kdf: fast);
    await vault.put(host());
    final raw = file.readAsStringSync();
    for (final secret in ['Server rahasia', '10.0.0.5', 'sandi-server']) {
      expect(raw, isNot(contains(secret)));
    }
    final again = await Vault.unlock(file, 'master-password');
    expect(again.hosts.single.password, 'sandi-server');
  });

  test('password salah ditolak', () async {
    await Vault.create(file, 'master-password', kdf: fast);
    expect(Vault.unlock(file, 'salah'), throwsA(isA<WrongPassword>()));
  });

  test('host yang dihapus tidak menyisakan rahasia', () async {
    final vault = await Vault.create(file, 'master-password', kdf: fast);
    await vault.put(host());
    await vault.remove('a');
    final again = await Vault.unlock(file, 'master-password');
    expect(again.hosts, isEmpty);
  });

  test('penyimpanan bersamaan tidak saling menimpa', () async {
    final vault = await Vault.create(file, 'master-password', kdf: fast);
    await Future.wait([for (var i = 0; i < 10; i++) vault.put(host('$i'))]);
    final again = await Vault.unlock(file, 'master-password');
    expect(again.hosts, hasLength(10));
  });
}
