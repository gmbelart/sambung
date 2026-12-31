import 'dart:math' as math;

// Aplikasi utama masih memakai Theme dan MaterialApp dari flutter/material.dart.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'strings.dart';
import 'terminal_page.dart';
import 'theme.dart';
import 'vault.dart';

/// Teks yang dikirim ke terminal. Baris baru menjadi Enter.
String runText(String command) {
  final trimmed = command.replaceAll(RegExp(r'[\r\n]+$'), '');
  final normalized = trimmed.replaceAll('\r\n', '\r').replaceAll('\n', '\r');
  return '$normalized\r';
}

/// Pratinjau satu baris untuk ditampilkan di daftar dan palet.
String snippetPreview(String command) => command
    .replaceAll(RegExp(r'[\r\n]+$'), '')
    .replaceAll(RegExp(r'\r?\n'), ' ↵ ');

/// Semua kata harus cocok dengan nama atau isi perintah.
bool snippetMatches(Snippet snippet, String query) {
  final text = '${snippet.name} ${snippet.command}'.toLowerCase();
  return query.toLowerCase().trim().split(RegExp(r'\s+')).every(text.contains);
}

/// Mengirim perintah ke [session] tanpa dipengaruhi tombol Ctrl atau Alt layar.
void sendSnippet(Session session, String command, {required bool run}) {
  if (session.closed || session.status != SessionStatus.connected) return;
  final ctrl = session.ctrl;
  final alt = session.alt;
  // Perintah satu huruf seperti `w` tidak boleh berubah menjadi Ctrl+W.
  session.ctrl = Sticky.off;
  session.alt = Sticky.off;
  try {
    if (run) {
      session.type(runText(command));
    } else {
      session.terminal.paste(command.replaceAll(RegExp(r'[\r\n]+$'), ''));
    }
  } finally {
    session.ctrl = ctrl;
    session.alt = alt;
  }
  session.toBottom();
}

enum _SnippetAction { run, typeOnly, edit, delete }

/// Daftar perintah tersimpan dalam dialog (desktop) atau lembar bawah (HP).
class SnippetPanel extends StatefulWidget {
  const SnippetPanel({
    super.key,
    required this.vault,
    this.session,
    this.persist,
    this.onUnlock,
  });

  /// Null selama brankas terkunci.
  final Vault? vault;

  /// Sesi yang dipilih saat panel dibuka, atau null bila tidak ada sesi aktif.
  final Session? session;

  /// Menyimpan perubahan ke brankas dan menampilkan galat bila gagal.
  final Future<bool> Function(Future<void> Function())? persist;

  /// Dipanggil saat pengguna memilih membuka brankas.
  final VoidCallback? onUnlock;

  static Future<void> show(
    BuildContext context, {
    required Vault? vault,
    Session? session,
    Future<bool> Function(Future<void> Function())? persist,
    VoidCallback? onUnlock,
  }) {
    final narrow = MediaQuery.sizeOf(context).width < narrowWidth;
    if (narrow) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) {
          final media = MediaQuery.of(sheetContext);
          final available = media.size.height - media.viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(240.0, available * .85),
                ),
                child: SnippetPanel(
                  vault: vault,
                  session: session,
                  persist: persist,
                  onUnlock: onUnlock,
                ),
              ),
            ),
          );
        },
      );
    }
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 480,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * .8,
            ),
            child: SnippetPanel(
              vault: vault,
              session: session,
              persist: persist,
              onUnlock: onUnlock,
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<SnippetPanel> createState() => _SnippetPanelState();
}

class _SnippetPanelState extends State<SnippetPanel> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _attachSession(widget.session);
  }

  @override
  void didUpdateWidget(SnippetPanel old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) {
      _detachSession(old.session);
      _attachSession(widget.session);
    }
  }

  @override
  void dispose() {
    _detachSession(widget.session);
    _search.dispose();
    super.dispose();
  }

  void _attachSession(Session? s) {
    if (s != null && !s.closed) s.addListener(_onSessionChanged);
  }

  void _detachSession(Session? s) {
    if (s != null && !s.closed) s.removeListener(_onSessionChanged);
  }

  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  bool get _canRun {
    final s = widget.session;
    return s != null && !s.closed && s.status == SessionStatus.connected;
  }

  Future<bool> _save(Future<void> Function() action) async {
    if (widget.persist case final persist?) return persist(action);
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) {
        final tr = context.tr;
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(tr.saveFailed(explain(e, tr)))));
      }
      return false;
    }
  }

  void _send(Snippet snippet, {required bool run}) {
    final s = widget.session;
    if (s == null || s.closed || s.status != SessionStatus.connected) return;
    sendSnippet(s, snippet.command, run: run);
    Navigator.pop(context);
  }

  void _activate(Snippet snippet) => _send(snippet, run: snippet.run);

  Future<void> _add() async {
    final vault = widget.vault;
    if (vault == null) return;
    final created = await SnippetDialog.show(context);
    if (created == null || !mounted) return;
    await _save(() => vault.putSnippet(created));
  }

  Future<void> _edit(Snippet snippet) async {
    final vault = widget.vault;
    if (vault == null) return;
    final updated = await SnippetDialog.show(context, snippet: snippet);
    if (updated == null || !mounted) return;
    await _save(() => vault.putSnippet(updated));
  }

  Future<void> _delete(Snippet snippet) async {
    final vault = widget.vault;
    if (vault == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final c = Theme.of(dialogContext).colorScheme;
        final tr = dialogContext.tr;
        return AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: c.error),
          title: Text(tr.snippetDelete(snippet.name)),
          content: SelectableText(tr.snippetDeleteBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: c.error,
                foregroundColor: c.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr.delete),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;
    await _save(() => vault.removeSnippet(snippet.id));
  }

  Future<void> _onAction(Snippet snippet, _SnippetAction action) async {
    switch (action) {
      case _SnippetAction.run:
        _send(snippet, run: true);
      case _SnippetAction.typeOnly:
        _send(snippet, run: false);
      case _SnippetAction.edit:
        await _edit(snippet);
      case _SnippetAction.delete:
        await _delete(snippet);
    }
  }

  Widget _header(BuildContext context, {required bool narrow}) {
    final theme = Theme.of(context);
    final tr = context.tr;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, narrow ? 0 : 16, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr.savedCommands,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge,
            ),
          ),
          IconButton(
            tooltip: tr.close,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _lockedBody(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final tr = context.tr;
    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(Icons.lock_outline, size: 48, color: c.onSurfaceVariant),
            Text(
              tr.snippetLocked,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            Text(
              tr.snippetLockedHint,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            FilledButton.icon(
              icon: const Icon(Icons.lock_open),
              label: Text(tr.unlockVault),
              onPressed: () {
                Navigator.pop(context);
                widget.onUnlock?.call();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyBody(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final tr = context.tr;
    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(Icons.playlist_play, size: 48, color: c.onSurfaceVariant),
            Text(
              tr.snippetEmpty,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            Text(
              tr.snippetEmptyHint,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: Text(tr.snippetAddFirst),
              onPressed: _add,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < narrowWidth;
    final vault = widget.vault;
    if (vault == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, narrow: narrow),
          _lockedBody(context),
        ],
      );
    }
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) {
        final theme = Theme.of(context);
        final c = theme.colorScheme;
        final tr = context.tr;
        final all = vault.snippets;
        if (all.isEmpty) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, narrow: narrow),
              _emptyBody(context),
            ],
          );
        }
        final query = _search.text.trim();
        final shown = [
          for (final s in all)
            if (query.isEmpty || snippetMatches(s, query)) s,
        ];
        final canRun = _canRun;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context, narrow: narrow),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _search,
                autofocus: !isTouch,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.go,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  if (shown.isNotEmpty && canRun) _activate(shown.first);
                },
                decoration: InputDecoration(
                  hintText: tr.snippetSearch,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: tr.clearSearch,
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            ),
            if (!canRun)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: c.onSurfaceVariant,
                      ),
                      Expanded(
                        child: Text(
                          widget.session == null
                              ? tr.snippetNoSession
                              : tr.snippetNotConnected,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (shown.isEmpty)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Text(tr.nothingMatches, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: () => setState(_search.clear),
                        child: Text(tr.clearSearch),
                      ),
                    ],
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) => _SnippetRow(
                    shown[i],
                    enabled: canRun,
                    onTap: () => _activate(shown[i]),
                    onAction: (a) => _onAction(shown[i], a),
                  ),
                ),
              ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: FilledButton.icon(
                icon: const Icon(Icons.add),
                label: Text(tr.snippetNew),
                onPressed: _add,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SnippetRow extends StatelessWidget {
  const _SnippetRow(
    this.snippet, {
    required this.enabled,
    required this.onTap,
    required this.onAction,
  });

  final Snippet snippet;
  final bool enabled;
  final VoidCallback onTap;
  final void Function(_SnippetAction) onAction;

  PopupMenuItem<_SnippetAction> _item(
    _SnippetAction value,
    IconData icon,
    String text, {
    bool enabled = true,
    Color? color,
  }) => PopupMenuItem(
    value: value,
    enabled: enabled,
    child: Row(
      spacing: 12,
      children: [
        Icon(icon, size: 20, color: enabled ? color : null),
        Flexible(
          child: Text(
            text,
            style: enabled && color != null ? TextStyle(color: color) : null,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final tr = context.tr;
    final dim = c.onSurfaceVariant.withValues(alpha: 0.5);
    return ListTile(
      enabled: enabled,
      onTap: enabled ? onTap : null,
      leading: Icon(
        snippet.run ? Icons.play_arrow_rounded : Icons.keyboard_outlined,
        color: enabled ? c.primary : dim,
      ),
      title: Text(snippet.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        snippetPreview(snippet.command),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'monospace',
          fontFamilyFallback: monoFallback,
          color: enabled ? c.onSurfaceVariant : dim,
        ),
      ),
      trailing: PopupMenuButton<_SnippetAction>(
        tooltip: tr.menuOf(snippet.name),
        icon: Icon(Icons.more_vert, color: c.onSurfaceVariant),
        onSelected: onAction,
        itemBuilder: (_) => [
          _item(
            _SnippetAction.run,
            Icons.play_arrow_outlined,
            tr.snippetRun,
            enabled: enabled,
          ),
          _item(
            _SnippetAction.typeOnly,
            Icons.keyboard_outlined,
            tr.snippetTypeOnly,
            enabled: enabled,
          ),
          _item(_SnippetAction.edit, Icons.edit_outlined, tr.edit),
          const PopupMenuDivider(),
          _item(
            _SnippetAction.delete,
            Icons.delete_outline,
            tr.delete,
            color: c.error,
          ),
        ],
      ),
    );
  }
}

/// Formulir untuk membuat atau mengubah satu perintah tersimpan.
class SnippetDialog extends StatefulWidget {
  const SnippetDialog({super.key, this.snippet});

  final Snippet? snippet;

  static Future<Snippet?> show(BuildContext context, {Snippet? snippet}) =>
      showDialog<Snippet>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SnippetDialog(snippet: snippet),
      );

  @override
  State<SnippetDialog> createState() => _SnippetDialogState();
}

class _SnippetDialogState extends State<SnippetDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.snippet?.name);
  late final _command = TextEditingController(text: widget.snippet?.command);
  late bool _run = widget.snippet?.run ?? true;

  @override
  void dispose() {
    _name.dispose();
    _command.dispose();
    super.dispose();
  }

  String? _required(String? v) =>
      v == null || v.trim().isEmpty ? context.tr.required : null;

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      Snippet(
        id: widget.snippet?.id ?? randomId(),
        name: _name.text.trim(),
        command: _command.text,
        run: _run,
      ),
    );
  }

  Widget _formBody() {
    final tr = context.tr;
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextFormField(
            controller: _name,
            autofocus: widget.snippet == null,
            textInputAction: TextInputAction.next,
            validator: _required,
            decoration: InputDecoration(
              labelText: tr.snippetName,
              hintText: tr.snippetNameHint,
            ),
          ),
          TextFormField(
            controller: _command,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.multiline,
            minLines: 3,
            maxLines: 8,
            validator: _required,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: monoFallback,
            ),
            decoration: InputDecoration(
              labelText: tr.snippetCommand,
              hintText: tr.snippetCommandHint,
              alignLabelWithHint: true,
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr.snippetRunImmediately),
            subtitle: Text(tr.snippetRunImmediatelyHint),
            value: _run,
            onChanged: (v) => setState(() => _run = v),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final title = Text(widget.snippet == null ? tr.snippetNew : tr.snippetEdit);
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
        width: 480,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8),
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
