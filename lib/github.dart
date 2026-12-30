import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Identitas GitHub App. Keduanya bukan rahasia dan boleh ada di kode.
const githubClientId = String.fromEnvironment(
  'GITHUB_CLIENT_ID',
  defaultValue: 'Iv23liIrZEh6J8XJDxVE',
);
const githubAppSlug = String.fromEnvironment(
  'GITHUB_APP_SLUG',
  defaultValue: 'sambung-terminal',
);

const vaultRepo = 'sambung-vault';
const _vaultPath = 'vault.json';

class SyncConfig {
  const SyncConfig({
    required this.repo,
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
  });

  /// Nama lengkap, misalnya `nama/sambung-vault`.
  final String repo;
  final String accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;

  bool get expiring =>
      expiresAt != null &&
      DateTime.now().toUtc().isAfter(
        expiresAt!.subtract(const Duration(minutes: 5)),
      );

  SyncConfig withRepo(String repo) => SyncConfig(
    repo: repo,
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt: expiresAt,
  );

  Map<String, Object?> toJson() => {
    'repo': repo,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt?.toIso8601String(),
  };

  factory SyncConfig.fromJson(Map<String, dynamic> j) => SyncConfig(
    repo: j['repo'],
    accessToken: j['accessToken'],
    refreshToken: j['refreshToken'],
    expiresAt: j['expiresAt'] == null ? null : DateTime.parse(j['expiresAt']),
  );
}

class DeviceCode {
  const DeviceCode(this.device, this.user, this.url, this.interval);
  final String device, user;
  final Uri url;
  final Duration interval;
}

class RemoteFile {
  const RemoteFile(this.text, this.sha);
  final String text, sha;
}

class GitHubException implements Exception {
  const GitHubException(this.message, [this.status = 0]);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// Login tidak berlaku lagi dan harus diulang.
class LoginRequired implements Exception {}

/// File di GitHub berubah sejak terakhir dibaca.
class RemoteChanged implements Exception {}

class GitHub {
  GitHub({
    this.clientId = githubClientId,
    this.appSlug = githubAppSlug,
    Uri? web,
    Uri? api,
  }) : _web = web ?? Uri.parse('https://github.com'),
       _api = api ?? Uri.parse('https://api.github.com');

  final String clientId, appSlug;
  final Uri _web, _api;
  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = 'Sambung';

  bool get configured => clientId.isNotEmpty && appSlug.isNotEmpty;

  Uri get newRepoUrl => _web.replace(
    path: '/new',
    queryParameters: {'name': vaultRepo, 'visibility': 'private'},
  );
  Uri get installUrl => _web.replace(path: '/apps/$appSlug/installations/new');

  Future<DeviceCode> startLogin() async {
    final j = await _oauth('/login/device/code', {'client_id': clientId});
    final error = j['error'];
    if (error != null) throw _loginError(error);
    final url = Uri.parse(j['verification_uri']);
    return DeviceCode(
      j['device_code'],
      j['user_code'],
      url,
      Duration(seconds: j['interval'] ?? 5),
    );
  }

  /// Menunggu sampai pengguna memasukkan kode. Berhenti dengan null bila
  /// [cancelled] menjadi true.
  Future<SyncConfig?> waitForLogin(
    DeviceCode code,
    bool Function() cancelled,
  ) async {
    var interval = code.interval;
    while (true) {
      await Future<void>.delayed(interval);
      if (cancelled()) return null;
      final Map<String, dynamic> j;
      try {
        j = await _oauth('/login/oauth/access_token', {
          'client_id': clientId,
          'device_code': code.device,
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        });
      } on IOException {
        continue; // Jaringan putus sebentar, terutama saat pindah ke browser.
      } on TimeoutException {
        continue;
      }
      switch (j['error']) {
        case null:
          return _tokens(j, '');
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval = j['interval'] is int
              ? Duration(seconds: j['interval'])
              : interval + const Duration(seconds: 5);
        case final error:
          throw _loginError(error);
      }
    }
  }

  /// Refresh token hanya berlaku sekali, jadi hasilnya harus langsung disimpan.
  Future<SyncConfig> refresh(SyncConfig config) async {
    if (config.refreshToken == null) throw LoginRequired();
    final j = await _oauth('/login/oauth/access_token', {
      'client_id': clientId,
      'grant_type': 'refresh_token',
      'refresh_token': config.refreshToken!,
    });
    if (j['error'] == 'bad_refresh_token') throw LoginRequired();
    if (j['error'] != null) throw _loginError(j['error']);
    return _tokens(j, config.repo);
  }

  /// Mencari repo brankas milik pengguna sendiri. Null bila repo belum dibuat
  /// atau aplikasi belum diberi akses.
  Future<String?> findRepo(SyncConfig config) async {
    final (_, user) = await _call('GET', '/user', config);
    final (status, repo) = await _call(
      'GET',
      '/repos/${user['login']}/$vaultRepo',
      config,
      allow: {404},
    );
    if (status == 404) return null;
    if (repo['private'] != true) {
      throw const GitHubException(
        'Repo $vaultRepo bersifat publik. Ubah menjadi private dulu.',
      );
    }
    return repo['full_name'];
  }

  Future<RemoteFile?> read(SyncConfig config) async {
    final (status, j) = await _call(
      'GET',
      '/repos/${config.repo}/contents/$_vaultPath',
      config,
      allow: {404},
    );
    if (status == 404) return null;
    final String sha = j['sha'];
    var content = j['content'] as String? ?? '';
    if (content.isEmpty) {
      // File di atas 1 MB tidak disertakan isinya.
      final (_, blob) = await _call(
        'GET',
        '/repos/${config.repo}/git/blobs/$sha',
        config,
      );
      content = blob['content'];
    }
    return RemoteFile(
      utf8.decode(base64.decode(content.replaceAll('\n', ''))),
      sha,
    );
  }

  /// [sha] adalah versi yang terakhir dibaca, null untuk file baru.
  Future<void> write(SyncConfig config, String text, String? sha) async {
    final (status, _) = await _call(
      'PUT',
      '/repos/${config.repo}/contents/$_vaultPath',
      config,
      body: {
        'message': 'Perbarui brankas',
        'content': base64.encode(utf8.encode(text)),
        'sha': ?sha,
      },
      allow: {404, 409, 422},
    );
    if (status == 409 || status == 422) throw RemoteChanged();
    if (status == 404) {
      throw const GitHubException(
        'Repo brankas tidak ditemukan atau aksesnya dicabut',
        404,
      );
    }
  }

  SyncConfig _tokens(Map<String, dynamic> j, String repo) => SyncConfig(
    repo: repo,
    accessToken: j['access_token'],
    refreshToken: j['refresh_token'],
    expiresAt: j['expires_in'] is int
        ? DateTime.now().toUtc().add(Duration(seconds: j['expires_in']))
        : null,
  );

  GitHubException _loginError(Object error) => GitHubException(switch (error) {
    'expired_token' => 'Kode sudah kedaluwarsa. Coba lagi.',
    'access_denied' => 'Login dibatalkan di GitHub.',
    _ => 'Login GitHub gagal: $error',
  });

  Future<Map<String, dynamic>> _oauth(
    String path,
    Map<String, String> form,
  ) async {
    final (status, json) = await _send('POST', _web.replace(path: path), {
      'Accept': 'application/json',
      'Content-Type': 'application/x-www-form-urlencoded',
    }, Uri(queryParameters: form).query);
    // Sebagian kesalahan OAuth memakai status 4xx, isinya tetap JSON.
    if (json is Map<String, dynamic> &&
        (status == 200 || json['error'] != null)) {
      return json;
    }
    throw GitHubException('GitHub menjawab status $status', status);
  }

  Future<(int, Map<String, dynamic>)> _call(
    String method,
    String path,
    SyncConfig config, {
    Object? body,
    Set<int> allow = const {},
  }) async {
    final (status, json) = await _send(method, _api.replace(path: path), {
      'Accept': 'application/vnd.github+json',
      'Authorization': 'Bearer ${config.accessToken}',
      'X-GitHub-Api-Version': '2026-03-10',
      if (body != null) 'Content-Type': 'application/json',
    }, body == null ? null : jsonEncode(body));
    final map = json is Map<String, dynamic> ? json : <String, dynamic>{};
    if (status == 401) throw LoginRequired();
    if (status >= 300 && !allow.contains(status)) {
      throw GitHubException(
        'GitHub menjawab $status: ${map['message'] ?? 'tanpa keterangan'}',
        status,
      );
    }
    return (status, map);
  }

  Future<(int, Object?)> _send(
    String method,
    Uri url,
    Map<String, String> headers,
    String? body,
  ) async {
    Future<(int, Object?)> run() async {
      final request = await _http.openUrl(method, url);
      headers.forEach(request.headers.set);
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close();
      final text = await utf8.decodeStream(response);
      Object? json;
      try {
        json = jsonDecode(text);
      } on FormatException {
        json = null;
      }
      return (response.statusCode, json);
    }

    return run().timeout(const Duration(seconds: 30));
  }
}
