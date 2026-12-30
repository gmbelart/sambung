// Salinan lib/vault.dart sebelum ada recovery key (dac6c52), untuk menguji
// bahwa perangkat yang belum diperbarui tetap cocok.

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import 'package:sambung/github.dart';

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

  Map<String, Object> toJson() => {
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
  OpenedVault._(this._dataKey, this._wrap, this.hosts);

  final List<int> _dataKey;
  final Map<String, dynamic> _wrap;
  final Map<String, Host> hosts;

  static Future<OpenedVault> withPassword(String text, String password) async {
    final json = _parse(text);
    final Map<String, dynamic> wrap = json['wrap'];
    final int memory = wrap['memory'], iterations = wrap['iterations'];
    // File bisa datang dari sinkronisasi, jadi batasi beban KDF.
    if (memory < 8 || memory > 262144 || iterations < 1 || iterations > 10) {
      throw const FormatException('Parameter brankas tidak wajar');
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
    return OpenedVault._(dataKey, wrap, await _readHosts(json, dataKey));
  }

  /// Dengan kunci yang disimpan perangkat ini, tanpa master password.
  static Future<OpenedVault> withKey(String text, List<int> dataKey) async {
    final json = _parse(text);
    try {
      final hosts = await _readHosts(json, dataKey);
      return OpenedVault._(dataKey, json['wrap'], hosts);
    } on SecretBoxAuthenticationError {
      throw WrongPassword();
    }
  }
}

Map<String, dynamic> _parse(String text) {
  final json = jsonDecode(text) as Map<String, dynamic>;
  if (json['version'] != 1) {
    throw const FormatException('Versi brankas tidak dikenal');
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

/// Perubahan terbaru menang. Bila waktunya sama persis, hasilnya tetap harus
/// sama di semua perangkat.
bool _wins(Host a, Host b) {
  final time = a.updatedAt.compareTo(b.updatedAt);
  if (time != 0) return time > 0;
  if (a.deleted != b.deleted) return a.deleted;
  return jsonEncode(a).compareTo(jsonEncode(b)) > 0;
}

/// Brankas terenkripsi. Isi dienkripsi dengan kunci data acak, dan kunci itu
/// dibungkus oleh master password (nanti juga oleh recovery key).
class Vault extends ChangeNotifier {
  Vault._(this.file, this._dataKey, this._wrap, this._hosts, this._sync);

  final File file;
  List<int> _dataKey;
  Map<String, dynamic> _wrap;
  final Map<String, Host> _hosts;
  SyncConfig? _sync;
  Future<void> _pending = Future.value();

  List<Host> get hosts => _hosts.values.where((h) => !h.deleted).toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

  /// Login GitHub perangkat ini. Hanya disimpan lokal, tidak ikut diunggah.
  SyncConfig? get sync => _sync;

  static Future<Vault> create(
    File file,
    String password, {
    KdfParams kdf = const KdfParams(),
    SyncConfig? sync,
  }) async {
    final salt = _randomBytes(16);
    final dataKey = _randomBytes(32);
    final wrap = {
      'salt': base64.encode(salt),
      'memory': kdf.memory,
      'iterations': kdf.iterations,
      ...await _seal(dataKey, await _derive(password, salt, kdf)),
    };
    final vault = Vault._(file, dataKey, wrap, {}, sync);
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
      opened._wrap,
      opened.hosts,
      sync == null ? null : SyncConfig.fromJson(sync),
    );
  }

  /// Memasang brankas dari GitHub di perangkat baru.
  static Future<Vault> install(
    File file,
    OpenedVault remote,
    SyncConfig sync,
  ) async {
    final vault = Vault._(file, remote._dataKey, remote._wrap, {
      ...remote.hosts,
    }, sync);
    await vault._save();
    return vault;
  }

  Future<void> put(Host host) {
    // Jam perangkat bisa mundur, tapi perubahan baru harus tetap menang.
    final now = DateTime.now().toUtc();
    final old = _hosts[host.id]?.updatedAt;
    host.updatedAt = old == null || now.isAfter(old)
        ? now
        : old.add(const Duration(milliseconds: 1));
    _hosts[host.id] = host;
    notifyListeners();
    return _save();
  }

  /// Menyisakan penanda hapus tanpa rahasia apa pun.
  Future<void> remove(String id) =>
      put(Host(id: id, label: '', address: '', username: '', deleted: true));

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
  Future<Map<String, Host>?> openRemote(String text) async {
    try {
      return await _readHosts(_parse(text), _dataKey);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  /// Menggabungkan per host. Hasilnya true bila [remote] perlu diperbarui.
  Future<bool> merge(Map<String, Host> remote) async {
    var changed = false;
    for (final r in remote.values) {
      final mine = _hosts[r.id];
      if (mine == null || _wins(r, mine)) {
        _hosts[r.id] = r;
        changed = true;
      }
    }
    final behind = _hosts.values.any((h) {
      final r = remote[h.id];
      return r == null || _wins(h, r);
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
    _wrap = remote._wrap;
    _sync = sync;
    await merge(remote.hosts);
    await _save();
  }

  Future<Map<String, Object>> _contents() async => {
    'version': 1,
    'wrap': _wrap,
    'data': await _seal(
      utf8.encode(jsonEncode(_hosts.values.toList())),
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
      if (Platform.isLinux) await Process.run('chmod', ['600', tmp.path]);
      await tmp.rename(file.path);
    });
    return _pending = next;
  }
}
