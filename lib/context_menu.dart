import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Satu baris pada menu klik kanan.
sealed class ContextMenuEntry {
  const ContextMenuEntry();
}

/// Garis pemisah antar kelompok pilihan di menu klik kanan.
class ContextMenuDivider extends ContextMenuEntry {
  const ContextMenuDivider();
}

/// Pilihan yang bisa diklik pada menu klik kanan.
class ContextMenuItem extends ContextMenuEntry {
  const ContextMenuItem({
    required this.label,
    this.icon,
    this.shortcut = '',
    this.enabled = true,
    this.danger = false,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final String shortcut;
  final bool enabled;
  final bool danger;
  final VoidCallback? onTap;
}

VoidCallback? _activeDismiss;

/// Menutup menu klik kanan yang sedang terbuka, bila ada.
void dismissFastContextMenu() => _activeDismiss?.call();

ThemeData _resolveTheme(BuildContext context) {
  if (context.findAncestorWidgetOfExactType<Theme>() != null) {
    return Theme.of(context);
  }
  // Aplikasi utama masih memakai Theme dari flutter/material.dart.
  final fg =
      DefaultTextStyle.of(context).style.color ?? IconTheme.of(context).color;
  final isDark = fg != null
      ? fg.computeLuminance() > 0.5
      : MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  return ThemeData(
    colorScheme: isDark
        ? const ColorScheme.dark(
            error: Color(0xFFFF8A80),
            onSurface: Color(0xFFE8EAF0),
            onSurfaceVariant: Color(0xFFA5ACBD),
            surfaceContainerHigh: Color(0xFF242A3A),
            outlineVariant: Color(0xFF2D3447),
          )
        : const ColorScheme.light(
            error: Color(0xFFB3261E),
            onSurface: Color(0xFF181C27),
            onSurfaceVariant: Color(0xFF555E72),
            surfaceContainerHigh: Color(0xFFEBEEF5),
            outlineVariant: Color(0xFFD5DAE5),
          ),
  );
}

/// Menampilkan menu klik kanan langsung di overlay tanpa mengambil fokus.
void showFastContextMenu({
  required BuildContext context,
  required Offset position,
  required List<ContextMenuEntry> items,
  VoidCallback? onDismiss,
}) {
  dismissFastContextMenu();

  final overlay = Overlay.of(context, rootOverlay: true);
  final overlayBox = overlay.context.findRenderObject() as RenderBox?;
  final anchor = overlayBox == null
      ? position
      : overlayBox.globalToLocal(position);
  final theme = _resolveTheme(context);
  final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;

  late final OverlayEntry entry;
  var closed = false;
  bool Function(KeyEvent)? keyHandler;

  void detachKeyboard() {
    final handler = keyHandler;
    if (handler != null) {
      HardwareKeyboard.instance.removeHandler(handler);
      keyHandler = null;
    }
  }

  void close() {
    if (closed) return;
    closed = true;
    if (_activeDismiss == close) _activeDismiss = null;
    detachKeyboard();
    entry.remove();
    entry.dispose();
    onDismiss?.call();
  }

  _activeDismiss = close;
  entry = OverlayEntry(
    builder: (_) => Directionality(
      textDirection: direction,
      child: Theme(
        data: theme,
        child: _FastContextMenu(
          anchor: anchor,
          items: items,
          onClose: close,
          onRegisterKeyHandler: (handler) {
            if (closed) return;
            detachKeyboard();
            keyHandler = handler;
            HardwareKeyboard.instance.addHandler(handler);
          },
          onUnregisterKeyHandler: () {
            detachKeyboard();
            if (_activeDismiss == close) _activeDismiss = null;
          },
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

class _FastContextMenu extends StatefulWidget {
  const _FastContextMenu({
    required this.anchor,
    required this.items,
    required this.onClose,
    required this.onRegisterKeyHandler,
    required this.onUnregisterKeyHandler,
  });

  final Offset anchor;
  final List<ContextMenuEntry> items;
  final VoidCallback onClose;
  final void Function(bool Function(KeyEvent) handler) onRegisterKeyHandler;
  final VoidCallback onUnregisterKeyHandler;

  @override
  State<_FastContextMenu> createState() => _FastContextMenuState();
}

class _FastContextMenuState extends State<_FastContextMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 75),
  )..forward();
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 0.96,
    end: 1.0,
  ).animate(_opacity);

  int? _highlighted;

  @override
  void initState() {
    super.initState();
    widget.onRegisterKeyHandler(_onKeyEvent);
  }

  @override
  void dispose() {
    widget.onUnregisterKeyHandler();
    _controller.dispose();
    super.dispose();
  }

  void _activate(ContextMenuItem item) {
    if (!item.enabled) return;
    widget.onClose();
    item.onTap?.call();
  }

  void _moveHighlight(int delta) {
    final enabled = [
      for (var i = 0; i < widget.items.length; i++)
        if (widget.items[i] case final ContextMenuItem item when item.enabled)
          i,
    ];
    if (enabled.isEmpty) return;
    final current = _highlighted == null ? -1 : enabled.indexOf(_highlighted!);
    final next = current == -1
        ? (delta > 0 ? enabled.first : enabled.last)
        : enabled[(current + delta) % enabled.length];
    setState(() => _highlighted = next);
  }

  bool _onKeyEvent(KeyEvent event) {
    final key = event.logicalKey;
    final isNavKey =
        key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (!isNavKey) return false;
    if (event is KeyUpEvent) return true;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;

    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) widget.onClose();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveHighlight(1);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveHighlight(-1);
      return true;
    }
    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      final idx = _highlighted;
      if (idx != null && idx >= 0 && idx < widget.items.length) {
        if (widget.items[idx] case final ContextMenuItem item
            when item.enabled) {
          _activate(item);
        }
      }
      return true;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => widget.onClose(),
          ),
        ),
        CustomSingleChildLayout(
          delegate: _MenuLayoutDelegate(widget.anchor),
          child: RepaintBoundary(
            child: FadeTransition(
              opacity: _opacity,
              child: ScaleTransition(
                scale: _scale,
                alignment: Alignment.topLeft,
                child: Material(
                  color: c.surfaceContainerHigh,
                  elevation: 6,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: c.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: IntrinsicWidth(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < widget.items.length; i++)
                            switch (widget.items[i]) {
                              ContextMenuDivider() => Divider(
                                height: 9,
                                thickness: 1,
                                color: c.outlineVariant,
                              ),
                              final ContextMenuItem item => _MenuRow(
                                item: item,
                                highlighted: _highlighted == i,
                                onHover: (hovered) {
                                  if (!item.enabled) return;
                                  if (hovered) {
                                    if (_highlighted != i) {
                                      setState(() => _highlighted = i);
                                    }
                                  } else if (_highlighted == i) {
                                    setState(() => _highlighted = null);
                                  }
                                },
                                onTap: () => _activate(item),
                              ),
                            },
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.item,
    required this.highlighted,
    required this.onHover,
    required this.onTap,
  });

  final ContextMenuItem item;
  final bool highlighted;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final baseColor = item.danger ? c.error : c.onSurface;
    final fg = item.enabled ? baseColor : baseColor.withValues(alpha: 0.38);
    final shortcutColor = item.enabled
        ? (item.danger ? c.error.withValues(alpha: 0.8) : c.onSurfaceVariant)
        : c.onSurfaceVariant.withValues(alpha: 0.38);
    final highlightColor = (item.danger ? c.error : c.onSurface).withValues(
      alpha: 0.08,
    );

    return MouseRegion(
      cursor: item.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: Material(
        color: highlighted && item.enabled
            ? highlightColor
            : Colors.transparent,
        child: InkWell(
          canRequestFocus: false,
          hoverColor: Colors.transparent,
          splashColor: highlightColor,
          highlightColor: highlightColor,
          onTap: item.enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (item.icon != null) ...[
                  Icon(item.icon, size: 18, color: fg),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(color: fg),
                  ),
                ),
                if (item.shortcut.isNotEmpty) ...[
                  const SizedBox(width: 16),
                  Text(
                    item.shortcut,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: shortcutColor,
                    ),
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

class _MenuLayoutDelegate extends SingleChildLayoutDelegate {
  const _MenuLayoutDelegate(this.anchor);

  static const _margin = 8.0;
  static const _minWidth = 200.0;
  static const _maxWidth = 280.0;

  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxAvailW = math.max(0.0, constraints.maxWidth - _margin * 2);
    final maxAvailH = math.max(0.0, constraints.maxHeight - _margin * 2);
    final minW = math.min(_minWidth, maxAvailW);
    final maxW = math.min(_maxWidth, maxAvailW).clamp(minW, maxAvailW);
    return BoxConstraints(
      minWidth: minW,
      maxWidth: maxW,
      minHeight: 0,
      maxHeight: maxAvailH,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var dx = anchor.dx;
    var dy = anchor.dy;
    if (dx + childSize.width > size.width - _margin &&
        anchor.dx - childSize.width >= _margin) {
      dx = anchor.dx - childSize.width;
    }
    if (dy + childSize.height > size.height - _margin &&
        anchor.dy - childSize.height >= _margin) {
      dy = anchor.dy - childSize.height;
    }
    final maxX = math.max(_margin, size.width - _margin - childSize.width);
    final maxY = math.max(_margin, size.height - _margin - childSize.height);
    return Offset(
      dx.clamp(_margin, maxX).toDouble(),
      dy.clamp(_margin, maxY).toDouble(),
    );
  }

  @override
  bool shouldRelayout(covariant _MenuLayoutDelegate oldDelegate) =>
      oldDelegate.anchor != anchor;
}
