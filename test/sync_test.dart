import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sambung/github.dart';
import 'package:sambung/sync.dart';
import 'package:sambung/vault.dart';

import 'old_vault.dart' as old;

const fast = KdfParams(memory: 64, iterations: 1);

/// Tiruan bagian API GitHub yang dipakai aplikasi.
class FakeGitHub {
  FakeGitHub._(this._server) {
    _server.listen(_handle);
  }
  static Future<FakeGitHub> start() async =>
      FakeGitHub._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  String? content;
  int _version = 0, writes = 0, polls = 0, refreshes = 0;
  String access = 'ghu_1', refresh = 'ghr_1';
  bool private = true, installed = true;
  Future<void> Function()? beforeWrite;
  final log = <String>[];

  GitHub client() {
    final url = Uri.parse('http://127.0.0.1:${_server.port}');
    return GitHub(clientId: 'id', appSlug: 'app', web: url, api: url);
  }

  Future<void> stop() => _server.close(force: true);

  Map<String, Object> _tokens() => {
    'access_token': access,
    'refresh_token': refresh,
    'expires_in': 28800,
  };

  Future<void> _handle(HttpRequest q) async {
    final body = await utf8.decodeStream(q);
    final path = q.uri.path;
    log.add('${q.method} $path $body');
    var status = 200;
    Object reply = {};
    if (path == '/login/device/code') {
      reply = {
        'device_code': 'dev',
        'user_code': 'WDJB-MJHT',
        'verification_uri': 'https://github.com/login/device',
        'interval': 0,
      };
    } else if (path == '/login/oauth/access_token') {
      final form = Uri.splitQueryString(body);
      if (form['grant_type'] == 'refresh_token') {
        if (form['refresh_token'] == refresh) {
          refreshes++;
          access = 'ghu_r$refreshes';
          refresh = 'ghr_r$refreshes';
          reply = _tokens();
        } else {
          reply = {'error': 'bad_refresh_token'};
        }
      } else {
        reply = ++polls < 3 ? {'error': 'authorization_pending'} : _tokens();
      }
    } else if (q.headers.value('authorization') != 'Bearer $access') {
      status = 401;
    } else if (path == '/user') {
      reply = {'login': 'ani'};
    } else if (!installed) {
      status = 404;
    } else if (path == '/repos/ani/sambung-vault') {
      reply = {'full_name': 'ani/sambung-vault', 'private': private};
    } else if (path.endsWith('/contents/vault.json') && q.method == 'GET') {
      if (content == null) {
        status = 404;
      } else {
        // GitHub memecah base64 menjadi beberapa baris.
        final b = base64.encode(utf8.encode(content!));
        reply = {
          'sha': 'v$_version',
          'content': b.replaceAllMapped(RegExp('.{60}'), (m) => '${m[0]}\n'),
        };
      }
    } else if (path.endsWith('/contents/vault.json') && q.method == 'PUT') {
      final hook = beforeWrite;
      beforeWrite = null;
      await hook?.call();
      final j = jsonDecode(body);
      if (content != null && j['sha'] == null) {
        status = 422;
      } else if (content != null && j['sha'] != 'v$_version') {
        status = 409;
      } else {
        content = utf8.decode(base64.decode(j['content']));
        _version++;
        writes++;
      }
    }
    q.response.statusCode = status;
    q.response.headers.contentType = ContentType.json;
    q.response.write(jsonEncode(reply));
    await q.response.close();
  }
}

void main() {
  late Directory dir;
  late FakeGitHub server;
  final services = <SyncService>[];

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('sambung');
    server = await FakeGitHub.start();
  });
  tearDown(() async {
    for (final s in services) {
      await s.stop();
    }
    services.clear();
    await server.stop();
    dir.deleteSync(recursive: true);
  });

  File file(String name) => File('${dir.path}/$name.json');
  Host host(
    String id, {
    String label = 'Server',
    String password = 'x',
    Map<String, dynamic> extra = const {},
  }) => Host(
    id: id,
    label: label,
    address: '10.0.0.5',
    username: 'root',
    password: password,
    extra: extra,
  );
  SyncConfig config({DateTime? expiresAt}) => SyncConfig(
    repo: 'ani/sambung-vault',
    accessToken: server.access,
    refreshToken: server.refresh,
    expiresAt: expiresAt,
  );
  SyncService service(Vault v, {Duration delay = const Duration(hours: 1)}) {
    final s = SyncService(v, server.client(), delay: delay);
    services.add(s);
    return s;
  }

  /// Perangkat pertama yang sudah mengunggah host `a`.
  Future<(Vault, SyncService)> first() async {
    final v = await Vault.create(
      file('a'),
      'master',
      kdf: fast,
      sync: config(),
    );
    await v.put(host('a', password: 'sandi-server'));
    final s = service(v);
    await s.sync();
    expect(s.status, SyncStatus.done, reason: '${s.error}');
    return (v, s);
  }

  Future<(Vault, SyncService)> second() async {
    final opened = await OpenedVault.withPassword(server.content!, 'master');
    final v = await Vault.install(file('b'), opened, config());
    final s = service(v);
    await s.sync();
    return (v, s);
  }

  test('login, cari repo, dan repo publik ditolak', () async {
    final github = server.client();
    final code = await github.startLogin();
    expect(code.user, 'WDJB-MJHT');
    final c = (await github.waitForLogin(code, () => false))!;
    expect(server.polls, 3);
    server.installed = false;
    expect(await github.findRepo(c), isNull);
    server.installed = true;
    expect(await github.findRepo(c), 'ani/sambung-vault');
    server.private = false;
    expect(github.findRepo(c), throwsA(isA<GitHubException>()));
  });

  test('yang diunggah terenkripsi dan tanpa token', () async {
    await first();
    for (final secret in ['sandi-server', '10.0.0.5', 'ghu_', 'ghr_']) {
      expect(server.content, isNot(contains(secret)));
    }
    expect(jsonDecode(server.content!).containsKey('local'), isFalse);
  });

  test('token tersimpan terenkripsi di perangkat', () async {
    await first();
    expect(file('a').readAsStringSync(), isNot(contains('ghu_')));
    final again = await Vault.unlock(file('a'), 'master');
    expect(again.sync!.accessToken, 'ghu_1');
  });

  test('perangkat baru mendapat semua host', () async {
    await first();
    final (b, _) = await second();
    expect(b.hosts.single.password, 'sandi-server');
    expect(server.writes, 1, reason: 'tidak mengunggah tanpa perubahan');
  });

  test('perubahan dua perangkat digabung, hapus ikut tersebar', () async {
    final (a, sa) = await first();
    final (b, sb) = await second();
    await a.put(host('dari-a'));
    await b.put(host('dari-b'));
    await b.remove('a');
    await sa.sync();
    await sb.sync();
    await sa.sync();
    for (final v in [a, b]) {
      expect(v.hosts.map((h) => h.id).toSet(), {'dari-a', 'dari-b'});
    }
  });

  test('host yang sama: perubahan terakhir menang', () async {
    final (a, sa) = await first();
    final (b, sb) = await second();
    await b.put(host('a', label: 'lama'));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await a.put(host('a', label: 'baru'));
    await sa.sync();
    await sb.sync();
    expect(b.hosts.single.label, 'baru');
    expect(a.hosts.single.label, 'baru');
  });

  test('tabrakan unggahan tidak menghilangkan data', () async {
    final (a, sa) = await first();
    final (b, sb) = await second();
    await a.put(host('dari-a'));
    await b.put(host('dari-b'));
    server.beforeWrite = sb.sync; // b menyelinap saat a sedang mengunggah
    await sa.sync();
    expect(sa.status, SyncStatus.done);
    expect(a.hosts, hasLength(3));
    await sb.sync();
    expect(b.hosts, hasLength(3));
  });

  test('perubahan terunggah otomatis', () async {
    final v = await Vault.create(file('a'), 'm', kdf: fast, sync: config());
    final s = service(v, delay: const Duration(milliseconds: 20));
    await s.sync();
    final before = server.writes;
    await v.put(host('a'));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(server.writes, before + 1);
  });

  test('token kedaluwarsa diperbarui dan langsung disimpan', () async {
    final v = await Vault.create(
      file('a'),
      'master',
      kdf: fast,
      sync: config(expiresAt: DateTime.utc(2020)),
    );
    final s = service(v);
    await s.sync();
    expect(s.status, SyncStatus.done);
    expect(server.refreshes, 1);
    final again = await Vault.unlock(file('a'), 'master');
    expect(again.sync!.refreshToken, 'ghr_r1');
  });

  test('token dicabut meminta login ulang', () async {
    final (_, s) = await first();
    server
      ..access = 'lain'
      ..refresh = 'lain';
    await s.sync();
    expect(s.status, SyncStatus.loginRequired);
  });

  test('offline tidak mengganggu data lokal', () async {
    final (a, s) = await first();
    await server.stop();
    await a.put(host('b'));
    await s.sync();
    expect(s.status, SyncStatus.offline);
    expect(a.hosts, hasLength(2));
  });

  test('brankas lain tidak ditimpa, lalu bisa digabung', () async {
    await first();
    final c = await Vault.create(file('c'), 'lain', kdf: fast, sync: config());
    await c.put(host('c'));
    final s = service(c);
    final before = server.content;
    await s.sync();
    expect(s.status, SyncStatus.failed);
    expect(server.content, before);

    final opened = await OpenedVault.withPassword(server.content!, 'master');
    await c.adopt(opened, config());
    await s.sync();
    expect(s.status, SyncStatus.done);
    final again = await Vault.unlock(file('c'), 'master');
    expect(again.hosts.map((h) => h.id).toSet(), {'a', 'c'});
    final remote = await OpenedVault.withPassword(server.content!, 'master');
    expect(remote.hosts.keys.toSet(), {'a', 'c'});
  });

  test('putus sinkronisasi menghapus token, host tetap ada', () async {
    final (a, s) = await first();
    await s.disconnect();
    expect(s.status, SyncStatus.off);
    final again = await Vault.unlock(file('a'), 'master');
    expect(again.sync, isNull);
    expect(again.hosts, hasLength(1));
    expect(a.sync, isNull);
  });

  test('sidik jari tidak menimpa host yang sudah berubah', () async {
    final (a, _) = await first();
    final old = a.hosts.single;
    await a.put(host('a', label: 'nama baru'));
    await a.trust(old, 'SHA256:abc');
    expect(a.hosts.single.label, 'nama baru');
    expect(a.hosts.single.fingerprint, 'SHA256:abc');
  });

  test(
    'recovery key memulihkan, dan password baru sampai ke perangkat lain',
    () async {
      final (a, sa) = await first();
      final code = newRecoveryCode();
      expect(a.hasRecovery, isFalse);
      await a.setRecovery(code);
      await sa.sync();
      expect(server.content, isNot(contains(code)));
      final (b, sb) = await second();
      expect(b.hasRecovery, isTrue);

      // Perangkat baru yang hanya punya recovery key.
      final typed = code
          .toLowerCase()
          .replaceAll('-', ' ')
          .replaceAll('0', 'o');
      final opened = await OpenedVault.withRecovery(server.content!, typed);
      final c = await Vault.install(
        file('c'),
        await opened.withNewPassword('baru', kdf: fast),
        config(),
      );
      await service(c).sync();
      await sb.sync();
      for (final text in [server.content!, file('b').readAsStringSync()]) {
        expect(
          OpenedVault.withPassword(text, 'master'),
          throwsA(isA<WrongPassword>()),
        );
        expect(
          (await OpenedVault.withPassword(text, 'baru')).hosts,
          hasLength(1),
        );
        expect(
          (await OpenedVault.withRecovery(text, code)).hosts,
          hasLength(1),
        );
      }
    },
  );

  test(
    'versi lama tetap bisa membaca dan tidak menghapus recovery key',
    () async {
      final (a, sa) = await first();
      final code = newRecoveryCode();
      await a.setRecovery(code);
      await sa.sync();
      final opened = await old.OpenedVault.withPassword(
        server.content!,
        'master',
      );
      final o = await old.Vault.install(file('o'), opened, config());
      await o.put(
        old.Host(id: 'dari-lama', label: 'L', address: 'x', username: 'u'),
      );
      server
        ..content = await o.export()
        .._version += 1;
      expect(OpenedVault.hasRecovery(server.content!), isFalse);
      await sa.sync();
      expect(a.hosts, hasLength(2));
      final again = await OpenedVault.withRecovery(server.content!, code);
      expect(again.hosts, hasLength(2));
      final writes = server.writes;
      await sa.sync();
      expect(
        server.writes,
        writes,
        reason: 'sudah sama, tidak mengunggah lagi',
      );
    },
  );

  test('versi lama tidak menghapus setelan tambahan dan perintah', () async {
    final (a, sa) = await first();
    await a.put(host('b', extra: {'startup': 'tmux', 'nanti': 1}));
    await a.putSnippet(Snippet(id: 's', name: 'Log', command: 'tail -f x'));
    await sa.sync();

    Future<void> fromOld(old.Host edited) async {
      final opened = await old.OpenedVault.withPassword(
        server.content!,
        'master',
      );
      final o = await old.Vault.install(file('o'), opened, config());
      await o.put(edited);
      server
        ..content = await o.export()
        .._version += 1;
      expect(server.content, isNot(contains('snippets')));
    }

    Host b() => a.hosts.firstWhere((h) => h.id == 'b');

    // Host lain yang diubah: 'b' terunggah ulang tanpa setelannya.
    await fromOld(old.Host(id: 'c', label: 'C', address: 'x', username: 'u'));
    await sa.sync();
    expect(b().extra, {'startup': 'tmux', 'nanti': 1});
    // Host itu sendiri yang diubah.
    await fromOld(
      old.Host(id: 'b', label: 'Baru', address: 'x', username: 'u'),
    );
    await sa.sync();
    expect(b().label, 'Baru');
    expect(b().extra, {'startup': 'tmux', 'nanti': 1});
    expect(a.snippets.single.command, 'tail -f x');

    final again = await OpenedVault.withPassword(server.content!, 'master');
    expect(again.hosts['b']!.extra, {'startup': 'tmux', 'nanti': 1});
    expect(again.snippets, hasLength(1));
    final writes = server.writes;
    await sa.sync();
    expect(server.writes, writes, reason: 'sudah sama, tidak mengunggah lagi');

    // Dikosongkan oleh versi baru tetap kosong.
    await a.put(b().withExtra({}));
    await sa.sync();
    await fromOld(old.Host(id: 'd', label: 'D', address: 'x', username: 'u'));
    await sa.sync();
    expect(b().extra, isEmpty);
  });

  test('perintah tersimpan digabung dan dihapus antar perangkat', () async {
    final (a, sa) = await first();
    await a.putSnippet(Snippet(id: 's', name: 'Log', command: 'rahasia-x'));
    await sa.sync();
    expect(server.content, isNot(contains('rahasia-x')));
    final b = await Vault.install(
      file('b'),
      await OpenedVault.withPassword(server.content!, 'master'),
      config(),
    );
    expect(b.snippets.single.command, 'rahasia-x');
    await b.removeSnippet('s');
    expect(await a.merge((await a.openRemote(await b.export()))!), isFalse);
    expect(a.snippets, isEmpty);
    expect((await Vault.unlock(file('a'), 'master')).snippets, isEmpty);
  });

  test(
    'brankas dari versi lama bisa dibuka lalu diberi recovery key',
    () async {
      final o = await old.Vault.create(
        file('o'),
        'master',
        kdf: const old.KdfParams(memory: 64, iterations: 1),
      );
      await o.put(old.Host(id: 'a', label: 'A', address: 'x', username: 'u'));
      final v = await Vault.unlock(file('o'), 'master');
      expect(v.hasRecovery, isFalse);
      final code = newRecoveryCode();
      await v.setRecovery(code);
      final text = file('o').readAsStringSync();
      expect((await OpenedVault.withRecovery(text, code)).hosts, hasLength(1));
    },
  );

  test('kunci yang diganti orang lain di repo tidak dipercaya', () async {
    final (a, sa) = await first();
    final json = jsonDecode(server.content!);
    final evil = await Vault.create(file('x'), 'jahat', kdf: fast);
    json['wrap'] = jsonDecode(await evil.export())['wrap'];
    server
      ..content = jsonEncode(json)
      .._version += 1;
    await a.put(host('b'));
    await sa.sync();
    final again = await Vault.unlock(file('a'), 'master');
    expect(again.hosts, hasLength(2));
    expect(
      (await OpenedVault.withPassword(server.content!, 'master')).hosts,
      hasLength(2),
    );
  });
}
