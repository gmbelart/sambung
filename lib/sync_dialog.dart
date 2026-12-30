import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'github.dart';
import 'recovery_dialog.dart';
import 'strings.dart';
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
  Message? _error;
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
      _error = (tr) => tr.wrongMasterPassword;
    } on LoginRequired {
      _error = (tr) => tr.githubDenied;
      _config = null;
      _step = _Step.start;
    } on GitHubException catch (e) {
      _error = e.message;
      if (_step == _Step.code) _step = _afterFailure;
    } on AppException catch (e) {
      _error = (tr) => tr.githubVaultUnreadable(e.message(tr));
    } on FormatException catch (e) {
      _error = (tr) => tr.githubVaultUnreadable(e.message);
    } catch (_) {
      _error = (tr) => tr.githubUnreachable;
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
        _error = (tr) => tr.repoNotReady;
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
      setState(() => _error = (tr) => tr.browserFailed('$url'));
    }
  }

  List<Widget> _body(TextTheme text, Strings tr) => switch (_step) {
    _Step.start => [Text(tr.syncIntro)],
    _Step.code => [
      Text(tr.enterCode),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SelectableText(_code!.user, style: text.headlineMedium),
          IconButton(
            tooltip: tr.copyCode,
            icon: const Icon(Icons.copy),
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: _code!.user)),
          ),
        ],
      ),
      Row(
        spacing: 12,
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(),
          ),
          Expanded(child: Text(tr.waitingGitHub)),
        ],
      ),
    ],
    _Step.repo => [
      Text(tr.repoIntro),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const CircleAvatar(child: Text('1')),
        title: Text(tr.createRepo(vaultRepo)),
        subtitle: Text(tr.createRepoHint),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => _browse(widget.github.newRepoUrl),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const CircleAvatar(child: Text('2')),
        title: Text(tr.grantRepo),
        subtitle: Text(tr.grantRepoHint(vaultRepo)),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => _browse(widget.github.installUrl),
      ),
    ],
    _Step.password => [
      Text(widget.vault == null ? tr.vaultFound : tr.vaultMerge),
      TextField(
        controller: _password,
        autofocus: true,
        obscureText: true,
        decoration: InputDecoration(labelText: tr.masterPassword),
        onSubmitted: (_) => _openRemote(),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: _busy ? null : _recover,
          child: Text(tr.forgotMasterPassword),
        ),
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = context.tr;
    final (label, action) = switch (_step) {
      _Step.start => (tr.signInGitHub, _login),
      _Step.code => (tr.openGitHub, () => _browse(_code!.url)),
      _Step.repo => (tr.continueNext, () => _run(_findRepo)),
      _Step.password => (tr.unlockVault, _openRemote),
    };
    return AlertDialog(
      title: Text(tr.githubSync),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              ..._body(theme.textTheme, tr),
              if (_error != null)
                SelectableText(
                  _error!(tr),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr.cancel),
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

  static (IconData, String) _look(SyncService s, Strings tr) =>
      switch (s.status) {
        SyncStatus.off => (Icons.cloud_off_outlined, tr.syncOff),
        SyncStatus.syncing => (Icons.cloud_sync_outlined, tr.syncing),
        SyncStatus.done => (Icons.cloud_done_outlined, tr.synced),
        SyncStatus.offline => (Icons.cloud_off_outlined, tr.syncOffline),
        SyncStatus.loginRequired => (Icons.error_outline, tr.syncLoginExpired),
        SyncStatus.failed => (
          Icons.error_outline,
          tr.syncFailed(s.error?.call(tr) ?? ''),
        ),
      };

  Future<void> _setup(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final tr = context.tr;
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
      messenger.showSnackBar(
        SnackBar(content: Text(tr.saveFailed(explain(e, tr)))),
      );
    }
  }

  Future<void> _open(BuildContext context) async {
    if (sync.vault.sync == null) return _setup(context);
    final reconnect = await showDialog<bool>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: sync,
        builder: (context, _) => AlertDialog(
          title: Text(context.tr.githubSync),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                SelectableText(_look(sync, context.tr).$2),
                if (sync.vault.sync != null)
                  SelectableText(context.tr.repoName(sync.vault.sync!.repo)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await sync.disconnect();
                if (context.mounted) Navigator.pop(context);
              },
              child: Text(context.tr.disconnect),
            ),
            if (sync.status == SyncStatus.loginRequired)
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(context.tr.signInAgain),
              )
            else
              FilledButton(
                onPressed: sync.status == SyncStatus.syncing ? null : sync.sync,
                child: Text(context.tr.syncNow),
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
      final (icon, tooltip) = _look(sync, context.tr);
      return IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        onPressed: () => _open(context),
      );
    },
  );
}
