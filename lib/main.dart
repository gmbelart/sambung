import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'github.dart';
import 'home_page.dart';
import 'prefs.dart';
import 'sync.dart';
import 'theme.dart';
import 'unlock_page.dart';
import 'vault.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  runApp(
    SambungApp(
      File('${dir.path}/vault.json'),
      Prefs(File('${dir.path}/tampilan.json')),
    ),
  );
}

class SambungApp extends StatefulWidget {
  const SambungApp(this.file, this.prefs, {super.key});

  final File file;
  final Prefs prefs;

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
    return ListenableBuilder(
      listenable: widget.prefs,
      builder: (context, _) => MaterialApp(
        // Kunci baru saat terkunci supaya semua dialog ikut tertutup.
        key: ValueKey(sync == null),
        title: 'Sambung',
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: widget.prefs.themeMode,
        home: sync == null
            ? UnlockPage(
                file: widget.file,
                github: _github,
                ready: _closing,
                onUnlocked: _open,
              )
            : HomePage(sync: sync, prefs: widget.prefs, onLock: _lock),
      ),
    );
  }
}
