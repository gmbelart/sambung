import 'package:flutter/material.dart';

import 'prefs.dart';
import 'terminal_page.dart';
import 'theme.dart';

/// Pengaturan tampilan. Semua perubahan langsung berlaku.
class SettingsDialog extends StatelessWidget {
  const SettingsDialog(this.prefs, {super.key});

  final Prefs prefs;

  static final _shortcuts = [
    ('Cari sesi, host, atau perintah', '${appKeys}K'),
    ('Sambungan baru', '${appKeys}T'),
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
        title: const Text('Tampilan'),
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
