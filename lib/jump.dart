// Mengikuti formulir host yang masih memakai Theme dari flutter/material.dart.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'strings.dart';
import 'vault.dart';

/// Batas jumlah host perantara berantai.
const maxJumpHops = 5;

extension HostJump on Host {
  /// Id host perantara, atau kosong bila sambungan langsung.
  String get jumpId => switch (extra?['jump']) {
    final String id => id,
    _ => '',
  };
}

/// Menulis atau menghapus pilihan host perantara pada peta [extra].
void setJumpId(Map<String, dynamic> extra, String jumpId) {
  if (jumpId.isEmpty) {
    extra.remove('jump');
  } else {
    extra['jump'] = jumpId;
  }
}

/// Host perantara yang dipilih sudah tidak ada di brankas.
class JumpMissing implements Exception {
  const JumpMissing(this.host, this.jumpId);
  final Host host;
  final String jumpId;

  @override
  String toString() => 'JumpMissing(${host.label} -> $jumpId)';
}

/// Rangkaian host perantara kembali ke host yang sama.
class JumpLoop implements Exception {
  const JumpLoop(this.host);
  final Host host;

  @override
  String toString() => 'JumpLoop(${host.label})';
}

/// Rangkaian host perantara melebihi [maxJumpHops].
class JumpTooDeep implements Exception {
  const JumpTooDeep();

  @override
  String toString() => 'JumpTooDeep(max $maxJumpHops)';
}

/// Gagal menyambung ke server perantara [jump].
class JumpFailed implements Exception {
  const JumpFailed(this.jump, this.cause);
  final Host jump;
  final Object cause;

  @override
  String toString() => 'JumpFailed(${jump.label}: $cause)';
}

/// Perantara [jump] tersambung, tetapi gagal meneruskan koneksi ke [target].
class JumpForwardFailed implements Exception {
  const JumpForwardFailed(this.jump, this.target, this.cause);
  final Host jump;
  final Host target;
  final Object cause;

  @override
  String toString() =>
      'JumpForwardFailed(${jump.label} -> ${target.label}: $cause)';
}

/// Dari perantara terluar sampai yang terdekat dengan [host].
/// Melempar [JumpMissing], [JumpLoop], atau [JumpTooDeep].
List<Host> jumpChain(Host host, Iterable<Host> hosts) {
  final byId = {for (final h in hosts) h.id: h};
  final seen = {host.id};
  final hops = <Host>[];
  var current = host;
  while (current.jumpId.isNotEmpty) {
    final nextId = current.jumpId;
    if (!seen.add(nextId)) throw JumpLoop(current);
    if (hops.length >= maxJumpHops) throw const JumpTooDeep();
    final next = byId[nextId];
    if (next == null) throw JumpMissing(current, nextId);
    hops.add(next);
    current = next;
  }
  return hops.reversed.toList();
}

/// Host tersimpan yang boleh dipilih sebagai perantara untuk [host]: bukan
/// dirinya sendiri dan tidak membentuk lingkaran, urut nama.
List<Host> jumpCandidates(Host? host, Iterable<Host> hosts) {
  final byId = {for (final h in hosts) h.id: h};
  bool createsLoop(Host candidate) {
    final seen = {if (host != null) host.id, candidate.id};
    var current = candidate;
    while (current.jumpId.isNotEmpty) {
      final nextId = current.jumpId;
      if (!seen.add(nextId)) return true;
      final next = byId[nextId];
      if (next == null) return false;
      current = next;
    }
    return false;
  }

  return [
    for (final h in hosts)
      if ((host == null || h.id != host.id) && !createsLoop(h)) h,
  ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
}

/// Apakah pilihan perantara perlu ditampilkan di formulir host.
bool hasJumpChoice(Host? host, Iterable<Host> hosts, String currentJumpId) =>
    currentJumpId.isNotEmpty || jumpCandidates(host, hosts).isNotEmpty;

/// Jumlah host lain yang jalurnya melewati [host].
int jumpDependentCount(Host host, Iterable<Host> hosts) {
  final byId = {for (final h in hosts) h.id: h};
  var count = 0;
  for (final other in hosts) {
    if (other.id == host.id) continue;
    final seen = {other.id};
    var current = other;
    while (current.jumpId.isNotEmpty) {
      final nextId = current.jumpId;
      if (nextId == host.id) {
        count++;
        break;
      }
      if (!seen.add(nextId)) break;
      final next = byId[nextId];
      if (next == null) break;
      current = next;
    }
  }
  return count;
}

/// Keterangan singkat perantara untuk daftar host, atau null bila langsung.
String? jumpSubtitle(Host host, Iterable<Host> hosts, Strings tr) {
  if (host.jumpId.isEmpty) return null;
  final jump = hosts.where((h) => h.id == host.jumpId).firstOrNull;
  return jump == null ? tr.jumpViaMissing : tr.jumpVia(jump.label);
}

class JumpHostField extends StatelessWidget {
  const JumpHostField({
    super.key,
    required this.host,
    required this.hosts,
    required this.value,
    required this.onChanged,
  });

  final Host? host;
  final List<Host> hosts;
  final String value;
  final ValueChanged<String> onChanged;

  Widget _selected(String text, {Color? color}) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: color == null ? null : TextStyle(color: color),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final candidates = jumpCandidates(host, hosts);
    final missing = value.isNotEmpty && !candidates.any((h) => h.id == value);
    if (candidates.isEmpty && !missing) return const SizedBox.shrink();
    final tr = context.tr;
    final theme = Theme.of(context);
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      itemHeight: null,
      decoration: InputDecoration(labelText: tr.jumpConnectThrough),
      selectedItemBuilder: (_) => [
        _selected(tr.jumpDirect),
        if (missing)
          _selected(tr.jumpDeletedHost, color: theme.colorScheme.error),
        for (final h in candidates)
          _selected('${h.label} (${h.username}@${h.address})'),
      ],
      items: [
        DropdownMenuItem(
          value: '',
          child: Text(
            tr.jumpDirect,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (missing)
          DropdownMenuItem(
            value: value,
            child: Text(
              tr.jumpDeletedHost,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        for (final h in candidates)
          DropdownMenuItem(
            value: h.id,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    '${h.username}@${h.address}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
