import 'package:flutter/material.dart';

import 'jump.dart';
import 'prefs.dart';
import 'strings.dart';
import 'target.dart';
import 'terminal_page.dart';
import 'theme.dart';
import 'vault.dart';

enum HostAction { connect, pin, edit, duplicate, delete }

/// Daftar host dengan pencarian, grup, dan sambung cepat.
class HostsPage extends StatefulWidget {
  const HostsPage({
    super.key,
    required this.vault,
    required this.prefs,
    required this.searchFocus,
    required this.connected,
    required this.onConnect,
    required this.onQuickConnect,
    required this.onAdd,
    required this.onAction,
  });

  final Vault vault;
  final Prefs prefs;
  final FocusNode searchFocus;

  /// Jumlah sesi yang sedang terbuka untuk host dengan id ini.
  final int Function(String id) connected;
  final void Function(Host) onConnect;
  final void Function(Target) onQuickConnect;
  final VoidCallback onAdd;
  final void Function(Host, HostAction) onAction;

  @override
  State<HostsPage> createState() => _HostsPageState();
}

/// Semua kata harus cocok dengan nama, alamat, username, atau grup.
bool hostMatches(Host h, String query) {
  final text = '${h.label} ${h.username}@${h.address} ${h.group}'.toLowerCase();
  return query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .every((word) => text.contains(word));
}

class _HostsPageState extends State<HostsPage> {
  final _search = TextEditingController();
  String? _group;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _connect(Host h) {
    _search.clear();
    setState(() {});
    widget.onConnect(h);
  }

  void _submit(List<Host> shown) {
    final target = Target.parse(_search.text);
    if (target != null) {
      _search.clear();
      setState(() {});
      widget.onQuickConnect(target);
    } else if (_search.text.trim().isNotEmpty && shown.isNotEmpty) {
      _connect(shown.first);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.vault, widget.prefs]),
    builder: (context, _) {
      final all = widget.vault.hosts;
      final groups = {
        for (final h in all)
          if (h.group.isNotEmpty) h.group,
      }.toList()..sort();
      if (!groups.contains(_group)) _group = null;
      final query = _search.text.trim();
      final target = Target.parse(query);
      final shown = [
        for (final h in all)
          if ((_group == null || h.group == _group) &&
              (query.isEmpty || hostMatches(h, query)))
            h,
      ];
      // Urutan yang tampil dipakai juga oleh Enter, jadi harus sama.
      final sections = _sections(shown, groups, query.isNotEmpty);
      final ordered = [for (final s in sections) ...s.$2];
      final narrow = MediaQuery.sizeOf(context).width < narrowWidth;
      final side = narrow ? 16.0 : 24.0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, narrow ? 8 : 24, side, 12),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    focusNode: widget.searchFocus,
                    autofocus: !isTouch,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(ordered),
                    decoration: InputDecoration(
                      hintText: narrow
                          ? context.tr.searchHostsShort
                          : context.tr.searchHosts,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: context.tr.clearSearch,
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                  ),
                ),
                if (!narrow)
                  FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(context.tr.newHost),
                    onPressed: widget.onAdd,
                  ),
              ],
            ),
          ),
          if (groups.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: side),
                children: [
                  for (final g in [null, ...groups])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(g ?? context.tr.all),
                        selected: g == _group,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _group = g),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: all.isEmpty && target == null
                ? _Empty(
                    icon: Icons.dns_outlined,
                    title: context.tr.noHosts,
                    body: context.tr.noHostsHint,
                    action: context.tr.addFirstHost,
                    onAction: widget.onAdd,
                  )
                : shown.isEmpty && target == null
                ? _Empty(
                    icon: Icons.search_off,
                    title: context.tr.nothingMatches,
                    body: context.tr.noMatchHint,
                    action: context.tr.clearSearch,
                    onAction: () => setState(_search.clear),
                  )
                : CustomScrollView(
                    slivers: [
                      if (target != null)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(side, 0, side, 8),
                          sliver: SliverToBoxAdapter(
                            child: _QuickTile(
                              target,
                              onTap: () => _submit(const []),
                            ),
                          ),
                        ),
                      for (final (title, hosts) in sections) ...[
                        if (title.isNotEmpty)
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(side, 12, side, 8),
                            sliver: SliverToBoxAdapter(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ),
                            ),
                          ),
                        SliverPadding(
                          padding: EdgeInsets.symmetric(horizontal: side),
                          sliver: SliverGrid.builder(
                            gridDelegate:
                                SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: narrow ? 720 : 340,
                                  mainAxisExtent:
                                      MediaQuery.textScalerOf(context)
                                          .scale(40) +
                                      36,
                                  mainAxisSpacing: narrow ? 8 : 12,
                                  crossAxisSpacing: 12,
                                ),
                            itemCount: hosts.length,
                            itemBuilder: (_, i) => _HostCard(
                              hosts[i],
                              pinned: widget.prefs.isPinned(hosts[i].id),
                              sessions: widget.connected(hosts[i].id),
                              jump: jumpSubtitle(hosts[i], all, context.tr),
                              onTap: () => _connect(hosts[i]),
                              onAction: (a) => widget.onAction(hosts[i], a),
                            ),
                          ),
                        ),
                      ],
                      // Ruang supaya kartu terakhir tidak tertutup tombol.
                      const SliverToBoxAdapter(child: SizedBox(height: 96)),
                    ],
                  ),
          ),
        ],
      );
    },
  );

  /// Tiap host hanya muncul sekali: disematkan, terakhir dipakai, lalu grup.
  List<(String, List<Host>)> _sections(
    List<Host> hosts,
    List<String> groups,
    bool searching,
  ) {
    final left = [...hosts];
    List<Host> take(bool Function(Host) test) {
      final found = left.where(test).toList();
      left.removeWhere(test);
      return found;
    }

    final pinned = take((h) => widget.prefs.isPinned(h.id));
    final recent = <Host>[];
    if (!searching && hosts.length > 6) {
      final ids = widget.prefs.recent;
      recent.addAll(take((h) => ids.take(3).contains(h.id)));
      recent.sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
    }
    final rest = [
      if (_group == null)
        for (final g in groups) (g, take((h) => h.group == g)),
      (context.tr.others, left),
    ].where((s) => s.$2.isNotEmpty).toList();
    final result = [
      if (pinned.isNotEmpty) (context.tr.pinned, pinned),
      if (recent.isNotEmpty) (context.tr.recent, recent),
      ...rest,
    ];
    // Satu bagian saja tidak perlu judul, kecuali judulnya bermakna.
    if (result.length == 1 && identical(result.first.$2, left)) {
      return [('', result.first.$2)];
    }
    return result;
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile(this.target, {required this.onTap});
  final Target target;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ListTile(
      tileColor: c.primaryContainer,
      textColor: c.onPrimaryContainer,
      iconColor: c.onPrimaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: const Icon(Icons.bolt),
      title: Text(context.tr.connectTo(target.address)),
      subtitle: Text(context.tr.connectAs(target.username, target.port)),
      trailing: const Icon(Icons.arrow_forward),
      onTap: onTap,
    );
  }
}

class _HostCard extends StatelessWidget {
  const _HostCard(
    this.host, {
    required this.pinned,
    required this.sessions,
    this.jump,
    required this.onTap,
    required this.onAction,
  });

  final Host host;
  final bool pinned;
  final int sessions;
  final String? jump;
  final VoidCallback onTap;
  final void Function(HostAction) onAction;

  List<PopupMenuEntry<HostAction>> _items(BuildContext context) {
    final red = Theme.of(context).colorScheme.error;
    final tr = context.tr;
    PopupMenuItem<HostAction> item(
      HostAction a,
      IconData icon,
      String text, [
      Color? color,
    ]) => PopupMenuItem(
      value: a,
      child: Row(
        spacing: 12,
        children: [
          Icon(icon, size: 20, color: color),
          Flexible(
            child: Text(text, style: TextStyle(color: color)),
          ),
        ],
      ),
    );
    return [
      item(HostAction.connect, Icons.terminal, tr.openNewSession),
      item(
        HostAction.pin,
        pinned ? Icons.push_pin : Icons.push_pin_outlined,
        pinned ? tr.unpin : tr.pin,
      ),
      item(HostAction.edit, Icons.edit_outlined, tr.edit),
      item(HostAction.duplicate, Icons.copy, tr.duplicate),
      const PopupMenuDivider(),
      item(HostAction.delete, Icons.delete_outline, tr.delete, red),
    ];
  }

  Future<void> _menuAt(BuildContext context, Offset global) async {
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<HostAction>(
      context: context,
      position: RelativeRect.fromSize(
        box.globalToLocal(global) & Size.zero,
        box.size,
      ),
      items: _items(context),
    );
    if (action != null) onAction(action);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final target = '${host.username}@${host.address}';
    final subtitle = sessions > 0
        ? context.tr.openSessions(sessions)
        : jump == null
        ? target
        : '$target · $jump';
    final card = Material(
      color: c.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: GestureDetector(
        onLongPressStart: (d) => _menuAt(context, d.globalPosition),
        child: InkWell(
          onTap: onTap,
          onSecondaryTapUp: (d) => _menuAt(context, d.globalPosition),
          child: Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Row(
              spacing: 12,
              children: [
                HostAvatar(host.label),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        host.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: sessions > 0 ? c.primary : c.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<HostAction>(
                  tooltip: context.tr.menuOf(host.label),
                  icon: const Icon(Icons.more_vert),
                  itemBuilder: _items,
                  onSelected: onAction,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return jump == null
        ? card
        : Tooltip(
            message: sessions > 0 ? '$subtitle · $jump' : subtitle,
            child: card,
          );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.onAction,
  });
  final IconData icon;
  final String title, body, action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            spacing: 12,
            children: [
              Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
              Text(title, style: theme.textTheme.titleLarge),
              Text(body, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              FilledButton.tonal(onPressed: onAction, child: Text(action)),
            ],
          ),
        ),
      ),
    );
  }
}
