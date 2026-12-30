import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'github.dart';
import 'recovery_dialog.dart';
import 'sync.dart';
import 'vault.dart';

/// Hasil login. [remote] berisi brankas GitHub yang sudah dibuka, atau null
/// bila repo masih kosong.
class SyncSetup {
  const SyncSetup(this.config, this.remote);
  final SyncConfig config;
  final OpenedVault? remote;
}

enum _Step { start, code, repo, password }

/// Memandu login GitHub, pembuatan repo, dan master password brankas yang
/// sudah ada di sana.
class SyncSetupDialog extends StatefulWidget {
  const SyncSetupDialog({super.key, required this.github, this.vault});

  final GitHub github;

  /// Brankas di perangkat ini, null di perangkat baru.
  final Vault? vault;

  @override
  State<SyncSetupDialog> createState() => _SyncSetupDialogState();
}

class _SyncSetupDialogState extends State<SyncSetupDialog> {
  final _password = TextEditingController();
  _Step _step = _Step.start;
  bool _busy = false;
  String? _error;
  DeviceCode? _code;
  SyncConfig? _config;
  String _remoteText = '';

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  /// Login yang sudah berhasil tidak perlu diulang.
  _Step get _afterFailure => _config == null ? _Step.start : _Step.repo;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on WrongPassword {
      _error = 'Master password salah';
    } on LoginRequired {
      _error = 'Login GitHub ditolak. Coba lagi.';
      _config = null;
      _step = _Step.start;
    } on GitHubException catch (e) {
      _error = e.message;
      if (_step == _Step.code) _step = _afterFailure;
    } on FormatException catch (e) {
      _error = 'Brankas di GitHub tidak bisa dibaca: ${e.message}';
    } catch (_) {
      _error = 'Tidak bisa menghubungi GitHub. Periksa internetmu.';
      if (_step == _Step.code) _step = _afterFailure;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _login() => _run(() async {
    final code = await widget.github.startLogin();
    if (!mounted) return;
    setState(() {
      _code = code;
      _step = _Step.code;
    });
    final config = await widget.github.waitForLogin(code, () => !mounted);
    if (config == null) return;
    _config = config;
    await _findRepo();
  });

  Future<void> _findRepo() async {
    final repo = await widget.github.findRepo(_config!);
    if (!mounted) return;
    if (repo == null) {
      if (_step == _Step.repo) {
        _error = 'Repo belum bisa diakses. Pastikan kedua langkah selesai.';
      }
      _step = _Step.repo;
      return;
    }
    final config = _config = _config!.withRepo(repo);
    final remote = await widget.github.read(config);
    if (!mounted) return;
    if (remote == null) return Navigator.pop(context, SyncSetup(config, null));
    // Kunci sama berarti brankas ini pernah tersambung, tidak perlu password.
    final vault = widget.vault;
    if (vault != null && await vault.openRemote(remote.text) != null) {
      if (mounted) Navigator.pop(context, SyncSetup(config, null));
      return;
    }
    _remoteText = remote.text;
    _step = _Step.password;
  }

  Future<void> _openRemote() => _run(() async {
    final opened = await OpenedVault.withPassword(_remoteText, _password.text);
    if (mounted) Navigator.pop(context, SyncSetup(_config!, opened));
  });

  Future<void> _recover() async {
    final opened = await showDialog<OpenedVault>(
      context: context,
      builder: (_) => RecoverDialog(_remoteText),
    );
    if (opened != null && mounted) {
      Navigator.pop(context, SyncSetup(_config!, opened));
    }
  }

  Future<void> _browse(Uri url) async {
    var ok = false;
    try {
      ok = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) {
      setState(() => _error = 'Browser tidak terbuka. Buka manual: $url');
    }
  }

  List<Widget> _body(TextTheme text) => switch (_step) {
    _Step.start => [
      const Text(
        'Host dan key disimpan di repo GitHub private milikmu. Isinya '
        'dienkripsi di perangkat ini dulu, jadi GitHub tidak bisa membacanya.',
      ),
    ],
    _Step.code => [
      const Text('Masukkan kode ini di halaman GitHub:'),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SelectableText(_code!.user, style: text.headlineMedium),
          IconButton(
            tooltip: 'Salin kode',
            icon: const Icon(Icons.copy),
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: _code!.user)),
          ),
        ],
      ),
      const Row(
        spacing: 12,
        children: [
          SizedBox.square(dimension: 16, child: CircularProgressIndicator()),
          Expanded(child: Text('Menunggu persetujuan di GitHub...')),
        ],
      ),
    ],
    _Step.repo => [
      const Text(
        'Sambung hanya akan punya akses ke satu repo. Ini cukup dilakukan '
        'sekali.',
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const CircleAvatar(child: Text('1')),
        title: const Text('Buat repo $vaultRepo'),
        subtitle: const Text(
          'Nama sudah terisi. Pastikan Private, lalu klik Create. Lewati bila '
          'repo sudah ada.',
        ),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => _browse(widget.github.newRepoUrl),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const CircleAvatar(child: Text('2')),
        title: const Text('Beri akses ke repo itu'),
        subtitle: const Text(
          'Pilih "Only select repositories", lalu pilih $vaultRepo.',
        ),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => _browse(widget.github.installUrl),
      ),
    ],
    _Step.password => [
      Text(
        widget.vault == null
            ? 'Brankasmu ditemukan. Masukkan master password-nya.'
            : 'Sudah ada brankas di GitHub. Masukkan master password brankas '
                  'itu untuk menggabungkannya. Setelah ini, perangkat ini '
                  'memakai master password yang sama.',
      ),
      TextField(
        controller: _password,
        autofocus: true,
        obscureText: true,
        decoration: const InputDecoration(labelText: 'Master password'),
        onSubmitted: (_) => _openRemote(),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: _busy ? null : _recover,
          child: const Text('Lupa master password?'),
        ),
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, action) = switch (_step) {
      _Step.start => ('Login dengan GitHub', _login),
      _Step.code => ('Buka GitHub', () => _browse(_code!.url)),
      _Step.repo => ('Lanjut', () => _run(_findRepo)),
      _Step.password => ('Buka brankas', _openRemote),
    };
    return AlertDialog(
      title: const Text('Sinkronisasi GitHub'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              ..._body(theme.textTheme),
              if (_error != null)
                SelectableText(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _busy && _step != _Step.code ? null : action,
          child: Text(label),
        ),
      ],
    );
  }
}

/// Tombol status di daftar host.
class SyncButton extends StatelessWidget {
  const SyncButton(this.sync, {super.key});

  final SyncService sync;

  static (IconData, String) _look(SyncService s) => switch (s.status) {
    SyncStatus.off => (Icons.cloud_off_outlined, 'Sinkronisasi belum aktif'),
    SyncStatus.syncing => (Icons.cloud_sync_outlined, 'Menyinkronkan...'),
    SyncStatus.done => (Icons.cloud_done_outlined, 'Tersinkron'),
    SyncStatus.offline => (
      Icons.cloud_off_outlined,
      'Sedang offline. Perubahan dikirim setelah tersambung lagi.',
    ),
    SyncStatus.loginRequired => (
      Icons.error_outline,
      'Login GitHub sudah tidak berlaku. Sambungkan ulang.',
    ),
    SyncStatus.failed => (
      Icons.error_outline,
      'Sinkronisasi gagal: ${s.error}',
    ),
  };

  Future<void> _setup(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<SyncSetup>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SyncSetupDialog(github: sync.github, vault: sync.vault),
    );
    if (result == null) return;
    try {
      final remote = result.remote;
      if (remote == null) {
        await sync.vault.setSync(result.config);
      } else {
        await sync.vault.adopt(remote, result.config);
      }
      await sync.sync();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
    }
  }

  Future<void> _open(BuildContext context) async {
    if (sync.vault.sync == null) return _setup(context);
    final reconnect = await showDialog<bool>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: sync,
        builder: (context, _) => AlertDialog(
          title: const Text('Sinkronisasi GitHub'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                SelectableText(_look(sync).$2),
                if (sync.vault.sync != null)
                  SelectableText('Repo: ${sync.vault.sync!.repo}'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await sync.disconnect();
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Putuskan'),
            ),
            if (sync.status == SyncStatus.loginRequired)
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Login ulang'),
              )
            else
              FilledButton(
                onPressed: sync.status == SyncStatus.syncing ? null : sync.sync,
                child: const Text('Sinkronkan sekarang'),
              ),
          ],
        ),
      ),
    );
    if (reconnect == true && context.mounted) await _setup(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final (icon, tooltip) = _look(sync);
      return IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        onPressed: () => _open(context),
      );
    },
  );
}
