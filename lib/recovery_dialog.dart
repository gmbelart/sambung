import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  String? _error;

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      await widget.vault.setRecovery(_code);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Gagal menyimpan: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final half = _code.length ~/ 2;
    return AlertDialog(
      title: const Text('Simpan recovery key'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              const Text(
                'Kode ini membuka brankasmu kalau master password lupa. '
                'Catat di kertas atau password manager, jangan hanya di '
                'perangkat ini.',
              ),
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
                  label: Text(_copied ? 'Tersalin' : 'Salin kode'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _code));
                    setState(() => _copied = true);
                  },
                ),
              ),
              if (widget.vault.hasRecovery)
                const Text('Kode yang lama akan diganti dengan kode ini.'),
              const Text(
                'Siapa pun yang punya kode ini dan salinan brankasmu bisa '
                'membukanya, jadi jangan dibagikan.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Sudah kusimpan'),
                value: _saved,
                onChanged: _busy ? null : (v) => setState(() => _saved = v!),
              ),
              if (_error != null)
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Nanti saja'),
        ),
        FilledButton(
          onPressed: _saved && !_busy ? _confirm : null,
          child: const Text('Aktifkan'),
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
  String? _error;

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
      return setState(() => _error = 'Master password minimal 10 karakter');
    }
    if (_password.text != _repeat.text) {
      return setState(() => _error = 'Master password tidak sama');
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
      _error = 'Recovery key salah. Periksa lagi tiap kelompoknya.';
    } catch (e) {
      _error = 'Brankas tidak bisa dibaca: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Lupa master password'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: _available
              ? [
                  const Text(
                    'Masukkan recovery key yang pernah kamu simpan, lalu buat '
                    'master password baru.',
                  ),
                  TextField(
                    controller: _code,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    minLines: 1,
                    maxLines: 2,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: const InputDecoration(
                      labelText: 'Recovery key',
                    ),
                  ),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Master password baru',
                      helperText: 'Minimal 10 karakter',
                    ),
                  ),
                  TextField(
                    controller: _repeat,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Ulangi master password baru',
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ]
              : const [
                  Text(
                    'Brankas ini belum punya recovery key. Kalau ada perangkat '
                    'lain yang masih bisa membukanya, buat recovery key di '
                    'sana lewat Pengaturan.',
                  ),
                ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(_available ? 'Batal' : 'Mengerti'),
      ),
      if (_available)
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Memproses...' : 'Pulihkan'),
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
      title: const Text('Recovery key'),
      subtitle: Text(
        vault.hasRecovery
            ? 'Aktif. Dipakai kalau master password lupa.'
            : 'Belum ada. Tanpa ini, master password yang lupa tidak bisa '
                  'dipulihkan.',
      ),
      trailing: OutlinedButton(
        onPressed: () => showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => SaveRecoveryDialog(vault),
        ),
        child: Text(vault.hasRecovery ? 'Ganti' : 'Buat'),
      ),
    ),
  );
}
