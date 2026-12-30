import 'dart:io';

import 'package:flutter/material.dart';

import 'github.dart';
import 'sync_dialog.dart';
import 'vault.dart';

class UnlockPage extends StatefulWidget {
  const UnlockPage({
    super.key,
    required this.file,
    required this.github,
    required this.ready,
    required this.onUnlocked,
  });

  final File file;
  final GitHub github;

  /// Selesai setelah brankas yang baru dikunci tidak lagi menulis file.
  final Future<void> ready;
  final void Function(Vault) onUnlocked;

  @override
  State<UnlockPage> createState() => _UnlockPageState();
}

class _UnlockPageState extends State<UnlockPage> {
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  late final bool _isNew = !widget.file.existsSync();
  bool _busy = false, _show = false;
  String? _error;
  SyncConfig? _sync;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final password = _password.text;
    if (_isNew && password.length < 10) {
      return setState(() => _error = 'Minimal 10 karakter');
    }
    if (_isNew && password != _repeat.text) {
      return setState(() => _error = 'Password tidak sama');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.ready;
      final vault = _isNew
          ? await Vault.create(widget.file, password, sync: _sync)
          : await Vault.unlock(widget.file, password);
      if (mounted) widget.onUnlocked(vault);
    } on WrongPassword {
      if (mounted) setState(() => _error = 'Master password salah');
    } catch (e) {
      if (mounted) setState(() => _error = 'Brankas tidak bisa dibuka: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fromGitHub() async {
    final result = await showDialog<SyncSetup>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SyncSetupDialog(github: widget.github),
    );
    if (result == null || !mounted) return;
    final remote = result.remote;
    if (remote == null) return setState(() => _sync = result.config);
    try {
      final vault = await Vault.install(widget.file, remote, result.config);
      if (mounted) widget.onUnlocked(vault);
    } catch (e) {
      if (mounted) setState(() => _error = 'Brankas gagal disimpan: $e');
    }
  }

  Widget _field(TextEditingController c, String label, {bool first = false}) =>
      TextField(
        controller: c,
        autofocus: first,
        obscureText: !_show,
        textInputAction: first && _isNew
            ? TextInputAction.next
            : TextInputAction.done,
        decoration: InputDecoration(
          labelText: label,
          helperText: first && _isNew ? 'Minimal 10 karakter' : null,
          suffixIcon: first
              ? IconButton(
                  tooltip: _show ? 'Sembunyikan' : 'Tampilkan',
                  icon: Icon(
                    _show
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => _show = !_show),
                )
              : null,
        ),
        onSubmitted: first && _isNew ? null : (_) => _submit(),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      Icons.terminal,
                      size: 34,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
                Text(
                  _isNew ? 'Selamat datang di Sambung' : 'Buka Sambung',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (_sync != null)
                  const Text(
                    'GitHub tersambung, tapi belum ada brankas di sana.',
                    textAlign: TextAlign.center,
                  ),
                if (_isNew)
                  const Text(
                    'Buat satu master password untuk mengamankan semua host dan '
                    'key. Simpan baik-baik, karena tidak bisa dipulihkan bila '
                    'lupa.',
                    textAlign: TextAlign.center,
                  ),
                _field(_password, 'Master password', first: true),
                if (_isNew) _field(_repeat, 'Ulangi master password'),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(
                    _busy
                        ? 'Memproses...'
                        : _isNew
                        ? 'Buat brankas'
                        : 'Buka',
                  ),
                ),
                if (_isNew && _sync == null && widget.github.configured)
                  TextButton(
                    onPressed: _busy ? null : _fromGitHub,
                    child: const Text('Sudah punya brankas? Ambil dari GitHub'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
