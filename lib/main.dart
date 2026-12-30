import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import 'github.dart';
import 'home_page.dart';
import 'prefs.dart';
import 'quick_unlock.dart';
import 'strings.dart';
import 'sync.dart';
import 'terminal_page.dart';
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
  late final _quick = QuickUnlock(widget.prefs);
  bool _wasLocked = false;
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
    _wasLocked = true;
    // Kunci yang gagal dihapus tidak boleh menahan layar kunci.
    _closing = Future.wait([_sync!.stop(), _quick.locked().catchError((_) {})]);
    _sync = null;
  });

  @override
  Widget build(BuildContext context) {
    final sync = _sync;
    Widget unlock([FocusNode? focus]) => UnlockPage(
      file: widget.file,
      github: _github,
      ready: _closing,
      quick: _quick,
      auto: !_wasLocked,
      onUnlocked: _open,
      focus: focus,
    );
    // Di desktop terminal lokal tetap hidup saat brankas terkunci.
    final unlockOnly = !hasLocalShell && sync == null;
    return ListenableBuilder(
      listenable: widget.prefs,
      builder: (context, _) => MaterialApp(
        // Kunci baru saat terkunci supaya semua dialog ikut tertutup.
        key: ValueKey(unlockOnly),
        title: 'Sambung',
        debugShowCheckedModeBanner: false,
        locale: widget.prefs.language.locale,
        supportedLocales: [for (final l in Language.values) l.locale],
        localizationsDelegates: const [
          Strings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: widget.prefs.themeMode,
        home: unlockOnly
            ? unlock()
            : HomePage(
                sync: sync,
                prefs: widget.prefs,
                quick: _quick,
                onLock: _lock,
                unlock: unlock,
                startLocal: hasLocalShell,
              ),
      ),
    );
  }
}
