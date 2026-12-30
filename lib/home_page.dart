import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'context_menu.dart';
import 'host_dialog.dart';
import 'hosts_page.dart';
import 'key_bar.dart';
import 'local_session.dart';
import 'palette.dart';
import 'prefs.dart';
import 'quick_unlock.dart';
import 'settings_dialog.dart';
import 'strings.dart';
import 'sync.dart';
import 'sync_dialog.dart';
import 'target.dart';
import 'terminal_page.dart';
import 'theme.dart';
import 'vault.dart';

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
  final _sessions = <Session>[];
  final _search = FocusNode();
  final _stackKey = GlobalKey();

  /// Sesi host belum tersimpan yang tawaran simpannya sudah ditutup.
  final _dismissed = <SshSession>{};

  /// Sesi yang tampil, null untuk daftar host.
  Session? _active;
  bool _menuOpen = false;

  bool get _locked => widget.sync == null;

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
    if (widget.startLocal) _openLocal();
  }

  @override
  void didUpdateWidget(HomePage old) {
    super.didUpdateWidget(old);
    if (_locked && old.sync != null) {
      // Sesi SSH memegang isi brankas, terminal lokal tidak.
      final ssh = _sessions.whereType<SshSession>().toList();
      for (final s in ssh) {
        _sessions.remove(s);
        s.close();
      }
      _dismissed.clear();
      if (ssh.contains(_active)) _active = null;
    }
    // Isi tab Host berganti, jadi fokusnya perlu dipasang lagi.
    if (_locked != (old.sync == null) && _active == null) _focusActive();
  }

  @override
  void dispose() {
    if (_menuOpen) dismissFastContextMenu();
    for (final s in _sessions) {
      s.close();
    }
    _search.dispose();
    super.dispose();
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
  ) async =>
      mounted &&
      await _ask(
        context.tr.trustTitle,
        context.tr.trustBody(host.address, '$type\n$fingerprint'),
        context.tr.trust,
      );

  Future<String?> _askSecret(Host host, String? prompt, {bool echo = false}) =>
      mounted
      ? showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _SecretDialog(host, prompt, echo: echo),
        )
      : Future.value();

  // Sesi

  void _select(Session? s) {
    setState(() => _active = s);
    _focusActive();
  }

  void _focusActive() {
    final s = _active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _active != s) return;
      if (s != null) {
        s.focus.requestFocus();
      } else if (isTouch) {
        FocusManager.instance.primaryFocus?.unfocus();
      } else {
        _search.requestFocus();
      }
    });
  }

  void _openLocal() {
    final s = LocalSession(onExit: _close);
    _sessions.add(s);
    _select(s);
  }

  void _connect(Host host) {
    final s = SshSession(host, _vault, _confirmHostKey, _askSecret);
    _sessions.add(s);
    if (s.saved) _prefs.opened(host.id);
    _select(s);
  }

  void _quickConnect(Target t) {
    final known = _vault.hosts.where(
      (h) =>
          h.address == t.address &&
          h.username == t.username &&
          h.port == t.port,
    );
    _connect(
      known.firstOrNull ??
          Host(
            id: randomId(),
            label: t.address,
            address: t.address,
            username: t.username,
            port: t.port,
          ),
    );
  }

  void _close(Session s) {
    final i = _sessions.indexOf(s);
    if (i < 0) return;
    _sessions.removeAt(i);
    _dismissed.remove(s);
    s.close();
    if (_active == s) {
      _select(
        _sessions.isEmpty ? null : _sessions[i.clamp(0, _sessions.length - 1)],
      );
    } else {
      setState(() {});
    }
  }

  void _duplicate(Session s) {
    if (s is SshSession && !_locked) {
      _connect(s.host);
    } else if (hasLocalShell) {
      _openLocal();
    } else if (s is SshSession) {
      _connect(s.host);
    }
  }

  void _closeMany(List<Session> targets, {Session? fallback}) {
    if (targets.isEmpty) return;
    final wasActive = _active;
    var activeClosed = false;
    for (final s in List.of(targets)) {
      if (_sessions.remove(s)) {
        _dismissed.remove(s);
        s.close();
        if (s == wasActive) activeClosed = true;
      }
    }
    if (activeClosed) {
      final next = fallback != null && _sessions.contains(fallback)
          ? fallback
          : _sessions.firstOrNull;
      _select(next);
    } else {
      setState(() {});
    }
  }

  void _closeOthers(Session s) => _closeMany([
    for (final o in _sessions)
      if (o != s) o,
  ], fallback: s);

  void _closeToRight(Session s) {
    final i = _sessions.indexOf(s);
    if (i >= 0 && i < _sessions.length - 1) {
      _closeMany(_sessions.sublist(i + 1), fallback: s);
    }
  }

  void _closeToLeft(Session s) {
    final i = _sessions.indexOf(s);
    if (i > 0) _closeMany(_sessions.sublist(0, i), fallback: s);
  }

  void _closeAll() => _closeMany(List.of(_sessions));

  void _tabMenu(Session s, Offset position) {
    final i = _sessions.indexOf(s);
    if (i < 0) return;
    final tr = context.tr;
    _menuOpen = true;
    showFastContextMenu(
      context: context,
      position: position,
      onDismiss: () => _menuOpen = false,
      items: [
        ContextMenuItem(
          label: tr.duplicateTab,
          icon: Icons.content_copy_outlined,
          onTap: () => _duplicate(s),
        ),
        if (s is SshSession)
          ContextMenuItem(
            label: s.saved ? tr.editHost : tr.saveHost,
            icon: Icons.edit_outlined,
            onTap: () => _editSession(s),
          ),
        const ContextMenuDivider(),
        ContextMenuItem(
          label: tr.close,
          icon: Icons.close,
          shortcut: s == _active ? '${appKeys}W' : '',
          onTap: () => _close(s),
        ),
        ContextMenuItem(
          label: tr.closeOthers,
          icon: Icons.tab_unselected,
          enabled: _sessions.length > 1,
          onTap: () => _closeOthers(s),
        ),
        ContextMenuItem(
          label: tr.closeToRight,
          icon: Icons.arrow_forward,
          enabled: i < _sessions.length - 1,
          onTap: () => _closeToRight(s),
        ),
        ContextMenuItem(
          label: tr.closeToLeft,
          icon: Icons.arrow_back,
          enabled: i > 0,
          onTap: () => _closeToLeft(s),
        ),
        const ContextMenuDivider(),
        ContextMenuItem(
          label: tr.closeAll,
          icon: Icons.clear_all,
          danger: true,
          onTap: _closeAll,
        ),
      ],
    );
  }

  void _step(int by) {
    if (_sessions.isEmpty) return;
    final all = [null, ..._sessions];
    _select(all[(all.indexOf(_active) + by) % all.length]);
  }

  /// Nomor urut bila satu host dibuka beberapa kali.
  String _title(Session s) {
    final same = _sessions.where((o) => o.id == s.id).toList();
    final label = s.label(context.tr);
    return same.length < 2 ? label : '$label (${same.indexOf(s) + 1})';
  }

  Future<void> _lock() async {
    final open = _sessions
        .whereType<SshSession>()
        .where((s) => s.status == SessionStatus.connected)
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
    );
    if (result == null || !mounted) return;
    if (!await _persist(() => _vault.put(result.host)) || !mounted) return;
    if (from != null && _sessions.contains(from)) {
      setState(() => from.host = result.host);
      // Tersimpan dari tab yang sudah tersambung: tidak perlu tab baru.
      if (result.connect) from.reconnect();
      _select(from);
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
          ),
          isNew: true,
        );
      case HostAction.delete:
        if (await _ask(
          context.tr.deleteHost(h.label),
          context.tr.deleteHostBody('${h.username}@${h.address}'),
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
          for (final s in _sessions)
            if (s != _active)
              Command(
                _title(s),
                Icons.terminal,
                () => _select(s),
                subtitle: tr.sessionOpen,
              ),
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
          if (_active != null) _close(_active!);
        };
      }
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
    if (run == null && (isMac ? cmd && !alt : alt && !ctrl) && !shift) {
      final n = k.keyId - LogicalKeyboardKey.digit1.keyId;
      if (n >= 0 && n < 9 && n < _sessions.length) {
        run = () => _select(_sessions[n]);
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
                for (final s in _sessions)
                  ListenableBuilder(
                    listenable: s,
                    builder: (context, _) => ListTile(
                      selected: s == _active,
                      leading: HostAvatar(s.label(context.tr)),
                      title: Text(
                        _title(s),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(s.statusText(context.tr)),
                      trailing: IconButton(
                        tooltip: context.tr.closeNamed(_title(s)),
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _close(s);
                          _sessions.isEmpty
                              ? Navigator.pop(sheet)
                              : refresh(() {});
                        },
                      ),
                      onTap: () {
                        Navigator.pop(sheet);
                        _select(s);
                      },
                    ),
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
                for (final s in _sessions)
                  ListenableBuilder(
                    key: ObjectKey(s),
                    listenable: s,
                    builder: (_, _) => _Tab(
                      title: _title(s),
                      tooltip:
                          '${s.subtitle}, '
                          '${s.statusText(context.tr).toLowerCase()}',
                      icon: _StatusIcon(s),
                      active: s == _active,
                      onTap: () => _select(s),
                      onClose: () => _close(s),
                      onSecondaryTap: (pos) => _tabMenu(s, pos),
                    ),
                  ),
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

  PreferredSizeWidget _mobileBar() {
    final s = _active;
    if (s == null) {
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
    return AppBar(
      toolbarHeight: 52,
      titleSpacing: 0,
      leading: IconButton(
        tooltip: context.tr.hostList,
        icon: const Icon(Icons.arrow_back),
        onPressed: () => _select(null),
      ),
      title: ListenableBuilder(
        listenable: s,
        builder: (context, _) => InkWell(
          onTap: _switcher,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                _StatusIcon(s),
                Flexible(
                  child: Text(
                    _title(s),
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
            PopupMenuItem(
              value: s is SshSession ? () => _connect(s.host) : _openLocal,
              child: Text(context.tr.duplicateSession),
            ),
            if (s is SshSession)
              PopupMenuItem(
                value: () => _editSession(s),
                child: Text(
                  s.saved ? context.tr.editHost : context.tr.saveHost,
                ),
              ),
            PopupMenuItem(value: _settings, child: Text(context.tr.settings)),
            PopupMenuItem(
              value: () => _close(s),
              child: Text(context.tr.closeSession),
            ),
            if (_sessions.length > 1) ...[
              PopupMenuItem(
                value: () => _closeOthers(s),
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
    final one = _sessions.length == 1;
    return Material(
      color: c.primaryContainer,
      child: SafeArea(
        top: false,
        child: ListTile(
          textColor: c.onPrimaryContainer,
          iconColor: c.onPrimaryContainer,
          leading: const Icon(Icons.terminal),
          title: Text(
            one
                ? _title(_sessions.first)
                : context.tr.openSessions(_sessions.length),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: one ? Text(context.tr.backToTerminal) : null,
          trailing: Icon(one ? Icons.arrow_forward : Icons.expand_less),
          onTap: one ? () => _select(_sessions.first) : _switcher,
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

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < narrowWidth;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final active = _active;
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
              narrow && active == null && _sessions.isNotEmpty && !keyboardOpen
              ? _openSessionsBar()
              : null,
          body: SafeArea(
            child: Column(
              children: [
                // HP mendatar dengan keyboard terbuka: sisakan tempat untuk
                // terminal.
                if (!narrow && !(isTouch && keyboardOpen && active != null))
                  _tabBar(),
                if (active is SshSession) _saveOffer(active),
                Expanded(
                  key: _stackKey,
                  child: IndexedStack(
                    index: active == null ? 0 : _sessions.indexOf(active) + 1,
                    children: [
                      ExcludeFocus(
                        excluding: active != null,
                        child: _locked
                            ? widget.unlock!(_search)
                            : HostsPage(
                                vault: _vault,
                                prefs: _prefs,
                                searchFocus: _search,
                                connected: (id) =>
                                    _sessions.where((s) => s.id == id).length,
                                onConnect: _connect,
                                onQuickConnect: _quickConnect,
                                onAdd: _edit,
                                onAction: _onAction,
                              ),
                      ),
                      for (final s in _sessions)
                        ExcludeFocus(
                          key: s.key,
                          excluding: s != active,
                          child: TerminalPane(
                            s,
                            prefs: _prefs,
                            onAppKey: _onAppKey,
                            onEdit: () => _editSession(s as SshSession),
                            onClose: () => _close(s),
                          ),
                        ),
                    ],
                  ),
                ),
                if (isTouch && active != null)
                  KeyBar(active, keyboardOpen: keyboardOpen),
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

class _Tab extends StatelessWidget {
  const _Tab({
    required this.title,
    required this.icon,
    required this.active,
    required this.onTap,
    this.onClose,
    this.onSecondaryTap,
    this.tooltip,
  });

  final String title;
  final String? tooltip;
  final Widget icon;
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
