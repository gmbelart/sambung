import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import 'github.dart';
import 'strings.dart';

/// Satu server. [updatedAt] dan [deleted] disiapkan untuk sinkronisasi:
/// data dua perangkat digabung per host.
class Host {
  Host({
    required this.id,
    required this.label,
    required this.address,
    required this.username,
    this.port = 22,
    this.password = '',
    this.privateKey = '',
    this.passphrase = '',
    this.fingerprint = '',
    this.group = '',
    this.extra = const {},
    DateTime? updatedAt,
    this.deleted = false,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  final String id, label, address, username;
  final int port;
  final String password, privateKey, passphrase;

  /// Nama grup untuk merapikan daftar, kosong bila tanpa grup.
  final String group;

  /// Sidik jari host key yang sudah dipercaya, kosong bila belum pernah.
  String fingerprint;
  DateTime updatedAt;
  final bool deleted;

  /// Setelan tambahan per fitur. Null berarti ditulis versi sebelum 1.6, yang
  /// membuang bagian ini, jadi bukan tanda bahwa setelannya dihapus.
  final Map<String, dynamic>? extra;

  Host withExtra(Map<String, dynamic>? extra) =>
      Host.fromJson({...toJson(), 'extra': extra});

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'address': address,
    'port': port,
    'username': username,
    'password': password,
    'privateKey': privateKey,
    'passphrase': passphrase,
    'fingerprint': fingerprint,
    'group': group,
    'extra': ?extra,
    'updatedAt': updatedAt.toIso8601String(),
    'deleted': deleted,
  };

  factory Host.fromJson(Map<String, dynamic> j) => Host(
    id: j['id'],
    label: j['label'],
    address: j['address'],
    port: j['port'],
    username: j['username'],
    password: j['password'],
    privateKey: j['privateKey'],
    passphrase: j['passphrase'],
    fingerprint: j['fingerprint'],
    // Brankas lama belum punya grup.
    group: j['group'] ?? '',
    extra: j['extra'],
    updatedAt: DateTime.parse(j['updatedAt']),
    deleted: j['deleted'],
  );
}

/// Perintah yang disimpan untuk dipakai berulang.
class Snippet {
  Snippet({
    required this.id,
    required this.name,
    required this.command,
    this.run = true,
    DateTime? updatedAt,
    this.deleted = false,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  final String id, name, command;

  /// Langsung dijalankan, bukan hanya diketikkan.
  final bool run;
  DateTime updatedAt;
  final bool deleted;

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'command': command,
    'run': run,
    'updatedAt': updatedAt.toIso8601String(),
    'deleted': deleted,
  };

  factory Snippet.fromJson(Map<String, dynamic> j) => Snippet(
    id: j['id'],
    name: j['name'],
    command: j['command'],
    run: j['run'],
    updatedAt: DateTime.parse(j['updatedAt']),
    deleted: j['deleted'],
  );
}

String randomId() => base64Url.encode(_randomBytes(12));

List<int> _randomBytes(int n) {
  final r = Random.secure();
  return List.generate(n, (_) => r.nextInt(256));
}

class KdfParams {
  const KdfParams({this.memory = 19456, this.iterations = 2});
  final int memory; // KiB
  final int iterations;
}

class WrongPassword implements Exception {}

/// Brankas ini belum pernah diberi recovery key.
class NoRecovery implements Exception {}

// Crockford base32: tanpa I, L, O, dan U supaya tidak salah baca.
const _codeAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// 160 bit acak dalam 8 kelompok, misalnya `7QK2-...`.
String newRecoveryCode() {
  final r = Random.secure();
  return List.generate(
    8,
    (_) => List.generate(4, (_) => _codeAlphabet[r.nextInt(32)]).join(),
  ).join('-');
}

/// Kode sudah acak penuh, jadi tidak butuh Argon2id seperti password.
Future<List<int>> _recoveryKey(String code) async {
  final clean = code
      .toUpperCase()
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1')
      .replaceAll(RegExp('[^0-9A-Z]'), '');
  final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: SecretKey(utf8.encode(clean)),
    info: utf8.encode('sambung recovery v1'),
  );
  return key.extractBytes();
}

/// Kunci data yang dibungkus master password dan, bila ada, recovery key.
/// Ikut disinkronkan, dan yang terbaru menang.
class _Keys {
  const _Keys(this.wrap, this.recovery, this.at);

  final Map<String, dynamic> wrap;
  final Map<String, dynamic>? recovery;
  final DateTime at;

  /// Dari versi sebelum ada recovery key.
  static final _old = DateTime.utc(1970);

  static Future<Map<String, dynamic>> wrapWith(
    String password,
    List<int> dataKey,
    KdfParams kdf,
  ) async {
    final salt = _randomBytes(16);
    return {
      'salt': base64.encode(salt),
      'memory': kdf.memory,
      'iterations': kdf.iterations,
      ...await _seal(dataKey, await _derive(password, salt, kdf)),
    };
  }

  /// Salinan terenkripsinya yang dipercaya, supaya orang yang bisa menulis ke
  /// repo tidak bisa mengganti kunci di semua perangkat.
  static Future<_Keys> read(Map<String, dynamic> json, List<int> key) async {
    if (json['keys'] == null) return _Keys(json['wrap'], null, _old);
    final j = jsonDecode(utf8.decode(await _open(json['keys'], key)));
    return _Keys(j['wrap'], j['recovery'], DateTime.parse(j['at']));
  }

  Map<String, Object?> toJson() => {
    'wrap': wrap,
    'recovery': recovery,
    'at': at.toIso8601String(),
  };

  _Keys changed({Map<String, dynamic>? wrap, Map<String, dynamic>? recovery}) =>
      _Keys(wrap ?? this.wrap, recovery ?? this.recovery, _after(at));

  bool wins(_Keys other) {
    final time = at.compareTo(other.at);
    if (time != 0) return time > 0;
    return jsonEncode(this).compareTo(jsonEncode(other)) > 0;
  }
}

/// Jam perangkat bisa mundur, tapi perubahan baru harus tetap menang.
DateTime _after(DateTime? old) {
  final now = DateTime.now().toUtc();
  return old == null || now.isAfter(old)
      ? now
      : old.add(const Duration(milliseconds: 1));
}

final _aes = AesGcm.with256bits();

Future<List<int>> _derive(String password, List<int> salt, KdfParams p) {
  final memory = p.memory, iterations = p.iterations;
  // Argon2id berat, jadi dijalankan di luar thread UI.
  return Isolate.run(() async {
    final key = await Argon2id(
      memory: memory,
      iterations: iterations,
      parallelism: 1,
      hashLength: 32,
    ).deriveKeyFromPassword(password: password, nonce: salt);
    return key.extractBytes();
  });
}

Future<Map<String, String>> _seal(List<int> data, List<int> key) async {
  final box = await _aes.encrypt(data, secretKey: SecretKey(key));
  return {'box': base64.encode(box.concatenation())};
}

Future<List<int>> _open(Map<String, dynamic> m, List<int> key) => _aes.decrypt(
  SecretBox.fromConcatenation(
    base64.decode(m['box']),
    nonceLength: 12,
    macLength: 16,
  ),
  secretKey: SecretKey(key),
);

/// Isi brankas yang sudah didekripsi, dari file lokal atau dari GitHub.
class OpenedVault {
  OpenedVault._(this._dataKey, this._keys, this.hosts, this.snippets);

  final List<int> _dataKey;
  final _Keys _keys;
  final Map<String, Host> hosts;
  final Map<String, Snippet> snippets;

  static Future<OpenedVault> withPassword(String text, String password) async {
    final json = _parse(text);
    final Map<String, dynamic> wrap = json['wrap'];
    final int memory = wrap['memory'], iterations = wrap['iterations'];
    // File bisa datang dari sinkronisasi, jadi batasi beban KDF.
    if (memory < 8 || memory > 262144 || iterations < 1 || iterations > 10) {
      throw AppException((tr) => tr.badVaultSettings);
    }
    final key = await _derive(
      password,
      base64.decode(wrap['salt']),
      KdfParams(memory: memory, iterations: iterations),
    );
    final List<int> dataKey;
    try {
      dataKey = await _open(wrap, key);
    } on SecretBoxAuthenticationError {
      throw WrongPassword();
    }
    return _read(json, dataKey);
  }

  static bool hasRecovery(String text) => _parse(text)['recovery'] != null;

  static Future<OpenedVault> withRecovery(String text, String code) async {
    final json = _parse(text);
    final recovery = json['recovery'];
    if (recovery == null) throw NoRecovery();
    final List<int> dataKey;
    try {
      dataKey = await _open(recovery, await _recoveryKey(code));
    } on SecretBoxAuthenticationError {
      throw WrongPassword();
    }
    return _read(json, dataKey);
  }

  static Future<OpenedVault> _read(
    Map<String, dynamic> json,
    List<int> dataKey,
  ) async => OpenedVault._(
    dataKey,
    await _Keys.read(json, dataKey),
    await _readHosts(json, dataKey),
    await _readSnippets(json, dataKey),
  );

  /// Mengganti master password. Recovery key tetap berlaku.
  Future<OpenedVault> withNewPassword(
    String password, {
    KdfParams kdf = const KdfParams(),
  }) async => OpenedVault._(
    _dataKey,
    _keys.changed(wrap: await _Keys.wrapWith(password, _dataKey, kdf)),
    hosts,
    snippets,
  );

  /// Dengan kunci yang disimpan perangkat ini, tanpa master password.
  static Future<OpenedVault> withKey(String text, List<int> dataKey) async {
    final json = _parse(text);
    try {
      return await _read(json, dataKey);
    } on SecretBoxAuthenticationError {
      throw WrongPassword();
    }
  }
}

Map<String, dynamic> _parse(String text) {
  final json = jsonDecode(text) as Map<String, dynamic>;
  if (json['version'] != 1) {
    throw AppException((tr) => tr.unknownVaultVersion);
  }
  return json;
}

Future<Map<String, Host>> _readHosts(
  Map<String, dynamic> json,
  List<int> dataKey,
) async {
  final list = jsonDecode(utf8.decode(await _open(json['data'], dataKey)));
  return {for (final j in list as List) j['id'] as String: Host.fromJson(j)};
}

/// Versi lama tidak mengenal bagian ini dan membuangnya saat mengunggah.
Future<Map<String, Snippet>> _readSnippets(
  Map<String, dynamic> json,
  List<int> dataKey,
) async {
  final sealed = json['snippets'];
  if (sealed == null) return {};
  final list = jsonDecode(utf8.decode(await _open(sealed, dataKey)));
  return {for (final j in list as List) j['id'] as String: Snippet.fromJson(j)};
}

/// Perubahan terbaru menang. Bila waktunya sama persis, hasilnya tetap harus
/// sama di semua perangkat.
bool _wins(Host a, Host b) {
  final time = a.updatedAt.compareTo(b.updatedAt);
  if (time != 0) return time > 0;
  if (a.deleted != b.deleted) return a.deleted;
  // Versi lama mengunggah ulang host yang sama tanpa setelan tambahannya.
  if ((a.extra == null) != (b.extra == null)) return b.extra == null;
  return jsonEncode(a).compareTo(jsonEncode(b)) > 0;
}

/// Host yang menang, dengan setelan tambahan yang dibuang versi lama
/// dikembalikan dari yang kalah.
Host _merged(Host mine, Host other) {
  final (win, lose) = _wins(other, mine) ? (other, mine) : (mine, other);
  final keep =
      win.extra == null &&
      !win.deleted &&
      !lose.deleted &&
      (lose.extra?.isNotEmpty ?? false);
  return keep ? win.withExtra(lose.extra) : win;
}

bool _snippetWins(Snippet a, Snippet b) {
  final time = a.updatedAt.compareTo(b.updatedAt);
  if (time != 0) return time > 0;
  if (a.deleted != b.deleted) return a.deleted;
  return jsonEncode(a).compareTo(jsonEncode(b)) > 0;
}

/// Brankas terenkripsi. Isi dienkripsi dengan kunci data acak, dan kunci itu
/// dibungkus oleh master password dan recovery key.
class Vault extends ChangeNotifier {
  Vault._(
    this.file,
    this._dataKey,
    this._keys,
    this._hosts,
    this._snippets,
    this._sync,
  );

  final File file;
  List<int> _dataKey;
  _Keys _keys;
  final Map<String, Host> _hosts;
  final Map<String, Snippet> _snippets;
  SyncConfig? _sync;
  Future<void> _pending = Future.value();

  List<Host> get hosts => _hosts.values.where((h) => !h.deleted).toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

  List<Snippet> get snippets =>
      _snippets.values.where((s) => !s.deleted).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Login GitHub perangkat ini. Hanya disimpan lokal, tidak ikut diunggah.
  SyncConfig? get sync => _sync;

  static Future<Vault> create(
    File file,
    String password, {
    KdfParams kdf = const KdfParams(),
    SyncConfig? sync,
  }) async {
    final dataKey = _randomBytes(32);
    final wrap = await _Keys.wrapWith(password, dataKey, kdf);
    final vault = Vault._(
      file,
      dataKey,
      _Keys(wrap, null, _after(null)),
      {},
      {},
      sync,
    );
    await vault._save();
    return vault;
  }

  /// Rahasia yang membuka seluruh brankas. Hanya untuk penyimpanan aman milik
  /// sistem, tidak pernah untuk file biasa atau sinkronisasi.
  List<int> get deviceKey => List.unmodifiable(_dataKey);

  static Future<Vault> unlock(File file, String password) async {
    final text = await file.readAsString();
    return _opened(file, text, await OpenedVault.withPassword(text, password));
  }

  /// Melempar [WrongPassword] bila kuncinya bukan milik brankas ini.
  static Future<Vault> unlockWithKey(File file, List<int> dataKey) async {
    final text = await file.readAsString();
    return _opened(file, text, await OpenedVault.withKey(text, dataKey));
  }

  /// Menyimpan hasil pemulihan ke brankas perangkat ini.
  static Future<Vault> restore(File file, OpenedVault opened) async {
    final vault = await _opened(file, await file.readAsString(), opened);
    await vault._save();
    return vault;
  }

  bool get hasRecovery => _keys.recovery != null;

  /// Kode sebelumnya tidak berlaku lagi untuk brankas yang terbaru.
  Future<void> setRecovery(String code) async {
    final sealed = await _seal(_dataKey, await _recoveryKey(code));
    _keys = _keys.changed(recovery: sealed);
    notifyListeners();
    await _save();
  }

  static Future<Vault> _opened(
    File file,
    String text,
    OpenedVault opened,
  ) async {
    final local = _parse(text)['local'];
    final sync = local == null
        ? null
        : jsonDecode(utf8.decode(await _open(local, opened._dataKey)));
    return Vault._(
      file,
      opened._dataKey,
      opened._keys,
      opened.hosts,
      opened.snippets,
      sync == null ? null : SyncConfig.fromJson(sync),
    );
  }

  /// Memasang brankas dari GitHub di perangkat baru.
  static Future<Vault> install(
    File file,
    OpenedVault remote,
    SyncConfig sync,
  ) async {
    final vault = Vault._(
      file,
      remote._dataKey,
      remote._keys,
      {...remote.hosts},
      {...remote.snippets},
      sync,
    );
    await vault._save();
    return vault;
  }

  Future<void> put(Host host) {
    host.updatedAt = _after(_hosts[host.id]?.updatedAt);
    _hosts[host.id] = host;
    notifyListeners();
    return _save();
  }

  /// Menyisakan penanda hapus tanpa rahasia apa pun.
  Future<void> remove(String id) =>
      put(Host(id: id, label: '', address: '', username: '', deleted: true));

  Future<void> putSnippet(Snippet snippet) {
    snippet.updatedAt = _after(_snippets[snippet.id]?.updatedAt);
    _snippets[snippet.id] = snippet;
    notifyListeners();
    return _save();
  }

  /// Menyisakan penanda hapus tanpa isi perintahnya.
  Future<void> removeSnippet(String id) =>
      putSnippet(Snippet(id: id, name: '', command: '', deleted: true));

  /// Mencatat sidik jari pada data host yang terbaru, karena host bisa sudah
  /// berubah lewat sinkronisasi sejak sesi dibuka.
  Future<void> trust(Host host, String fingerprint) async {
    final now = _hosts[host.id];
    if (now == null ||
        now.deleted ||
        now.address != host.address ||
        now.port != host.port) {
      return;
    }
    now.fingerprint = fingerprint;
    await put(now);
  }

  Future<void> setSync(SyncConfig? sync) {
    _sync = sync;
    return _save();
  }

  /// Teks terenkripsi untuk diunggah, tanpa data khusus perangkat.
  Future<String> export() async => jsonEncode(await _contents());

  /// Membuka file dari GitHub dengan kunci brankas ini, atau null bila file
  /// itu memakai kunci lain.
  Future<OpenedVault?> openRemote(String text) async {
    try {
      return await OpenedVault.withKey(text, _dataKey);
    } on WrongPassword {
      return null;
    }
  }

  /// Menggabungkan per host. Hasilnya true bila [remote] perlu diperbarui.
  Future<bool> merge(OpenedVault remote) async {
    var changed = false;
    if (remote._keys.wins(_keys)) {
      _keys = remote._keys;
      changed = true;
    }
    for (final r in remote.hosts.values) {
      final mine = _hosts[r.id];
      final next = mine == null ? r : _merged(mine, r);
      if (!identical(next, mine)) {
        _hosts[r.id] = next;
        changed = true;
      }
    }
    for (final r in remote.snippets.values) {
      final mine = _snippets[r.id];
      if (mine == null || _snippetWins(r, mine)) {
        _snippets[r.id] = r;
        changed = true;
      }
    }
    final behind =
        _keys.wins(remote._keys) ||
        _hosts.values.any((h) {
          final r = remote.hosts[h.id];
          return r == null || _wins(h, r);
        }) ||
        _snippets.values.any((s) {
          final r = remote.snippets[s.id];
          return r == null || _snippetWins(s, r);
        });
    if (changed) {
      notifyListeners();
      await _save();
    }
    return behind;
  }

  /// Menggabungkan brankas ini ke brankas GitHub yang sudah ada. Setelah ini
  /// master password-nya mengikuti brankas GitHub.
  Future<void> adopt(OpenedVault remote, SyncConfig sync) async {
    _dataKey = remote._dataKey;
    _keys = remote._keys;
    _sync = sync;
    await merge(remote);
    await _save();
  }

  Future<Map<String, Object>> _contents() async => {
    'version': 1,
    'wrap': _keys.wrap,
    'recovery': ?_keys.recovery,
    'keys': await _seal(utf8.encode(jsonEncode(_keys)), _dataKey),
    'data': await _seal(
      utf8.encode(jsonEncode(_hosts.values.toList())),
      _dataKey,
    ),
    if (_snippets.isNotEmpty)
      'snippets': await _seal(
        utf8.encode(jsonEncode(_snippets.values.toList())),
        _dataKey,
      ),
  };

  /// Penyimpanan diantrekan, dan ditulis lewat file sementara supaya
  /// brankas tidak rusak bila aplikasi mati di tengah jalan.
  Future<void> _save() {
    final next = _pending.catchError((_) {}).then((_) async {
      final sync = _sync;
      final text = jsonEncode({
        ...await _contents(),
        if (sync != null)
          'local': await _seal(utf8.encode(jsonEncode(sync)), _dataKey),
      });
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      if (Platform.isLinux || Platform.isMacOS) {
        await Process.run('chmod', ['600', tmp.path]);
      }
      await tmp.rename(file.path);
    });
    return _pending = next;
  }
}
