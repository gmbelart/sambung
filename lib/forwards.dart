import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
// Aplikasi masih memakai flutter/material sampai migrasi ke material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'strings.dart';
import 'terminal_page.dart';
import 'theme.dart';
import 'vault.dart';

/// Jenis penerusan port SSH.
enum ForwardType {
  local('local'),
  remote('remote'),
  socks('dynamic');

  const ForwardType(this.wire);

  /// Nilai yang disimpan di JSON brankas.
  final String wire;

  static ForwardType? fromWire(Object? value) => switch (value) {
    'local' => local,
    'remote' => remote,
    'dynamic' => socks,
    _ => null,
  };
}

/// Menghapus tanda kurung siku IPv6 seperti `[::1]` menjadi `::1`.
String stripHostBrackets(String host) {
  final s = host.trim();
  if (s.startsWith('[') && s.endsWith(']') && s.length > 2) {
    return s.substring(1, s.length - 1).trim();
  }
  return s;
}

/// Memformat alamat dan port, membungkus IPv6 dengan tanda kurung siku.
String formatHostPort(String host, int port) {
  final clean = stripHostBrackets(host);
  return clean.contains(':') ? '[$clean]:$port' : '$clean:$port';
}

/// Apakah alamat hanya dapat diakses dari perangkat itu sendiri.
bool isLoopbackHost(String host) {
  final clean = stripHostBrackets(host).toLowerCase();
  if (clean.isEmpty || clean == 'localhost') return true;
  final parsed = InternetAddress.tryParse(clean);
  return parsed != null && parsed.isLoopback;
}

bool _isWildcardHost(String host) {
  final clean = stripHostBrackets(host).toLowerCase();
  return clean == '0.0.0.0' || clean == '::' || clean == '*';
}

/// Memecah teks tujuan `alamat:port`, `[::1]:5432`, atau nomor port saja
/// (dengan bawaan `localhost`). Null bila tidak valid.
({String host, int port})? parseTargetAddress(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final barePort = int.tryParse(s);
  if (barePort != null) {
    return barePort >= 1 && barePort <= 65535
        ? (host: 'localhost', port: barePort)
        : null;
  }
  String host;
  String portText;
  if (s.startsWith('[')) {
    final close = s.indexOf(']');
    if (close < 2 || close + 2 > s.length || s[close + 1] != ':') {
      return null;
    }
    host = s.substring(1, close).trim();
    portText = s.substring(close + 2).trim();
  } else {
    final colon = s.lastIndexOf(':');
    if (colon < 0 || s.indexOf(':') != colon) return null;
    host = s.substring(0, colon).trim();
    portText = s.substring(colon + 1).trim();
  }
  if (host.isEmpty) host = 'localhost';
  if (host.contains(RegExp(r'\s'))) return null;
  final port = int.tryParse(portText);
  if (port == null || port < 1 || port > 65535) return null;
  return (host: host, port: port);
}

/// Satu aturan penerusan port milik host atau sementara di sesi aktif.
class Forward {
  Forward({
    required this.type,
    String bindHost = '127.0.0.1',
    required this.bindPort,
    String host = '',
    int port = 0,
  }) : bindHost = _cleanBindHost(bindHost),
       host = type == ForwardType.socks ? '' : stripHostBrackets(host),
       port = type == ForwardType.socks ? 0 : port;

  final ForwardType type;
  final String bindHost;
  final int bindPort;
  final String host;
  final int port;

  static String _cleanBindHost(String value) {
    final clean = stripHostBrackets(value);
    return clean.isEmpty ? '127.0.0.1' : clean;
  }

  /// Apakah port dibuka di sisi perangkat ini (lokal dan SOCKS5).
  bool get isLocalSide => type != ForwardType.remote;

  /// Alamat dengar yang bisa disalin pengguna.
  String listenAddress([int? actualPort]) =>
      formatHostPort(bindHost, actualPort ?? bindPort);

  /// Alamat tujuan terformat, kosong untuk SOCKS5.
  String get targetAddress =>
      type == ForwardType.socks ? '' : formatHostPort(host, port);

  /// Kunci unik berdasarkan sisi, alamat dengar, dan port untuk mendeteksi
  /// aturan ganda atau bentrok antar sesi.
  String get bindKey {
    final side = isLocalSide ? 'local' : 'remote';
    var h = bindHost.toLowerCase();
    if (h == 'localhost') h = '127.0.0.1';
    return '$side|$h|$bindPort';
  }

  /// Apakah dua aturan berebut alamat dan port yang sama di sisi yang sama.
  bool conflictsWith(Forward other) {
    if (isLocalSide != other.isLocalSide || bindPort != other.bindPort) {
      return false;
    }
    if (bindKey == other.bindKey) return true;
    return _isWildcardHost(bindHost) || _isWildcardHost(other.bindHost);
  }

  Map<String, Object> toJson() => switch (type) {
    ForwardType.socks => {
      'type': type.wire,
      'bindHost': bindHost,
      'bindPort': bindPort,
    },
    ForwardType.local || ForwardType.remote => {
      'type': type.wire,
      'bindHost': bindHost,
      'bindPort': bindPort,
      'host': host,
      'port': port,
    },
  };

  /// Membaca satu aturan secara toleran. Mengembalikan null bila tidak valid.
  static Forward? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final type = ForwardType.fromWire(raw['type']);
    if (type == null) return null;
    final bindPort = raw['bindPort'];
    if (bindPort is! int || bindPort < 1 || bindPort > 65535) return null;
    final rawBindHost = raw['bindHost'];
    if (rawBindHost != null && rawBindHost is! String) return null;
    final bindHost = _cleanBindHost(rawBindHost ?? '');
    if (type == ForwardType.socks) {
      return Forward(
        type: ForwardType.socks,
        bindHost: bindHost,
        bindPort: bindPort,
      );
    }
    final rawHost = raw['host'];
    final port = raw['port'];
    if (rawHost is! String) return null;
    final host = stripHostBrackets(rawHost);
    if (host.isEmpty) return null;
    if (port is! int || port < 1 || port > 65535) return null;
    return Forward(
      type: type,
      bindHost: bindHost,
      bindPort: bindPort,
      host: host,
      port: port,
    );
  }

  /// Membaca daftar aturan dari `Host.extra['forwards']` secara toleran.
  static List<Forward> parseList(Object? raw) {
    if (raw is! List) return const [];
    return [for (final item in raw) ?Forward.fromJson(item)];
  }

  @override
  bool operator ==(Object other) =>
      other is Forward &&
      type == other.type &&
      bindHost == other.bindHost &&
      bindPort == other.bindPort &&
      host == other.host &&
      port == other.port;

  @override
  int get hashCode => Object.hash(type, bindHost, bindPort, host, port);
}

extension HostForwards on Host {
  static const extraKey = 'forwards';

  List<Forward> get forwards => Forward.parseList(extra?[extraKey]);
}

/// Menulis daftar aturan ke peta `extra` host, atau menghapus kuncinya bila
/// kosong supaya brankas tetap bersih.
void writeForwardsExtra(Map<String, dynamic> extra, List<Forward> forwards) {
  if (forwards.isEmpty) {
    extra.remove(HostForwards.extraKey);
  } else {
    extra[HostForwards.extraKey] = [for (final f in forwards) f.toJson()];
  }
}

enum ForwardStatus { opening, open, stopped, failed }

/// Keadaan satu aturan port pada sesi aktif.
class ForwardEntry {
  ForwardEntry({required this.rule, this.temporary = false});

  final Forward rule;
  final bool temporary;
  ForwardStatus status = ForwardStatus.stopped;

  /// Alasan kegagalan bila [status] adalah [ForwardStatus.failed].
  Message? error;

  /// Catatan dari koneksi yang gagal saat port tetap terbuka.
  Message? note;

  /// Port yang benar-benar terbuka saat aktif.
  int? activePort;

  SSHPortForward? _handle;
  int _op = 0;
  Timer? _retry;
}

/// Melacak port yang sedang dipakai sesi-sesi Sambung lain supaya bentrok
/// antar sesi bisa dijelaskan dengan jelas.
class _PortClaim {
  _PortClaim({required this.owner, required this.rule, this.serverKey});

  final PortForwards owner;
  final Forward rule;
  final String? serverKey;

  bool conflicts(Forward other, PortForwards requester, String? otherServer) {
    if (owner == requester) return false;
    if (rule.isLocalSide) {
      return other.isLocalSide && rule.conflictsWith(other);
    }
    return !other.isLocalSide &&
        serverKey != null &&
        serverKey == otherServer &&
        rule.conflictsWith(other);
  }
}

final _activeClaims = <_PortClaim>{};

/// Pengelola port forwarding untuk satu [SshSession].
class PortForwards extends ChangeNotifier {
  final _entries = <ForwardEntry>[];

  /// Jeda mencoba lagi port remote yang masih dipegang koneksi lama di server.
  /// Yang terakhir diulang sampai [retryLimit].
  @visibleForTesting
  static List<Duration> retryDelays = const [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];
  static const retryLimit = Duration(minutes: 10);

  /// Port remote yang pernah dibuka di tab ini, jadi server mengizinkannya.
  final _allowedRemote = <Forward>{};
  final _inFlight = <Future<void>>{};
  final _closing = <Future<void>>{};

  SSHClient? _client;
  String? _serverKey;
  int _generation = 0;
  bool _disposed = false;

  List<ForwardEntry> get entries => List.unmodifiable(_entries);

  int get openCount =>
      _entries.where((e) => e.status == ForwardStatus.open).length;

  bool get isConnected => _client != null && !_disposed;

  /// Menunggu semua proses buka atau tutup yang sedang berjalan selesai.
  Future<void> get settled async {
    while (_inFlight.isNotEmpty || _closing.isNotEmpty) {
      final pending = [..._inFlight, ..._closing];
      await Future.wait(pending);
    }
  }

  /// Membuka semua [rules] bersama port sementara yang sudah ada di tab ini.
  Future<void> open(
    SSHClient client,
    List<Forward> rules, {
    String? serverKey,
  }) async {
    if (_disposed) return;
    final gen = ++_generation;
    final previousClose = _beginStop(keepEntries: true);

    final keptTemporary = [
      for (final e in _entries)
        if (e.temporary && !rules.any((r) => r.conflictsWith(e.rule)))
          ForwardEntry(rule: e.rule, temporary: true),
    ];

    _entries
      ..clear()
      ..addAll([for (final r in rules) ForwardEntry(rule: r)])
      ..addAll(keptTemporary);
    _client = client;
    _serverKey = serverKey;
    for (final e in _entries) {
      e.status = ForwardStatus.opening;
      e.error = null;
      e.note = null;
      e.activePort = null;
    }
    _notify();

    // Tunggu soket dari sambungan sebelumnya benar-benar tertutup sebelum
    // membuka lagi port yang sama.
    await previousClose;
    if (_disposed || gen != _generation) return;

    // Bila koneksi SSH berakhir karena sebab apa pun, semua port ikut berhenti.
    // Galatnya sudah ditangani sesi, jadi di sini diabaikan.
    client.done.whenComplete(() {
      if (!_disposed && gen == _generation) unawaited(stop());
    }).ignore();

    if (_entries.isEmpty) return;
    await Future.wait([
      for (final entry in List.of(_entries)) _openEntry(entry, client, gen),
    ]);
  }

  /// Menghentikan semua port dan menunggu penutupannya selesai.
  Future<void> stop() async {
    ++_generation;
    await _beginStop(keepEntries: true);
    _notify();
  }

  Future<void> _beginStop({required bool keepEntries}) {
    _client = null;
    _releaseAllClaims();
    final closes = <Future<void>>[];
    for (final entry in _entries) {
      entry._op++;
      entry._retry?.cancel();
      entry.status = ForwardStatus.stopped;
      entry.error = null;
      entry.note = null;
      entry.activePort = null;
      final handle = entry._handle;
      entry._handle = null;
      if (handle != null) closes.add(_closeHandle(handle));
    }
    if (!keepEntries) _entries.clear();
    final pending = [...closes, ..._inFlight];
    if (pending.isEmpty) return Future<void>.value();
    final future = Future.wait(pending).then((_) {});
    _trackClosing(future);
    return future;
  }

  Future<void> stopEntry(ForwardEntry entry) async {
    if (!_entries.contains(entry)) return;
    entry._op++;
    entry._retry?.cancel();
    _releaseEntryClaim(entry.rule);
    final handle = entry._handle;
    entry._handle = null;
    entry.status = ForwardStatus.stopped;
    entry.error = null;
    entry.note = null;
    entry.activePort = null;
    _notify();
    if (handle != null) await _closeHandle(handle);
  }

  Future<void> startEntry(ForwardEntry entry) async {
    final client = _client;
    if (_disposed || client == null || !_entries.contains(entry)) return;
    if (entry.status == ForwardStatus.open ||
        entry.status == ForwardStatus.opening) {
      return;
    }
    await _openEntry(entry, client, _generation);
  }

  Future<void> addTemporary(Forward rule) async {
    if (_disposed) return;
    final entry = ForwardEntry(rule: rule, temporary: true);
    _entries.add(entry);
    final client = _client;
    if (client == null) {
      entry.status = ForwardStatus.stopped;
      _notify();
      return;
    }
    await _openEntry(entry, client, _generation);
  }

  Future<void> removeTemporary(ForwardEntry entry) async {
    if (!entry.temporary || !_entries.contains(entry)) return;
    await stopEntry(entry);
    _entries.remove(entry);
    _notify();
  }

  Future<void> _openEntry(
    ForwardEntry entry,
    SSHClient client,
    int gen, {
    int retries = 0,
    Duration waited = Duration.zero,
  }) {
    final op = ++entry._op;
    entry._retry?.cancel();
    bool stale() =>
        _disposed ||
        gen != _generation ||
        op != entry._op ||
        !_entries.contains(entry);

    final rule = entry.rule;
    entry.status = ForwardStatus.opening;
    entry.error = null;
    entry.note = null;
    entry.activePort = null;
    _notify();

    // Periksa bentrok dengan sesi Sambung lain sebelum mencoba bind.
    final claimedByOther = _activeClaims.any(
      (c) => c.conflicts(rule, this, _serverKey),
    );
    if (claimedByOther) {
      entry.status = ForwardStatus.failed;
      entry.error = (tr) => tr.forwardsInUseBySambung(rule.bindPort);
      _notify();
      return Future<void>.value();
    }

    final claim = _PortClaim(owner: this, rule: rule, serverKey: _serverKey);
    _activeClaims.add(claim);

    final task = () async {
      SSHPortForward? handle;
      try {
        handle = await _dial(client, entry, () => stale());
        if (stale()) {
          _activeClaims.remove(claim);
          await _closeHandle(handle);
          return;
        }
        entry._handle = handle;
        entry.status = ForwardStatus.open;
        entry.activePort = handle.port;
        entry.error = null;
        if (!rule.isLocalSide) _allowedRemote.add(rule);
        _notify();

        final activeHandle = handle;
        unawaited(
          activeHandle.done.whenComplete(() {
            _activeClaims.remove(claim);
            if (!stale() && entry._handle == activeHandle) {
              entry._handle = null;
              entry.activePort = null;
              if (entry.status == ForwardStatus.open) {
                entry.status = ForwardStatus.stopped;
                _notify();
              }
            }
          }),
        );
      } catch (e) {
        _activeClaims.remove(claim);
        if (handle != null) await _closeHandle(handle);
        if (stale()) return;
        entry.status = ForwardStatus.failed;
        entry.error = _explainOpenError(e, rule);
        entry.activePort = null;
        // Server yang tadinya mengizinkan biasanya hanya belum sadar koneksi
        // lama sudah mati, dan masih memegang port-nya.
        if (e is SSHForwardError && _allowedRemote.contains(rule)) {
          entry.error = (tr) => tr.forwardsHeldByOldConnection;
          final delay = retryDelays[retries.clamp(0, retryDelays.length - 1)];
          if (waited + delay <= retryLimit) {
            entry._retry = Timer(delay, () {
              if (stale()) return;
              unawaited(
                _openEntry(
                  entry,
                  client,
                  gen,
                  retries: retries + 1,
                  waited: waited + delay,
                ),
              );
            });
          }
        }
        _notify();
      }
    }();

    _inFlight.add(task);
    task.whenComplete(() => _inFlight.remove(task));
    return task;
  }

  Future<SSHPortForward> _dial(
    SSHClient client,
    ForwardEntry entry,
    bool Function() stale,
  ) {
    final rule = entry.rule;
    void onConnectionError(Object error, StackTrace _) {
      if (stale() || entry.status != ForwardStatus.open) return;
      entry.note = _explainConnectionError(error, rule);
      _notify();
    }

    final bindHost = _effectiveBindHost(rule);
    return switch (rule.type) {
      ForwardType.local => client.forwardLocalPort(
        rule.host,
        rule.port,
        bindHost: bindHost,
        bindPort: rule.bindPort,
        onConnectionError: onConnectionError,
      ),
      ForwardType.remote => client.forwardRemotePort(
        rule.host,
        rule.port,
        bindHost: bindHost,
        bindPort: rule.bindPort,
        onConnectionError: onConnectionError,
      ),
      ForwardType.socks => client.forwardDynamic(
        bindHost: bindHost,
        bindPort: rule.bindPort,
      ),
    };
  }

  static String _effectiveBindHost(Forward rule) {
    final clean = stripHostBrackets(rule.bindHost);
    if (clean.isEmpty) return '127.0.0.1';
    if (clean == '*') return rule.type == ForwardType.remote ? '' : '0.0.0.0';
    return clean;
  }

  static Message _explainOpenError(Object error, Forward rule) {
    if (error is SSHForwardError) {
      return (tr) => tr.forwardsServerRefused;
    }
    if (error is SocketException) {
      if (_isAddressInUse(error)) {
        return (tr) => tr.forwardsInUseByOther(rule.bindPort);
      }
      if (_isPermissionDenied(error)) {
        return (tr) => tr.forwardsPermissionDenied(rule.bindPort);
      }
    }
    return (tr) => tr.forwardsOpenFailed('$error');
  }

  static Message _explainConnectionError(Object error, Forward rule) {
    if (error is SSHChannelOpenError) {
      if (error.code == 1) return (tr) => tr.forwardsServerRefused;
      return (tr) => tr.forwardsTargetUnreachable(rule.targetAddress);
    }
    if (error is SocketException) {
      return (tr) => tr.forwardsTargetUnreachable(rule.targetAddress);
    }
    return (tr) => tr.forwardsConnectionError('$error');
  }

  static bool _isAddressInUse(SocketException e) {
    final code = e.osError?.errorCode;
    if (code == 98 || code == 48 || code == 10048) return true;
    final msg = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    return msg.contains('address already in use') ||
        msg.contains('only one usage of each socket address') ||
        msg.contains('shared flag to bind');
  }

  static bool _isPermissionDenied(SocketException e) {
    final code = e.osError?.errorCode;
    if (code == 13 || code == 10013) return true;
    final msg = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    return msg.contains('permission denied') ||
        msg.contains('access is denied');
  }

  Future<void> _closeHandle(SSHPortForward handle) {
    final future = handle.close().catchError((_) {});
    _trackClosing(future);
    return future;
  }

  void _trackClosing(Future<void> future) {
    _closing.add(future);
    future.whenComplete(() => _closing.remove(future));
  }

  void _releaseAllClaims() {
    _activeClaims.removeWhere((c) => c.owner == this);
  }

  void _releaseEntryClaim(Forward rule) {
    _activeClaims.removeWhere((c) => c.owner == this && c.rule == rule);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _beginStop(keepEntries: false);
    super.dispose();
  }
}

/// Menghubungkan satu [PortForwards] ke tiap [SshSession] tanpa mengubah bidang
/// kelasnya di berkas bersama.
final _sessionForwards = Expando<PortForwards>('forwards');

extension SshSessionForwards on SshSession {
  PortForwards get forwards => _sessionForwards[this] ??= PortForwards();
}

/// Menghentikan port forwarding sesi bila sudah pernah dibuat.
Future<void> stopSessionForwards(SshSession session) {
  final existing = _sessionForwards[session];
  return existing == null ? Future<void>.value() : existing.stop();
}

// ============================================================================
// Tampilan: bagian Port di formulir host, dialog tambah/ubah, dan panel sesi.
// ============================================================================

String _typeLabel(ForwardType type, Strings tr) => switch (type) {
  ForwardType.local => tr.forwardsTypeLocal,
  ForwardType.remote => tr.forwardsTypeRemote,
  ForwardType.socks => tr.forwardsTypeSocks,
};

String _typeDescription(ForwardType type, Strings tr) => switch (type) {
  ForwardType.local => tr.forwardsDescLocal,
  ForwardType.remote => tr.forwardsDescRemote,
  ForwardType.socks => tr.forwardsDescSocks,
};

String _ruleRouteText(Forward rule, {int? actualPort}) {
  final listen = rule.listenAddress(actualPort);
  return switch (rule.type) {
    ForwardType.local => '$listen → ${rule.targetAddress}',
    ForwardType.remote => '$listen ← ${rule.targetAddress}',
    ForwardType.socks => listen,
  };
}

/// Bagian Port di formulir host. Tertutup bila kosong.
class ForwardsSection extends StatelessWidget {
  const ForwardsSection({
    super.key,
    required this.forwards,
    required this.onChanged,
  });

  final List<Forward> forwards;
  final VoidCallback onChanged;

  Future<void> _add(BuildContext context) async {
    final created = await ForwardRuleDialog.show(context, existing: forwards);
    if (created == null) return;
    forwards.add(created);
    onChanged();
  }

  Future<void> _edit(BuildContext context, int index) async {
    final others = [
      for (var i = 0; i < forwards.length; i++)
        if (i != index) forwards[i],
    ];
    final updated = await ForwardRuleDialog.show(
      context,
      initial: forwards[index],
      existing: others,
    );
    if (updated == null) return;
    forwards[index] = updated;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    return Material(
      color: c.surfaceContainerHigh.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: forwards.isNotEmpty,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          leading: const Icon(Icons.alt_route),
          title: Text(
            forwards.isEmpty
                ? tr.forwardsTitle
                : tr.forwardsTitleCount(forwards.length),
            style: theme.textTheme.titleSmall,
          ),
          children: [
            if (forwards.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr.forwardsEmptyHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else ...[
              for (var i = 0; i < forwards.length; i++)
                _HostForwardTile(
                  rule: forwards[i],
                  onEdit: () => unawaited(_edit(context, i)),
                  onDelete: () {
                    forwards.removeAt(i);
                    onChanged();
                  },
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr.forwardsNextConnectHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: Text(tr.forwardsAdd),
                onPressed: () => unawaited(_add(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HostForwardTile extends StatelessWidget {
  const _HostForwardTile({
    required this.rule,
    required this.onEdit,
    required this.onDelete,
  });

  final Forward rule;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final exposed = !isLoopbackHost(rule.bindHost);
    final lowPort = rule.bindPort < 1024;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: c.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  _typeLabel(rule.type, tr),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: c.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _ruleRouteText(rule),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontFamilyFallback: monoFallback,
                  ),
                ),
                if (exposed)
                  Text(
                    tr.forwardsPublicWarning,
                    style: theme.textTheme.bodySmall?.copyWith(color: c.error),
                  ),
                if (lowPort)
                  Text(
                    tr.forwardsLowPortNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr.forwardsEditRule,
            icon: const Icon(Icons.edit_outlined),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: tr.forwardsDeleteRule,
            icon: const Icon(Icons.delete_outline),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// Dialog tambah atau ubah satu aturan port forwarding.
class ForwardRuleDialog extends StatefulWidget {
  const ForwardRuleDialog({
    super.key,
    this.initial,
    this.existing = const [],
    this.temporary = false,
  });

  final Forward? initial;
  final List<Forward> existing;
  final bool temporary;

  static Future<Forward?> show(
    BuildContext context, {
    Forward? initial,
    List<Forward> existing = const [],
    bool temporary = false,
  }) => showDialog<Forward>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ForwardRuleDialog(
      initial: initial,
      existing: existing,
      temporary: temporary,
    ),
  );

  @override
  State<ForwardRuleDialog> createState() => _ForwardRuleDialogState();
}

class _ForwardRuleDialogState extends State<ForwardRuleDialog> {
  final _form = GlobalKey<FormState>();
  late ForwardType _type = widget.initial?.type ?? ForwardType.local;
  late final _bindPort = TextEditingController(
    text: widget.initial == null ? '' : '${widget.initial!.bindPort}',
  );
  late final _target = TextEditingController(
    text: widget.initial == null || widget.initial!.type == ForwardType.socks
        ? ''
        : widget.initial!.targetAddress,
  );
  late final _bindHost = TextEditingController(
    text: widget.initial?.bindHost ?? '127.0.0.1',
  );

  @override
  void dispose() {
    _bindPort.dispose();
    _target.dispose();
    _bindHost.dispose();
    super.dispose();
  }

  int? get _parsedBindPort => int.tryParse(_bindPort.text.trim());

  bool get _isLowPort {
    final p = _parsedBindPort;
    return p != null && p >= 1 && p < 1024;
  }

  bool get _isExposed => !isLoopbackHost(_bindHost.text);

  Forward _candidate(int bindPort) {
    final target = _type == ForwardType.socks
        ? null
        : parseTargetAddress(_target.text);
    return Forward(
      type: _type,
      bindHost: _bindHost.text,
      bindPort: bindPort,
      host: target?.host ?? '',
      port: target?.port ?? 0,
    );
  }

  String? _validateBindPort(String? value) {
    final tr = context.tr;
    final port = int.tryParse((value ?? '').trim());
    if (port == null || port < 1 || port > 65535) return tr.portRange;
    final candidate = Forward(
      type: _type,
      bindHost: _bindHost.text,
      bindPort: port,
    );
    if (widget.existing.any((e) => e.conflictsWith(candidate))) {
      return tr.forwardsDuplicate;
    }
    return null;
  }

  String? _validateTarget(String? value) {
    if (_type == ForwardType.socks) return null;
    return parseTargetAddress(value ?? '') == null
        ? context.tr.forwardsBadTarget
        : null;
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final port = int.parse(_bindPort.text.trim());
    Navigator.pop(context, _candidate(port));
  }

  Widget _typeOption(ForwardType type) {
    final tr = context.tr;
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final selected = _type == type;
    return Material(
      color: selected ? c.primaryContainer : c.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? c.primary : c.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _type = type),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
                color: selected ? c.primary : c.onSurfaceVariant,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      _typeLabel(type, tr),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: selected ? c.onPrimaryContainer : c.onSurface,
                      ),
                    ),
                    Text(
                      _typeDescription(type, tr),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: selected
                            ? c.onPrimaryContainer
                            : c.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _formBody() {
    final tr = context.tr;
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final nonDefaultBind =
        widget.initial != null && widget.initial!.bindHost != '127.0.0.1';
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final type in ForwardType.values) _typeOption(type),
          TextFormField(
            controller: _bindPort,
            autofocus: widget.initial == null,
            keyboardType: TextInputType.number,
            textInputAction: _type == ForwardType.socks
                ? TextInputAction.done
                : TextInputAction.next,
            validator: _validateBindPort,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr.forwardsListenPort,
              hintText: tr.forwardsListenPortHint,
            ),
          ),
          if (_isLowPort)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Icon(Icons.info_outline, size: 18, color: c.onSurfaceVariant),
                Expanded(
                  child: Text(
                    tr.forwardsLowPortNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          if (_type != ForwardType.socks)
            TextFormField(
              controller: _target,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              validator: _validateTarget,
              decoration: InputDecoration(
                labelText: _type == ForwardType.local
                    ? tr.forwardsTargetLocal
                    : tr.forwardsTargetRemote,
                hintText: tr.forwardsTargetHint,
                helperText: tr.forwardsTargetHelper,
                helperMaxLines: 3,
              ),
            ),
          Material(
            color: c.surfaceContainerHigh.withValues(alpha: 0.4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: c.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: nonDefaultBind || _isExposed,
                tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                title: Text(tr.forwardsAdvanced),
                children: [
                  TextFormField(
                    controller: _bindHost,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: tr.forwardsBindHost,
                      helperText: tr.forwardsBindHostHelper,
                      helperMaxLines: 2,
                    ),
                  ),
                  if (_isExposed) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 20,
                            color: c.onErrorContainer,
                          ),
                          Expanded(
                            child: Text(
                              tr.forwardsPublicWarning,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: c.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (widget.temporary)
            Text(
              tr.forwardsTemporaryHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: c.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final title = Text(
      widget.initial != null
          ? tr.forwardsEdit
          : widget.temporary
          ? tr.forwardsAddTemporary
          : tr.forwardsAdd,
    );
    if (MediaQuery.sizeOf(context).width < narrowWidth) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: tr.cancel,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
            title: title,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _formBody(),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: FilledButton(onPressed: _submit, child: Text(tr.save)),
            ),
          ),
        ),
      );
    }
    return AlertDialog(
      title: title,
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 4),
          child: _formBody(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(tr.save)),
      ],
    );
  }
}

/// Membuka panel Port untuk sesi SSH aktif (bottom sheet di HP, dialog di desktop).
Future<void> showPortForwardsPanel(BuildContext context, SshSession session) {
  final narrow = MediaQuery.sizeOf(context).width < narrowWidth;
  if (narrow) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: _PortForwardsPanel(session, sheet: true),
        ),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(context.tr.forwardsTitle),
      content: SizedBox(
        width: 520,
        child: _PortForwardsPanel(session, sheet: false),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr.close),
        ),
      ],
    ),
  );
}

class _PortForwardsPanel extends StatefulWidget {
  const _PortForwardsPanel(this.session, {required this.sheet});

  final SshSession session;
  final bool sheet;

  @override
  State<_PortForwardsPanel> createState() => _PortForwardsPanelState();
}

class _PortForwardsPanelState extends State<_PortForwardsPanel> {
  ForwardEntry? _copiedEntry;

  Future<void> _addTemporary() async {
    final forwards = widget.session.forwards;
    final created = await ForwardRuleDialog.show(
      context,
      existing: [for (final e in forwards.entries) e.rule],
      temporary: true,
    );
    if (created == null || !mounted) return;
    unawaited(forwards.addTemporary(created));
  }

  void _copy(ForwardEntry entry) {
    unawaited(
      Clipboard.setData(
        ClipboardData(text: entry.rule.listenAddress(entry.activePort)),
      ),
    );
    setState(() => _copiedEntry = entry);
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final forwards = session.forwards;
    return ListenableBuilder(
      listenable: Listenable.merge([session, forwards]),
      builder: (context, _) {
        final tr = context.tr;
        final theme = Theme.of(context);
        final c = theme.colorScheme;
        final entries = forwards.entries;
        final connected =
            session.status == SessionStatus.connected && forwards.isConnected;
        final body = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (widget.sheet)
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.forwardsTitle,
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          session.host.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr.close,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            if (!connected)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  tr.forwardsNoActiveSession,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.onSurfaceVariant,
                  ),
                ),
              ),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  tr.forwardsPanelEmpty,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: c.onSurfaceVariant,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => _ActiveForwardCard(
                    entry: entries[index],
                    connected: connected,
                    copied: _copiedEntry == entries[index],
                    onCopy: () => _copy(entries[index]),
                    onStop: () => unawaited(forwards.stopEntry(entries[index])),
                    onStart: () =>
                        unawaited(forwards.startEntry(entries[index])),
                    onRemove: entries[index].temporary
                        ? () => unawaited(
                            forwards.removeTemporary(entries[index]),
                          )
                        : null,
                  ),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: Text(tr.forwardsAddTemporary),
                onPressed: () => unawaited(_addTemporary()),
              ),
            ),
          ],
        );
        if (widget.sheet) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: body,
          );
        }
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.65,
          ),
          child: body,
        );
      },
    );
  }
}

class _ActiveForwardCard extends StatelessWidget {
  const _ActiveForwardCard({
    required this.entry,
    required this.connected,
    required this.copied,
    required this.onCopy,
    required this.onStop,
    required this.onStart,
    this.onRemove,
  });

  final ForwardEntry entry;
  final bool connected;
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback onStop;
  final VoidCallback onStart;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final statusLabel = switch (entry.status) {
      ForwardStatus.opening => tr.forwardsStatusOpening,
      ForwardStatus.open => tr.forwardsStatusOpen,
      ForwardStatus.stopped => tr.forwardsStatusStopped,
      ForwardStatus.failed => tr.forwardsStatusFailed,
    };
    final statusIcon = switch (entry.status) {
      ForwardStatus.opening => const SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      ForwardStatus.open => Icon(
        Icons.check_circle_outline,
        size: 18,
        color: c.primary,
      ),
      ForwardStatus.stopped => Icon(
        Icons.pause_circle_outline,
        size: 18,
        color: c.onSurfaceVariant,
      ),
      ForwardStatus.failed => Icon(
        Icons.error_outline,
        size: 18,
        color: c.error,
      ),
    };
    final running =
        entry.status == ForwardStatus.open ||
        entry.status == ForwardStatus.opening;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: entry.status == ForwardStatus.failed
              ? c.error.withValues(alpha: 0.6)
              : c.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Semantics(label: statusLabel, child: statusIcon),
              Text(
                _typeLabel(entry.rule.type, tr),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: c.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                statusLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: entry.status == ForwardStatus.failed
                      ? c.error
                      : c.onSurfaceVariant,
                ),
              ),
              if (entry.temporary)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: c.secondaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tr.forwardsTemporaryBadge,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: c.onSecondaryContainer,
                    ),
                  ),
                ),
            ],
          ),
          SelectableText(
            _ruleRouteText(entry.rule, actualPort: entry.activePort),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: monoFallback,
            ),
          ),
          if (entry.error case final err?)
            Text(
              err(tr),
              style: theme.textTheme.bodySmall?.copyWith(color: c.error),
            ),
          if (entry.note case final note?)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Icon(Icons.warning_amber_rounded, size: 16, color: c.error),
                Expanded(
                  child: Text(
                    note(tr),
                    style: theme.textTheme.bodySmall?.copyWith(color: c.error),
                  ),
                ),
              ],
            ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton.icon(
                icon: Icon(copied ? Icons.check : Icons.copy, size: 18),
                label: Text(copied ? tr.copied : tr.forwardsCopyAddress),
                onPressed: onCopy,
              ),
              if (running)
                TextButton.icon(
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(tr.forwardsStop),
                  onPressed: onStop,
                )
              else
                TextButton.icon(
                  icon: const Icon(Icons.play_arrow_outlined, size: 18),
                  label: Text(tr.forwardsStart),
                  onPressed: connected ? onStart : null,
                ),
              if (onRemove != null)
                IconButton(
                  tooltip: tr.forwardsDeleteRule,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onRemove,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
