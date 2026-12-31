import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import 'strings.dart';
import 'terminal_page.dart';

/// Tombol yang tidak ada di keyboard HP, tepat di atas keyboard.
class KeyBar extends StatelessWidget {
  const KeyBar(
    this.session, {
    super.key,
    required this.keyboardOpen,
    // SLOT-03 parameter
    this.onSnippets,
  });

  final Session session;
  final bool keyboardOpen;

  // SLOT-03 panggilan
  final VoidCallback? onSnippets;

  void _toggleKeyboard() =>
      keyboardOpen ? session.input.hide() : session.input.show();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final s = session;
      if (s.status != SessionStatus.connected) return const SizedBox.shrink();
      _Key key(String label, TerminalKey k, {IconData? icon, String? name}) =>
          _Key(
            label: label,
            name: name ?? label,
            icon: icon,
            repeat: icon != null,
            onTap: () => s.press(k),
          );
      _Key text(String t) => _Key(label: t, name: t, onTap: () => s.type(t));
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  children: [
                    key('Esc', TerminalKey.escape),
                    key('Tab', TerminalKey.tab),
                    _Key(
                      label: 'Ctrl',
                      name: 'Ctrl',
                      sticky: s.ctrl,
                      onTap: s.toggleCtrl,
                      onLongPress: () => s.toggleCtrl(lock: true),
                    ),
                    _Key(
                      label: '^C',
                      name: context.tr.interrupt,
                      onTap: () => s.type('\x03'),
                    ),
                    key(
                      '',
                      TerminalKey.arrowUp,
                      icon: Icons.keyboard_arrow_up,
                      name: context.tr.arrowUp,
                    ),
                    key(
                      '',
                      TerminalKey.arrowDown,
                      icon: Icons.keyboard_arrow_down,
                      name: context.tr.arrowDown,
                    ),
                    key(
                      '',
                      TerminalKey.arrowLeft,
                      icon: Icons.keyboard_arrow_left,
                      name: context.tr.arrowLeft,
                    ),
                    key(
                      '',
                      TerminalKey.arrowRight,
                      icon: Icons.keyboard_arrow_right,
                      name: context.tr.arrowRight,
                    ),
                    for (final t in ['/', '-', '|', '~', '_', r'$', '&'])
                      text(t),
                    _Key(
                      label: 'Alt',
                      name: 'Alt',
                      sticky: s.alt,
                      onTap: s.toggleAlt,
                      onLongPress: () => s.toggleAlt(lock: true),
                    ),
                    key('Home', TerminalKey.home),
                    key('End', TerminalKey.end),
                    key('PgUp', TerminalKey.pageUp),
                    key('PgDn', TerminalKey.pageDown),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              // SLOT-03 tombol
              if (onSnippets != null)
                _Key(
                  label: '',
                  name: context.tr.savedCommands,
                  icon: Icons.playlist_play,
                  onTap: onSnippets!,
                ),
              _Key(
                label: '',
                name: context.tr.paste,
                icon: Icons.paste,
                onTap: s.paste,
              ),
              _Key(
                label: '',
                name: keyboardOpen
                    ? context.tr.closeKeyboard
                    : context.tr.openKeyboard,
                icon: keyboardOpen
                    ? Icons.keyboard_hide_outlined
                    : Icons.keyboard_outlined,
                onTap: _toggleKeyboard,
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Key extends StatefulWidget {
  const _Key({
    required this.label,
    required this.name,
    required this.onTap,
    this.icon,
    this.onLongPress,
    this.sticky = Sticky.off,
    this.repeat = false,
  });

  final String label, name;
  final IconData? icon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Sticky sticky;

  /// Tahan untuk mengulang, dipakai tombol panah.
  final bool repeat;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _stop() => _timer?.cancel();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final on = widget.sticky != Sticky.off;
    final locked = widget.sticky == Sticky.locked;
    final color = on ? c.onPrimary : c.onSurface;
    return Semantics(
      button: true,
      selected: on,
      label: locked ? context.tr.keyLocked(widget.name) : widget.name,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Material(
          color: on ? c.primary : c.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          child: GestureDetector(
            onLongPressStart: widget.repeat
                ? (_) => _timer = Timer.periodic(
                    const Duration(milliseconds: 60),
                    (_) => widget.onTap(),
                  )
                : null,
            onLongPressEnd: widget.repeat ? (_) => _stop() : null,
            onLongPressCancel: widget.repeat ? _stop : null,
            child: InkWell(
              // Fokus harus tetap di terminal supaya keyboard tidak tertutup.
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onTap();
              },
              onLongPress: widget.onLongPress,
              child: Container(
                constraints: const BoxConstraints(minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                child: widget.icon != null
                    ? Icon(widget.icon, size: 22, color: color)
                    : Text(
                        locked ? '${widget.label} ●' : widget.label,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
