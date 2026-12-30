part of 'home_page.dart';

/// Pemilih sesi inline untuk panel kosong setelah membelah tab.
class _PanePicker extends StatefulWidget {
  const _PanePicker({
    super.key,
    required this.item,
    required this.vault,
    required this.prefs,
    required this.autofocus,
    required this.openSessions,
    required this.onLocal,
    required this.onHost,
    required this.onQuickConnect,
    required this.onAdopt,
    required this.onUnlock,
    required this.onFocus,
  });

  final PickerItem item;
  final Vault? vault;
  final Prefs prefs;
  final bool autofocus;
  final List<({Session session, String title})> openSessions;
  final VoidCallback? onLocal;
  final void Function(Host) onHost;
  final void Function(Target) onQuickConnect;
  final void Function(Session) onAdopt;
  final VoidCallback onUnlock;
  final VoidCallback onFocus;

  @override
  State<_PanePicker> createState() => _PanePickerState();
}

class _PanePickerState extends State<_PanePicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matchesOpen(({Session session, String title}) entry, String query) {
    final text = '${entry.title} ${entry.session.subtitle}'.toLowerCase();
    return query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every((word) => text.contains(word));
  }

  List<Host> _sortedHosts(Vault vault, String query) {
    final list = [
      for (final h in vault.hosts)
        if (query.isEmpty || hostMatches(h, query)) h,
    ];
    final recent = widget.prefs.recent;
    list.sort((a, b) {
      final ap = widget.prefs.isPinned(a.id);
      final bp = widget.prefs.isPinned(b.id);
      if (ap != bp) return ap ? -1 : 1;
      final ar = recent.indexOf(a.id);
      final br = recent.indexOf(b.id);
      if ((ar >= 0) != (br >= 0)) return ar >= 0 ? -1 : 1;
      if (ar >= 0 && br >= 0 && ar != br) return ar.compareTo(br);
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
    return list;
  }

  void _submit(
    String query,
    Target? target,
    List<Host> hosts,
    List<({Session session, String title})> open,
  ) {
    if (widget.vault != null && target != null) {
      widget.onQuickConnect(target);
    } else if (hosts.isNotEmpty) {
      widget.onHost(hosts.first);
    } else if (open.isNotEmpty) {
      widget.onAdopt(open.first.session);
    } else if (query.isEmpty && widget.onLocal != null) {
      widget.onLocal!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final listenables = <Listenable>[widget.prefs, ?widget.vault];
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => widget.onFocus(),
      child: Material(
        color: c.surface,
        child: ListenableBuilder(
          listenable: Listenable.merge(listenables),
          builder: (context, _) {
            final query = _search.text.trim();
            final vault = widget.vault;
            final target = vault == null ? null : Target.parse(query);
            final showLocal =
                widget.onLocal != null &&
                (query.isEmpty ||
                    '${tr.localTerminal} local lokal terminal'
                        .toLowerCase()
                        .contains(query.toLowerCase()));
            final filteredOpen = query.isEmpty
                ? widget.openSessions
                : [
                    for (final entry in widget.openSessions)
                      if (_matchesOpen(entry, query)) entry,
                  ];
            final filteredHosts = vault == null
                ? const <Host>[]
                : _sortedHosts(vault, query);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                  child: TextField(
                    controller: _search,
                    focusNode: widget.item.focus,
                    autofocus: widget.autofocus,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) =>
                        _submit(query, target, filteredHosts, filteredOpen),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: tr.searchHostsShort,
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr.clearSearch,
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                    children: [
                      if (showLocal)
                        ListTile(
                          dense: true,
                          visualDensity: const VisualDensity(vertical: -2),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          leading: const Icon(Icons.terminal, size: 18),
                          title: Text(
                            tr.localTerminal,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: widget.onLocal,
                        ),
                      if (vault != null && target != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: ListTile(
                            dense: true,
                            visualDensity: const VisualDensity(vertical: -2),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                            ),
                            tileColor: c.primaryContainer,
                            textColor: c.onPrimaryContainer,
                            iconColor: c.onPrimaryContainer,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            leading: const Icon(Icons.bolt, size: 18),
                            title: Text(
                              tr.connectTo(target.address),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              tr.connectAs(target.username, target.port),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => widget.onQuickConnect(target),
                          ),
                        ),
                      if (filteredOpen.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                          child: Text(
                            tr.openTabs,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ),
                        for (final entry in filteredOpen)
                          ListTile(
                            dense: true,
                            visualDensity: const VisualDensity(vertical: -2),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            leading: ListenableBuilder(
                              listenable: entry.session,
                              builder: (_, _) => _StatusIcon(entry.session),
                            ),
                            title: Text(
                              entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              entry.session.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => widget.onAdopt(entry.session),
                          ),
                      ],
                      if (vault == null)
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: c.outlineVariant),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 10,
                            children: [
                              Text(
                                tr.unlockToSeeHosts,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: c.onSurfaceVariant,
                                ),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.lock_open, size: 18),
                                label: Text(
                                  tr.unlockVault,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onPressed: widget.onUnlock,
                              ),
                            ],
                          ),
                        )
                      else ...[
                        if (filteredHosts.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                            child: Text(
                              tr.hosts,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ),
                          for (final h in filteredHosts)
                            ListTile(
                              dense: true,
                              visualDensity: const VisualDensity(vertical: -2),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              leading: HostAvatar(h.label, size: 26),
                              title: Text(
                                h.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${h.username}@${h.address}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => widget.onHost(h),
                            ),
                        ] else if (target == null &&
                            query.isNotEmpty &&
                            !showLocal &&
                            filteredOpen.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 4,
                            ),
                            child: Text(
                              tr.nothingMatches,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Target jatuhan tab ke 4 sisi panel (atau mengisi penuh panel pemilih).
class _PaneDropTarget extends StatefulWidget {
  const _PaneDropTarget({
    required this.currentTab,
    required this.item,
    required this.canSplitSelf,
    required this.onDropTab,
    required this.child,
  });

  final WorkspaceTab currentTab;
  final PaneItem item;
  final bool canSplitSelf;
  final void Function(
    WorkspaceTab draggedTab,
    DropSide side, {
    required bool fillPicker,
  })
  onDropTab;
  final Widget child;

  @override
  State<_PaneDropTarget> createState() => _PaneDropTargetState();
}

class _PaneDropTargetState extends State<_PaneDropTarget> {
  DropSide? _dropSide;
  bool _dropFill = false;

  ({DropSide? side, bool fill}) _computeHover(
    DragTargetDetails<_TabDrag> details,
  ) {
    final fill =
        widget.item is PickerItem && details.data.tab != widget.currentTab;
    if (fill) return (side: null, fill: true);
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return (side: _dropSide ?? DropSide.right, fill: false);
    }
    final local = box.globalToLocal(details.offset);
    final w = box.size.width;
    final h = box.size.height;
    if (w <= 0 || h <= 0) {
      return (side: _dropSide ?? DropSide.right, fill: false);
    }
    final left = (local.dx / w).clamp(0.0, 1.0);
    final right = 1 - left;
    final top = (local.dy / h).clamp(0.0, 1.0);
    final bottom = 1 - top;

    var side = DropSide.left;
    var best = left;
    if (right < best) {
      best = right;
      side = DropSide.right;
    }
    if (top < best) {
      best = top;
      side = DropSide.top;
    }
    if (bottom < best) {
      side = DropSide.bottom;
    }
    return (side: side, fill: false);
  }

  void _updateHover(DragTargetDetails<_TabDrag> details) {
    final next = _computeHover(details);
    if (_dropFill != next.fill || _dropSide != next.side) {
      setState(() {
        _dropFill = next.fill;
        _dropSide = next.side;
      });
    }
  }

  void _clearHover() {
    if (!_dropFill && _dropSide == null) return;
    setState(() {
      _dropFill = false;
      _dropSide = null;
    });
  }

  Widget _buildOverlay(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final decoration = BoxDecoration(
      color: c.primary.withValues(alpha: 0.18),
      border: Border.all(color: c.primary, width: 2),
    );
    if (_dropFill) {
      return Positioned.fill(
        child: IgnorePointer(child: DecoratedBox(decoration: decoration)),
      );
    }
    final side = _dropSide!;
    final alignment = switch (side) {
      DropSide.left => Alignment.centerLeft,
      DropSide.right => Alignment.centerRight,
      DropSide.top => Alignment.topCenter,
      DropSide.bottom => Alignment.bottomCenter,
    };
    final horizontal = side == DropSide.left || side == DropSide.right;
    return Positioned.fill(
      child: IgnorePointer(
        child: FractionallySizedBox(
          alignment: alignment,
          widthFactor: horizontal ? 0.5 : 1.0,
          heightFactor: horizontal ? 1.0 : 0.5,
          child: DecoratedBox(decoration: decoration),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DragTarget<_TabDrag>(
    onWillAcceptWithDetails: (details) =>
        details.data.tab != widget.currentTab || widget.canSplitSelf,
    onMove: _updateHover,
    onLeave: (_) => _clearHover(),
    onAcceptWithDetails: (details) {
      final hover = _computeHover(details);
      _clearHover();
      widget.onDropTab(
        details.data.tab,
        hover.side ?? DropSide.right,
        fillPicker: hover.fill,
      );
    },
    builder: (context, candidateData, _) => Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (candidateData.isNotEmpty && (_dropFill || _dropSide != null))
          _buildOverlay(context),
      ],
    ),
  );
}
