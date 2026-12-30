import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import 'vault.dart';

class HostDialog extends StatefulWidget {
  const HostDialog({super.key, this.host});

  final Host? host;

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
  late String _fingerprint = widget.host?.fingerprint ?? '';

  @override
  void dispose() {
    for (final c in [
      _label,
      _address,
      _port,
      _username,
      _password,
      _key,
      _passphrase,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      v == null || v.trim().isEmpty ? 'Wajib diisi' : null;

  String? _checkKey(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    try {
      if (SSHKeyPair.isEncryptedPem(v.trim())) {
        return _passphrase.text.isEmpty ? 'Key ini butuh passphrase' : null;
      }
      SSHKeyPair.fromPem(v.trim());
      return null;
    } catch (_) {
      return 'Bukan private key yang dikenali';
    }
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final address = _address.text.trim();
    final port = int.parse(_port.text);
    final old = widget.host;
    // Alamat baru berarti server lain, jadi sidik jari lama tidak berlaku.
    final sameServer = old?.address == address && old?.port == port;
    Navigator.pop(
      context,
      Host(
        id: old?.id ?? randomId(),
        label: _label.text.trim().isEmpty ? address : _label.text.trim(),
        address: address,
        port: port,
        username: _username.text.trim(),
        password: _password.text,
        privateKey: _key.text.trim(),
        passphrase: _passphrase.text,
        fingerprint: sameServer ? _fingerprint : '',
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label, {
    bool secret = false,
    int lines = 1,
    String? Function(String?)? validator,
  }) => TextFormField(
    controller: c,
    obscureText: secret,
    minLines: lines,
    maxLines: lines,
    validator: validator,
    decoration: InputDecoration(labelText: label),
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.host == null ? 'Host baru' : 'Ubah host'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                _field(_label, 'Nama (opsional)'),
                _field(_address, 'Alamat atau IP', validator: _required),
                _field(
                  _port,
                  'Port',
                  validator: (v) {
                    final n = int.tryParse(v ?? '');
                    return n == null || n < 1 || n > 65535
                        ? 'Port 1 sampai 65535'
                        : null;
                  },
                ),
                _field(_username, 'Username', validator: _required),
                _field(_password, 'Password (opsional)', secret: true),
                _field(
                  _key,
                  'Private key (opsional, tempel isinya)',
                  lines: 4,
                  validator: _checkKey,
                ),
                _field(_passphrase, 'Passphrase key', secret: true),
                if (_fingerprint.isNotEmpty)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sidik jari server'),
                    subtitle: Text(_fingerprint),
                    trailing: TextButton(
                      onPressed: () => setState(() => _fingerprint = ''),
                      child: const Text('Hapus'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Simpan')),
      ],
    );
  }
}
