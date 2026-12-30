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
import 'package:xterm/xterm.dart';

import 'prefs.dart';
import 'terminal_input.dart';
import 'theme.dart';
import 'vault.dart';

/// HP dan tablet: butuh baris tombol tambahan dan gerakan sentuh.
bool get isTouch =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Komputer yang bisa membuka terminal lokal.
bool get hasLocalShell => !isTouch;

enum SessionStatus { connecting, connected, ended, failed }

bool get isMac => defaultTargetPlatform == TargetPlatform.macOS;

/// Awalan pintasan aplikasi. Di Mac, Cmd tidak dipakai shell sehingga tidak
/// perlu Shift.
String get appKeys => isMac ? 'Cmd+' : 'Ctrl+Shift+';

/// Cmd+H menyembunyikan aplikasi di Mac, jadi daftar host tetap memakai Shift.
String get hostKeys => isMac ? 'Cmd+Shift+H' : 'Ctrl+Shift+H';

/// Keadaan tombol Ctrl dan Alt di layar sentuh.
enum Sticky { off, once, locked }

typedef ConfirmHostKey = Future<bool> Function(
  Host host,
  String type,
  String fingerprint,
);

/// Meminta jawaban rahasia ke pengguna, null bila dibatalkan.
typedef AskSecret = Future<String?> Function(
  Host host,
  String prompt, {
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
  String message = '', detail = '';

  Sticky ctrl = Sticky.off, alt = Sticky.off;

  bool _closed = false;
  bool get closed => _closed;

  /// Tab dengan id yang sama diberi nomor urut.
  String get id;
  String get label;

  /// Keterangan di bawah nama, misalnya alamat server.
  String get subtitle;
  String get statusText;

  /// Tulisan tombol untuk memulai lagi sesi yang sudah selesai.
  String get restartText;

  void reconnect();

  /// Menghentikan koneksi atau proses di balik terminal.
  @protected
  void release();

  @protected
  void setStatus(SessionStatus s, [String text = '', String more = '']) {
    status = s;
    message = text;
    detail = more;
    if (!_closed) notifyListeners();
  }

  /// Menyiapkan terminal untuk sesi baru dan mengalirkan ketikan ke [send].
  @protected
  void attach(
    void Function(List<int> data) send,
    void Function(int w, int h, int pw, int ph) resize,
  ) {
    // Kembali ke layar utama bila sesi lama putus saat vim atau htop.
    terminal.write('\x1b[?1049l\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[0m');
    terminal.buffer.clear();
    terminal.buffer.setCursor(0, 0);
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
    detach();
    release();
    // Terminal masih terpasang sampai frame berikutnya.
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
    if (known) input.afterText(() => terminal.onOutput?.call(data));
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
  /// lagi. Hanya di memori.
  String typedPassword = '';

  SSHClient? _client;

  /// Bertambah tiap kali menyambung, supaya hasil koneksi lama diabaikan.
  int _attempt = 0;

  bool get saved => vault.hosts.any((h) => h.id == host.id);

  @override
  String get id => host.id;

  @override
  String get label => host.label;

  @override
  String get subtitle => '${host.username}@${host.address}:${host.port}';

  @override
  String get statusText => switch (status) {
    SessionStatus.connecting => 'Menghubungkan',
    SessionStatus.connected => 'Tersambung',
    SessionStatus.ended => 'Selesai',
    SessionStatus.failed => 'Gagal',
  };

  @override
  String get restartText => 'Sambung lagi';

  @override
  void reconnect() {
    if (_closed || status == SessionStatus.connecting) return;
    _client?.close();
    // Host bisa sudah diubah sejak tab dibuka.
    host = vault.hosts.where((h) => h.id == host.id).firstOrNull ?? host;
    controller.clearSelection();
    unawaited(_connect());
  }

  @override
  void release() => _client?.close();

  Future<String?> _password() async {
    if (host.password.isNotEmpty) return host.password;
    if (typedPassword.isNotEmpty) return typedPassword;
    final answer = await askSecret(host, 'Password');
    if (answer != null) typedPassword = answer;
    return answer;
  }

  Future<List<String>?> _userInfo(SSHUserInfoRequest request) async {
    final answers = <String>[];
    for (final p in request.prompts) {
      final isPassword =
          !p.echo && p.promptText.toLowerCase().contains('password');
      final answer = isPassword
          ? await _password()
          : await askSecret(host, p.promptText.trim(), echo: p.echo);
      if (answer == null) return null;
      answers.add(answer);
    }
    return answers;
  }

  Future<void> _connect() async {
    final attempt = ++_attempt;
    bool stale() => _closed || attempt != _attempt;
    final host = this.host;
    var rejected = '';
    SSHClient? client;
    setStatus(SessionStatus.connecting);
    try {
      final identities = host.privateKey.isEmpty
          ? null
          : SSHKeyPair.fromPem(
              host.privateKey,
              host.passphrase.isEmpty ? null : host.passphrase,
            );
      final socket = await SSHSocket.connect(
        host.address,
        host.port,
        timeout: const Duration(seconds: 15),
      );
      if (stale()) {
        socket.destroy();
        return;
      }
      client = _client = SSHClient(
        socket,
        username: host.username,
        identities: identities,
        onVerifyHostKey: (type, bytes) async {
          final print = utf8.decode(bytes);
          if (host.fingerprint == print) return true;
          if (host.fingerprint.isNotEmpty) {
            rejected = 'Tersimpan: ${host.fingerprint}\nDiterima: $print';
            return false;
          }
          if (!await confirmHostKey(host, type, print)) return false;
          host.fingerprint = print;
          await vault.trust(host, print);
          return true;
        },
        // Dengan private key, password hanya dipakai bila memang disimpan.
        onPasswordRequest: host.password.isEmpty && identities != null
            ? null
            : _password,
        onUserInfoRequest: _userInfo,
      );
      final shell = await client.shell(
        pty: SSHPtyConfig(
          type: 'xterm-256color',
          width: terminal.viewWidth,
          height: terminal.viewHeight,
        ),
      );
      if (stale()) {
        client.close();
        return;
      }
      attach(
        (data) => shell.write(Uint8List.fromList(data)),
        shell.resizeTerminal,
      );
      setStatus(SessionStatus.connected);
      for (final stream in [shell.stdout, shell.stderr]) {
        stream
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true))
            .listen((text) {
              if (!stale()) terminal.write(text);
            }, onError: (_) {});
      }
      await shell.done;
      if (stale()) return;
      _stop(client);
      // Tanpa kode keluar berarti jaringan atau server yang terputus.
      final dropped = shell.exitCode == null && shell.exitSignal == null;
      setStatus(
        SessionStatus.ended,
        dropped ? 'Koneksi terputus.' : 'Sesi selesai.',
      );
    } catch (e) {
      if (stale()) {
        client?.close();
        return;
      }
      _stop(client);
      if (rejected.isNotEmpty) {
        setStatus(
          SessionStatus.failed,
          'Identitas server ini berubah. Bisa jadi ada yang menyadap koneksi. '
          'Jika server memang dipasang ulang, buka Ubah host lalu hapus sidik '
          'jarinya.',
          rejected,
        );
      } else {
        if (e is SSHAuthError) typedPassword = '';
        setStatus(SessionStatus.failed, _explain(e, host), '$e');
      }
    }
  }

  static String _explain(Object e, Host host) {
    final text = '$e'.toLowerCase();
    if (e is SSHAuthError) {
      return 'Login ditolak. Periksa username, password, atau private key.';
    }
    if (e is SSHHostkeyError) return 'Server ini tidak dipercaya.';
    if (e is SSHKeyDecodeError) {
      return 'Private key tidak bisa dibuka. Periksa key dan passphrase-nya.';
    }
    if (e is TimeoutException || text.contains('timed out')) {
      return 'Server tidak menjawab. Pastikan server menyala dan jaringan atau '
          'VPN sudah benar.';
    }
    if (text.contains('refused')) {
      return 'Server menolak koneksi di port ${host.port}. Pastikan SSH aktif '
          'dan port-nya benar.';
    }
    if (text.contains('host lookup')) {
      return 'Alamat ${host.address} tidak ditemukan. Periksa penulisannya.';
    }
    if (text.contains('unreachable')) {
      return 'Server tidak terjangkau dari jaringan ini.';
    }
    if (e is SocketException) return 'Koneksi ke server gagal.';
    return 'Koneksi terputus sebelum terminal siap.';
  }

  void _stop(SSHClient? client) {
    detach();
    client?.close();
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
  });

  final Session session;
  final Prefs prefs;

  /// Pintasan aplikasi. Diperiksa sebelum tombol dikirim ke server.
  final KeyEventResult Function(KeyEvent) onAppKey;
  final VoidCallback onEdit, onClose;

  @override
  State<TerminalPane> createState() => _TerminalPaneState();
}

class _TerminalPaneState extends State<TerminalPane> {
  final _fingers = <int, Offset>{};
  double? _startDistance;
  double _startFont = 0;
  PointerDownEvent? _down;

  Session get _s => widget.session;

  @override
  void initState() {
    super.initState();
    _s.input; // Mulai mengikuti fokus sebelum terminal meminta fokus.
    _s.input.composing.addListener(_placeInput);
  }

  @override
  void dispose() {
    _s.input.composing.removeListener(_placeInput);
    super.dispose();
  }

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

  Future<void> _menu(TapUpDetails details) async {
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final p = box.globalToLocal(details.globalPosition);
    final hasSelection = _s.controller.selection != null;
    await showMenu<void>(
      context: context,
      position: RelativeRect.fromSize(p & Size.zero, box.size),
      items: [
        PopupMenuItem(
          enabled: hasSelection,
          onTap: _s.copy,
          child: _MenuRow(Icons.copy, 'Salin', '${appKeys}C'),
        ),
        PopupMenuItem(
          enabled: _s.status == SessionStatus.connected,
          onTap: _s.paste,
          child: _MenuRow(Icons.paste, 'Tempel', '${appKeys}V'),
        ),
        PopupMenuItem(
          onTap: _s.selectAll,
          child: const _MenuRow(Icons.select_all, 'Pilih semua', ''),
        ),
      ],
    );
    if (mounted) _s.focus.requestFocus();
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

  /// Ketukan singkat satu jari membuka lagi keyboard yang tadi ditutup.
  void _tapped(PointerUpEvent e) {
    final down = _down;
    _down = null;
    if (down == null ||
        e.timeStamp - down.timeStamp > const Duration(milliseconds: 300) ||
        (e.position - down.position).distance > kTouchSlop) {
      return;
    }
    _s.input.show();
  }

  void _placeInput() {
    final view = _s.view.currentState;
    if (isTouch || view == null || !_s.focus.hasFocus) return;
    final box = view.renderTerminal;
    if (!box.hasSize) return;
    _s.input.place(box.size, box.getTransformTo(null), view.cursorRect);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_s, widget.prefs]),
    builder: (context, _) {
      final theme = terminalThemes[widget.prefs.terminalTheme]!;
      return Column(
        children: [
          Expanded(
            child: ColoredBox(
              color: theme.background,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Listener(
                    onPointerDown: (e) {
                      if (e.kind != PointerDeviceKind.touch) return;
                      _fingers[e.pointer] = e.position;
                      _down = _fingers.length == 1 ? e : null;
                      _pinch();
                    },
                    onPointerMove: (e) {
                      if (!_fingers.containsKey(e.pointer)) return;
                      _fingers[e.pointer] = e.position;
                      _pinch();
                    },
                    onPointerUp: (e) {
                      _lift(e.pointer);
                      _tapped(e);
                    },
                    onPointerCancel: (e) => _lift(e.pointer),
                    child: TerminalView(
                      _s.terminal,
                      key: _s.view,
                      controller: _s.controller,
                      focusNode: _s.focus,
                      autofocus: true,
                      theme: theme,
                      padding: const EdgeInsets.all(8),
                      scrollController: _s.scroll,
                      // Teks masuk lewat TerminalInput.
                      hardwareKeyboardOnly: true,
                      textStyle: TerminalStyle(
                        fontFamily: 'monospace',
                        fontSize: widget.prefs.fontSize,
                      ),
                      onSecondaryTapUp: (d, _) => _menu(d),
                      // Bawaan xterm mengambil Ctrl+A dan Ctrl+V, padahal
                      // dipakai di shell.
                      shortcuts: const {},
                      onKeyEvent: _onKey,
                    ),
                  ),
                  _Composing(_s),
                  if (isTouch)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: _SelectionBar(_s),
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
          if (_s.status == SessionStatus.ended)
            _EndedBar(_s, onClose: widget.onClose),
        ],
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

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label, this.shortcut);
  final IconData icon;
  final String label, shortcut;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      Icon(icon, size: 20),
      Expanded(child: Text(label)),
      Text(
        shortcut,
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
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
                label: const Text('Salin'),
                onPressed: () async {
                  await session.copy();
                  session.controller.clearSelection();
                },
              ),
              IconButton(
                tooltip: 'Batal pilih',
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
                HostAvatar(session.label, size: 56),
                const SizedBox(height: 16),
                Text(
                  session.label,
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
                  const Text('Menghubungkan...'),
                  const SizedBox(height: 16),
                  TextButton(onPressed: onClose, child: const Text('Batal')),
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
                            session.message,
                            style: TextStyle(color: c.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (session.detail.isNotEmpty)
                    ExpansionTile(
                      title: const Text('Detail teknis'),
                      shape: const Border(),
                      childrenPadding: const EdgeInsets.only(bottom: 12),
                      children: [SelectableText(session.detail)],
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.refresh),
                        label: const Text('Coba lagi'),
                        onPressed: session.reconnect,
                      ),
                      if (ssh != null)
                        OutlinedButton(
                          onPressed: onEdit,
                          child: Text(ssh.saved ? 'Ubah host' : 'Atur host'),
                        ),
                      TextButton(
                        onPressed: onClose,
                        child: const Text('Tutup'),
                      ),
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

class _EndedBar extends StatelessWidget {
  const _EndedBar(this.session, {required this.onClose});
  final Session session;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        spacing: 8,
        children: [
          const Icon(Icons.link_off, size: 20),
          Expanded(child: Text(session.message)),
          TextButton(onPressed: onClose, child: const Text('Tutup')),
          FilledButton(
            onPressed: session.reconnect,
            child: Text(session.restartText),
          ),
        ],
      ),
    ),
  );
}
