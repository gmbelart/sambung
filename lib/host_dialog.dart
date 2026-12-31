import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

// SLOT-06 import
import 'forwards.dart';
import 'strings.dart';
// SLOT-02 import
import 'startup.dart';
import 'target.dart';
import 'theme.dart';
// SLOT-07 import
import 'jump.dart';
import 'vault.dart';

/// Hasil formulir. [connect] bila pengguna ingin langsung terhubung.
typedef HostResult = ({Host host, bool connect});

class HostDialog extends StatefulWidget {
  const HostDialog({
    super.key,
    this.host,
    this.isNew = false,
    this.groups = const [],
    // SLOT-07 parameter
    this.hosts = const [],
  });

  /// Isi awal formulir.
  final Host? host;

  /// Host belum ada di brankas, walau formulirnya sudah terisi.
  final bool isNew;

  /// Nama grup yang sudah dipakai, sebagai saran.
  final List<String> groups;

  // SLOT-07 daftar host
  final List<Host> hosts;

  static Future<HostResult?> show(
    BuildContext context, {
    Host? host,
    bool isNew = false,
    List<String> groups = const [],
    // SLOT-07 parameter show
    List<Host> hosts = const [],
  }) => showDialog<HostResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => HostDialog(
      host: host,
      isNew: isNew || host == null,
      groups: groups,
      // SLOT-07 argumen
      hosts: hosts,
    ),
  );

  @override
  State<HostDialog> createState() => _HostDialogState();
}

class _HostDialogState extends State<HostDialog> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.host?.label);
  late final _address = TextEditingController(text: widget.host?.address);
  late final _port = TextEditingController(text: '${widget.host?.port ?? 22}');
  late final _username = TextEditingController(text: widget.host?.username);
  late final _password = TextEditingController(text: widget.host?.password);
  late final _key = TextEditingController(text: widget.host?.privateKey);
  late final _passphrase = TextEditingController(text: widget.host?.passphrase);
  late final _group = TextEditingController(text: widget.host?.group);
  late bool _useKey = widget.host?.privateKey.isNotEmpty ?? false;
  bool _showPassword = false, _showPassphrase = false;
  late String _fingerprint = widget.host?.fingerprint ?? '';

  // SLOT-02 isian
  late final _startup = TextEditingController(text: widget.host?.startup);

  // SLOT-06 isian
  late final _forwards = List<Forward>.of(widget.host?.forwards ?? const []);

  // SLOT-07 isian
  late String _jumpId = widget.host?.jumpId ?? '';

  @override
  void dispose() {
    // SLOT-02 dispose
    _startup.dispose();
    //
    // SLOT-06 dispose
    for (final c in [
      _label,
      _address,
      _port,
      _username,
      _password,
      _key,
      _passphrase,
      _group,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      v == null || v.trim().isEmpty ? context.tr.required : null;

  String? _checkKey(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    try {
      if (SSHKeyPair.isEncryptedPem(v.trim())) {
        return _passphrase.text.isEmpty ? context.tr.keyNeedsPassphrase : null;
      }
      SSHKeyPair.fromPem(v.trim());
      return null;
    } catch (_) {
      return context.tr.badPrivateKey;
    }
  }

  /// `root@10.0.0.5:2222` atau perintah ssh yang ditempel di kolom alamat
  /// langsung mengisi kolom lain.
  void _splitAddress() {
    final t = Target.parse(_address.text);
    if (t == null) return;
    _address.text = t.address;
    _username.text = t.username;
    _port.text = '${t.port}';
  }

  void _submit({bool connect = false}) {
    _splitAddress();
    if (!_form.currentState!.validate()) return;
    final address = _address.text.trim();
    final port = int.parse(_port.text);
    final old = widget.host;
    // Alamat baru berarti server lain, jadi sidik jari lama tidak berlaku.
    final sameServer = old?.address == address && old?.port == port;
    // Kunci yang tidak dikenal tetap ikut, mungkin milik versi lebih baru.
    final extra = {...?old?.extra};
    // SLOT-02 simpan
    writeStartup(extra, _startup.text);
    //
    // SLOT-06 simpan
    writeForwardsExtra(extra, _forwards);
    //
    // SLOT-07 simpan
    setJumpId(extra, _jumpId);
    Navigator.pop(context, (
      connect: connect,
      host: Host(
        id: old?.id ?? randomId(),
        label: _label.text.trim().isEmpty ? address : _label.text.trim(),
        address: address,
        port: port,
        username: _username.text.trim(),
        password: _password.text,
        privateKey: _useKey ? _key.text.trim() : '',
        passphrase: _useKey ? _passphrase.text : '',
        fingerprint: sameServer ? _fingerprint : '',
        group: _group.text.trim(),
        extra: extra,
      ),
    ));
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    String? helper,
    int lines = 1,
    bool autofocus = false,
    bool? shown,
    VoidCallback? onToggle,
    TextInputType? keyboard,
    String? Function(String?)? validator,
  }) => TextFormField(
    controller: c,
    autofocus: autofocus,
    obscureText: shown == false,
    autocorrect: false,
    enableSuggestions: false,
    keyboardType: keyboard,
    textInputAction: lines == 1 ? TextInputAction.next : null,
    minLines: lines,
    maxLines: lines,
    validator: validator,
    style: lines > 1
        ? const TextStyle(
            fontFamily: 'monospace',
            fontFamilyFallback: monoFallback,
          )
        : null,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 3,
      alignLabelWithHint: true,
      suffixIcon: onToggle == null
          ? null
          : IconButton(
              tooltip: shown! ? context.tr.hide : context.tr.show,
              icon: Icon(
                shown
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: onToggle,
            ),
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _formBody() => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        // Dipecah saat pindah kolom, karena saat mengetik belum tentu lengkap.
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            if (!focused) _splitAddress();
          },
          child: _field(
            _address,
            context.tr.address,
            hint: context.tr.addressHint,
            autofocus: widget.isNew && _address.text.isEmpty,
            keyboard: TextInputType.url,
            validator: _required,
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(
              child: _field(
                _username,
                context.tr.username,
                validator: _required,
              ),
            ),
            SizedBox(
              width: 104,
              child: _field(
                _port,
                context.tr.port,
                keyboard: TextInputType.number,
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  return n == null || n < 1 || n > 65535
                      ? context.tr.portRange
                      : null;
                },
              ),
            ),
          ],
        ),
        _heading(context.tr.signInMethod),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(
              value: false,
              icon: const Icon(Icons.password),
              label: Text(context.tr.password),
            ),
            ButtonSegment(
              value: true,
              icon: const Icon(Icons.key),
              label: Text(context.tr.privateKey),
            ),
          ],
          selected: {_useKey},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _useKey = v.first),
        ),
        if (_useKey) ...[
          _field(
            _key,
            context.tr.privateKey,
            hint: context.tr.privateKeyHint,
            lines: 4,
            validator: (v) => _required(v) ?? _checkKey(v),
          ),
          _field(
            _passphrase,
            context.tr.passphrase,
            shown: _showPassphrase,
            onToggle: () => setState(() => _showPassphrase = !_showPassphrase),
          ),
        ] else
          _field(
            _password,
            context.tr.password,
            helper: context.tr.passwordHint,
            shown: _showPassword,
            onToggle: () => setState(() => _showPassword = !_showPassword),
          ),
        _heading(context.tr.inTheList),
        _field(_label, context.tr.nameOptional, hint: context.tr.nameHint),
        _field(_group, context.tr.groupOptional, hint: context.tr.groupHint),
        if (widget.groups.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final g in widget.groups)
                ActionChip(
                  label: Text(g),
                  onPressed: () => setState(() => _group.text = g),
                ),
            ],
          ),
        // SLOT-02 kolom
        TextFormField(
          key: startupFieldKey,
          controller: _startup,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          minLines: 1,
          maxLines: 3,
          inputFormatters: startupFormatters,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontFamilyFallback: monoFallback,
          ),
          decoration: InputDecoration(
            labelText: context.tr.startupCommandOptional,
            helperText: context.tr.startupCommandHelper,
            helperMaxLines: 4,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            alignLabelWithHint: true,
          ),
        ),
        //
        // SLOT-07 kolom
        if (hasJumpChoice(widget.host, widget.hosts, _jumpId))
          JumpHostField(
            host: widget.host,
            hosts: widget.hosts,
            value: _jumpId,
            onChanged: (v) => setState(() => _jumpId = v),
          ),
        //
        // SLOT-06 kolom
        ForwardsSection(forwards: _forwards, onChanged: () => setState(() {})),
        if (_fingerprint.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.tr.serverFingerprint),
            subtitle: Text(_fingerprint),
            trailing: TextButton(
              onPressed: () => setState(() => _fingerprint = ''),
              child: Text(context.tr.delete),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = Text(widget.isNew ? context.tr.newHost : context.tr.editHost);
    final buttons = [
      OutlinedButton(onPressed: _submit, child: Text(context.tr.save)),
      FilledButton(
        onPressed: () => _submit(connect: true),
        child: Text(context.tr.saveAndConnect),
      ),
    ];
    if (MediaQuery.sizeOf(context).width < narrowWidth) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: context.tr.cancel,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
            title: title,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _formBody(),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              // Dialog sudah menyediakan ruang untuk keyboard.
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                spacing: 12,
                children: [
                  buttons[0],
                  Expanded(child: buttons[1]),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return AlertDialog(
      title: title,
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          // Ruang untuk label kolom pertama.
          padding: const EdgeInsets.only(top: 8),
          child: _formBody(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr.cancel),
        ),
        ...buttons,
      ],
    );
  }
}
