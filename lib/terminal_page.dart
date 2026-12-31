import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// Pemetaan tombol xterm tidak diekspor.
// ignore: implementation_imports
import 'package:xterm/src/ui/input_map.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xterm/xterm.dart';

import 'context_menu.dart';
import 'links.dart';
import 'prefs.dart';
// SLOT-04 import
import 'terminal_search.dart';
import 'ssh_link.dart';
// SLOT-06 import
import 'forwards.dart';
import 'strings.dart';
// SLOT-02 import
import 'startup.dart';
import 'terminal_input.dart';
// SLOT-01 import
import 'reconnect.dart';
import 'theme.dart';
import 'vault.dart';

/// HP dan tablet: butuh baris tombol tambahan dan gerakan sentuh.
bool get isTouch =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Komputer yang bisa membuka terminal lokal.
bool get hasLocalShell => !isTouch;

enum SessionStatus { connecting, connected, waiting, ended, failed }

bool get isMac => defaultTargetPlatform == TargetPlatform.macOS;

/// Awalan pintasan aplikasi. Di Mac, Cmd tidak dipakai shell sehingga tidak
/// perlu Shift.
String get appKeys => isMac ? 'Cmd+' : 'Ctrl+Shift+';

/// Cmd+H menyembunyikan aplikasi di Mac, jadi daftar host tetap memakai Shift.
String get hostKeys => isMac ? 'Cmd+Shift+H' : 'Ctrl+Shift+H';

/// Klik biasa tetap untuk fokus dan memilih teks, seperti terminal lain.
String get linkKeys => isMac ? 'Cmd' : 'Ctrl';

String get splitRightKeys => isMac ? 'Cmd+D' : 'Ctrl+Shift+D';
String get splitDownKeys => isMac ? 'Cmd+Shift+D' : 'Ctrl+Shift+E';
String get movePaneKeys => '${isMac ? 'Cmd+Option' : 'Ctrl+Shift'}+←↑↓→';

/// Keadaan tombol Ctrl dan Alt di layar sentuh.
enum Sticky { off, once, locked }

typedef ConfirmHostKey = Future<bool> Function(
  Host host,
  String type,
  String fingerprint,
);

/// Meminta jawaban rahasia ke pengguna, null bila dibatalkan. [prompt] adalah
/// pertanyaan dari server, atau null untuk password biasa.
typedef AskSecret = Future<String?> Function(
  Host host,
  String? prompt, {
  bool echo,
});

/// Satu tab terminal. Tetap hidup selama tab belum ditutup.
abstract class Session extends ChangeNotifier {
  final terminal = Terminal(maxLines: 10000);
  final controller = TerminalController();
  final focus = FocusNode();
  final view = GlobalKey<TerminalViewState>();
  final key = GlobalKey();
  final scroll = ScrollController();
  late final input = TerminalInput(
    focus: focus,
    live: isTouch,
    onText: (text) {
      terminal.textInput(text);
      toBottom();
    },
    onBackspace: () => press(TerminalKey.backspace),
    onEnter: () => press(TerminalKey.enter),
  );

  SessionStatus status = SessionStatus.connecting;

  /// Penjelasan saat gagal, dan detail teknisnya.
  Message? message, detail;

  Sticky ctrl = Sticky.off, alt = Sticky.off;

  // SLOT-04 keadaan pencarian
  TerminalSearch? _search;
  TerminalSearch get search => _search ??= TerminalSearch(
    terminal: terminal,
    controller: controller,
    scroll: scroll,
    view: view,
    terminalFocus: focus,
  );
  bool get hasSearchFocus => _search?.focus.hasFocus ?? false;

  bool _closed = false;
  bool get closed => _closed;
  final _closeListeners = <VoidCallback>[];

  void addCloseListener(VoidCallback cb) {
    if (_closed) {
      cb();
    } else {
      _closeListeners.add(cb);
    }
  }

  void removeCloseListener(VoidCallback cb) => _closeListeners.remove(cb);

  /// Apakah program atau koneksi di sesi ini masih aktif berjalan.
  bool get isBusy => false;

  /// Tab dengan id yang sama diberi nomor urut.
  String get id;
  String label(Strings tr);

  /// Keterangan di bawah nama, misalnya alamat server.
  String get subtitle;
  String statusText(Strings tr);

  /// Tulisan tombol untuk memulai lagi sesi yang sudah selesai.
  String restartText(Strings tr);

  void reconnect();

  /// Menghentikan koneksi atau proses di balik terminal.
  @protected
  void release();

  @protected
  void setStatus(SessionStatus s, [Message? text, Message? more]) {
    status = s;
    message = text;
    detail = more;
    if (!_closed) notifyListeners();
  }

  /// Menyiapkan terminal untuk sesi baru dan mengalirkan ketikan ke [send].
  @protected
  void attach(
    void Function(List<int> data) send,
    void Function(int w, int h, int pw, int ph) resize, {
    bool keep = false,
  }) {
    // Kembali ke layar utama dan reset mode bila sesi lama putus saat vim/htop.
    terminal.write(
      '\x1b[?1049l\x1b[?1047l\x1b[?1l\x1b[?66l'
      '\x1b[?9l\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1004l'
      '\x1b[?1005l\x1b[?1006l\x1b[?1015l'
      '\x1b[?2004l\x1b[?25h\x1b[r\x1b[0m',
    );
    if (!keep) {
      terminal.buffer.clear();
      terminal.buffer.setCursor(0, 0);
    }
    terminal.onOutput = (data) => send(utf8.encode(_modify(data)));
    terminal.onResize = resize;
    resize(terminal.viewWidth, terminal.viewHeight, 0, 0);
  }

  @protected
  void detach() {
    terminal.onOutput = null;
    terminal.onResize = null;
    ctrl = alt = Sticky.off;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final cb in List<VoidCallback>.of(_closeListeners)) {
      cb();
    }
    _closeListeners.clear();
    detach();
    release();
    // Terminal masih terpasang sampai frame berikutnya.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _search?.dispose();
      input.dispose();
      focus.dispose();
      scroll.dispose();
      controller.dispose();
      dispose();
    });
  }

  void toggleCtrl({bool lock = false}) {
    ctrl = _next(ctrl, lock);
    notifyListeners();
  }

  void toggleAlt({bool lock = false}) {
    alt = _next(alt, lock);
    notifyListeners();
  }

  static Sticky _next(Sticky s, bool lock) => lock
      ? Sticky.locked
      : s == Sticky.off
      ? Sticky.once
      : Sticky.off;

  void _release() {
    if (ctrl != Sticky.once && alt != Sticky.once) return;
    if (ctrl == Sticky.once) ctrl = Sticky.off;
    if (alt == Sticky.once) alt = Sticky.off;
    notifyListeners();
  }

  /// Menerapkan Ctrl dan Alt dari layar pada huruf yang diketik di keyboard HP.
  String _modify(String data) {
    if (ctrl == Sticky.off && alt == Sticky.off || data.length != 1) {
      return data;
    }
    final result = applyModifiers(
      data,
      ctrl: ctrl != Sticky.off,
      alt: alt != Sticky.off,
    );
    _release();
    return result;
  }

  static String applyModifiers(
    String char, {
    required bool ctrl,
    required bool alt,
  }) {
    var out = char;
    if (ctrl) {
      final c = char.toUpperCase().codeUnitAt(0);
      if (c >= 0x40 && c <= 0x5f) out = String.fromCharCode(c & 0x1f);
      if (c == 0x20) out = '\x00';
      if (c == 0x3f) out = '\x7f';
    }
    return alt ? '\x1b$out' : out;
  }

  /// Tombol khusus dari baris tombol.
  void press(TerminalKey key) {
    final c = ctrl != Sticky.off, a = alt != Sticky.off;
    _release();
    terminal.keyInput(key, ctrl: c, alt: a);
    toBottom();
  }

  /// Tombol dari keyboard fisik. Dikirim setelah huruf sebelumnya sampai.
  bool sendKey(
    TerminalKey key, {
    required bool ctrl,
    required bool alt,
    required bool shift,
  }) {
    final send = terminal.onOutput;
    var data = '';
    terminal.onOutput = (text) => data += text;
    final known = terminal.keyInput(key, ctrl: ctrl, alt: alt, shift: shift);
    terminal.onOutput = send;
    if (known && send != null) {
      input.afterText(() => terminal.onOutput?.call(data));
    }
    return known;
  }

  void toBottom() {
    if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
  }

  void type(String text) => terminal.textInput(text);

  Future<void> copy() async {
    final selection = controller.selection;
    if (selection == null) return;
    await Clipboard.setData(
      ClipboardData(text: terminal.buffer.getText(selection)),
    );
  }

  Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && !_closed) terminal.paste(data!.text!);
  }

  void selectAll() {
    final b = terminal.buffer;
    controller.setSelection(
      b.createAnchor(0, 0),
      b.createAnchor(terminal.viewWidth, b.height - 1),
    );
  }
}

/// Tab yang tersambung ke server lewat SSH.
class SshSession extends Session {
  SshSession(this.host, this.vault, this.confirmHostKey, this.askSecret) {
    unawaited(_connect());
  }

  Host host;
  final Vault vault;
  final ConfirmHostKey confirmHostKey;
  final AskSecret askSecret;

  /// Password yang diketik saat diminta, supaya sambung ulang tidak bertanya
  /// lagi. Hanya di memori, dipisah per host supaya tidak pernah tertukar.
  final _typedPasswords = <String, String>{};
  String get typedPassword => _typedPasswords[host.id] ?? '';
  set typedPassword(String value) {
    if (value.isEmpty) {
      _typedPasswords.remove(host.id);
    } else {
      _typedPasswords[host.id] = value;
    }
  }

  SshLink? _link;
  SSHClient? _client;

  /// Koneksi yang sedang hidup, untuk fitur yang menumpang di sesi ini. Null
  /// bila tidak tersambung.
  SSHClient? get client => status == SessionStatus.connected ? _client : null;

  // SLOT-01 keadaan sambung ulang
  ReconnectPolicy _policy = ReconnectPolicy();
  Duration _pingInterval = const Duration(seconds: 15);
  Duration _pingTimeout = const Duration(seconds: 20);
  Duration _resumePingTimeout = const Duration(seconds: 5);
  bool Function() _autoReconnect = () => false;
  Strings Function() _strings = () => Language.en.strings;
  DateTime Function() _now = DateTime.now;
  VoidCallback? _onStateChange;

  bool _everConnected = false;
  DateTime? _disconnectedAt;
  DateTime? _retryAt;
  int _retryAttempt = 0;
  Timer? _retryTimer;
  ConnectionMonitor? _monitor;

  DateTime? get retryAt => _retryAt;
  int get retryAttempt => _retryAttempt;
  DateTime get currentTime => _now();

  @visibleForTesting
  bool get hasActiveTimer => _retryTimer != null || (_monitor?.active ?? false);

  void configureReconnect({
    bool Function()? enabled,
    ReconnectPolicy? policy,
    Duration? pingInterval,
    Duration? pingTimeout,
    Duration? resumePingTimeout,
    Strings Function()? strings,
    DateTime Function()? now,
    VoidCallback? onStateChange,
  }) {
    if (enabled != null) _autoReconnect = enabled;
    if (policy != null) _policy = policy;
    if (pingInterval != null) _pingInterval = pingInterval;
    if (pingTimeout != null) _pingTimeout = pingTimeout;
    if (resumePingTimeout != null) _resumePingTimeout = resumePingTimeout;
    if (strings != null) _strings = strings;
    if (now != null) _now = now;
    if (onStateChange != null) _onStateChange = onStateChange;
  }

  /// Menghentikan sambung ulang otomatis dan menampilkan bilah koneksi putus.
  void stopReconnect() {
    if (_closed || status != SessionStatus.waiting) return;
    _attempt++;
    _clearReconnect();
    _stop(_link);
    setStatus(SessionStatus.ended, (tr) => tr.connectionLost);
  }

  /// Dipanggil saat aplikasi kembali ke depan.
  void onAppResumed() {
    if (_closed) return;
    if (status == SessionStatus.waiting && _retryAt != null) {
      reconnect();
    } else if (status == SessionStatus.connected) {
      _monitor?.pingNow(limit: _resumePingTimeout);
    }
  }

  void _cancelRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAt = null;
  }

  void _clearReconnect() {
    _cancelRetryTimer();
    _disconnectedAt = null;
    _retryAttempt = 0;
  }

  void _stopMonitor() {
    _monitor?.stop();
    _monitor = null;
  }

  void _scheduleReconnect() {
    if (_closed) return;
    final start = _disconnectedAt ??= _now();
    final delay = _policy.next(
      attempt: _retryAttempt,
      elapsed: _now().difference(start),
    );
    if (delay == null) {
      _clearReconnect();
      setStatus(SessionStatus.ended, (tr) => tr.connectionLost);
      return;
    }
    _cancelRetryTimer();
    _retryAt = _now().add(delay);
    _retryTimer = Timer(delay, _runScheduledReconnect);
    setStatus(SessionStatus.waiting, (tr) => tr.connectionLost);
  }

  void _runScheduledReconnect() {
    _retryTimer = null;
    if (_closed || status != SessionStatus.waiting) return;
    if (!_autoReconnect()) {
      _clearReconnect();
      setStatus(SessionStatus.ended, (tr) => tr.connectionLost);
      return;
    }
    _retryAt = null;
    _retryAttempt++;
    host = vault.hosts.where((h) => h.id == host.id).firstOrNull ?? host;
    notifyListeners();
    unawaited(_connect(auto: true, keep: true));
  }

  @override
  void setStatus(SessionStatus s, [Message? text, Message? more]) {
    super.setStatus(s, text, more);
    _onStateChange?.call();
  }

  /// Bertambah tiap kali menyambung, supaya hasil koneksi lama diabaikan.
  int _attempt = 0;

  bool get saved => vault.hosts.any((h) => h.id == host.id);

  @override
  String get id => host.id;

  @override
  bool get isBusy =>
      status == SessionStatus.connected || status == SessionStatus.waiting;

  @override
  String label(Strings tr) => host.label;

  @override
  String get subtitle => '${host.username}@${host.address}:${host.port}';

  @override
  String statusText(Strings tr) => switch (status) {
    SessionStatus.connecting => tr.connecting,
    SessionStatus.connected => tr.connected,
    SessionStatus.waiting => tr.reconnectWaiting,
    SessionStatus.ended => tr.ended,
    SessionStatus.failed => tr.failed,
  };

  @override
  String restartText(Strings tr) => tr.connectAgain;

  @override
  void reconnect() {
    if (_closed || status == SessionStatus.connecting) return;
    // SLOT-01 sambung ulang manual
    final fromWaiting = status == SessionStatus.waiting;
    _cancelRetryTimer();
    _stopMonitor();
    _link?.close();
    // Host bisa sudah diubah sejak tab dibuka.
    host = vault.hosts.where((h) => h.id == host.id).firstOrNull ?? host;
    controller.clearSelection();
    if (fromWaiting) {
      _retryAt = null;
      _disconnectedAt ??= _now();
      _retryAttempt++;
      notifyListeners();
      unawaited(_connect(auto: true, keep: true));
      return;
    }
    _clearReconnect();
    unawaited(_connect());
  }

  @override
  void release() {
    // SLOT-01 sesi ditutup
    _clearReconnect();
    _stopMonitor();
    _client = null;
    _link?.close();
    _onStateChange?.call();
    // SLOT-06 sesi ditutup
    unawaited(stopSessionForwards(this));
  }

  Future<String?> _password(
    Host target, {
    bool interactive = true,
    VoidCallback? onNeedInput,
  }) async {
    if (target.password.isNotEmpty) return target.password;
    final saved = _typedPasswords[target.id];
    if (saved != null && saved.isNotEmpty) return saved;
    if (!interactive) {
      onNeedInput?.call();
      return null;
    }
    final answer = await askSecret(target, null);
    if (answer != null) _typedPasswords[target.id] = answer;
    return answer;
  }

  Future<List<String>?> _userInfo(
    Host target,
    SSHUserInfoRequest request, {
    bool interactive = true,
    VoidCallback? onNeedInput,
  }) async {
    final answers = <String>[];
    for (final p in request.prompts) {
      final isPassword =
          !p.echo && p.promptText.toLowerCase().contains('password');
      final String? answer;
      if (isPassword) {
        answer = await _password(
          target,
          interactive: interactive,
          onNeedInput: onNeedInput,
        );
      } else if (!interactive) {
        onNeedInput?.call();
        return null;
      } else {
        answer = await askSecret(target, p.promptText.trim(), echo: p.echo);
      }
      if (answer == null) return null;
      answers.add(answer);
    }
    return answers;
  }

  Future<void> _connect({bool auto = false, bool keep = false}) async {
    final attempt = ++_attempt;
    bool stale() => _closed || attempt != _attempt;
    final host = this.host;
    SshLink? link;
    var needsManualAuth = false;
    if (!auto) setStatus(SessionStatus.connecting);
    try {
      link = _link = SshLink(
        host,
        vault,
        confirmHostKey: auto
            ? (_, _, _) async {
                needsManualAuth = true;
                return false;
              }
            : confirmHostKey,
        password: (target) => _password(
          target,
          interactive: !auto,
          onNeedInput: () => needsManualAuth = true,
        ),
        userInfo: (target, request) => _userInfo(
          target,
          request,
          interactive: !auto,
          onNeedInput: () => needsManualAuth = true,
        ),
      );
      final client = await link.open();
      if (client == null || stale()) {
        link.close();
        return;
      }
      final shell = await client.shell(
        pty: SSHPtyConfig(
          type: 'xterm-256color',
          width: terminal.viewWidth,
          height: terminal.viewHeight,
        ),
      );
      if (stale()) {
        link.close();
        return;
      }
      _client = client;
      attach(
        (data) => shell.write(Uint8List.fromList(data)),
        shell.resizeTerminal,
        keep: keep,
      );
      setStatus(SessionStatus.connected);
      // SLOT-01 tersambung
      _everConnected = true;
      _clearReconnect();
      if (keep) {
        final nl = terminal.buffer.cursorX > 0 ? '\r\n' : '';
        final time = formatReconnectTime(_now());
        terminal.write(
          '$nl\x1b[2m── ${_strings().reconnectAt(time)} ──\x1b[0m\r\n',
        );
      }
      _stopMonitor();
      final activeLink = link;
      _monitor = ConnectionMonitor(
        ping: client.ping,
        interval: _pingInterval,
        timeout: _pingTimeout,
        onTimeout: () {
          if (!stale()) activeLink.close();
        },
      )..start();
      // SLOT-06 buka port forwarding
      unawaited(
        forwards.open(
          client,
          host.forwards,
          serverKey: '${host.address}:${host.port}',
        ),
      );
      for (final stream in [shell.stdout, shell.stderr]) {
        stream
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true))
            .listen((text) {
              if (!stale()) terminal.write(text);
            }, onError: (_) {});
      }
      // SLOT-02 perintah saat tersambung
      sendStartup(shell, host);
      await shell.done;
      if (stale()) return;
      _stop(link);
      // Tanpa kode keluar berarti jaringan atau server yang terputus.
      final dropped = shell.exitCode == null && shell.exitSignal == null;
      // SLOT-01 koneksi putus
      if (dropped && _everConnected && _autoReconnect()) {
        _disconnectedAt = _now();
        _retryAttempt = 0;
        _scheduleReconnect();
        return;
      }
      setStatus(
        SessionStatus.ended,
        (tr) => dropped ? tr.connectionLost : tr.sessionEnded,
      );
    } catch (e) {
      if (stale()) {
        link?.close();
        return;
      }
      _stop(link);
      // SLOT-01 gagal menyambung
      if (auto) {
        if (e is HostKeyChanged) {
          _clearReconnect();
          setStatus(
            SessionStatus.failed,
            (tr) => tr.hostKeyChanged,
            (tr) => tr.hostKeyDetail(e.saved, e.received),
          );
          return;
        }
        if (needsManualAuth) {
          _clearReconnect();
          setStatus(SessionStatus.ended, (tr) => tr.reconnectNeedsInput);
          return;
        }
        if (canRetry(e) && _autoReconnect()) {
          _scheduleReconnect();
          return;
        }
        _clearReconnect();
        if (!canRetry(e)) {
          if (e is SSHAuthFailError) typedPassword = '';
          setStatus(SessionStatus.failed, _explain(e, host), (_) => '$e');
          return;
        }
        setStatus(SessionStatus.ended, (tr) => tr.connectionLost);
        return;
      }
      if (e is HostKeyChanged) {
        setStatus(
          SessionStatus.failed,
          (tr) => tr.hostKeyChanged,
          (tr) => tr.hostKeyDetail(e.saved, e.received),
        );
      } else if (e is JumpFailed && e.cause is HostKeyChanged) {
        final c = e.cause as HostKeyChanged;
        setStatus(
          SessionStatus.failed,
          (tr) => tr.jumpHostKeyChanged(e.jump.label),
          (tr) => tr.hostKeyDetail(c.saved, c.received),
        );
      } else {
        if (e is SSHAuthFailError) _typedPasswords.remove(host.id);
        if (e is JumpFailed && e.cause is SSHAuthFailError) {
          _typedPasswords.remove(e.jump.id);
        }
        setStatus(SessionStatus.failed, _explain(e, host), (_) => '$e');
      }
    }
  }

  static Message _explain(Object e, Host host) {
    final text = '$e'.toLowerCase();
    // Putus di tengah login bukan berarti loginnya ditolak.
    if (e is SSHAuthAbortError) {
      return e.reason is SSHHostkeyError
          ? (tr) => tr.notTrusted
          : (tr) => tr.connectionCut;
    }
    if (e is SSHAuthError) {
      return (tr) => tr.loginRejected;
    }
    if (e is SSHHostkeyError) return (tr) => tr.notTrusted;
    if (e is SSHKeyDecodeError) {
      return (tr) => tr.keyUnreadable;
    }
    if (e is TimeoutException ||
        (e is! JumpFailed &&
            e is! JumpForwardFailed &&
            text.contains('timed out'))) {
      return (tr) => tr.serverSilent;
    }
    // SLOT-07 penjelasan gagal lewat jump host
    if (e is JumpFailed) {
      final reason = _explain(e.cause, e.jump);
      return (tr) => tr.jumpFailed(e.jump.label, reason(tr));
    }
    if (e is JumpForwardFailed) {
      return switch (e.cause) {
        TimeoutException() => (tr) => tr.jumpForwardTimeout(
          e.jump.label,
          e.target.label,
        ),
        SSHChannelOpenError(code: 1) => (tr) => tr.jumpForwardDenied(
          e.jump.label,
        ),
        _ => (tr) => tr.jumpForwardFailed(e.jump.label, e.target.label),
      };
    }
    if (e is JumpMissing) return (tr) => tr.jumpMissing;
    if (e is JumpLoop) return (tr) => tr.jumpLoop;
    if (e is JumpTooDeep) return (tr) => tr.jumpTooDeep;
    if (text.contains('refused')) {
      return (tr) => tr.connectionRefused(host.port);
    }
    if (text.contains('host lookup')) {
      return (tr) => tr.addressNotFound(host.address);
    }
    if (text.contains('unreachable')) {
      return (tr) => tr.serverUnreachable;
    }
    if (e is SocketException) return (tr) => tr.connectionFailed;
    return (tr) => tr.connectionCut;
  }

  void _stop(SshLink? link) {
    _stopMonitor();
    _client = null;
    detach();
    link?.close();
  }
}

class TerminalPane extends StatefulWidget {
  const TerminalPane(
    this.session, {
    super.key,
    required this.prefs,
    required this.onAppKey,
    required this.onEdit,
    required this.onClose,
    this.autofocus = true,
    this.onFocus,
    this.onSplitRight,
    this.onSplitDown,
    this.onClosePane,
    // SLOT-03 parameter
    this.onSnippets,
    //
    // SLOT-05 parameter
    this.onOpenFiles,
  });

  final Session session;
  final Prefs prefs;

  /// Pintasan aplikasi. Diperiksa sebelum tombol dikirim ke server.
  final KeyEventResult Function(KeyEvent) onAppKey;
  final VoidCallback onEdit, onClose;
  final bool autofocus;
  final VoidCallback? onFocus;
  final VoidCallback? onSplitRight;
  final VoidCallback? onSplitDown;
  final VoidCallback? onClosePane;

  // SLOT-03 panggilan dari menu
  final VoidCallback? onSnippets;

  // SLOT-05 panggilan dari menu
  final VoidCallback? onOpenFiles;

  @override
  State<TerminalPane> createState() => _TerminalPaneState();
}

class _TerminalPaneState extends State<TerminalPane> {
  final _fingers = <int, Offset>{};
  double? _startDistance;
  double _startFont = 0;
  PointerDownEvent? _down;
  bool _menuOpen = false;

  /// Letak mouse, alamat di bawahnya, dan apakah klik akan membukanya.
  Offset? _mouse;
  TerminalLink? _hovered;
  bool _ready = false;
  bool _refreshing = false;

  /// Bertambah saat isi terminal berubah atau bergeser.
  final _moved = ValueNotifier(0);

  /// Alamat yang ditekan mouse, dibuka saat tombolnya dilepas.
  (TerminalLink, Offset)? _pressed;

  /// Alamat yang diketuk di layar sentuh.
  TerminalLink? _tappedLink;
  bool _hadSelection = false;

  static const _padding = EdgeInsets.all(8);

  Session get _s => widget.session;

  @override
  void initState() {
    super.initState();
    _s.input; // Mulai mengikuti fokus sebelum terminal meminta fokus.
    _s.input.composing.addListener(_placeInput);
    _s.terminal.addListener(_contentMoved);
    _s.scroll.addListener(_contentMoved);
    HardwareKeyboard.instance.addHandler(_onAnyKey);
  }

  @override
  void dispose() {
    if (_menuOpen) dismissFastContextMenu();
    _s.input.composing.removeListener(_placeInput);
    _s.terminal.removeListener(_contentMoved);
    _s.scroll.removeListener(_contentMoved);
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    _moved.dispose();
    if (_ready) {
      // Sesi bisa pindah ke panel lain, dan di sana klik harus normal lagi.
      final session = _s;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!session.closed) session.controller.setSuspendPointerInput(false);
      });
    }
    super.dispose();
  }

  TerminalLink? _linkAt(Offset global) {
    final box = _s.view.currentState?.renderTerminal;
    if (box == null || !box.hasSize) return null;
    final local = box.globalToLocal(global);
    final cell = box.getCellOffset(local);
    // Sel terdekat bisa jauh dari mouse, misalnya di ruang kosong di bawah.
    final area = box.getOffset(cell) & box.cellSize;
    return area.contains(local) ? linkAt(_s.terminal.buffer, cell) : null;
  }

  bool get _linkKeyHeld {
    final keys = HardwareKeyboard.instance;
    return isMac ? keys.isMetaPressed : keys.isControlPressed;
  }

  bool _onAnyKey(KeyEvent event) {
    _refreshLink();
    return false;
  }

  void _contentMoved() {
    _moved.value++;
    _refreshLater();
  }

  /// Isi terminal bergeser di bawah mouse yang diam. Dihitung setelah frame,
  /// saat letak barisnya sudah pasti.
  void _refreshLater() {
    if (_refreshing || _mouse == null) return;
    _refreshing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshing = false;
      _refreshLink();
    });
  }

  void _refreshLink() {
    if (!mounted || _s.closed) return;
    final mouse = _mouse;
    final link = mouse == null ? null : _linkAt(mouse);
    final ready = link != null && _linkKeyHeld;
    if (ready != _ready) {
      // Program seperti vim dan tmux tidak ikut menerima klik ini.
      _s.controller.setSuspendPointerInput(ready);
    }
    final same = link == null ? _hovered == null : link.sameAs(_hovered);
    if (same && ready == _ready) return;
    setState(() {
      _hovered = link;
      _ready = ready;
    });
  }

  void _hover(Offset? position) {
    _mouse = position;
    _refreshLink();
  }

  void _mouseDown(PointerDownEvent e) {
    _hover(e.position);
    final link = _hovered;
    _pressed = _ready && link != null && e.buttons == kPrimaryButton
        ? (link, e.position)
        : null;
  }

  void _mouseUp(PointerUpEvent e) {
    final pressed = _pressed;
    _pressed = null;
    if (pressed == null) return;
    final (link, position) = pressed;
    if ((e.position - position).distance <= kTouchSlop) unawaited(_open(link));
  }

  Future<void> _open(TerminalLink link) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final tr = context.tr;
    var ok = false;
    try {
      ok = await launchUrl(link.uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) {
      messenger?.showSnackBar(
        SnackBar(content: Text(tr.browserFailed('${link.uri}'))),
      );
    }
  }

  void _copyLink(TerminalLink link) =>
      unawaited(Clipboard.setData(ClipboardData(text: '${link.uri}')));

  void _closeLinkBar() => setState(() => _tappedLink = null);

  double get _distance {
    final p = _fingers.values.toList();
    return (p[0] - p[1]).distance;
  }

  void _pinch() {
    if (_fingers.length != 2) {
      _startDistance = null;
      return;
    }
    if (_startDistance == null) {
      _startDistance = _distance;
      _startFont = widget.prefs.fontSize;
      return;
    }
    if (_startDistance! < 20) return;
    // Setengah poin supaya ukuran tidak bergetar.
    final size = _startFont * _distance / _startDistance!;
    widget.prefs.fontSize = (size * 2).round() / 2;
  }

  void _lift(int pointer) {
    _fingers.remove(pointer);
    _startDistance = null;
  }

  void _menu(Offset position) {
    final hasSelection = _s.controller.selection != null;
    final link = _linkAt(position);
    final tr = context.tr;
    _menuOpen = true;
    showFastContextMenu(
      context: context,
      position: position,
      onDismiss: () => _menuOpen = false,
      items: [
        if (link != null) ...[
          ContextMenuItem(
            label: tr.openLink,
            icon: Icons.open_in_new,
            shortcut: '$linkKeys+${tr.click}',
            onTap: () => unawaited(_open(link)),
          ),
          ContextMenuItem(
            label: tr.copyLink,
            icon: Icons.link,
            onTap: () => _copyLink(link),
          ),
          const ContextMenuDivider(),
        ],
        ContextMenuItem(
          label: tr.copy,
          icon: Icons.copy,
          shortcut: '${appKeys}C',
          enabled: hasSelection,
          onTap: () => unawaited(_s.copy()),
        ),
        ContextMenuItem(
          label: tr.paste,
          icon: Icons.paste,
          shortcut: '${appKeys}V',
          enabled: _s.status == SessionStatus.connected,
          onTap: () => unawaited(_s.paste()),
        ),
        ContextMenuItem(
          label: tr.selectAll,
          icon: Icons.select_all,
          onTap: _s.selectAll,
        ),
        // SLOT-04 menu klik kanan
        ContextMenuItem(
          label: tr.searchInTerminal,
          icon: Icons.search,
          shortcut: '${appKeys}F',
          onTap: _s.search.open,
        ),
        //
        // SLOT-03 menu klik kanan
        if (widget.onSnippets != null)
          ContextMenuItem(
            label: tr.savedCommands,
            icon: Icons.playlist_play,
            shortcut: '${appKeys}S',
            onTap: widget.onSnippets,
          ),
        //
        // SLOT-05 menu klik kanan
        if (widget.onOpenFiles != null && _s.status == SessionStatus.connected)
          ContextMenuItem(
            label: tr.filesTitle,
            icon: Icons.folder_outlined,
            shortcut: '${appKeys}O',
            onTap: widget.onOpenFiles,
          ),
        if (widget.onSplitRight != null || widget.onSplitDown != null) ...[
          const ContextMenuDivider(),
          if (widget.onSplitRight != null)
            ContextMenuItem(
              label: tr.splitRight,
              icon: Icons.vertical_split_outlined,
              shortcut: splitRightKeys,
              onTap: widget.onSplitRight,
            ),
          if (widget.onSplitDown != null)
            ContextMenuItem(
              label: tr.splitDown,
              icon: Icons.horizontal_split_outlined,
              shortcut: splitDownKeys,
              onTap: widget.onSplitDown,
            ),
        ],
        if (widget.onClosePane != null) ...[
          const ContextMenuDivider(),
          ContextMenuItem(
            label: tr.closePane,
            icon: Icons.close,
            shortcut: '${appKeys}W',
            danger: true,
            onTap: widget.onClosePane,
          ),
        ],
      ],
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final app = widget.onAppKey(event);
    if (app != KeyEventResult.ignored) return app;
    // Diserahkan ke IME, yang mengembalikannya lewat TerminalInput.
    const toInput = KeyEventResult.skipRemainingHandlers;
    if (event is KeyUpEvent || _s.input.composing.value.isNotEmpty) {
      return toInput;
    }
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed,
        alt = keys.isAltPressed,
        shift = keys.isShiftPressed;
    if (isMac ? keys.isMetaPressed : ctrl && shift) {
      if (event.logicalKey == LogicalKeyboardKey.keyC) {
        unawaited(_s.copy());
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyV) {
        unawaited(_s.paste());
        return KeyEventResult.handled;
      }
    }
    // Pintasan Cmd lain milik sistem, jangan sampai terketik di shell.
    if (isMac && keys.isMetaPressed) return KeyEventResult.ignored;
    final char = event.character ?? '';
    final printable =
        char.isNotEmpty && char.codeUnitAt(0) >= 0x20 && char != '\x7f';
    if (printable && !ctrl && !alt) {
      if (!isTouch) _s.input.expectText();
      return toInput;
    }
    final key = keyToTerminalKey(event.logicalKey);
    if (key == null || !_s.sendKey(key, ctrl: ctrl, alt: alt, shift: shift)) {
      return toInput;
    }
    _s.toBottom();
    return KeyEventResult.handled;
  }

  /// Ketukan singkat satu jari membuka lagi keyboard yang tadi ditutup, atau
  /// menawarkan alamat yang diketuk. Alamat tidak langsung dibuka, karena
  /// ketukan yang sama dipakai untuk mulai mengetik.
  void _tapped(PointerUpEvent e) {
    final down = _down;
    _down = null;
    if (down == null ||
        e.timeStamp - down.timeStamp > const Duration(milliseconds: 300) ||
        (e.position - down.position).distance > kTouchSlop) {
      return;
    }
    final link = _hadSelection ? null : _linkAt(down.position);
    if (link != null || _tappedLink != null) {
      setState(() => _tappedLink = link);
    }
    if (link == null) _s.input.show();
  }

  void _placeInput() {
    final view = _s.view.currentState;
    if (isTouch || view == null || !_s.focus.hasFocus) return;
    final box = view.renderTerminal;
    if (!box.hasSize) return;
    _s.input.place(box.size, box.getTransformTo(null), view.cursorRect);
  }

  /// Keterangan alamat berada di sisi yang jauh, supaya tidak menutupinya.
  bool _hintAbove(TerminalLink link) {
    final box = _s.view.currentState?.renderTerminal;
    if (box == null || !box.hasSize) return false;
    return box.getOffset(link.start).dy > box.size.height / 2;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_s, widget.prefs]),
    builder: (context, _) {
      final theme = terminalThemes[widget.prefs.terminalTheme]!;
      final underlined = _hovered ?? _tappedLink;
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => widget.onFocus?.call(),
        child: Column(
          children: [
            Expanded(
              child: ColoredBox(
                color: theme.background,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Listener(
                      onPointerDown: (e) {
                        if (e.kind == PointerDeviceKind.mouse) _mouseDown(e);
                        if (e.kind != PointerDeviceKind.touch) return;
                        // Ketukan pertama hanya membatalkan pilihan teks.
                        _hadSelection = _s.controller.selection != null;
                        _fingers[e.pointer] = e.position;
                        _down = _fingers.length == 1 ? e : null;
                        _pinch();
                      },
                      onPointerHover: (e) => _hover(e.position),
                      onPointerMove: (e) {
                        if (e.kind == PointerDeviceKind.mouse) {
                          _hover(e.position);
                        }
                        if (!_fingers.containsKey(e.pointer)) return;
                        _fingers[e.pointer] = e.position;
                        _pinch();
                      },
                      onPointerUp: (e) {
                        if (e.kind == PointerDeviceKind.mouse) _mouseUp(e);
                        _lift(e.pointer);
                        _tapped(e);
                      },
                      onPointerCancel: (e) => _lift(e.pointer),
                      child: MouseRegion(
                        onExit: (_) => _hover(null),
                        child: RepaintBoundary(
                          child: TerminalView(
                            _s.terminal,
                            key: _s.view,
                            controller: _s.controller,
                            focusNode: _s.focus,
                            autofocus: widget.autofocus,
                            theme: theme,
                            padding: _padding,
                            scrollController: _s.scroll,
                            // Teks masuk lewat TerminalInput.
                            hardwareKeyboardOnly: true,
                            textStyle: TerminalStyle(
                              fontFamily: 'monospace',
                              fontSize: widget.prefs.fontSize,
                            ),
                            onSecondaryTapDown: (d, _) =>
                                _menu(d.globalPosition),
                            // Bawaan xterm mengambil Ctrl+A dan Ctrl+V, padahal
                            // dipakai di shell.
                            shortcuts: const {},
                            onKeyEvent: _onKey,
                            mouseCursor: _ready
                                ? SystemMouseCursors.click
                                : SystemMouseCursors.text,
                          ),
                        ),
                      ),
                    ),
                    if (underlined != null)
                      Padding(
                        padding: _padding,
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: LinkUnderline(
                              link: underlined,
                              terminal: _s.terminal,
                              view: _s.view,
                              repaint: _moved,
                              color: theme.foreground,
                            ),
                          ),
                        ),
                      ),
                    if (_hovered case final link?)
                      _LinkHint(link, above: _hintAbove(link)),
                    _Composing(_s),
                    // SLOT-04 kotak cari
                    TerminalSearchBar(_s.search, theme: theme),
                    if (isTouch)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: _SelectionBar(_s),
                      ),
                    if (_tappedLink case final link?)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: _LinkBar(
                          link,
                          onOpen: () {
                            _closeLinkBar();
                            unawaited(_open(link));
                          },
                          onCopy: () {
                            _closeLinkBar();
                            _copyLink(link);
                          },
                          onClose: _closeLinkBar,
                        ),
                      ),
                    // Terminal lokal siap seketika, jadi tidak perlu layar tunggu.
                    if (_s.status == SessionStatus.connecting &&
                            _s is SshSession ||
                        _s.status == SessionStatus.failed)
                      _StatusCard(
                        _s,
                        onEdit: widget.onEdit,
                        onClose: widget.onClose,
                      ),
                  ],
                ),
              ),
            ),
            if (_s.status == SessionStatus.waiting && _s is SshSession)
              _WaitingBar(_s as SshSession)
            else if (_s.status == SessionStatus.ended)
              _EndedBar(_s, onClose: widget.onClose),
          ],
        ),
      );
    },
  );
}

/// Teks yang masih disusun IME, misalnya aksen atau huruf Mandarin.
class _Composing extends StatelessWidget {
  const _Composing(this.session);
  final Session session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.input.composing,
    builder: (context, text, _) => text.isEmpty
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.bottomLeft,
            child: Card(
              margin: const EdgeInsets.all(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(text),
              ),
            ),
          ),
  );
}

/// Muncul saat teks dipilih dengan tekan lama di layar sentuh.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar(this.session);
  final Session session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session.controller,
    builder: (context, _) {
      if (session.controller.selection == null) return const SizedBox.shrink();
      return Card(
        elevation: 6,
        margin: const EdgeInsets.all(12),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.copy, size: 18),
                label: Text(context.tr.copy),
                onPressed: () async {
                  await session.copy();
                  session.controller.clearSelection();
                },
              ),
              IconButton(
                tooltip: context.tr.clearSelection,
                icon: const Icon(Icons.close),
                onPressed: session.controller.clearSelection,
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Alamat lengkap dan cara membukanya, selama mouse menunjuk alamat itu.
class _LinkHint extends StatelessWidget {
  const _LinkHint(this.link, {required this.above});
  final TerminalLink link;
  final bool above;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Align(
        alignment: above ? Alignment.topLeft : Alignment.bottomLeft,
        child: Card(
          elevation: 6,
          margin: const EdgeInsets.all(8),
          color: c.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${link.uri}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.onSurface),
                ),
                Text(
                  context.tr.linkHint(linkKeys),
                  style: TextStyle(color: c.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Muncul saat alamat diketuk di layar sentuh.
class _LinkBar extends StatelessWidget {
  const _LinkBar(
    this.link, {
    required this.onOpen,
    required this.onCopy,
    required this.onClose,
  });
  final TerminalLink link;
  final VoidCallback onOpen, onCopy, onClose;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Card(
      elevation: 6,
      margin: const EdgeInsets.all(12),
      color: c.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${link.uri}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.onSurface),
                  ),
                ),
                IconButton(
                  tooltip: context.tr.close,
                  icon: const Icon(Icons.close),
                  onPressed: onClose,
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(context.tr.openLink),
                  onPressed: onOpen,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(context.tr.copyLink),
                  onPressed: onCopy,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard(
    this.session, {
    required this.onEdit,
    required this.onClose,
  });
  final Session session;
  final VoidCallback onEdit, onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = context.tr;
    final c = theme.colorScheme;
    final ssh = session is SshSession ? session as SshSession : null;
    final failed = session.status == SessionStatus.failed;
    return ColoredBox(
      color: c.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                HostAvatar(session.label(tr), size: 56),
                const SizedBox(height: 16),
                Text(
                  session.label(tr),
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  session.subtitle,
                  style: TextStyle(color: c.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (!failed) ...[
                  const SizedBox(width: 200, child: LinearProgressIndicator()),
                  const SizedBox(height: 16),
                  Text(tr.connectingWait),
                  const SizedBox(height: 16),
                  TextButton(onPressed: onClose, child: Text(tr.cancel)),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: c.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Icon(Icons.error_outline, color: c.onErrorContainer),
                        Expanded(
                          child: SelectableText(
                            session.message?.call(tr) ?? '',
                            style: TextStyle(color: c.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (session.detail case final detail?)
                    ExpansionTile(
                      title: Text(tr.technicalDetails),
                      shape: const Border(),
                      childrenPadding: const EdgeInsets.only(bottom: 12),
                      children: [SelectableText(detail(tr))],
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.refresh),
                        label: Text(tr.tryAgain),
                        onPressed: session.reconnect,
                      ),
                      if (ssh != null)
                        OutlinedButton(
                          onPressed: onEdit,
                          child: Text(ssh.saved ? tr.editHost : tr.setUpHost),
                        ),
                      TextButton(onPressed: onClose, child: Text(tr.close)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WaitingBar extends StatefulWidget {
  const _WaitingBar(this.session);
  final SshSession session;

  @override
  State<_WaitingBar> createState() => _WaitingBarState();
}

class _WaitingBarState extends State<_WaitingBar> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _syncTick();
  }

  @override
  void didUpdateWidget(_WaitingBar old) {
    super.didUpdateWidget(old);
    _syncTick();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _syncTick() {
    if (widget.session.retryAt == null) {
      _tick?.cancel();
      _tick = null;
    } else {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final retryAt = widget.session.retryAt;
    final String text;
    if (retryAt == null) {
      text = tr.reconnectTrying;
    } else {
      final diff = retryAt.difference(widget.session.currentTime);
      final seconds = ((diff.inMilliseconds + 999) ~/ 1000).clamp(1, 999);
      text = tr.reconnectIn(seconds);
    }
    const minButton = Size(44, 44);
    final stopButton = TextButton(
      style: TextButton.styleFrom(
        minimumSize: minButton,
        visualDensity: VisualDensity.standard,
      ),
      onPressed: widget.session.stopReconnect,
      child: Text(tr.reconnectStop),
    );
    final nowButton = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: minButton,
        visualDensity: VisualDensity.standard,
      ),
      onPressed: retryAt == null ? null : widget.session.reconnect,
      child: Text(tr.reconnectNow),
    );
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final stacked = constraints.maxWidth < 560 || scale > 1.2;
            if (!stacked) {
              return Row(
                spacing: 8,
                children: [
                  const Icon(Icons.sync, size: 20),
                  Expanded(child: Text(text)),
                  stopButton,
                  nowButton,
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    const Icon(Icons.sync, size: 20),
                    Expanded(child: Text(text)),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.end,
                    children: [stopButton, nowButton],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EndedBar extends StatelessWidget {
  const _EndedBar(this.session, {required this.onClose});
  final Session session;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final text = session.message?.call(context.tr) ?? '';
    const minButton = Size(44, 44);
    final closeButton = TextButton(
      style: TextButton.styleFrom(
        minimumSize: minButton,
        visualDensity: VisualDensity.standard,
      ),
      onPressed: onClose,
      child: Text(context.tr.close),
    );
    final restartButton = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: minButton,
        visualDensity: VisualDensity.standard,
      ),
      onPressed: session.reconnect,
      child: Text(session.restartText(context.tr)),
    );
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final stacked = constraints.maxWidth < 520 || scale > 1.2;
            if (!stacked) {
              return Row(
                spacing: 8,
                children: [
                  const Icon(Icons.link_off, size: 20),
                  Expanded(child: Text(text)),
                  closeButton,
                  restartButton,
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    const Icon(Icons.link_off, size: 20),
                    Expanded(child: Text(text)),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.end,
                    children: [closeButton, restartButton],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
