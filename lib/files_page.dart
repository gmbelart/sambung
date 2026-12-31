import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'context_menu.dart';
import 'remote_files.dart';
import 'strings.dart';
import 'terminal_page.dart';
import 'theme.dart';

/// Pintasan keyboard untuk membuka panel file server.
String get filesKeys => '${appKeys}O';

/// Berkas yang dipilih pengguna untuk diunggah, mendukung desktop maupun Android.
class PickedUploadFile {
  const PickedUploadFile({
    required this.name,
    required this.file,
    this.isCopy = false,
  });

  final String name;
  final File file;

  /// Pemilih berkas Android menyalin pilihan pengguna ke cache aplikasi.
  /// Hanya salinan seperti itu yang boleh dihapus, bukan berkas asli pengguna.
  final bool isCopy;

  /// Menghapus salinannya bila tidak diperlukan lagi.
  void discard() {
    if (!isCopy) return;
    try {
      if (file.existsSync()) file.deleteSync();
      // Tiap salinan punya folder sendiri. Yang masih berisi tidak terhapus.
      file.parent.deleteSync();
    } on FileSystemException {
      // Sisanya dibersihkan Android bersama cache.
    }
  }
}

/// Jembatan pemilih berkas dan penyimpanan Android agar bisa ditiru saat tes.
abstract class FilePickerBridge {
  Future<List<PickedUploadFile>> pickUploadFiles();
  Future<File?> pickSaveFile(String suggestedName);
  bool get usesAndroidSaver;
  Future<Directory> tempDirectory();
  Future<bool> saveOnAndroid(File cachedFile, String suggestedName);
}

/// Implementasi pemilih berkas sistem dengan `file_selector` dan saluran
/// Android `sambung/berkas`.
class SystemFilePickerBridge implements FilePickerBridge {
  const SystemFilePickerBridge();

  static const _channel = MethodChannel('sambung/berkas');

  @override
  bool get usesAndroidSaver =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<List<PickedUploadFile>> pickUploadFiles() async {
    if (usesAndroidSaver) return _pickOnAndroid();
    final files = await fs.openFiles();
    final result = <PickedUploadFile>[];
    for (final x in files) {
      final path = x.path;
      if (path.isNotEmpty && File(path).existsSync()) {
        final name = x.name.isNotEmpty ? x.name : _nameFromPath(path);
        result.add(PickedUploadFile(name: name, file: File(path)));
      }
    }
    return result;
  }

  /// Di Android `file_selector` memuat seluruh isi berkas ke memori, sehingga
  /// berkas besar menutup paksa aplikasi. Lihat `FilePicker.kt`.
  Future<List<PickedUploadFile>> _pickOnAndroid() async {
    try {
      final files = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'pickFiles',
      );
      return [
        for (final f in files ?? const <Map<Object?, Object?>>[])
          PickedUploadFile(
            name: f['name']! as String,
            file: File(f['path']! as String),
            isCopy: true,
          ),
      ];
    } on PlatformException catch (e) {
      throw AppException(
        (tr) => e.code == 'penuh' ? tr.filesDiskFull : tr.filesPickFailed,
      );
    }
  }

  @override
  Future<File?> pickSaveFile(String suggestedName) async {
    final loc = await fs.getSaveLocation(suggestedName: suggestedName);
    if (loc == null || loc.path.isEmpty) return null;
    return File(loc.path);
  }

  @override
  Future<Directory> tempDirectory() => getTemporaryDirectory();

  @override
  Future<bool> saveOnAndroid(File cachedFile, String suggestedName) async {
    try {
      final saved = await _channel.invokeMethod<bool>('saveFile', {
        'sourcePath': cachedFile.path,
        'fileName': suggestedName,
      });
      return saved == true;
    } on PlatformException catch (e) {
      if (e.code == 'batal') return false;
      throw AppException((tr) => tr.filesSaveFailed);
    }
  }

  static String _nameFromPath(String path) {
    final idx = path.lastIndexOf(RegExp(r'[/\\]'));
    return idx < 0 ? path : path.substring(idx + 1);
  }
}

/// Tema `material_ui` yang mengikuti palet warna `lib/theme.dart`, karena
/// aplikasi utama masih memakai `Theme` dari `flutter/material.dart`.
ThemeData _filesTheme(Brightness brightness) {
  final c = brightness == Brightness.dark
      ? const ColorScheme.dark(
          primary: Color(0xFF3DD6B0),
          onPrimary: Color(0xFF00291F),
          primaryContainer: Color(0xFF14453A),
          onPrimaryContainer: Color(0xFFB5F5E3),
          secondary: Color(0xFF8FB8FF),
          onSecondary: Color(0xFF0B1F40),
          error: Color(0xFFFF8A80),
          onError: Color(0xFF3B0906),
          errorContainer: Color(0xFF4A1F20),
          onErrorContainer: Color(0xFFFFD9D6),
          surface: Color(0xFF12151E),
          onSurface: Color(0xFFE8EAF0),
          onSurfaceVariant: Color(0xFFA5ACBD),
          surfaceContainerLowest: Color(0xFF0C0E15),
          surfaceContainerLow: Color(0xFF181C27),
          surfaceContainer: Color(0xFF1D2230),
          surfaceContainerHigh: Color(0xFF242A3A),
          surfaceContainerHighest: Color(0xFF2D3447),
          outline: Color(0xFF6F788D),
          outlineVariant: Color(0xFF2D3447),
        )
      : const ColorScheme.light(
          primary: Color(0xFF08705A),
          onPrimary: Colors.white,
          primaryContainer: Color(0xFFCDEFE5),
          onPrimaryContainer: Color(0xFF04392D),
          secondary: Color(0xFF2B5CB0),
          onSecondary: Colors.white,
          error: Color(0xFFB3261E),
          onError: Colors.white,
          errorContainer: Color(0xFFFBE0DD),
          onErrorContainer: Color(0xFF5C120D),
          surface: Color(0xFFF4F6FA),
          onSurface: Color(0xFF181C27),
          onSurfaceVariant: Color(0xFF555E72),
          surfaceContainerLowest: Color(0xFFE6EAF1),
          surfaceContainerLow: Colors.white,
          surfaceContainer: Colors.white,
          surfaceContainerHigh: Color(0xFFEBEEF5),
          surfaceContainerHighest: Color(0xFFDDE2EC),
          outline: Color(0xFF7A8398),
          outlineVariant: Color(0xFFD5DAE5),
        );
  final round = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    colorScheme: c,
    scaffoldBackgroundColor: c.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      scrolledUnderElevation: 0,
    ),
    dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceContainerHigh,
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(c.primary, 2),
      errorBorder: border(c.error),
      focusedErrorBorder: border(c.error, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: round,
        minimumSize: const Size(44, 44),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: round,
        minimumSize: const Size(44, 44),
        side: BorderSide(color: c.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: round,
        minimumSize: const Size(44, 44),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceContainerHigh,
      shape: round,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surfaceContainer,
      showDragHandle: true,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Panel penjelajah, pengunggah, dan pengunduh file di server lewat SFTP.
class FilesPage extends StatefulWidget {
  const FilesPage({
    super.key,
    required this.title,
    required this.openRemote,
    this.session,
    this.isSessionConnected,
    this.sessionListenable,
    this.registerClose,
    this.onDismiss,
    this.onBindClose,
    this.picker = const SystemFilePickerBridge(),
    this.isDialog = false,
  });

  final String title;
  final Future<RemoteFiles> Function() openRemote;
  final SshSession? session;
  final bool Function()? isSessionConnected;
  final Listenable? sessionListenable;
  final VoidCallback Function(VoidCallback onClose)? registerClose;
  final VoidCallback? onDismiss;
  final void Function(VoidCallback requestClose)? onBindClose;
  final FilePickerBridge picker;
  final bool isDialog;

  /// Membuka File server sebagai dialog besar di desktop atau layar penuh di HP.
  static Future<void> open(
    BuildContext context, {
    required SshSession session,
    required String title,
    required Brightness brightness,
    Future<RemoteFiles> Function()? openRemote,
    FilePickerBridge picker = const SystemFilePickerBridge(),
  }) {
    final narrow = MediaQuery.sizeOf(context).width < narrowWidth;
    final outerNav = Navigator.of(context);
    final opener =
        openRemote ??
        () {
          final client = session.client;
          if (client == null) {
            return Future.error(AppException((tr) => tr.filesConnectionLost));
          }
          return SftpRemoteFiles.open(client);
        };

    var dismissed = false;
    void dismissOuter() {
      if (dismissed) return;
      dismissed = true;
      if (outerNav.canPop()) outerNav.pop();
    }

    Widget buildScoped(Widget Function(void Function(VoidCallback) bind) body) {
      final innerNav = GlobalKey<NavigatorState>();
      VoidCallback? requestClose;
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          final nav = innerNav.currentState;
          if (nav != null && nav.canPop()) {
            nav.pop();
          } else {
            (requestClose ?? dismissOuter)();
          }
        },
        child: Localizations.override(
          context: context,
          delegates: GlobalMaterialLocalizations.delegates,
          child: Theme(
            data: _filesTheme(brightness),
            child: ScaffoldMessenger(
              child: Navigator(
                key: innerNav,
                onGenerateRoute: (_) => PageRouteBuilder<void>(
                  transitionDuration: Duration.zero,
                  pageBuilder: (_, _, _) => body((cb) => requestClose = cb),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (narrow) {
      return outerNav.push<void>(
        PageRouteBuilder<void>(
          fullscreenDialog: true,
          transitionDuration: const Duration(milliseconds: 200),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          pageBuilder: (_, _, _) => buildScoped(
            (bind) => FilesPage(
              title: title,
              session: session,
              openRemote: opener,
              picker: picker,
              onDismiss: dismissOuter,
              onBindClose: bind,
              isDialog: false,
            ),
          ),
          transitionsBuilder: (_, anim, _, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
      );
    }

    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => buildScoped(
        (bind) => Dialog(
          insetPadding: const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860, maxHeight: 600),
            child: FilesPage(
              title: title,
              session: session,
              openRemote: opener,
              picker: picker,
              onDismiss: dismissOuter,
              onBindClose: bind,
              isDialog: true,
            ),
          ),
        ),
      ),
      transitionBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    );
  }

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  final _pathController = TextEditingController();
  final _pathFocus = FocusNode();
  late final TransferQueue _queue = TransferQueue(
    maxConcurrent: 2,
    onFinished: _onTransferFinished,
  );

  RemoteFiles? _files;
  String _currentPath = '/';
  List<RemoteEntry> _entries = const [];
  bool _loading = true;

  /// Pemilih berkas terbuka, atau Android sedang menyalin pilihannya.
  bool _picking = false;
  bool _showHidden = false;
  bool _disconnected = false;
  bool _forceClosing = false;
  bool _confirmingClose = false;
  Object? _error;

  /// Bertambah tiap kali pindah folder agar hasil folder lama diabaikan.
  int _loadToken = 0;

  VoidCallback? _unregisterClose;
  Listenable? _listenable;

  bool get _sessionConnected {
    if (widget.isSessionConnected != null) return widget.isSessionConnected!();
    if (widget.session != null) {
      return widget.session!.status == SessionStatus.connected &&
          !widget.session!.closed;
    }
    return true;
  }

  bool get _canAct =>
      !_disconnected &&
      _sessionConnected &&
      _files != null &&
      !_files!.isClosed;

  List<RemoteEntry> get _visibleEntries => _showHidden
      ? _entries
      : _entries.where((e) => !e.isHidden).toList(growable: false);

  @override
  void initState() {
    super.initState();
    widget.onBindClose?.call(() => unawaited(_requestClose()));
    _listenable = widget.sessionListenable ?? widget.session;
    _listenable?.addListener(_onSessionChanged);
    if (widget.registerClose != null) {
      _unregisterClose = widget.registerClose!(_onSessionClosed);
    } else if (widget.session != null) {
      widget.session!.addCloseListener(_onSessionClosed);
      _unregisterClose = () =>
          widget.session!.removeCloseListener(_onSessionClosed);
    }
    unawaited(_initOpen());
  }

  @override
  void dispose() {
    _listenable?.removeListener(_onSessionChanged);
    _unregisterClose?.call();
    _queue.dispose();
    unawaited(_files?.close().catchError((_) {}));
    _pathController.dispose();
    _pathFocus.dispose();
    super.dispose();
  }

  void _dismissSelf() {
    if (widget.onDismiss != null) {
      widget.onDismiss!();
      return;
    }
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) nav.pop();
  }

  void _onSessionClosed() {
    if (_forceClosing) return;
    _forceClosing = true;
    _queue.cancelAll();
    unawaited(_files?.close().catchError((_) {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _dismissSelf();
    });
  }

  void _onSessionChanged() {
    if (!mounted || _forceClosing) return;
    if (widget.session?.closed == true) {
      _onSessionClosed();
      return;
    }
    if (!_sessionConnected) {
      if (!_disconnected) {
        setState(() => _disconnected = true);
      }
    } else {
      // Sesi sudah tersambung lagi; aktifkan tombol Muat ulang.
      setState(() {});
    }
  }

  void _onTransferFinished(Transfer transfer) {
    if (!mounted || _forceClosing) return;
    if (transfer.state == TransferState.done &&
        transfer.direction == TransferDirection.upload &&
        parentRemotePath(transfer.remotePath) == _currentPath) {
      unawaited(_load(_currentPath, silent: true));
    }
  }

  Future<void> _initOpen() async {
    final token = ++_loadToken;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final files = await widget.openRemote();
      if (!mounted || _forceClosing) {
        unawaited(files.close());
        return;
      }
      if (token != _loadToken) {
        unawaited(files.close());
        return;
      }
      _files = files;
      final home = await files.home();
      if (!mounted || _forceClosing || token != _loadToken) return;
      await _loadWithToken(home, token);
    } catch (e) {
      if (!mounted || _forceClosing || token != _loadToken) return;
      final mapped = mapRemoteFileError(e);
      setState(() {
        _loading = false;
        _error = mapped;
        if (!_sessionConnected) _disconnected = true;
      });
    }
  }

  Future<void> _refresh() async {
    if (!_sessionConnected) return;
    final needsNewClient = _disconnected || _files == null || _files!.isClosed;
    if (needsNewClient) {
      final token = ++_loadToken;
      final old = _files;
      _files = null;
      unawaited(old?.close().catchError((_) {}));
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final fresh = await widget.openRemote();
        if (!mounted || _forceClosing || token != _loadToken) {
          unawaited(fresh.close());
          return;
        }
        _files = fresh;
        _disconnected = false;
        final target = _currentPath.isEmpty || _currentPath == '/'
            ? await fresh.home()
            : _currentPath;
        if (!mounted || _forceClosing || token != _loadToken) return;
        await _loadWithToken(target, token);
      } catch (e) {
        if (!mounted || _forceClosing || token != _loadToken) return;
        setState(() {
          _loading = false;
          _error = mapRemoteFileError(e);
          if (!_sessionConnected) _disconnected = true;
        });
      }
      return;
    }
    await _load(_currentPath);
  }

  Future<void> _load(String path, {bool silent = false}) async {
    final token = ++_loadToken;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    await _loadWithToken(path, token);
  }

  Future<void> _loadWithToken(String path, int token) async {
    final files = _files;
    if (files == null) return;
    try {
      final resolved = await files.resolve(path);
      if (!mounted || _forceClosing || token != _loadToken) return;
      final list = await files.list(resolved);
      if (!mounted || _forceClosing || token != _loadToken) return;
      setState(() {
        _currentPath = resolved;
        _pathController.text = resolved;
        _entries = list;
        _loading = false;
        _error = null;
        _disconnected = false;
      });
    } catch (e) {
      if (!mounted || _forceClosing || token != _loadToken) return;
      final mapped = mapRemoteFileError(e);
      if (!_sessionConnected || files.isClosed) {
        setState(() {
          _loading = false;
          _disconnected = true;
        });
      } else {
        setState(() {
          _loading = false;
          if (_entries.isEmpty) {
            _error = mapped;
          }
        });
        if (_entries.isNotEmpty) {
          _showSnack(explain(mapped, context.tr));
        }
      }
    }
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _requestClose() async {
    if (_forceClosing || _confirmingClose) return;
    if (!_queue.hasActive) {
      _dismissSelf();
      return;
    }
    _confirmingClose = true;
    try {
      final tr = context.tr;
      final c = Theme.of(context).colorScheme;
      final ok =
          await showDialog<bool>(
            context: context,
            useRootNavigator: false,
            builder: (ctx) => AlertDialog(
              icon: Icon(Icons.warning_amber_rounded, color: c.error),
              title: Text(tr.filesCloseBusyTitle),
              content: Text(tr.filesCloseBusyBody(_queue.activeCount)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr.cancel),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.error,
                    foregroundColor: c.onError,
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr.filesCloseAndCancel),
                ),
              ],
            ),
          ) ==
          true;
      if (ok && mounted) {
        _forceClosing = true;
        _queue.cancelAll();
        _dismissSelf();
      }
    } finally {
      _confirmingClose = false;
    }
  }

  Future<void> _goToTypedPath() async {
    if (!_canAct) return;
    final raw = _pathController.text.trim();
    if (raw.isEmpty) return;
    _pathFocus.unfocus();
    await _load(raw);
  }

  Future<void> _goUp() async {
    if (!_canAct || _currentPath == '/') return;
    await _load(parentRemotePath(_currentPath));
  }

  Future<void> _createFolder() async {
    if (!_canAct) return;
    final tr = context.tr;
    final name = await _askName(
      title: tr.filesNewFolder,
      label: tr.filesFolderName,
      confirm: tr.create,
    );
    if (name == null || !mounted || !_canAct) return;
    try {
      await _files!.createDirectory(joinRemotePath(_currentPath, name));
      if (!mounted) return;
      await _load(_currentPath);
    } catch (e) {
      if (mounted) _showSnack(explain(mapRemoteFileError(e), context.tr));
    }
  }

  Future<void> _rename(RemoteEntry entry) async {
    if (!_canAct) return;
    final tr = context.tr;
    final name = await _askName(
      title: tr.filesRename,
      label: tr.filesNewName,
      initial: entry.name,
      confirm: tr.save,
    );
    if (name == null || name == entry.name || !mounted || !_canAct) return;
    try {
      await _files!.rename(entry.path, joinRemotePath(_currentPath, name));
      if (!mounted) return;
      await _load(_currentPath);
    } catch (e) {
      if (mounted) _showSnack(explain(mapRemoteFileError(e), context.tr));
    }
  }

  Future<void> _copyPath(RemoteEntry entry) async {
    await Clipboard.setData(ClipboardData(text: entry.path));
    if (mounted) _showSnack(context.tr.filesPathCopied);
  }

  Future<void> _delete(RemoteEntry entry) async {
    if (!_canAct) return;
    final tr = context.tr;
    final shown = displayRemoteName(entry.name);
    String body;

    if (entry.isLink) {
      // Tautan simbolis dihapus tautannya saja; jangan pernah menelusuri isinya.
      body = tr.filesDeleteLinkBody;
    } else if (!entry.isDirectory) {
      body = tr.filesDeleteFileBody;
    } else {
      final count = await _countFolderDialog(entry);
      if (count == null || !mounted) return;
      body = count == 0
          ? tr.filesDeleteEmptyFolderBody
          : tr.filesDeleteFolderBody(count);
    }

    if (!mounted) return;
    final c = Theme.of(context).colorScheme;
    final ok =
        await showDialog<bool>(
          context: context,
          useRootNavigator: false,
          builder: (ctx) => AlertDialog(
            icon: Icon(Icons.warning_amber_rounded, color: c.error),
            title: Text(tr.filesDeleteTitle(shown)),
            content: Text(body),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.error,
                  foregroundColor: c.onError,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr.delete),
              ),
            ],
          ),
        ) ==
        true;
    if (!ok || !mounted || !_canAct) return;
    try {
      await _files!.delete(entry);
      if (!mounted) return;
      await _load(_currentPath);
    } catch (e) {
      if (mounted) _showSnack(explain(mapRemoteFileError(e), context.tr));
    }
  }

  Future<int?> _countFolderDialog(RemoteEntry entry) async {
    var cancelled = false;
    final countFuture = _files!.countContents(entry.path);
    int? result;
    Object? err;

    // Bila penghitungan cepat, dialog langsung tertutup setelah selesai.
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (ctx) {
        countFuture.then(
          (n) {
            result = n;
            if (!cancelled && ctx.mounted) Navigator.pop(ctx);
          },
          onError: (Object e) {
            err = e;
            if (!cancelled && ctx.mounted) Navigator.pop(ctx);
          },
        );
        return AlertDialog(
          content: Row(
            spacing: 16,
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              Expanded(child: Text(context.tr.filesCounting)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                Navigator.pop(ctx);
              },
              child: Text(context.tr.cancel),
            ),
          ],
        );
      },
    );

    if (cancelled) return null;
    if (err != null) {
      if (mounted) _showSnack(explain(mapRemoteFileError(err!), context.tr));
      return null;
    }
    return result;
  }

  Future<ConflictChoice?> _askConflict(String name) {
    final tr = context.tr;
    return showDialog<ConflictChoice>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr.filesConflictTitle),
        content: Text(tr.filesConflictBody(displayRemoteName(name))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, ConflictChoice.skip),
            child: Text(tr.filesSkip),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, ConflictChoice.keepBoth),
            child: Text(tr.filesKeepBoth),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ConflictChoice.replace),
            child: Text(tr.filesReplace),
          ),
        ],
      ),
    );
  }

  Future<void> _upload() async {
    if (!_canAct || _picking) return;
    setState(() => _picking = true);
    final List<PickedUploadFile> picked;
    try {
      picked = await widget.picker.pickUploadFiles();
    } catch (e) {
      if (mounted) _showSnack(explain(mapRemoteFileError(e), context.tr));
      return;
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    final unused = picked.toSet();
    try {
      await _enqueueUploads(picked, unused);
    } finally {
      for (final item in unused) {
        item.discard();
      }
    }
  }

  /// Berkas yang masuk antrean dikeluarkan dari [unused], lalu salinannya
  /// dibersihkan saat transfernya berakhir dengan cara apa pun.
  Future<void> _enqueueUploads(
    List<PickedUploadFile> picked,
    Set<PickedUploadFile> unused,
  ) async {
    if (picked.isEmpty || !mounted || !_canAct) return;

    final targetDir = _currentPath;
    final files = _files!;
    Iterable<Transfer> uploadsTo(String path) => _queue.items.where(
      (t) =>
          t.isActive &&
          t.direction == TransferDirection.upload &&
          t.remotePath == path,
    );
    for (final item in picked) {
      if (!mounted || !_canAct) break;
      final String? remotePath;
      try {
        remotePath = await resolveUploadTarget(
          files,
          targetDir,
          item.name,
          _askConflict,
          taken: (path) => uploadsTo(path).isNotEmpty,
        );
      } catch (e) {
        if (mounted) _showSnack(explain(mapRemoteFileError(e), context.tr));
        continue;
      }
      if (remotePath == null || !mounted || !_canAct) continue;
      // Pengguna memilih Ganti, jadi unggahan lama ke nama ini tidak perlu.
      for (final t in uploadsTo(remotePath).toList()) {
        t.cancel();
      }

      var total = 0;
      try {
        total = item.file.lengthSync();
      } catch (_) {}
      final name = remoteBaseName(remotePath);
      unused.remove(item);
      final transfer = _queue.enqueue(
        name: name,
        direction: TransferDirection.upload,
        remotePath: remotePath,
        localPath: item.file.path,
        totalBytes: total,
        runner: (onProgress, cancel) => files
            .upload(
              item.file,
              remotePath!,
              onProgress: onProgress,
              cancel: cancel,
            )
            .whenComplete(item.discard),
      );
      // Dibatalkan selagi antre: runner di atas tidak pernah jalan.
      transfer.addListener(() {
        if (transfer.state == TransferState.cancelled) item.discard();
      });
    }
  }

  Future<void> _download(RemoteEntry entry) async {
    if (!_canAct || entry.canOpen || entry.brokenLink) return;
    final files = _files!;
    final safeName = sanitizeLocalFilename(entry.name);

    if (widget.picker.usesAndroidSaver) {
      final cacheDir = await widget.picker.tempDirectory();
      if (!mounted || !_canAct) return;
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final cacheFile = File(
        '${cacheDir.path}${Platform.pathSeparator}.dl-$stamp-$safeName',
      );
      _queue.enqueue(
        name: safeName,
        direction: TransferDirection.download,
        remotePath: entry.path,
        localPath: cacheFile.path,
        totalBytes: entry.size ?? 0,
        runner: (onProgress, cancel) async {
          try {
            await files.download(
              entry.path,
              cacheFile,
              expectedSize: entry.size,
              onProgress: onProgress,
              cancel: cancel,
            );
            if (cancel.isCancelled) throw const TransferCancelled();
            final saved = await widget.picker.saveOnAndroid(
              cacheFile,
              safeName,
            );
            if (!saved) throw const TransferCancelled();
          } finally {
            try {
              if (cacheFile.existsSync()) cacheFile.deleteSync();
            } catch (_) {}
          }
        },
      );
      return;
    }

    final picked = await widget.picker.pickSaveFile(safeName);
    if (picked == null || !mounted || !_canAct) return;
    // Pastikan nama file lokal tetap aman meski server mengirim nama aneh.
    final sanitizedTarget = safeLocalFileIn(
      picked.parent,
      _nameFromPath(picked.path),
    );
    final resolvedTarget = await resolveDownloadTarget(
      sanitizedTarget,
      _askConflict,
    );
    if (resolvedTarget == null || !mounted || !_canAct) return;

    _queue.enqueue(
      name: _nameFromPath(resolvedTarget.path),
      direction: TransferDirection.download,
      remotePath: entry.path,
      localPath: resolvedTarget.path,
      totalBytes: entry.size ?? 0,
      runner: (onProgress, cancel) => files.download(
        entry.path,
        resolvedTarget,
        expectedSize: entry.size,
        onProgress: onProgress,
        cancel: cancel,
      ),
    );
  }

  static String _nameFromPath(String path) {
    final idx = path.lastIndexOf(RegExp(r'[/\\]'));
    return idx < 0 ? path : path.substring(idx + 1);
  }

  Future<String?> _askName({
    required String title,
    required String label,
    required String confirm,
    String initial = '',
  }) => showDialog<String>(
    context: context,
    useRootNavigator: false,
    builder: (_) => _NameDialog(
      title: title,
      label: label,
      confirm: confirm,
      initial: initial,
    ),
  );

  void _showEntryContextMenu(RemoteEntry entry, Offset position) {
    final tr = context.tr;
    showFastContextMenu(
      context: context,
      position: position,
      items: [
        if (!entry.canOpen && !entry.brokenLink)
          ContextMenuItem(
            label: tr.filesDownload,
            icon: Icons.download_outlined,
            enabled: _canAct,
            onTap: () => unawaited(_download(entry)),
          ),
        ContextMenuItem(
          label: tr.filesRename,
          icon: Icons.edit_outlined,
          enabled: _canAct,
          onTap: () => unawaited(_rename(entry)),
        ),
        ContextMenuItem(
          label: tr.filesCopyPath,
          icon: Icons.copy,
          onTap: () => unawaited(_copyPath(entry)),
        ),
        const ContextMenuDivider(),
        ContextMenuItem(
          label: tr.delete,
          icon: Icons.delete_outline,
          enabled: _canAct,
          danger: true,
          onTap: () => unawaited(_delete(entry)),
        ),
      ],
    );
  }

  Future<void> _showEntrySheet(RemoteEntry entry) async {
    final tr = context.tr;
    final c = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                displayRemoteName(entry.name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
              subtitle: Text(
                entry.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Divider(),
            if (!entry.canOpen && !entry.brokenLink)
              ListTile(
                enabled: _canAct,
                leading: const Icon(Icons.download_outlined),
                title: Text(tr.filesDownload),
                onTap: () {
                  Navigator.pop(ctx);
                  unawaited(_download(entry));
                },
              ),
            ListTile(
              enabled: _canAct,
              leading: const Icon(Icons.edit_outlined),
              title: Text(tr.filesRename),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_rename(entry));
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: Text(tr.filesCopyPath),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_copyPath(entry));
              },
            ),
            ListTile(
              enabled: _canAct,
              leading: Icon(Icons.delete_outline, color: c.error),
              title: Text(tr.delete, style: TextStyle(color: c.error)),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_delete(entry));
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(BuildContext context, bool compact) {
    final tr = context.tr;
    final c = Theme.of(context).colorScheme;
    final canRefresh = _sessionConnected;

    final actions = [
      IconButton(
        tooltip: tr.filesUp,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(Icons.arrow_upward),
        onPressed: _canAct && _currentPath != '/' ? _goUp : null,
      ),
      IconButton(
        tooltip: tr.filesRefresh,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(Icons.refresh),
        onPressed: canRefresh ? _refresh : null,
      ),
      IconButton(
        tooltip: _showHidden ? tr.filesHideHidden : tr.filesShowHidden,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        isSelected: _showHidden,
        icon: Icon(
          _showHidden
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          color: _showHidden ? c.primary : null,
        ),
        onPressed: () => setState(() => _showHidden = !_showHidden),
      ),
      IconButton(
        tooltip: tr.filesNewFolder,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(Icons.create_new_folder_outlined),
        onPressed: _canAct ? _createFolder : null,
      ),
      if (compact)
        IconButton(
          tooltip: tr.filesUpload,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(Icons.upload_outlined, color: _canAct ? c.primary : null),
          onPressed: _canAct && !_picking ? _upload : null,
        )
      else
        FilledButton.icon(
          onPressed: _canAct && !_picking ? _upload : null,
          icon: const Icon(Icons.upload_outlined, size: 18),
          label: Text(tr.filesUpload),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        spacing: 4,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 4, children: actions),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumbs(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final crumbs = remoteBreadcrumbs(_currentPath);
    return SizedBox(
      height: 44,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        scrollDirection: Axis.horizontal,
        itemCount: crumbs.length,
        separatorBuilder: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Icon(
              Icons.chevron_right,
              size: 16,
              color: c.onSurfaceVariant,
            ),
          ),
        ),
        itemBuilder: (context, index) {
          final crumb = crumbs[index];
          final isCurrent = index == crumbs.length - 1;
          return Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _canAct && !isCurrent ? () => _load(crumb.path) : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Center(
                    child: Text(
                      displayRemoteName(crumb.label),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: isCurrent
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: isCurrent ? c.onSurface : c.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPathInput(BuildContext context) {
    final tr = context.tr;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: TextField(
              controller: _pathController,
              focusNode: _pathFocus,
              enabled: _canAct,
              textInputAction: TextInputAction.go,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontFamilyFallback: monoFallback,
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                hintText: tr.filesPathHint,
              ),
              onSubmitted: (_) => unawaited(_goToTypedPath()),
            ),
          ),
          IconButton(
            tooltip: tr.filesGo,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.arrow_forward),
            onPressed: _canAct ? _goToTypedPath : null,
          ),
        ],
      ),
    );
  }

  Widget _buildDisconnectedBanner(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final tr = context.tr;
    return Material(
      color: c.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          spacing: 10,
          children: [
            Icon(Icons.wifi_off, size: 20, color: c.onErrorContainer),
            Expanded(
              child: Text(
                tr.filesDisconnected,
                style: TextStyle(color: c.onErrorContainer),
              ),
            ),
            TextButton(
              onPressed: _sessionConnected ? _refresh : null,
              child: Text(tr.filesRefresh),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, bool compact) {
    final tr = context.tr;
    final c = Theme.of(context).colorScheme;

    if (_loading && _entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              const CircularProgressIndicator(),
              Text(tr.filesLoading, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    if (_error != null && _entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Icon(Icons.error_outline, size: 36, color: c.error),
              Text(
                explain(_error!, tr),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.onSurface),
              ),
              FilledButton.icon(
                onPressed: _sessionConnected ? _refresh : null,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(tr.filesRefresh),
              ),
            ],
          ),
        ),
      );
    }

    final visible = _visibleEntries;
    if (visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Icon(
                Icons.folder_open_outlined,
                size: 40,
                color: c.onSurfaceVariant,
              ),
              Text(
                tr.filesEmptyFolder,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        ListView.builder(
          itemCount: visible.length,
          itemBuilder: (context, index) =>
              _buildEntryRow(context, visible[index], compact),
        ),
        if (_loading || _picking)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
  }

  Widget _buildEntryRow(BuildContext context, RemoteEntry entry, bool compact) {
    final tr = context.tr;
    final c = Theme.of(context).colorScheme;
    final shownName = displayRemoteName(entry.name);

    final IconData icon;
    final Color iconColor;
    if (entry.brokenLink) {
      icon = Icons.link_off;
      iconColor = c.error;
    } else if (entry.canOpen) {
      icon = entry.isLink ? Icons.folder_outlined : Icons.folder;
      iconColor = c.primary;
    } else if (entry.isLink) {
      icon = Icons.link;
      iconColor = c.secondary;
    } else {
      icon = Icons.insert_drive_file_outlined;
      iconColor = c.onSurfaceVariant;
    }

    final sizeText = (!entry.canOpen && entry.size != null)
        ? formatBytes(entry.size!)
        : '';
    final modText = formatModified(entry.modified);
    final metaParts = <String>[
      if (entry.brokenLink)
        tr.filesBrokenLink
      else if (entry.isLink)
        tr.filesLink,
      if (sizeText.isNotEmpty) sizeText,
      if (modText.isNotEmpty) modText,
    ];
    final metaText = metaParts.join(' · ');

    void onTapRow() {
      if (entry.canOpen) {
        if (_canAct) unawaited(_load(entry.path));
      } else if (compact) {
        unawaited(_showEntrySheet(entry));
      }
    }

    Widget trailing;
    if (compact) {
      trailing = IconButton(
        tooltip: tr.filesMoreActions(shownName),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(Icons.more_vert),
        onPressed: () => unawaited(_showEntrySheet(entry)),
      );
    } else {
      trailing = PopupMenuButton<String>(
        tooltip: tr.filesMoreActions(shownName),
        icon: const Icon(Icons.more_vert),
        onSelected: (value) {
          switch (value) {
            case 'download':
              unawaited(_download(entry));
            case 'rename':
              unawaited(_rename(entry));
            case 'copy':
              unawaited(_copyPath(entry));
            case 'delete':
              unawaited(_delete(entry));
          }
        },
        itemBuilder: (_) => [
          if (!entry.canOpen && !entry.brokenLink)
            PopupMenuItem(
              value: 'download',
              enabled: _canAct,
              child: Text(tr.filesDownload),
            ),
          PopupMenuItem(
            value: 'rename',
            enabled: _canAct,
            child: Text(tr.filesRename),
          ),
          PopupMenuItem(value: 'copy', child: Text(tr.filesCopyPath)),
          PopupMenuItem(
            value: 'delete',
            enabled: _canAct,
            child: Text(tr.delete, style: TextStyle(color: c.error)),
          ),
        ],
      );
    }

    return GestureDetector(
      onSecondaryTapDown: compact
          ? null
          : (d) => _showEntryContextMenu(entry, d.globalPosition),
      child: InkWell(
        onTap: onTapRow,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            spacing: 12,
            children: [
              Icon(icon, color: iconColor, size: 22),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      shownName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: entry.brokenLink ? c.error : c.onSurface,
                        fontWeight: entry.canOpen
                            ? FontWeight.w500
                            : FontWeight.normal,
                      ),
                    ),
                    if (metaText.isNotEmpty)
                      Text(
                        metaText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: entry.brokenLink
                              ? c.error
                              : c.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTransferTray(BuildContext context) {
    return ListenableBuilder(
      listenable: _queue,
      builder: (context, _) {
        final items = _queue.items;
        if (items.isEmpty) return const SizedBox.shrink();
        final tr = context.tr;
        final c = Theme.of(context).colorScheme;
        final hasFinished = items.any((t) => !t.isActive);

        return Container(
          decoration: BoxDecoration(
            color: c.surfaceContainerLow,
            border: Border(top: BorderSide(color: c.outlineVariant)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr.filesTransfers,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    if (hasFinished)
                      TextButton(
                        onPressed: _queue.clearFinished,
                        child: Text(tr.filesClearDone),
                      ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 150),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final t = items[index];
                    final speed = formatSpeed(t.bytesPerSecond);
                    final status = switch (t.state) {
                      TransferState.queued => tr.filesQueued,
                      TransferState.running =>
                        speed.isEmpty
                            ? '${t.percent}%'
                            : '${t.percent}% · $speed',
                      TransferState.done => tr.filesTransferDone,
                      TransferState.cancelled => tr.filesTransferCancelled,
                      TransferState.failed => t.error?.call(tr) ?? '',
                    };
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        spacing: 10,
                        children: [
                          Icon(
                            t.direction == TransferDirection.upload
                                ? Icons.upload
                                : Icons.download,
                            size: 18,
                            color: t.state == TransferState.failed
                                ? c.error
                                : c.primary,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              spacing: 2,
                              children: [
                                Row(
                                  spacing: 8,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        displayRemoteName(t.name),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ),
                                    Flexible(
                                      child: Text(
                                        status,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color:
                                                  t.state ==
                                                      TransferState.failed
                                                  ? c.error
                                                  : c.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (t.isActive)
                                  LinearProgressIndicator(
                                    value: t.state == TransferState.queued
                                        ? 0
                                        : t.progress,
                                    minHeight: 3,
                                  ),
                              ],
                            ),
                          ),
                          if (t.isActive)
                            IconButton(
                              tooltip: tr.filesCancelTransfer,
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: t.cancel,
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final compact = MediaQuery.sizeOf(context).width < narrowWidth;

    final body = Column(
      children: [
        if (_disconnected) _buildDisconnectedBanner(context),
        _buildToolbar(context, compact),
        _buildBreadcrumbs(context),
        _buildPathInput(context),
        const Divider(),
        Expanded(child: _buildBody(context, compact)),
        _buildTransferTray(context),
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_requestClose());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: widget.isDialog
              ? null
              : IconButton(
                  tooltip: tr.close,
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _requestClose,
                ),
          automaticallyImplyLeading: false,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(tr.filesTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            if (widget.isDialog)
              IconButton(
                tooltip: tr.close,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: const Icon(Icons.close),
                onPressed: _requestClose,
              ),
          ],
        ),
        body: SafeArea(top: false, child: body),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.confirm,
    this.initial = '',
  });

  final String title;
  final String label;
  final String confirm;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (!isValidRemoteName(value)) {
      setState(() => _errorText = context.tr.filesInvalidName);
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: _errorText,
      ),
      onChanged: (_) {
        if (_errorText != null) setState(() => _errorText = null);
      },
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr.cancel),
      ),
      FilledButton(onPressed: _submit, child: Text(widget.confirm)),
    ],
  );
}
