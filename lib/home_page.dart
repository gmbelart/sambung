import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// SLOT-01 import
import 'background.dart';
import 'context_menu.dart';
// SLOT-05 import
import 'files_page.dart';
import 'host_dialog.dart';
import 'hosts_page.dart';
import 'jump.dart';
import 'key_bar.dart';
import 'local_session.dart';
// SLOT-06 import
import 'forwards.dart';
import 'palette.dart';
import 'prefs.dart';
import 'quick_unlock.dart';
import 'settings_dialog.dart';
// SLOT-03 import
import 'snippets.dart';
import 'split_pane.dart';
import 'strings.dart';
import 'sync.dart';
import 'sync_dialog.dart';
import 'target.dart';
import 'terminal_page.dart';
import 'theme.dart';
import 'vault.dart';

part 'pane_picker.dart';

class _TabDrag {
  const _TabDrag(this.tab);
  final WorkspaceTab tab;
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.sync,
    required this.prefs,
    required this.onLock,
    this.quick,
    this.unlock,
    this.startLocal = false,
  });

  /// Null selama brankas terkunci. Terminal lokal tetap bisa dipakai.
  final SyncService? sync;
  final Prefs prefs;
  final VoidCallback onLock;
  final QuickUnlock? quick;

  /// Pengganti daftar host selama terkunci. Wajib bila [sync] bisa null.
  final Widget Function(FocusNode focus)? unlock;

  /// Langsung membuka terminal lokal.
  final bool startLocal;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _tabs = <WorkspaceTab>[];
  final _search = FocusNode();
  final _stackKey = GlobalKey();

  /// Sesi host belum tersimpan yang tawaran simpannya sudah ditutup.
  final _dismissed = <SshSession>{};

  /// Tab yang tampil, null untuk daftar host.
  WorkspaceTab? _active;
  late final AppLifecycleListener _lifecycle;
  bool _menuOpen = false;
  bool _confirmingExit = false;

  // SLOT-01 layanan latar belakang
  void _syncBackground({bool again = false}) {
    final count = _allSessions
        .whereType<SshSession>()
        .where(
          (s) =>
              !s.closed &&
              (s.status == SessionStatus.connected ||
                  s.status == SessionStatus.waiting),
        )
        .length;
    unawaited(BackgroundSessions.update(count, _prefs.language.strings, again));
  }

  void _onPrefsChanged() {
    if (!_prefs.autoReconnect) {
      for (final s in _allSessions.whereType<SshSession>()) {
        if (s.status == SessionStatus.waiting) s.stopReconnect();
      }
    }
    _syncBackground();
  }

  void _onAppResumed() {
    for (final s in _allSessions.whereType<SshSession>()) {
      s.onAppResumed();
    }
    _syncBackground(again: true);
  }

  void _disconnectAllSsh() {
    final removeTabs = <WorkspaceTab>[];
    for (final tab in _tabs) {
      final ssh = tab.sessions.whereType<SshSession>().toList();
      if (ssh.isEmpty) continue;
      var empty = false;
      for (final s in ssh) {
        empty = tab.removeSession(s);
        _dismissed.remove(s);
        s.close();
        if (empty) break;
      }
      if (empty || tab.sessions.isEmpty) {
        tab.disposePickers();
        removeTabs.add(tab);
      }
    }
    for (final tab in removeTabs) {
      _tabs.remove(tab);
    }
    if (_active != null && !_tabs.contains(_active)) _active = null;
    if (mounted) setState(() {});
    _syncBackground();
  }

  bool get _locked => widget.sync == null;
  List<Session> get _allSessions => [for (final t in _tabs) ...t.sessions];
  Session? get _activeSession => _active?.focusedSession;

  /// Hanya dipakai saat brankas terbuka.
  Vault get _vault => widget.sync!.vault;
  Prefs get _prefs => widget.prefs;

  List<String> get _groups => {
    for (final h in _vault.hosts)
      if (h.group.isNotEmpty) h.group,
  }.toList()..sort();

  @override
  void initState() {
    super.initState();
    // SLOT-01 mulai, dan aplikasi kembali dibuka
    BackgroundSessions.onDisconnectAll = _disconnectAllSsh;
    _prefs.addListener(_onPrefsChanged);
    _lifecycle = AppLifecycleListener(
      onExitRequested: _onExitRequested,
      onResume: _onAppResumed,
    );
    if (widget.startLocal) _openLocal();
  }

  @override
  void didUpdateWidget(HomePage old) {
    super.didUpdateWidget(old);
    if (_locked && old.sync != null) {
      // Sesi SSH memegang isi brankas, terminal lokal tidak.
      final removeTabs = <WorkspaceTab>[];
      for (final tab in _tabs) {
        final ssh = tab.sessions.whereType<SshSession>().toList();
        if (ssh.isEmpty) continue;
        var empty = false;
        for (final s in ssh) {
          empty = tab.removeSession(s);
          _dismissed.remove(s);
          s.close();
          if (empty) break;
        }
        if (empty || tab.sessions.isEmpty) {
          tab.disposePickers();
          removeTabs.add(tab);
        }
      }
      for (final tab in removeTabs) {
        _tabs.remove(tab);
      }
      if (_active != null && !_tabs.contains(_active)) _active = null;
    }
    // Isi tab Host berganti, jadi fokusnya perlu dipasang lagi.
    if (_locked != (old.sync == null)) _focusActive();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _prefs.removeListener(_onPrefsChanged);
    if (BackgroundSessions.onDisconnectAll == _disconnectAllSsh) {
      BackgroundSessions.onDisconnectAll = null;
    }
    if (_menuOpen) dismissFastContextMenu();
    for (final tab in _tabs) {
      tab.disposePickers();
    }
    for (final s in _allSessions) {
      s.close();
    }
    _search.dispose();
    super.dispose();
  }

  Future<AppExitResponse> _onExitRequested() async {
    final busy = _allSessions.where((s) => s.isBusy).length;
    if (busy == 0) return AppExitResponse.exit;
    if (_confirmingExit) return AppExitResponse.cancel;
    _confirmingExit = true;
    try {
      final ok = await _ask(
        context.tr.closeWindowTitle,
        context.tr.closeSessionsWarning(busy),
        context.tr.close,
        danger: true,
      );
      return ok ? AppExitResponse.exit : AppExitResponse.cancel;
    } finally {
      _confirmingExit = false;
    }
  }

  // Dialog

  Future<bool> _ask(
    String title,
    String body,
    String yes, {
    bool danger = false,
  }) async =>
      mounted &&
      await showDialog<bool>(
            context: context,
            builder: (context) {
              final c = Theme.of(context).colorScheme;
              return AlertDialog(
                icon: danger
                    ? Icon(Icons.warning_amber_rounded, color: c.error)
                    : null,
                title: Text(title),
                content: SelectableText(body),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(context.tr.cancel),
                  ),
                  FilledButton(
                    style: danger
                        ? FilledButton.styleFrom(
                            backgroundColor: c.error,
                            foregroundColor: c.onError,
                          )
                        : null,
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(yes),
                  ),
                ],
              );
            },
          ) ==
          true;

  Future<bool> _confirmHostKey(
    Host host,
    String type,
    String fingerprint,
  ) async {
    final target = host.label == host.address
        ? host.address
        : '${host.label} (${host.address})';
    return mounted &&
        await _ask(
          context.tr.trustTitle,
          context.tr.trustBody(target, '$type\n$fingerprint'),
          context.tr.trust,
        );
  }

  Future<String?> _askSecret(Host host, String? prompt, {bool echo = false}) =>
      mounted
      ? showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _SecretDialog(host, prompt, echo: echo),
        )
      : Future.value();

  // Sesi

  void _select(WorkspaceTab? tab) {
    setState(() => _active = tab);
    _focusActive();
  }

  void _focusActive() {
    final tab = _active;
    final target = tab?.focused;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _active != tab || tab?.focused != target) return;
      if (target != null) {
        if (target is SessionItem && target.session.hasSearchFocus) return;
        target.focus.requestFocus();
      } else if (isTouch) {
        FocusManager.instance.primaryFocus?.unfocus();
      } else {
        _search.requestFocus();
      }
    });
  }

  LocalSession _createLocal() => LocalSession(onExit: _closeSessionNow);

  SshSession _createSsh(Host host) {
    final s = SshSession(host, _vault, _confirmHostKey, _askSecret);
    if (s.saved) _prefs.opened(host.id);
    // SLOT-01 sesi baru
    s.configureReconnect(
      enabled: () => _prefs.autoReconnect,
      strings: () => _prefs.language.strings,
      onStateChange: _syncBackground,
    );
    return s;
  }

  Session _spawnLike(Session s) {
    if (s is SshSession && !_locked) return _createSsh(s.host);
    if (hasLocalShell) return _createLocal();
    return _createSsh((s as SshSession).host);
  }

  void _openLocal() {
    final tab = WorkspaceTab(_createLocal());
    _tabs.add(tab);
    _select(tab);
  }

  void _connect(Host host) {
    final tab = WorkspaceTab(_createSsh(host));
    _tabs.add(tab);
    _select(tab);
  }

  Host _hostForTarget(Target t) {
    final known = _vault.hosts.where(
      (h) =>
          h.address == t.address &&
          h.username == t.username &&
          h.port == t.port,
    );
    return known.firstOrNull ??
        Host(
          id: randomId(),
          label: t.address,
          address: t.address,
          username: t.username,
          port: t.port,
        );
  }

  void _quickConnect(Target t) => _connect(_hostForTarget(t));

  WorkspaceTab? _tabOf(Session s) {
    for (final t in _tabs) {
      if (t.itemOf(s) != null) return t;
    }
    return null;
  }

  void _focusPane(WorkspaceTab tab, PaneItem item) {
    if (_active == tab && tab.focused == item) {
      if (item is SessionItem && item.session.hasSearchFocus) return;
      if (!item.focus.hasFocus) item.focus.requestFocus();
      return;
    }
    setState(() {
      _active = tab;
      tab.focused = item;
    });
    _focusActive();
  }

  void _splitPane(WorkspaceTab tab, PaneItem target, Axis axis) {
    if (_locked && !hasLocalShell) return;
    final picker = PickerItem();
    setState(() {
      _active = tab;
      tab.split(target, axis, picker);
    });
    _focusActive();
  }

  void _applyPreset(WorkspaceTab tab, PanePreset preset) {
    if (_locked && !hasLocalShell) return;
    final ok = tab.applyPreset(preset, PickerItem.new);
    if (!ok) return;
    setState(() => _active = tab);
    _focusActive();
  }

  void _fillWithLocal(WorkspaceTab tab, PickerItem picker) {
    if (!hasLocalShell || !tab.root.contains(picker)) return;
    setState(() {
      _active = tab;
      tab.replace(picker, SessionItem(_createLocal()));
    });
    _focusActive();
  }

  void _fillWithHost(WorkspaceTab tab, PickerItem picker, Host host) {
    if (_locked || !tab.root.contains(picker)) return;
    setState(() {
      _active = tab;
      tab.replace(picker, SessionItem(_createSsh(host)));
    });
    _focusActive();
  }

  void _fillWithTarget(WorkspaceTab tab, PickerItem picker, Target target) {
    if (_locked) return;
    _fillWithHost(tab, picker, _hostForTarget(target));
  }

  void _adoptSession(
    WorkspaceTab targetTab,
    PickerItem picker,
    Session source,
  ) {
    final sourceTab = _tabOf(source);
    final sourceItem = sourceTab?.itemOf(source);
    if (sourceTab == null ||
        sourceItem == null ||
        sourceTab == targetTab ||
        !targetTab.root.contains(picker)) {
      return;
    }
    final empty = sourceTab.remove(sourceItem, disposePicker: false);
    if (empty) {
      sourceTab.disposePickers();
      _tabs.remove(sourceTab);
    }
    targetTab.replace(picker, sourceItem);
    setState(() => _active = targetTab);
    _focusActive();
  }

  void _dropTabOnPane(
    WorkspaceTab targetTab,
    PaneItem targetItem,
    WorkspaceTab draggedTab,
    DropSide side, {
    required bool fillPicker,
  }) {
    if (!_tabs.contains(targetTab) ||
        !_tabs.contains(draggedTab) ||
        !targetTab.root.contains(targetItem)) {
      return;
    }
    if (draggedTab != targetTab) {
      _tabs.remove(draggedTab);
      if (fillPicker && targetItem is PickerItem) {
        targetTab.replaceWithNode(
          targetItem,
          draggedTab.root,
          nextFocus: draggedTab.focused,
        );
      } else {
        final axis = (side == DropSide.left || side == DropSide.right)
            ? Axis.horizontal
            : Axis.vertical;
        final insertFirst = side == DropSide.left || side == DropSide.top;
        targetTab.splitWithNode(
          targetItem,
          axis,
          draggedTab.root,
          insertFirst: insertFirst,
          nextFocus: draggedTab.focused,
        );
      }
      setState(() => _active = targetTab);
      _focusActive();
      return;
    }
    if (_locked && !hasLocalShell) return;
    final picker = PickerItem();
    final axis = (side == DropSide.left || side == DropSide.right)
        ? Axis.horizontal
        : Axis.vertical;
    final insertFirst = side == DropSide.right || side == DropSide.bottom;
    targetTab.split(targetItem, axis, picker, insertFirst: insertFirst);
    setState(() => _active = targetTab);
    _focusActive();
  }

  void _detachPane(WorkspaceTab tab, SessionItem item) {
    if (!tab.isSplit || !_tabs.contains(tab) || !tab.root.contains(item)) {
      return;
    }
    final tabIndex = _tabs.indexOf(tab);
    final empty = tab.remove(item);
    if (empty) {
      tab.disposePickers();
      _tabs.removeAt(tabIndex);
    }
    final newTab = WorkspaceTab.item(item);
    _tabs.insert((tabIndex + 1).clamp(0, _tabs.length), newTab);
    _select(newTab);
  }

  void _moveFocus(MoveDirection dir) {
    final tab = _active;
    if (tab == null || !tab.isSplit) return;
    final next = tab.neighbor(dir);
    if (next != null) _focusPane(tab, next);
  }

  Future<bool> _confirmClose(Iterable<Session> sessions) async {
    final busy = [
      for (final s in sessions)
        if (s.isBusy) s,
    ];
    if (busy.isEmpty) return true;
    final tr = context.tr;
    final body = busy.length == 1
        ? tr.closeSessionWarning(_title(busy.first))
        : tr.closeSessionsWarning(busy.length);
    return _ask(tr.closeRunningTitle, body, tr.close, danger: true);
  }

  void _closeItemNow(WorkspaceTab tab, PaneItem item) {
    final tabIndex = _tabs.indexOf(tab);
    if (tabIndex < 0 || !tab.root.contains(item)) return;
    final empty = tab.remove(item);
    if (item is SessionItem) {
      _dismissed.remove(item.session);
      item.session.close();
    }
    if (empty) {
      tab.disposePickers();
      _tabs.removeAt(tabIndex);
      if (_active == tab) {
        _select(
          _tabs.isEmpty ? null : _tabs[tabIndex.clamp(0, _tabs.length - 1)],
        );
      } else {
        setState(() {});
      }
    } else {
      setState(() {});
      if (_active == tab) _focusActive();
    }
  }

  void _closeSessionNow(Session s) {
    final tab = _tabOf(s);
    final item = tab?.itemOf(s);
    if (tab == null || item == null) return;
    _closeItemNow(tab, item);
  }

  Future<void> _requestCloseItem(WorkspaceTab tab, PaneItem item) async {
    if (!_tabs.contains(tab) || !tab.root.contains(item)) return;
    if (item is SessionItem) {
      if (!await _confirmClose([item.session]) || !mounted) return;
    }
    _closeItemNow(tab, item);
  }

  void _closeTabNow(WorkspaceTab tab) {
    final i = _tabs.indexOf(tab);
    if (i < 0) return;
    _tabs.removeAt(i);
    tab.disposePickers();
    for (final s in tab.sessions) {
      _dismissed.remove(s);
      s.close();
    }
    if (_active == tab) {
      _select(_tabs.isEmpty ? null : _tabs[i.clamp(0, _tabs.length - 1)]);
    } else {
      setState(() {});
    }
  }

  Future<void> _requestCloseTab(WorkspaceTab tab) async {
    if (!_tabs.contains(tab)) return;
    if (!await _confirmClose(tab.sessions) || !mounted) return;
    _closeTabNow(tab);
  }

  void _duplicateTab(WorkspaceTab tab) {
    final oldItems = tab.items;
    final focusedIndex = oldItems.indexOf(tab.focused);
    final clonedRoot = tab.cloneTree(
      (item) => switch (item) {
        SessionItem(:final session) => SessionItem(_spawnLike(session)),
        PickerItem() => PickerItem(),
      },
    );
    final clonedItems = clonedRoot.items;
    final newFocused = focusedIndex >= 0 && focusedIndex < clonedItems.length
        ? clonedItems[focusedIndex]
        : clonedItems.first;
    final copy = WorkspaceTab.tree(root: clonedRoot, focused: newFocused);
    _tabs.add(copy);
    _select(copy);
  }

  void _closeManyTabsNow(List<WorkspaceTab> targets, {WorkspaceTab? fallback}) {
    if (targets.isEmpty) return;
    final wasActive = _active;
    var activeClosed = false;
    for (final tab in List.of(targets)) {
      if (_tabs.remove(tab)) {
        tab.disposePickers();
        for (final s in tab.sessions) {
          _dismissed.remove(s);
          s.close();
        }
        if (tab == wasActive) activeClosed = true;
      }
    }
    if (activeClosed) {
      final next = fallback != null && _tabs.contains(fallback)
          ? fallback
          : _tabs.firstOrNull;
      _select(next);
    } else {
      setState(() {});
    }
  }

  Future<void> _requestCloseManyTabs(
    List<WorkspaceTab> targets, {
    WorkspaceTab? fallback,
  }) async {
    final openTargets = [
      for (final t in targets)
        if (_tabs.contains(t)) t,
    ];
    if (openTargets.isEmpty) return;
    final sessions = [for (final t in openTargets) ...t.sessions];
    if (!await _confirmClose(sessions) || !mounted) return;
    _closeManyTabsNow(openTargets, fallback: fallback);
  }

  Future<void> _closeOthers(WorkspaceTab tab) => _requestCloseManyTabs([
    for (final o in _tabs)
      if (o != tab) o,
  ], fallback: tab);

  Future<void> _closeToRight(WorkspaceTab tab) {
    final i = _tabs.indexOf(tab);
    if (i < 0 || i >= _tabs.length - 1) return Future.value();
    return _requestCloseManyTabs(_tabs.sublist(i + 1), fallback: tab);
  }

  Future<void> _closeToLeft(WorkspaceTab tab) {
    final i = _tabs.indexOf(tab);
    if (i <= 0) return Future.value();
    return _requestCloseManyTabs(_tabs.sublist(0, i), fallback: tab);
  }

  Future<void> _closeAll() => _requestCloseManyTabs(List.of(_tabs));

  void _tabMenu(WorkspaceTab tab, Offset position) {
    final i = _tabs.indexOf(tab);
    if (i < 0) return;
    final tr = context.tr;
    final single = !tab.isSplit ? tab.focusedSession : null;
    _menuOpen = true;
    showFastContextMenu(
      context: context,
      position: position,
      onDismiss: () => _menuOpen = false,
      items: [
        ContextMenuItem(
          label: tr.duplicateTab,
          icon: Icons.content_copy_outlined,
          onTap: () => _duplicateTab(tab),
        ),
        if (single is SshSession)
          ContextMenuItem(
            label: single.saved ? tr.editHost : tr.saveHost,
            icon: Icons.edit_outlined,
            onTap: () => _editSession(single),
          ),
        // SLOT-05 menu tab
        if (single is SshSession && single.status == SessionStatus.connected)
          ContextMenuItem(
            label: tr.filesTitle,
            icon: Icons.folder_outlined,
            shortcut: filesKeys,
            onTap: () => _openFiles(single),
          ),
        //
        // SLOT-06 menu tab
        if (tab.focusedSession case final SshSession ssh)
          ContextMenuItem(
            label: tr.forwardsTitle,
            icon: Icons.alt_route,
            onTap: () => _openForwards(ssh),
          ),
        const ContextMenuDivider(),
        ContextMenuItem(
          label: tr.close,
          icon: Icons.close,
          shortcut: tab == _active && !tab.isSplit ? '${appKeys}W' : '',
          onTap: () => unawaited(_requestCloseTab(tab)),
        ),
        ContextMenuItem(
          label: tr.closeOthers,
          icon: Icons.tab_unselected,
          enabled: _tabs.length > 1,
          onTap: () => unawaited(_closeOthers(tab)),
        ),
        ContextMenuItem(
          label: tr.closeToRight,
          icon: Icons.arrow_forward,
          enabled: i < _tabs.length - 1,
          onTap: () => unawaited(_closeToRight(tab)),
        ),
        ContextMenuItem(
          label: tr.closeToLeft,
          icon: Icons.arrow_back,
          enabled: i > 0,
          onTap: () => unawaited(_closeToLeft(tab)),
        ),
        const ContextMenuDivider(),
        ContextMenuItem(
          label: tr.closeAll,
          icon: Icons.clear_all,
          danger: true,
          onTap: () => unawaited(_closeAll()),
        ),
      ],
    );
  }

  void _openLayoutMenu(BuildContext buttonContext, WorkspaceTab tab) {
    final box = buttonContext.findRenderObject() as RenderBox;
    final pos = box.localToGlobal(Offset(0, box.size.height + 4));
    final tr = context.tr;
    final canAdd = !_locked || hasLocalShell;
    _menuOpen = true;
    showFastContextMenu(
      context: context,
      position: pos,
      onDismiss: () => _menuOpen = false,
      items: [
        ContextMenuItem(
          label: tr.splitRight,
          icon: Icons.vertical_split_outlined,
          shortcut: splitRightKeys,
          enabled: canAdd,
          onTap: () => _splitPane(tab, tab.focused, Axis.horizontal),
        ),
        ContextMenuItem(
          label: tr.splitDown,
          icon: Icons.horizontal_split_outlined,
          shortcut: splitDownKeys,
          enabled: canAdd,
          onTap: () => _splitPane(tab, tab.focused, Axis.vertical),
        ),
        const ContextMenuDivider(),
        ContextMenuItem(
          label: tr.layoutTwoSideBySide,
          icon: Icons.view_column_outlined,
          enabled: tab.count <= 2 && (canAdd || tab.count == 2),
          onTap: () => _applyPreset(tab, PanePreset.twoHorizontal),
        ),
        ContextMenuItem(
          label: tr.layoutTwoTopBottom,
          icon: Icons.view_agenda_outlined,
          enabled: tab.count <= 2 && (canAdd || tab.count == 2),
          onTap: () => _applyPreset(tab, PanePreset.twoVertical),
        ),
        ContextMenuItem(
          label: tr.layoutThreePanels,
          icon: Icons.view_quilt_outlined,
          enabled: tab.count <= 3 && (canAdd || tab.count == 3),
          onTap: () => _applyPreset(tab, PanePreset.three),
        ),
        ContextMenuItem(
          label: tr.layoutFourGrid,
          icon: Icons.grid_view_outlined,
          enabled: tab.count <= 4 && (canAdd || tab.count == 4),
          onTap: () => _applyPreset(tab, PanePreset.fourGrid),
        ),
        if (tab.isSplit) ...[
          const ContextMenuDivider(),
          ContextMenuItem(
            label: tr.closePane,
            icon: Icons.close,
            shortcut: '${appKeys}W',
            danger: true,
            onTap: () => unawaited(_requestCloseItem(tab, tab.focused)),
          ),
        ],
      ],
    );
  }

  void _step(int by) {
    if (_tabs.isEmpty) return;
    final all = [null, ..._tabs];
    _select(all[(all.indexOf(_active) + by) % all.length]);
  }

  /// Nomor urut bila satu host dibuka beberapa kali.
  String _title(Session s) {
    final same = _allSessions.where((o) => o.id == s.id).toList();
    final label = s.label(context.tr);
    return same.length < 2 ? label : '$label (${same.indexOf(s) + 1})';
  }

  Session? _displaySessionOf(WorkspaceTab tab) =>
      tab.focusedSession ?? tab.sessions.firstOrNull;

  String _titleOfTab(WorkspaceTab tab) {
    final s = _displaySessionOf(tab);
    return s == null ? context.tr.chooseSession : _title(s);
  }

  String _tooltipOfTab(WorkspaceTab tab) {
    final s = _displaySessionOf(tab);
    if (s == null) return context.tr.chooseSession;
    final base = '${s.subtitle}, ${s.statusText(context.tr).toLowerCase()}';
    final ports = s is SshSession ? s.forwards.openCount : 0;
    return ports > 0 ? '$base, ${context.tr.forwardsOpenCount(ports)}' : base;
  }

  Widget _iconOfTab(WorkspaceTab tab) {
    final s = _displaySessionOf(tab);
    if (s == null) return const Icon(Icons.add_box_outlined, size: 18);
    return _StatusIcon(s);
  }

  Future<void> _lock() async {
    final open = _allSessions
        .whereType<SshSession>()
        .where((s) => s.isBusy)
        .length;
    if (open == 0 ||
        await _ask(
          context.tr.lockAndDisconnect,
          context.tr.lockWarning(open),
          context.tr.lock,
          danger: true,
        )) {
      widget.onLock();
    }
  }

  // Host

  Future<void> _edit({Host? host, bool isNew = false, SshSession? from}) async {
    final result = await HostDialog.show(
      context,
      host: host,
      isNew: isNew,
      groups: _groups,
      // SLOT-07 daftar host untuk dipilih
      hosts: _vault.hosts,
    );
    if (result == null || !mounted) return;
    if (!await _persist(() => _vault.put(result.host)) || !mounted) return;
    if (from != null && _allSessions.contains(from)) {
      setState(() => from.host = result.host);
      // Tersimpan dari tab yang sudah tersambung: tidak perlu tab baru.
      if (result.connect) from.reconnect();
      final tab = _tabOf(from);
      final item = tab?.itemOf(from);
      if (tab != null && item != null) _focusPane(tab, item);
    } else if (result.connect) {
      _connect(result.host);
    }
  }

  void _editSession(SshSession s) {
    final h = _vault.hosts.where((h) => h.id == s.host.id).firstOrNull;
    if (h != null) {
      _edit(host: h, from: s);
      return;
    }
    // Password yang tadi diketik ikut diisikan, pengguna yang memutuskan.
    _edit(
      host: Host(
        id: s.host.id,
        label: s.host.label,
        address: s.host.address,
        username: s.host.username,
        port: s.host.port,
        password: s.typedPassword,
        fingerprint: s.host.fingerprint,
        extra: s.host.extra,
      ),
      isNew: true,
      from: s,
    );
  }

  Future<void> _onAction(Host h, HostAction action) async {
    switch (action) {
      case HostAction.connect:
        _connect(h);
      case HostAction.pin:
        _prefs.togglePin(h.id);
      case HostAction.edit:
        await _edit(host: h);
      case HostAction.duplicate:
        await _edit(
          host: Host(
            id: randomId(),
            label: context.tr.copyOf(h.label),
            address: h.address,
            username: h.username,
            port: h.port,
            password: h.password,
            privateKey: h.privateKey,
            passphrase: h.passphrase,
            fingerprint: h.fingerprint,
            group: h.group,
            extra: h.extra,
          ),
          isNew: true,
        );
      case HostAction.delete:
        final target = '${h.username}@${h.address}';
        final used = jumpDependentCount(h, _vault.hosts);
        final body = used > 0
            ? '${context.tr.deleteHostBody(target)}\n\n${context.tr.jumpDeleteWarning(used)}'
            : context.tr.deleteHostBody(target);
        if (await _ask(
          context.tr.deleteHost(h.label),
          body,
          context.tr.delete,
          danger: true,
        )) {
          await _persist(() => _vault.remove(h.id));
        }
    }
  }

  Future<bool> _persist(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) {
        final tr = context.tr;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr.saveFailed(explain(e, tr)))));
      }
      return false;
    }
  }

  // Perintah dan pintasan

  // SLOT-03 buka daftar perintah
  Future<void> _openSnippets([Session? target]) async {
    final keyboardWasOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (isTouch && !keyboardWasOpen) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    var unlocked = false;
    await SnippetPanel.show(
      context,
      vault: _locked ? null : _vault,
      session: target,
      persist: _persist,
      onUnlock: () {
        unlocked = true;
        _select(null);
      },
    );
    if (!mounted || unlocked) return;
    if (target != null && !target.closed && _activeSession == target) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || target.closed || _activeSession != target) return;
        if (isTouch) {
          if (keyboardWasOpen) {
            target.input.show();
          } else {
            target.input.hide();
          }
        } else {
          target.focus.requestFocus();
        }
      });
    } else if (!isTouch) {
      _focusActive();
    }
  }

  void _runSnippet(Session session, Snippet snippet) {
    sendSnippet(session, snippet.command, run: snippet.run);
    if (!isTouch && !session.closed && _activeSession == session) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !session.closed && _activeSession == session) {
          session.focus.requestFocus();
        }
      });
    }
  }

  // SLOT-05 buka file server
  void _openFiles(SshSession session) {
    if (session.status != SessionStatus.connected) return;
    unawaited(
      FilesPage.open(
        context,
        session: session,
        title: _title(session),
        brightness: Theme.of(context).brightness,
      ),
    );
  }

  // SLOT-06 buka daftar port
  void _openForwards(SshSession session) =>
      unawaited(showPortForwardsPanel(context, session));

  void _settings() => showDialog<void>(
    context: context,
    builder: (_) =>
        SettingsDialog(_prefs, quick: widget.quick, vault: widget.sync?.vault),
  );

  Future<void> _palette() async {
    final tr = context.tr;
    await showDialog<void>(
      context: context,
      builder: (_) => CommandPalette(
        typed: (text) {
          final t = Target.parse(text);
          return t == null || _locked
              ? null
              : Command(
                  tr.connectTo(t.address),
                  Icons.bolt,
                  () => _quickConnect(t),
                  subtitle: tr.userAndPort(t.username, t.port),
                );
        },
        commands: [
          for (final tab in _tabs)
            for (final item in tab.items)
              if (item is SessionItem && item != _active?.focused)
                Command(
                  _title(item.session),
                  Icons.terminal,
                  () => _focusPane(tab, item),
                  subtitle: tr.sessionOpen,
                ),
          if (_active case final tab?) ...[
            if (!_locked || hasLocalShell) ...[
              Command(
                tr.splitRight,
                Icons.vertical_split_outlined,
                () => _splitPane(tab, tab.focused, Axis.horizontal),
                subtitle: splitRightKeys,
              ),
              Command(
                tr.splitDown,
                Icons.horizontal_split_outlined,
                () => _splitPane(tab, tab.focused, Axis.vertical),
                subtitle: splitDownKeys,
              ),
              if (tab.count <= 3)
                Command(
                  tr.layoutThreePanels,
                  Icons.view_quilt_outlined,
                  () => _applyPreset(tab, PanePreset.three),
                ),
              if (tab.count <= 4)
                Command(
                  tr.layoutFourGrid,
                  Icons.grid_view_outlined,
                  () => _applyPreset(tab, PanePreset.fourGrid),
                ),
            ],
            if (tab.isSplit)
              Command(
                tr.closePane,
                Icons.close,
                () => unawaited(_requestCloseItem(tab, tab.focused)),
                subtitle: '${appKeys}W',
              ),
            // SLOT-03 palet
            Command(
              tr.savedCommands,
              Icons.playlist_play,
              () => unawaited(_openSnippets(tab.focusedSession)),
              subtitle: isTouch ? '' : '${appKeys}S',
            ),
            if (!_locked &&
                tab.focusedSession != null &&
                tab.focusedSession!.status == SessionStatus.connected)
              for (final s in _vault.snippets)
                Command(
                  s.name,
                  s.run ? Icons.play_arrow_outlined : Icons.keyboard_outlined,
                  () => _runSnippet(tab.focusedSession!, s),
                  subtitle: snippetPreview(s.command),
                ),
            //
            // SLOT-04 palet
            if (tab.focusedSession case final s?)
              Command(
                tr.searchInTerminal,
                Icons.search,
                s.search.open,
                subtitle: '${appKeys}F',
              ),
            //
            // SLOT-05 palet
            if (tab.focusedSession case final SshSession s
                when s.status == SessionStatus.connected)
              Command(
                tr.filesTitle,
                Icons.folder_outlined,
                () => _openFiles(s),
                subtitle: filesKeys,
              ),
            //
            // SLOT-06 palet
            if (tab.focusedSession case final SshSession ssh)
              Command(
                tr.forwardsTitle,
                Icons.alt_route,
                () => _openForwards(ssh),
                subtitle: tr.forwardsPaletteHint,
              ),
          ],
          if (hasLocalShell)
            Command(tr.newLocalTerminal, Icons.terminal, _openLocal),
          if (_locked)
            Command(tr.unlockVault, Icons.lock_open, () => _select(null))
          else ...[
            for (final h in _vault.hosts)
              Command(
                h.label,
                Icons.dns_outlined,
                () => _connect(h),
                subtitle: '${h.username}@${h.address}',
              ),
            Command(tr.newHost, Icons.add, _edit),
            Command(tr.hostList, Icons.grid_view, () => _select(null)),
          ],
          Command(tr.settings, Icons.tune, _settings),
          if (!_locked) Command(tr.lockVault, Icons.lock_outline, _lock),
        ],
      ),
    );
  }

  KeyEventResult _onAppKey(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed,
        cmd = isMac && keys.isMetaPressed,
        shift = keys.isShiftPressed,
        alt = keys.isAltPressed;
    final k = event.logicalKey;
    VoidCallback? run;
    // Di Mac pintasannya Cmd tanpa Shift.
    final app = isMac ? cmd : ctrl && shift;
    if (ctrl && !alt && k == LogicalKeyboardKey.tab) {
      run = () => _step(shift ? -1 : 1);
    } else if ((isMac ? cmd : ctrl) && !alt) {
      if (app && k == LogicalKeyboardKey.keyK) run = _palette;
      if (app && k == LogicalKeyboardKey.keyT) {
        run = hasLocalShell ? _openLocal : () => _select(null);
      }
      if (app && shift && k == LogicalKeyboardKey.keyH) {
        run = () => _select(null);
      }
      if (app && k == LogicalKeyboardKey.keyW) {
        run = () {
          if (_active != null) {
            unawaited(_requestCloseItem(_active!, _active!.focused));
          }
        };
      }
      if ((isMac ? cmd && !shift : ctrl && shift) &&
          k == LogicalKeyboardKey.keyD &&
          _active != null) {
        run = () => _splitPane(_active!, _active!.focused, Axis.horizontal);
      }
      if ((isMac
              ? cmd && shift && k == LogicalKeyboardKey.keyD
              : ctrl && shift && k == LogicalKeyboardKey.keyE) &&
          _active != null) {
        run = () => _splitPane(_active!, _active!.focused, Axis.vertical);
      }
      // SLOT-03 pintasan
      if (app && k == LogicalKeyboardKey.keyS) {
        run = () => unawaited(_openSnippets(_activeSession));
      }
      //
      // SLOT-04 pintasan
      if ((isMac ? cmd && !shift : ctrl && shift) &&
          k == LogicalKeyboardKey.keyF &&
          _activeSession != null) {
        run = _activeSession!.search.open;
      }
      //
      // SLOT-05 pintasan
      if ((isMac ? cmd && !shift : ctrl && shift) &&
          k == LogicalKeyboardKey.keyO &&
          _activeSession is SshSession &&
          _activeSession!.status == SessionStatus.connected) {
        run = () => _openFiles(_activeSession! as SshSession);
      }
      //
      // Ctrl+K milik shell, jadi hanya dipakai di daftar host.
      if (!shift && k == LogicalKeyboardKey.keyK && _active == null) {
        run = _palette;
      }
      if (k == LogicalKeyboardKey.equal ||
          k == LogicalKeyboardKey.add ||
          k == LogicalKeyboardKey.numpadAdd) {
        run = () => _prefs.fontSize += 1;
      }
      if (!shift &&
          (k == LogicalKeyboardKey.minus ||
              k == LogicalKeyboardKey.numpadSubtract)) {
        run = () => _prefs.fontSize -= 1;
      }
      if (!shift && k == LogicalKeyboardKey.digit0) {
        run = () => _prefs.fontSize = Prefs.defaultFont;
      }
    }
    if (run == null &&
        (isMac ? cmd && alt && !shift : ctrl && shift && !alt) &&
        _active != null &&
        _active!.isSplit) {
      final dir = switch (k) {
        LogicalKeyboardKey.arrowLeft => MoveDirection.left,
        LogicalKeyboardKey.arrowRight => MoveDirection.right,
        LogicalKeyboardKey.arrowUp => MoveDirection.up,
        LogicalKeyboardKey.arrowDown => MoveDirection.down,
        _ => null,
      };
      if (dir != null) run = () => _moveFocus(dir);
    }
    if (run == null && (isMac ? cmd && !alt : alt && !ctrl) && !shift) {
      final n = k.keyId - LogicalKeyboardKey.digit1.keyId;
      if (n >= 0 && n < 9 && n < _tabs.length) {
        run = () => _select(_tabs[n]);
      }
    }
    if (run == null) return KeyEventResult.ignored;
    run();
    return KeyEventResult.handled;
  }

  // Tampilan

  Future<void> _switcher() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, refresh) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .7,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final tab in _tabs)
                  for (final item in tab.items)
                    if (item is SessionItem)
                      ListenableBuilder(
                        listenable: item.session,
                        builder: (context, _) => ListTile(
                          selected: tab == _active && item == tab.focused,
                          leading: HostAvatar(item.session.label(context.tr)),
                          title: Text(
                            _title(item.session),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(item.session.statusText(context.tr)),
                          trailing: IconButton(
                            tooltip: context.tr.closeNamed(
                              _title(item.session),
                            ),
                            icon: const Icon(Icons.close),
                            onPressed: () async {
                              await _requestCloseItem(tab, item);
                              if (!mounted ||
                                  !sheet.mounted ||
                                  (_tabs.contains(tab) &&
                                      tab.root.contains(item))) {
                                return;
                              }
                              if (_tabs.isEmpty) {
                                Navigator.pop(sheet);
                              } else {
                                refresh(() {});
                              }
                            },
                          ),
                          onTap: () {
                            Navigator.pop(sheet);
                            _focusPane(tab, item);
                          },
                        ),
                      )
                    else
                      ListTile(
                        selected: tab == _active && item == tab.focused,
                        leading: const SizedBox(
                          width: 40,
                          child: Icon(Icons.add_box_outlined),
                        ),
                        title: Text(
                          context.tr.chooseSession,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: context.tr.closePane,
                          icon: const Icon(Icons.close),
                          onPressed: () async {
                            await _requestCloseItem(tab, item);
                            if (!mounted || !sheet.mounted) return;
                            if (_tabs.isEmpty) {
                              Navigator.pop(sheet);
                            } else {
                              refresh(() {});
                            }
                          },
                        ),
                        onTap: () {
                          Navigator.pop(sheet);
                          _focusPane(tab, item);
                        },
                      ),
                if (hasLocalShell)
                  ListTile(
                    leading: const SizedBox(
                      width: 40,
                      child: Icon(Icons.terminal),
                    ),
                    title: Text(context.tr.newLocalTerminal),
                    onTap: () {
                      Navigator.pop(sheet);
                      _openLocal();
                    },
                  ),
                ListTile(
                  leading: const SizedBox(width: 40, child: Icon(Icons.add)),
                  title: Text(context.tr.newConnection),
                  onTap: () {
                    Navigator.pop(sheet);
                    _select(null);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _globalActions() => [
    if (widget.sync case final sync? when sync.github.configured)
      SyncButton(sync),
    IconButton(
      tooltip: context.tr.settings,
      icon: const Icon(Icons.tune),
      onPressed: _settings,
    ),
    if (!_locked)
      IconButton(
        tooltip: context.tr.lockVaultHint,
        icon: const Icon(Icons.lock_outline),
        onPressed: _lock,
      ),
  ];

  Widget _tabBar() => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    child: SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 8),
          _Tab(
            title: context.tr.hosts,
            tooltip: '${context.tr.hostList} ($hostKeys)',
            icon: Icon(
              _locked ? Icons.lock_outline : Icons.dns_outlined,
              size: 18,
            ),
            active: _active == null,
            onTap: () => _select(null),
          ),
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final tab in _tabs) _buildSessionTab(tab),
                if (hasLocalShell)
                  IconButton(
                    tooltip: '${context.tr.newLocalTerminal} (${appKeys}T)',
                    icon: const Icon(Icons.add),
                    onPressed: _openLocal,
                  )
                else if (_active != null)
                  IconButton(
                    tooltip: '${context.tr.newConnection} (${appKeys}T)',
                    icon: const Icon(Icons.add),
                    onPressed: () => _select(null),
                  ),
              ],
            ),
          ),
          if (_active case final tab?)
            Builder(
              builder: (btnContext) => IconButton(
                tooltip: context.tr.splitLayout,
                icon: const Icon(Icons.view_quilt_outlined),
                onPressed: () => _openLayoutMenu(btnContext, tab),
              ),
            ),
          IconButton(
            tooltip: '${context.tr.searchAnything} (${appKeys}K)',
            icon: const Icon(Icons.search),
            onPressed: _palette,
          ),
          ..._globalActions(),
          const SizedBox(width: 8),
        ],
      ),
    ),
  );

  Widget _buildSessionTab(WorkspaceTab tab) {
    final display = _displaySessionOf(tab);
    return ListenableBuilder(
      key: ObjectKey(tab),
      listenable: Listenable.merge([
        ?display,
        if (display is SshSession) display.forwards,
      ]),
      builder: (context, _) {
        final title = _titleOfTab(tab);
        final icon = _iconOfTab(tab);
        final tabWidget = _Tab(
          title: title,
          tooltip: _tooltipOfTab(tab),
          icon: icon,
          paneCount: tab.count,
          active: tab == _active,
          onTap: () => _select(tab),
          onClose: () => unawaited(_requestCloseTab(tab)),
          onSecondaryTap: (pos) => _tabMenu(tab, pos),
        );
        final c = Theme.of(context).colorScheme;
        return Draggable<_TabDrag>(
          data: _TabDrag(tab),
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            elevation: 6,
            color: c.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.primary),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  icon,
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: tabWidget),
          child: tabWidget,
        );
      },
    );
  }

  PreferredSizeWidget _mobileBar() {
    final tab = _active;
    if (tab == null) {
      return AppBar(
        title: Text(context.tr.hosts),
        actions: [
          if (hasLocalShell)
            IconButton(
              tooltip: '${context.tr.newLocalTerminal} (${appKeys}T)',
              icon: const Icon(Icons.terminal),
              onPressed: _openLocal,
            ),
          ..._globalActions(),
        ],
      );
    }
    final focused = tab.focused;
    final s = _displaySessionOf(tab);
    return AppBar(
      toolbarHeight: 52,
      titleSpacing: 0,
      leading: IconButton(
        tooltip: context.tr.hostList,
        icon: const Icon(Icons.arrow_back),
        onPressed: () => _select(null),
      ),
      title: ListenableBuilder(
        listenable: Listenable.merge([?s]),
        builder: (context, _) => InkWell(
          onTap: _switcher,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                _iconOfTab(tab),
                Flexible(
                  child: Text(
                    _titleOfTab(tab),
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.expand_more, size: 20),
              ],
            ),
          ),
        ),
      ),
      actions: [
        PopupMenuButton<VoidCallback>(
          tooltip: context.tr.sessionMenu,
          onSelected: (run) => run(),
          itemBuilder: (_) => [
            if (!_locked || hasLocalShell) ...[
              PopupMenuItem(
                value: () => _splitPane(tab, focused, Axis.horizontal),
                child: Text(context.tr.splitRight),
              ),
              PopupMenuItem(
                value: () => _splitPane(tab, focused, Axis.vertical),
                child: Text(context.tr.splitDown),
              ),
            ],
            PopupMenuItem(
              value: () => _duplicateTab(tab),
              child: Text(
                tab.isSplit
                    ? context.tr.duplicateTab
                    : context.tr.duplicateSession,
              ),
            ),
            if (!tab.isSplit &&
                focused is SessionItem &&
                focused.session is SshSession)
              PopupMenuItem(
                value: () => _editSession(focused.session as SshSession),
                child: Text(
                  (focused.session as SshSession).saved
                      ? context.tr.editHost
                      : context.tr.saveHost,
                ),
              ),
            // SLOT-03 menu HP
            PopupMenuItem(
              value: () => unawaited(
                _openSnippets(focused is SessionItem ? focused.session : null),
              ),
              child: Text(context.tr.savedCommands),
            ),
            //
            // SLOT-04 menu HP
            if (focused is SessionItem)
              PopupMenuItem(
                value: focused.session.search.open,
                child: Text(context.tr.searchInTerminal),
              ),
            //
            // SLOT-05 menu HP
            if (focused is SessionItem &&
                focused.session is SshSession &&
                focused.session.status == SessionStatus.connected)
              PopupMenuItem(
                value: () => _openFiles(focused.session as SshSession),
                child: Text(context.tr.filesTitle),
              ),
            //
            // SLOT-06 menu HP
            if (focused is SessionItem && focused.session is SshSession)
              PopupMenuItem(
                value: () => _openForwards(focused.session as SshSession),
                child: Text(context.tr.forwardsTitle),
              ),
            PopupMenuItem(value: _settings, child: Text(context.tr.settings)),
            if (tab.isSplit)
              PopupMenuItem(
                value: () => _requestCloseItem(tab, focused),
                child: Text(context.tr.closePane),
              ),
            PopupMenuItem(
              value: () => _requestCloseTab(tab),
              child: Text(context.tr.closeSession),
            ),
            if (_tabs.length > 1) ...[
              PopupMenuItem(
                value: () => _closeOthers(tab),
                child: Text(context.tr.closeOthers),
              ),
              PopupMenuItem(value: _closeAll, child: Text(context.tr.closeAll)),
            ],
          ],
        ),
      ],
    );
  }

  /// Jalan kembali ke terminal dari daftar host di HP.
  Widget _openSessionsBar() {
    final c = Theme.of(context).colorScheme;
    final all = _allSessions;
    final one = all.length == 1;
    return Material(
      color: c.primaryContainer,
      child: SafeArea(
        top: false,
        child: ListTile(
          textColor: c.onPrimaryContainer,
          iconColor: c.onPrimaryContainer,
          leading: const Icon(Icons.terminal),
          title: Text(
            all.isEmpty
                ? context.tr.chooseSession
                : one
                ? _title(all.first)
                : context.tr.openSessions(all.length),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: all.isEmpty || one ? Text(context.tr.backToTerminal) : null,
          trailing: Icon(
            _tabs.length == 1 ? Icons.arrow_forward : Icons.expand_less,
          ),
          onTap: _tabs.length == 1 ? () => _select(_tabs.first) : _switcher,
        ),
      ),
    );
  }

  Widget _saveOffer(SshSession s) => ListenableBuilder(
    listenable: Listenable.merge([s, _vault]),
    builder: (context, _) {
      if (s.saved ||
          s.status != SessionStatus.connected ||
          _dismissed.contains(s)) {
        return const SizedBox.shrink();
      }
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              Expanded(child: Text(context.tr.offerSaveHost)),
              TextButton(
                onPressed: () => _editSession(s),
                child: Text(context.tr.save),
              ),
              IconButton(
                tooltip: context.tr.dismiss,
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _dismissed.add(s)),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _buildPane(
    WorkspaceTab tab,
    PaneItem item,
    bool isActiveTab, {
    required bool isSplit,
  }) {
    final c = Theme.of(context).colorScheme;
    final canSplit = !_locked || hasLocalShell;
    final isFocused = tab.focused == item;
    final body = switch (item) {
      SessionItem(:final session) => TerminalPane(
        session,
        key: session.key,
        prefs: _prefs,
        autofocus: isActiveTab && isFocused,
        onAppKey: _onAppKey,
        onEdit: () => _editSession(session as SshSession),
        onClose: () => unawaited(_requestCloseItem(tab, item)),
        onFocus: isSplit ? () => _focusPane(tab, item) : null,
        onSplitRight: canSplit
            ? () => _splitPane(tab, item, Axis.horizontal)
            : null,
        onSplitDown: canSplit
            ? () => _splitPane(tab, item, Axis.vertical)
            : null,
        onClosePane: isSplit
            ? () => unawaited(_requestCloseItem(tab, item))
            : null,
        // SLOT-03 argumen
        onSnippets: () => unawaited(_openSnippets(session)),
        //
        // SLOT-05 argumen
        onOpenFiles: session is SshSession ? () => _openFiles(session) : null,
      ),
      PickerItem() => _PanePicker(
        key: item.key,
        item: item,
        vault: _locked ? null : _vault,
        prefs: _prefs,
        autofocus: isActiveTab && isFocused,
        openSessions: [
          for (final other in _tabs)
            if (other != tab)
              for (final s in other.sessions) (session: s, title: _title(s)),
        ],
        onLocal: hasLocalShell ? () => _fillWithLocal(tab, item) : null,
        onHost: (h) => _fillWithHost(tab, item, h),
        onQuickConnect: (t) => _fillWithTarget(tab, item, t),
        onAdopt: (s) => _adoptSession(tab, item, s),
        onUnlock: () => _select(null),
        onFocus: () => _focusPane(tab, item),
      ),
    };
    final content = isSplit
        ? Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: isFocused ? c.primary : c.outlineVariant,
              ),
            ),
            child: Column(
              children: [
                _PaneHeader(
                  item: item,
                  title: switch (item) {
                    SessionItem(:final session) => _title(session),
                    PickerItem() => context.tr.chooseSession,
                  },
                  focused: isFocused,
                  onTap: () => _focusPane(tab, item),
                  onSplitRight: canSplit && item is SessionItem
                      ? () => _splitPane(tab, item, Axis.horizontal)
                      : null,
                  onSplitDown: canSplit && item is SessionItem
                      ? () => _splitPane(tab, item, Axis.vertical)
                      : null,
                  onDetach: item is SessionItem
                      ? () => _detachPane(tab, item)
                      : null,
                  onClose: () => unawaited(_requestCloseItem(tab, item)),
                ),
                Expanded(child: body),
              ],
            ),
          )
        : body;
    return _PaneDropTarget(
      currentTab: tab,
      item: item,
      canSplitSelf: canSplit,
      onDropTab: (draggedTab, side, {required fillPicker}) =>
          _dropTabOnPane(tab, item, draggedTab, side, fillPicker: fillPicker),
      child: content,
    );
  }

  Widget _buildTabContent(WorkspaceTab tab, bool isActiveTab) {
    final c = Theme.of(context).colorScheme;
    if (!tab.isSplit) {
      return _buildPane(tab, tab.focused, isActiveTab, isSplit: false);
    }
    return SplitPaneView(
      node: tab.root,
      dividerColor: c.outlineVariant,
      activeDividerColor: c.primary,
      onResize: (split, ratio) => setState(() => tab.resize(split, ratio)),
      paneBuilder: (context, item) =>
          _buildPane(tab, item, isActiveTab, isSplit: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < narrowWidth;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final active = _active;
    final activeSession = _activeSession;
    // Susunan isi sama di semua lebar, supaya terminal tidak dibuat ulang
    // saat HP diputar atau jendela diubah ukurannya.
    return PopScope(
      canPop: active == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(null);
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) => _onAppKey(event),
        child: Scaffold(
          appBar: narrow ? _mobileBar() : null,
          floatingActionButton: narrow && active == null && !_locked
              ? FloatingActionButton.extended(
                  icon: const Icon(Icons.add),
                  label: Text(context.tr.newHost),
                  onPressed: _edit,
                )
              : null,
          bottomNavigationBar:
              narrow && active == null && _tabs.isNotEmpty && !keyboardOpen
              ? _openSessionsBar()
              : null,
          body: SafeArea(
            child: Column(
              children: [
                // HP mendatar dengan keyboard terbuka: sisakan tempat untuk
                // terminal.
                if (!narrow && !(isTouch && keyboardOpen && active != null))
                  _tabBar(),
                if (activeSession is SshSession) _saveOffer(activeSession),
                Expanded(
                  key: _stackKey,
                  child: IndexedStack(
                    index: active == null ? 0 : _tabs.indexOf(active) + 1,
                    children: [
                      ExcludeFocus(
                        excluding: active != null,
                        child: _locked
                            ? widget.unlock!(_search)
                            : HostsPage(
                                vault: _vault,
                                prefs: _prefs,
                                searchFocus: _search,
                                connected: (id) => _allSessions
                                    .where((s) => s.id == id)
                                    .length,
                                onConnect: _connect,
                                onQuickConnect: _quickConnect,
                                onAdd: _edit,
                                onAction: _onAction,
                              ),
                      ),
                      for (final tab in _tabs)
                        ExcludeFocus(
                          key: tab.key,
                          excluding: tab != active,
                          child: _buildTabContent(tab, tab == active),
                        ),
                    ],
                  ),
                ),
                if (isTouch && activeSession != null)
                  KeyBar(
                    activeSession,
                    keyboardOpen: keyboardOpen,
                    // SLOT-03 tombol di baris tombol HP
                    onSnippets: () => unawaited(_openSnippets(activeSession)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bentuknya berbeda tiap keadaan, jadi tidak bergantung pada warna saja.
class _StatusIcon extends StatelessWidget {
  const _StatusIcon(this.session);
  final Session session;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      label: session.statusText(context.tr),
      child: SizedBox.square(
        dimension: 18,
        child: switch (session.status) {
          SessionStatus.connecting => const Padding(
            padding: EdgeInsets.all(2),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SessionStatus.connected => Icon(
            Icons.circle,
            size: 10,
            color: c.primary,
          ),
          SessionStatus.waiting => Icon(
            Icons.sync,
            size: 18,
            color: c.tertiary,
          ),
          SessionStatus.ended => Icon(
            Icons.link_off,
            size: 18,
            color: c.onSurfaceVariant,
          ),
          SessionStatus.failed => Icon(
            Icons.error_outline,
            size: 18,
            color: c.error,
          ),
        },
      ),
    );
  }
}

class _PaneHeader extends StatelessWidget {
  const _PaneHeader({
    required this.item,
    required this.title,
    required this.focused,
    required this.onTap,
    required this.onSplitRight,
    required this.onSplitDown,
    required this.onDetach,
    required this.onClose,
  });

  final PaneItem item;
  final String title;
  final bool focused;
  final VoidCallback onTap;
  final VoidCallback? onSplitRight;
  final VoidCallback? onSplitDown;
  final VoidCallback? onDetach;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final tr = context.tr;
    final btnStyle = IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
      minimumSize: const Size(24, 24),
      fixedSize: const Size(24, 24),
    );
    return ExcludeFocus(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 28,
          decoration: BoxDecoration(
            color: focused ? c.surfaceContainerHigh : c.surfaceContainerLowest,
            border: Border(bottom: BorderSide(color: c.outlineVariant)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              switch (item) {
                SessionItem(:final session) => ListenableBuilder(
                  listenable: session,
                  builder: (_, _) => _StatusIcon(session),
                ),
                PickerItem() => Icon(
                  Icons.add_box_outlined,
                  size: 18,
                  color: focused ? c.primary : c.onSurfaceVariant,
                ),
              },
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: focused ? c.onSurface : c.onSurfaceVariant,
                    fontWeight: focused ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (onSplitRight != null)
                IconButton(
                  tooltip: tr.splitRight,
                  style: btnStyle,
                  iconSize: 15,
                  icon: const Icon(Icons.vertical_split_outlined),
                  onPressed: onSplitRight,
                ),
              if (onSplitDown != null)
                IconButton(
                  tooltip: tr.splitDown,
                  style: btnStyle,
                  iconSize: 15,
                  icon: const Icon(Icons.horizontal_split_outlined),
                  onPressed: onSplitDown,
                ),
              if (onDetach != null)
                IconButton(
                  tooltip: tr.moveToNewTab,
                  style: btnStyle,
                  iconSize: 15,
                  icon: const Icon(Icons.open_in_new),
                  onPressed: onDetach,
                ),
              IconButton(
                tooltip: tr.closePane,
                style: btnStyle,
                iconSize: 15,
                icon: const Icon(Icons.close),
                onPressed: onClose,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.title,
    required this.icon,
    required this.active,
    required this.onTap,
    this.paneCount = 1,
    this.onClose,
    this.onSecondaryTap,
    this.tooltip,
  });

  final String title;
  final String? tooltip;
  final Widget icon;
  final int paneCount;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onClose;
  final void Function(Offset globalPosition)? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final tab = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      child: Material(
        color: !active
            ? Colors.transparent
            : c.brightness == Brightness.dark
            ? c.surfaceContainerHighest
            : c.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
        child: GestureDetector(
          // Klik tengah menutup tab, seperti di browser.
          onTertiaryTapUp: onClose == null ? null : (_) => onClose!(),
          onSecondaryTapDown: onSecondaryTap == null
              ? null
              : (d) => onSecondaryTap!(d.globalPosition),
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              height: 40,
              padding: EdgeInsets.only(
                left: 12,
                right: onClose == null ? 14 : 2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  icon,
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? c.onSurface : c.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (paneCount > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? c.primaryContainer
                            : c.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 3,
                        children: [
                          Icon(
                            Icons.grid_view,
                            size: 13,
                            color: active
                                ? c.onPrimaryContainer
                                : c.onSurfaceVariant,
                          ),
                          Text(
                            '$paneCount',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? c.onPrimaryContainer
                                  : c.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (onClose != null)
                    IconButton(
                      tooltip: context.tr.closeNamed(title),
                      iconSize: 16,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.close),
                      onPressed: onClose,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      selected: active,
      child: tooltip == null ? tab : Tooltip(message: tooltip, child: tab),
    );
  }
}

class _SecretDialog extends StatefulWidget {
  const _SecretDialog(this.host, this.prompt, {required this.echo});
  final Host host;
  final String? prompt;
  final bool echo;

  @override
  State<_SecretDialog> createState() => _SecretDialogState();
}

class _SecretDialogState extends State<_SecretDialog> {
  final _text = TextEditingController();
  late bool _show = widget.echo;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr.signInTo(widget.host.label)),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text('${widget.host.username}@${widget.host.address}'),
          TextField(
            controller: _text,
            autofocus: true,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (v) => Navigator.pop(context, v),
            decoration: InputDecoration(
              labelText: widget.prompt ?? context.tr.password,
              suffixIcon: IconButton(
                tooltip: _show ? context.tr.hide : context.tr.show,
                icon: Icon(
                  _show
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => _show = !_show),
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr.cancel),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: Text(context.tr.signIn),
      ),
    ],
  );
}
