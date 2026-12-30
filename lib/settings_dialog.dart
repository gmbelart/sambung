import 'package:flutter/material.dart';

import 'prefs.dart';
import 'quick_unlock.dart';
import 'recovery_dialog.dart';
import 'terminal_page.dart';
import 'theme.dart';
import 'vault.dart';

/// Pengaturan tampilan. Semua perubahan langsung berlaku.
class SettingsDialog extends StatelessWidget {
  const SettingsDialog(this.prefs, {super.key, this.quick, this.vault});

  final Prefs prefs;
  final QuickUnlock? quick;
  final Vault? vault;

  static final _shortcuts = [
    ('Cari sesi, host, atau perintah', '${appKeys}K'),
    ('Terminal lokal baru', '${appKeys}T'),
    ('Daftar host', hostKeys),
    ('Tutup sesi', '${appKeys}W'),
    ('Pindah sesi', 'Ctrl+Tab'),
    ('Ke sesi nomor 1 sampai 9', '${isMac ? 'Cmd' : 'Alt'}+1 ... 9'),
    ('Salin dan tempel', '${appKeys}C / V'),
    ('Ukuran huruf', '${isMac ? 'Cmd' : 'Ctrl'}+ +  /  -  /  0'),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      final text = Theme.of(context).textTheme;
      final t = terminalThemes[prefs.terminalTheme]!;
      return AlertDialog(
        title: const Text('Pengaturan'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text('Aplikasi', style: text.titleSmall),
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('Ikut sistem'),
                    ),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Gelap')),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('Terang'),
                    ),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (v) => prefs.themeMode = v.first,
                ),
                const SizedBox(height: 4),
                Text('Warna terminal', style: text.titleSmall),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    for (final name in terminalThemes.keys)
                      ButtonSegment(value: name, label: Text(name)),
                  ],
                  selected: {prefs.terminalTheme},
                  onSelectionChanged: (v) => prefs.terminalTheme = v.first,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text('Ukuran huruf', style: text.titleSmall),
                    ),
                    IconButton(
                      tooltip: 'Kecilkan huruf',
                      icon: const Icon(Icons.remove),
                      onPressed: () => prefs.fontSize -= 1,
                    ),
                    Text(prefs.fontSize.toStringAsFixed(0)),
                    IconButton(
                      tooltip: 'Besarkan huruf',
                      icon: const Icon(Icons.add),
                      onPressed: () => prefs.fontSize += 1,
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'root@server',
                          style: TextStyle(color: t.green),
                        ),
                        const TextSpan(text: ':'),
                        TextSpan(
                          text: '~',
                          style: TextStyle(color: t.blue),
                        ),
                        const TextSpan(text: r'$ uptime'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontFamilyFallback: monoFallback,
                      fontSize: prefs.fontSize,
                      color: t.foreground,
                    ),
                  ),
                ),
                if (quick != null && quick!.supported && vault != null)
                  _QuickUnlockSwitch(quick!, vault!),
                if (vault != null) RecoveryTile(vault!),
                if (isTouch)
                  const Text(
                    'Di terminal, cubit dengan dua jari untuk mengubah ukuran '
                    'huruf. Tekan lama untuk memilih teks.',
                  )
                else ...[
                  const SizedBox(height: 4),
                  Text('Pintasan keyboard', style: text.titleSmall),
                  for (final (what, keys) in _shortcuts)
                    Row(
                      spacing: 12,
                      children: [
                        Expanded(child: Text(what)),
                        Text(
                          keys,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontFamilyFallback: monoFallback,
                          ),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Selesai'),
          ),
        ],
      );
    },
  );
}

class _QuickUnlockSwitch extends StatefulWidget {
  const _QuickUnlockSwitch(this.quick, this.vault);

  final QuickUnlock quick;
  final Vault vault;

  @override
  State<_QuickUnlockSwitch> createState() => _QuickUnlockSwitchState();
}

class _QuickUnlockSwitchState extends State<_QuickUnlockSwitch> {
  bool _busy = false;
  String? _error;

  Future<void> _set(bool on) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await (on ? widget.quick.enable(widget.vault) : widget.quick.disable());
    } on QuickUnlockCancelled {
      // Batal: sakelarnya tetap seperti semula.
    } on QuickUnlockFailed catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(widget.quick.label),
    subtitle: Text(
      _error ?? widget.quick.explanation,
      style: _error == null
          ? null
          : TextStyle(color: Theme.of(context).colorScheme.error),
    ),
    value: widget.quick.enabled,
    onChanged: _busy ? null : _set,
  );
}
