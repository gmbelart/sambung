import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'github.dart';
import 'home_page.dart';
import 'sync.dart';
import 'unlock_page.dart';
import 'vault.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  runApp(SambungApp(File('${dir.path}/vault.json')));
}

class SambungApp extends StatefulWidget {
  const SambungApp(this.file, {super.key});

  final File file;

  @override
  State<SambungApp> createState() => _SambungAppState();
}

class _SambungAppState extends State<SambungApp> {
  final _github = GitHub();
  late final AppLifecycleListener _lifecycle;
  SyncService? _sync;
  Future<void> _closing = Future.value();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => _sync?.resumed());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _open(Vault vault) =>
      setState(() => _sync = SyncService(vault, _github));

  void _lock() => setState(() {
    _closing = _sync!.stop();
    _sync = null;
  });

  @override
  Widget build(BuildContext context) {
    final sync = _sync;
    return MaterialApp(
      // Kunci baru saat terkunci supaya semua dialog ikut tertutup.
      key: ValueKey(sync == null),
      title: 'Sambung',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: sync == null
          ? UnlockPage(
              file: widget.file,
              github: _github,
              ready: _closing,
              onUnlocked: _open,
            )
          : HomePage(sync: sync, onLock: _lock),
    );
  }
}
