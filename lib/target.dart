/// Tujuan yang diketik langsung, misalnya `root@10.0.0.5:2222`.
class Target {
  const Target(this.username, this.address, this.port);
  final String username, address;
  final int port;

  /// Mengenali `user@alamat`, `user@alamat:port`, `user@[ipv6]:port`, dan
  /// perintah `ssh -p port user@alamat`. Null bila bukan tujuan.
  static Target? parse(String text) {
    var s = text.trim();
    int? port;
    if (s.startsWith('ssh ')) {
      s = s.substring(4).trim();
      final p = RegExp(r'(?:^|\s)-p\s*(\d+)(?=\s|$)').firstMatch(s);
      if (p != null) {
        port = int.tryParse(p[1]!);
        s = s.replaceRange(p.start, p.end, ' ').trim();
      }
    }
    final m = RegExp(
      r'^([^\s@]+)@(?:\[([0-9a-fA-F:.]+)\]|([^\s@:\[\]]+))(?::(\d+))?$',
    ).firstMatch(s);
    if (m == null) return null;
    if (m[4] != null) port = int.tryParse(m[4]!);
    port ??= 22;
    if (port < 1 || port > 65535) return null;
    return Target(m[1]!, m[2] ?? m[3]!, port);
  }
}
