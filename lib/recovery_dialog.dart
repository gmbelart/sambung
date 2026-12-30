import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'strings.dart';
import 'theme.dart';
import 'vault.dart';

/// Menampilkan recovery key baru. Kodenya baru berlaku setelah pengguna
/// menyatakan sudah menyimpannya.
class SaveRecoveryDialog extends StatefulWidget {
  const SaveRecoveryDialog(this.vault, {super.key});

  final Vault vault;

  @override
  State<SaveRecoveryDialog> createState() => _SaveRecoveryDialogState();
}

class _SaveRecoveryDialogState extends State<SaveRecoveryDialog> {
  final _code = newRecoveryCode();
  bool _saved = false, _busy = false, _copied = false;
  Message? _error;

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      await widget.vault.setRecovery(_code);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = (tr) => tr.saveFailed(explain(e, tr));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = context.tr;
    final half = _code.length ~/ 2;
    return AlertDialog(
      title: Text(tr.saveRecoveryKey),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Text(tr.recoveryIntro),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SelectableText(
                    '${_code.substring(0, half)}\n${_code.substring(half + 1)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontFamilyFallback: monoFallback,
                      fontSize: 20,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
              Align(
                child: TextButton.icon(
                  icon: Icon(_copied ? Icons.check : Icons.copy),
                  label: Text(_copied ? tr.copied : tr.copyCode),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _code));
                    setState(() => _copied = true);
                  },
                ),
              ),
              if (widget.vault.hasRecovery) Text(tr.recoveryReplaces),
              Text(tr.recoveryWarning),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(tr.iSavedIt),
                value: _saved,
                onChanged: _busy ? null : (v) => setState(() => _saved = v!),
              ),
              if (_error != null)
                Text(
                  _error!(tr),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(tr.notNow),
        ),
        FilledButton(
          onPressed: _saved && !_busy ? _confirm : null,
          child: Text(tr.activate),
        ),
      ],
    );
  }
}

/// Membuka [text] dengan recovery key dan meminta master password baru.
class RecoverDialog extends StatefulWidget {
  const RecoverDialog(this.text, {super.key});

  final String text;

  @override
  State<RecoverDialog> createState() => _RecoverDialogState();
}

class _RecoverDialogState extends State<RecoverDialog> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  late final bool _available = OpenedVault.hasRecovery(widget.text);
  bool _busy = false;
  Message? _error;

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_password.text.length < 10) {
      return setState(() => _error = (tr) => tr.masterPasswordMin10);
    }
    if (_password.text != _repeat.text) {
      return setState(() => _error = (tr) => tr.passwordsDiffer);
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final opened = await OpenedVault.withRecovery(widget.text, _code.text);
      final fresh = await opened.withNewPassword(_password.text);
      if (mounted) Navigator.pop(context, fresh);
      return;
    } on WrongPassword {
      _error = (tr) => tr.wrongRecoveryKey;
    } catch (e) {
      _error = (tr) => tr.readFailed(explain(e, tr));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr.recoverTitle),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: _available
              ? [
                  Text(context.tr.recoverIntro),
                  TextField(
                    controller: _code,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    minLines: 1,
                    maxLines: 2,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      labelText: context.tr.recoveryKey,
                    ),
                  ),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: context.tr.newMasterPassword,
                      helperText: context.tr.min10,
                    ),
                  ),
                  TextField(
                    controller: _repeat,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: context.tr.repeatNewMasterPassword,
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  if (_error != null)
                    Text(
                      _error!(context.tr),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ]
              : [Text(context.tr.noRecoveryKey)],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(_available ? context.tr.cancel : context.tr.gotIt),
      ),
      if (_available)
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? context.tr.processing : context.tr.restore),
        ),
    ],
  );
}

/// Baris recovery key di Pengaturan.
class RecoveryTile extends StatelessWidget {
  const RecoveryTile(this.vault, {super.key});

  final Vault vault;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vault,
    builder: (context, _) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(context.tr.recoveryKey),
      subtitle: Text(
        vault.hasRecovery
            ? context.tr.recoveryActive
            : context.tr.recoveryMissing,
      ),
      trailing: OutlinedButton(
        onPressed: () => showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => SaveRecoveryDialog(vault),
        ),
        child: Text(vault.hasRecovery ? context.tr.replace : context.tr.create),
      ),
    ),
  );
}
