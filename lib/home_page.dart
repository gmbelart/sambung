import 'package:flutter/material.dart';

import 'host_dialog.dart';
import 'sync.dart';
import 'sync_dialog.dart';
import 'terminal_page.dart';
import 'vault.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.sync, required this.onLock});

  final SyncService sync;
  final VoidCallback onLock;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _sessions = <Session>[];
  int _active = 0;
  Vault get _vault => widget.sync.vault;

  @override
  void dispose() {
    for (final s in _sessions) {
      s.close();
    }
    super.dispose();
  }

  Future<bool> _ask(String title, String body, String yes) async =>
      mounted &&
      await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(title),
              content: SelectableText(body),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(yes),
                ),
              ],
            ),
          ) ==
          true;

  void _connect(Host host) {
    setState(() {
      _sessions.add(
        Session(
          host,
          _vault,
          (host, type, fingerprint) => _ask(
            'Percaya server ini?',
            'Pertama kali terhubung ke ${host.address}.\n\n$type\n$fingerprint\n\n'
                'Cocokkan dengan sidik jari di server bila bisa.',
            'Percaya',
          ),
        ),
      );
      _active = _sessions.length - 1;
    });
  }

  void _close(int i) {
    setState(() {
      _sessions.removeAt(i).close();
      if (_active > i || _active >= _sessions.length) _active--;
      if (_active < 0) _active = 0;
    });
  }

  Future<void> _edit([Host? host]) async {
    final result = await showDialog<Host>(
      context: context,
      builder: (_) => HostDialog(host: host),
    );
    if (result == null) return;
    await _persist(() => _vault.put(result));
  }

  Future<void> _delete(Host host) async {
    if (await _ask('Hapus host?', host.label, 'Hapus')) {
      await _persist(() => _vault.remove(host.id));
    }
  }

  Future<void> _persist(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
      }
    }
  }

  Widget _hostList({VoidCallback? afterSelect}) => ListenableBuilder(
    listenable: _vault,
    builder: (_, _) => _hostListBody(afterSelect),
  );

  Widget _hostListBody(VoidCallback? afterSelect) {
    final hosts = _vault.hosts;
    return Column(
      children: [
        ListTile(
          title: const Text('Host'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.sync.github.configured) SyncButton(widget.sync),
              IconButton(
                tooltip: 'Tambah host',
                icon: const Icon(Icons.add),
                onPressed: _edit,
              ),
              IconButton(
                tooltip: 'Kunci brankas (memutus semua sesi)',
                icon: const Icon(Icons.lock_outline),
                onPressed: widget.onLock,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: hosts.isEmpty
              ? const Center(child: Text('Belum ada host'))
              : ListView(
                  children: [
                    for (final h in hosts)
                      ListTile(
                        leading: const Icon(Icons.dns_outlined),
                        title: Text(h.label, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${h.username}@${h.address}',
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () {
                          afterSelect?.call();
                          _connect(h);
                        },
                        trailing: PopupMenuButton<void>(
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              onTap: () => _edit(h),
                              child: const Text('Ubah host'),
                            ),
                            PopupMenuItem(
                              onTap: () => _delete(h),
                              child: const Text('Hapus'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _workspace() {
    if (_sessions.isEmpty) {
      return const Center(child: Text('Pilih host untuk terhubung'));
    }
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (i, s) in _sessions.indexed)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: InputChip(
                    label: Text(s.host.label),
                    selected: i == _active,
                    showCheckmark: false,
                    onPressed: () => setState(() => _active = i),
                    onDeleted: () => _close(i),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _active,
            children: [
              for (final (i, s) in _sessions.indexed)
                ExcludeFocus(
                  key: s.key,
                  excluding: i != _active,
                  child: TerminalPane(s),
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Layar lebar: daftar di samping. Layar sempit (HP): daftar di laci.
    if (MediaQuery.sizeOf(context).width >= 720) {
      return Scaffold(
        body: Row(
          children: [
            SizedBox(width: 280, child: _hostList()),
            const VerticalDivider(width: 1),
            Expanded(child: _workspace()),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Sambung')),
      drawer: Drawer(
        child: SafeArea(
          child: Builder(
            builder: (context) =>
                _hostList(afterSelect: Scaffold.of(context).closeDrawer),
          ),
        ),
      ),
      body: SafeArea(child: _workspace()),
    );
  }
}
