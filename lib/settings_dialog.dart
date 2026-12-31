import 'package:flutter/material.dart';

import 'prefs.dart';
import 'quick_unlock.dart';
import 'recovery_dialog.dart';
import 'strings.dart';
import 'terminal_page.dart';
import 'theme.dart';
import 'vault.dart';

/// Pengaturan tampilan. Semua perubahan langsung berlaku.
class SettingsDialog extends StatelessWidget {
  const SettingsDialog(this.prefs, {super.key, this.quick, this.vault});

  final Prefs prefs;
  final QuickUnlock? quick;
  final Vault? vault;

  static List<(String, String)> _shortcuts(Strings tr) => [
    (tr.searchCommands, '${appKeys}K'),
    (tr.newLocalTerminal, '${appKeys}T'),
    (tr.hostList, hostKeys),
    (tr.closeSession, '${appKeys}W'),
    (tr.splitRight, splitRightKeys),
    (tr.splitDown, splitDownKeys),
    (tr.switchPane, movePaneKeys),
    (tr.switchSession, 'Ctrl+Tab'),
    (tr.goToSession, '${isMac ? 'Cmd' : 'Alt'}+1 ... 9'),
    (tr.copyAndPaste, '${appKeys}C / V'),
    (tr.openLink, '$linkKeys+${tr.click}'),
    // SLOT-03 pintasan
    (tr.savedCommands, '${appKeys}S'),
    //
    // SLOT-04 pintasan
    (tr.searchInTerminal, '${appKeys}F'),
    //
    // SLOT-05 pintasan
    (tr.filesTitle, '${appKeys}O'),
    (tr.fontSize, '${isMac ? 'Cmd' : 'Ctrl'}+ +  /  -  /  0'),
  ];

  static String _colorName(String key, Strings tr) => switch (key) {
    'Malam' => tr.colorNight,
    'Hitam' => tr.colorBlack,
    'Terang' => tr.colorLight,
    _ => key,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      final tr = context.tr;
      final text = Theme.of(context).textTheme;
      final t = terminalThemes[prefs.terminalTheme]!;
      return AlertDialog(
        title: Text(tr.settings),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(tr.language, style: text.titleSmall),
                SegmentedButton<Language>(
                  showSelectedIcon: false,
                  segments: [
                    for (final l in Language.values)
                      ButtonSegment(value: l, label: Text(l.endonym)),
                  ],
                  selected: {prefs.language},
                  onSelectionChanged: (v) => prefs.language = v.first,
                ),
                const SizedBox(height: 4),
                Text(tr.appTheme, style: text.titleSmall),
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(tr.themeSystem),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(tr.themeDark),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(tr.themeLight),
                    ),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (v) => prefs.themeMode = v.first,
                ),
                const SizedBox(height: 4),
                Text(tr.terminalColors, style: text.titleSmall),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    for (final name in terminalThemes.keys)
                      ButtonSegment(
                        value: name,
                        label: Text(_colorName(name, tr)),
                      ),
                  ],
                  selected: {prefs.terminalTheme},
                  onSelectionChanged: (v) => prefs.terminalTheme = v.first,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(child: Text(tr.fontSize, style: text.titleSmall)),
                    IconButton(
                      tooltip: tr.smallerFont,
                      icon: const Icon(Icons.remove),
                      onPressed: () => prefs.fontSize -= 1,
                    ),
                    Text(prefs.fontSize.toStringAsFixed(0)),
                    IconButton(
                      tooltip: tr.largerFont,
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
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr.reconnectAuto),
                  subtitle: Text(tr.reconnectAutoHint),
                  value: prefs.autoReconnect,
                  onChanged: (v) => prefs.autoReconnect = v,
                ),
                if (quick != null && quick!.supported && vault != null)
                  _QuickUnlockSwitch(quick!, vault!),
                if (vault != null) RecoveryTile(vault!),
                if (isTouch)
                  Text(tr.touchHint)
                else ...[
                  const SizedBox(height: 4),
                  Text(tr.keyboardShortcuts, style: text.titleSmall),
                  for (final (what, keys) in _shortcuts(tr))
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
            child: Text(tr.done),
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
  Message? _error;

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
    title: Text(widget.quick.label(context.tr)),
    subtitle: Text(
      (_error ?? widget.quick.explanation)(context.tr),
      style: _error == null
          ? null
          : TextStyle(color: Theme.of(context).colorScheme.error),
    ),
    value: widget.quick.enabled,
    onChanged: _busy ? null : _set,
  );
}
