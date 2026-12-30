import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/services.dart';

import 'strings.dart';

/// Tempat satu rahasia di penyimpanan aman milik sistem.
abstract class SecretStore {
  Future<bool> exists();

  /// Null bila belum ada yang tersimpan.
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();

  /// Null bila sistem ini belum didukung. [strings] dipakai di jendela sidik
  /// jari milik sistem.
  static SecretStore? forPlatform(Strings Function() strings) =>
      Platform.isAndroid
      ? AndroidSecretStore(strings)
      : Platform.isLinux
      ? KeyringSecretStore()
      : Platform.isWindows || Platform.isMacOS
      ? DesktopChannelSecretStore()
      : null;
}

/// Pengguna membatalkan sidik jari atau PIN.
class SecretCancelled implements Exception {}

/// Rahasianya tidak akan pernah bisa dibaca lagi.
class SecretBroken implements Exception {}

/// Penyimpanannya sedang tidak bisa dipakai.
class SecretUnavailable implements Exception {}

/// Android Keystore, lihat DeviceKeyHandler.kt.
class AndroidSecretStore implements SecretStore {
  AndroidSecretStore(this._strings);

  final Strings Function() _strings;
  static const _channel = MethodChannel('sambung/kunci');

  Future<T?> _call<T>(String method, [String? value]) async {
    final tr = _strings();
    try {
      return await _channel.invokeMethod<T>(method, {
        'value': value,
        'title': tr.unlockSambung,
        'subtitle': tr.fingerprintPrompt,
        'cancel': tr.cancel,
      });
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'batal' => SecretCancelled(),
        'rusak' => SecretBroken(),
        _ => SecretUnavailable(),
      };
    }
  }

  @override
  Future<bool> exists() async => await _call<bool>('exists') ?? false;
  @override
  Future<String?> read() => _call('read');
  @override
  Future<void> write(String value) => _call('write', value);
  @override
  Future<void> clear() => _call('clear');
}

/// Penyimpanan aman desktop (Windows Credential Manager, macOS Keychain) lewat
/// MethodChannel native.
class DesktopChannelSecretStore implements SecretStore {
  static const _channel = MethodChannel('sambung/kunci');

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'batal' => SecretCancelled(),
        'rusak' => SecretBroken(),
        _ => SecretUnavailable(),
      };
    } on MissingPluginException {
      throw SecretUnavailable();
    }
  }

  @override
  Future<bool> exists() async => await _call<bool>('exists') ?? false;

  @override
  Future<String?> read() => _call<String>('read');

  @override
  Future<void> write(String value) => _call<void>('write', {'value': value});

  @override
  Future<void> clear() => _call<void>('clear');
}

/// Keyring login di Linux (GNOME Keyring, KWallet, KeePassXC) lewat D-Bus.
/// https://specifications.freedesktop.org/secret-service/latest/
class KeyringSecretStore implements SecretStore {
  static const _name = 'org.freedesktop.secrets';
  static const _service = 'org.freedesktop.Secret.Service';
  static const _item = 'org.freedesktop.Secret.Item';
  static final _root = DBusObjectPath('/org/freedesktop/secrets');
  static final _none = DBusObjectPath('/');
  static final _attributes = DBusDict(DBusSignature('s'), DBusSignature('s'), {
    const DBusString('application'): const DBusString('dev.sambung.sambung'),
    const DBusString('type'): const DBusString('kunci-brankas'),
  });

  Future<T> _run<T>(Future<T> Function(DBusClient) action) async {
    final client = DBusClient.session();
    try {
      return await action(client);
    } on SecretUnavailable {
      rethrow;
    } catch (_) {
      // Tanpa D-Bus, tanpa layanan keyring, atau ditolak.
      throw SecretUnavailable();
    } finally {
      await client.close();
    }
  }

  Future<List<DBusValue>> _call(
    DBusClient client,
    DBusObjectPath path,
    String interface,
    String method,
    List<DBusValue> values,
  ) async => (await DBusRemoteObject(
    client,
    name: _name,
    path: path,
  ).callMethod(interface, method, values)).returnValues;

  /// Menampilkan dialog keyring bila diminta, lalu menunggu jawabannya.
  Future<void> _prompt(DBusClient client, DBusValue prompt) async {
    final path = prompt.asObjectPath();
    if (path == _none) return;
    const interface = 'org.freedesktop.Secret.Prompt';
    final done = DBusSignalStream(
      client,
      sender: _name,
      interface: interface,
      name: 'Completed',
      path: path,
    ).first;
    await _call(client, path, interface, 'Prompt', const [DBusString('')]);
    if ((await done).values.first.asBoolean()) throw SecretUnavailable();
  }

  Future<void> _unlock(DBusClient client, DBusObjectPath path) async {
    final r = await _call(client, _root, _service, 'Unlock', [
      DBusArray.objectPath([path]),
    ]);
    await _prompt(client, r[1]);
  }

  /// Item yang tersimpan, beserta apakah keyring-nya masih terkunci.
  Future<(DBusObjectPath, bool)?> _find(DBusClient client) async {
    final r = await _call(client, _root, _service, 'SearchItems', [
      _attributes,
    ]);
    final open = r[0].asObjectPathArray(), locked = r[1].asObjectPathArray();
    if (open.isNotEmpty) return (open.first, false);
    if (locked.isNotEmpty) return (locked.first, true);
    return null;
  }

  Future<DBusValue> _session(DBusClient client) async => (await _call(
    client,
    _root,
    _service,
    'OpenSession',
    const [DBusString('plain'), DBusVariant(DBusString(''))],
  ))[1];

  @override
  Future<bool> exists() => _run((c) async => await _find(c) != null);

  @override
  Future<String?> read() => _run((c) async {
    final found = await _find(c);
    if (found == null) return null;
    final (path, locked) = found;
    if (locked) await _unlock(c, path);
    final r = await _call(c, path, _item, 'GetSecret', [await _session(c)]);
    return utf8.decode(r[0].asStruct()[2].asByteArray().toList());
  });

  @override
  Future<void> write(String value) => _run((c) async {
    final alias = await _call(c, _root, _service, 'ReadAlias', const [
      DBusString('default'),
    ]);
    final collection = alias[0].asObjectPath();
    if (collection == _none) throw SecretUnavailable();
    await _unlock(c, collection);
    final r = await _call(
      c,
      collection,
      'org.freedesktop.Secret.Collection',
      'CreateItem',
      [
        DBusDict.stringVariant({
          '$_item.Label': const DBusString('Sambung: vault key'),
          '$_item.Attributes': _attributes,
        }),
        DBusStruct([
          await _session(c),
          DBusArray.byte(const []),
          DBusArray.byte(utf8.encode(value)),
          const DBusString('text/plain'),
        ]),
        const DBusBoolean(true),
      ],
    );
    await _prompt(c, r[1]);
  });

  @override
  Future<void> clear() => _run((c) async {
    final found = await _find(c);
    if (found == null) return;
    final r = await _call(c, found.$1, _item, 'Delete', const []);
    await _prompt(c, r[0]);
  });
}
