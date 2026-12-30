import 'dart:io';

import 'package:flutter/material.dart';

import 'github.dart';
import 'quick_unlock.dart';
import 'recovery_dialog.dart';
import 'sync_dialog.dart';
import 'vault.dart';

class UnlockPage extends StatefulWidget {
  const UnlockPage({
    super.key,
    required this.file,
    required this.github,
    required this.ready,
    required this.onUnlocked,
    required this.quick,
    this.auto = true,
    this.focus,
  });

  final File file;
  final GitHub github;

  /// Selesai setelah brankas yang baru dikunci tidak lagi menulis file.
  final Future<void> ready;
  final void Function(Vault) onUnlocked;
  final QuickUnlock quick;

  /// Langsung mencoba buka cepat, kecuali setelah pengguna menekan Kunci.
  final bool auto;

  /// Fokus kolom password, bila diatur dari luar.
  final FocusNode? focus;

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
  late bool _remember = widget.quick.enabled;
  late bool _trying = _canQuick && widget.auto;

  /// Kunci tersimpan yang bisa dicoba lagi lewat tombol.
  late bool _canQuick = !_isNew && widget.quick.enabled;

  @override
  void initState() {
    super.initState();
    if (_trying) WidgetsBinding.instance.addPostFrameCallback((_) => _quick());
  }

  Future<void> _quick() async {
    setState(() {
      _trying = true;
      _error = null;
    });
    Vault? vault;
    try {
      await widget.ready;
      vault = await widget.quick.open(widget.file);
      if (vault == null) _canQuick = false;
    } on QuickUnlockCancelled {
      // Pengguna memilih mengetik master password.
    } on QuickUnlockStale {
      _canQuick = false;
      _error =
          'Kunci di perangkat ini sudah tidak berlaku. Masukkan master '
          'password sekali lagi.';
    } on QuickUnlockFailed catch (e) {
      _error = '${e.message} Masukkan master password.';
    } catch (e) {
      _error = 'Brankas tidak bisa dibuka: $e';
    }
    if (!mounted) return;
    if (vault != null) return widget.onUnlocked(vault);
    setState(() => _trying = false);
  }

  /// Brankas sudah terbuka, jadi kegagalan di sini hanya diberitahukan.
  Future<void> _finish(Vault vault) async {
    try {
      if (_remember) {
        await widget.quick.enable(vault);
      } else if (widget.quick.enabled) {
        await widget.quick.disable();
      }
    } on QuickUnlockCancelled {
      widget.quick.prefs.quickUnlock = false;
    } on QuickUnlockFailed catch (e) {
      widget.quick.prefs.quickUnlock = false;
      if (_remember && mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Master password tetap diperlukan'),
            content: Text(
              '${e.message} Kamu bisa menyalakannya lagi di Pengaturan.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Mengerti'),
              ),
            ],
          ),
        );
      }
    }
    if (mounted) widget.onUnlocked(vault);
  }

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
      if (_isNew && mounted) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => SaveRecoveryDialog(vault),
        );
      }
      if (mounted) await _finish(vault);
    } on WrongPassword {
      if (mounted) setState(() => _error = 'Master password salah');
    } catch (e) {
      if (mounted) setState(() => _error = 'Brankas tidak bisa dibuka: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recover() async {
    try {
      await widget.ready;
      final text = await widget.file.readAsString();
      if (!mounted) return;
      final opened = await showDialog<OpenedVault>(
        context: context,
        builder: (_) => RecoverDialog(text),
      );
      if (opened == null) return;
      final vault = await Vault.restore(widget.file, opened);
      if (mounted) await _finish(vault);
    } catch (e) {
      if (mounted) setState(() => _error = 'Brankas gagal dipulihkan: $e');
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
      if (mounted) await _finish(vault);
    } catch (e) {
      if (mounted) setState(() => _error = 'Brankas gagal disimpan: $e');
    }
  }

  Widget _field(TextEditingController c, String label, {bool first = false}) =>
      TextField(
        controller: c,
        focusNode: first ? widget.focus : null,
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
    // Tanpa kedipan formulir password saat buka cepat berhasil.
    if (_trying) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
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
                  child: Image.asset(
                    'assets/ikon/sambung.png',
                    width: 72,
                    height: 72,
                    filterQuality: FilterQuality.medium,
                    excludeFromSemantics: true,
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
                    'key.',
                    textAlign: TextAlign.center,
                  ),
                _field(_password, 'Master password', first: true),
                if (_isNew) _field(_repeat, 'Ulangi master password'),
                if (widget.quick.supported)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(widget.quick.label),
                    subtitle: Text(widget.quick.explanation),
                    value: _remember,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _remember = v!),
                  ),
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
                if (_canQuick && widget.quick.asksUser)
                  TextButton.icon(
                    onPressed: _busy ? null : _quick,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Pakai sidik jari atau PIN'),
                  ),
                if (!_isNew)
                  TextButton(
                    onPressed: _busy ? null : _recover,
                    child: const Text('Lupa master password?'),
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
