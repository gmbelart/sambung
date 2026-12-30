import 'package:flutter/widgets.dart';

import 'terminal_page.dart';

/// Pilihan susunan panel bawaan untuk satu tab.
enum PanePreset { twoHorizontal, twoVertical, three, fourGrid }

/// Arah perpindahan fokus antarpanel dalam satu tab.
enum MoveDirection { left, right, up, down }

/// Simpul pohon tata letak panel dalam satu tab.
sealed class PaneNode {
  const PaneNode();

  List<Session> get sessions;
  int get count;
  bool contains(Session session);

  PaneNode split(Session target, Axis axis, Session added);
  PaneNode? remove(Session target);
  PaneNode resize(PaneSplit target, double ratio);
  PaneNode clone(Session Function(Session) cloneSession);
  Map<Session, Rect> layoutRects([
    Rect bounds = const Rect.fromLTWH(0, 0, 1, 1),
  ]);
}

/// Daun pohon yang berisi satu sesi terminal.
class PaneLeaf extends PaneNode {
  const PaneLeaf(this.session);

  final Session session;

  @override
  List<Session> get sessions => [session];

  @override
  int get count => 1;

  @override
  bool contains(Session session) => this.session == session;

  @override
  PaneNode split(Session target, Axis axis, Session added) {
    if (session != target) return this;
    return PaneSplit(axis: axis, first: this, second: PaneLeaf(added));
  }

  @override
  PaneNode? remove(Session target) => session == target ? null : this;

  @override
  PaneNode resize(PaneSplit target, double ratio) => this;

  @override
  PaneNode clone(Session Function(Session) cloneSession) =>
      PaneLeaf(cloneSession(session));

  @override
  Map<Session, Rect> layoutRects([
    Rect bounds = const Rect.fromLTWH(0, 0, 1, 1),
  ]) => {session: bounds};
}

/// Simpul belah yang membagi ruang menjadi dua anak secara mendatar atau tegak.
class PaneSplit extends PaneNode {
  PaneSplit({
    required this.axis,
    required this.first,
    required this.second,
    double ratio = 0.5,
  }) : ratio = ratio.clamp(0.15, 0.85).toDouble(),
       _id = Object();

  PaneSplit._(
    this._id, {
    required this.axis,
    required this.first,
    required this.second,
    required double ratio,
  }) : ratio = ratio.clamp(0.15, 0.85).toDouble();

  final Axis axis;
  final PaneNode first;
  final PaneNode second;
  final double ratio;
  // Dipertahankan lintas pembaruan rasio agar drag beruntun dalam satu frame
  // tetap mengenai simpul yang sama.
  final Object _id;

  @override
  List<Session> get sessions => [...first.sessions, ...second.sessions];

  @override
  int get count => first.count + second.count;

  @override
  bool contains(Session session) =>
      first.contains(session) || second.contains(session);

  @override
  PaneNode split(Session target, Axis axis, Session added) {
    final nextFirst = first.split(target, axis, added);
    if (!identical(nextFirst, first)) {
      return PaneSplit._(
        _id,
        axis: this.axis,
        first: nextFirst,
        second: second,
        ratio: ratio,
      );
    }
    final nextSecond = second.split(target, axis, added);
    if (!identical(nextSecond, second)) {
      return PaneSplit._(
        _id,
        axis: this.axis,
        first: first,
        second: nextSecond,
        ratio: ratio,
      );
    }
    return this;
  }

  @override
  PaneNode? remove(Session target) {
    final nextFirst = first.remove(target);
    final nextSecond = second.remove(target);
    if (nextFirst == null) return nextSecond;
    if (nextSecond == null) return nextFirst;
    if (identical(nextFirst, first) && identical(nextSecond, second)) {
      return this;
    }
    return PaneSplit._(
      _id,
      axis: axis,
      first: nextFirst,
      second: nextSecond,
      ratio: ratio,
    );
  }

  @override
  PaneNode resize(PaneSplit target, double ratio) {
    if (_id == target._id) {
      return PaneSplit._(
        _id,
        axis: axis,
        first: first,
        second: second,
        ratio: ratio,
      );
    }
    final nextFirst = first.resize(target, ratio);
    final nextSecond = second.resize(target, ratio);
    if (identical(nextFirst, first) && identical(nextSecond, second)) {
      return this;
    }
    return PaneSplit._(
      _id,
      axis: axis,
      first: nextFirst,
      second: nextSecond,
      ratio: this.ratio,
    );
  }

  @override
  PaneNode clone(Session Function(Session) cloneSession) => PaneSplit(
    axis: axis,
    first: first.clone(cloneSession),
    second: second.clone(cloneSession),
    ratio: ratio,
  );

  @override
  Map<Session, Rect> layoutRects([
    Rect bounds = const Rect.fromLTWH(0, 0, 1, 1),
  ]) {
    final Rect firstBounds;
    final Rect secondBounds;
    if (axis == Axis.horizontal) {
      final w1 = bounds.width * ratio;
      firstBounds = Rect.fromLTWH(bounds.left, bounds.top, w1, bounds.height);
      secondBounds = Rect.fromLTWH(
        bounds.left + w1,
        bounds.top,
        bounds.width - w1,
        bounds.height,
      );
    } else {
      final h1 = bounds.height * ratio;
      firstBounds = Rect.fromLTWH(bounds.left, bounds.top, bounds.width, h1);
      secondBounds = Rect.fromLTWH(
        bounds.left,
        bounds.top + h1,
        bounds.width,
        bounds.height - h1,
      );
    }
    return {
      ...first.layoutRects(firstBounds),
      ...second.layoutRects(secondBounds),
    };
  }
}

/// Satu tab ruang kerja yang menampung satu atau banyak panel terminal.
class WorkspaceTab {
  WorkspaceTab(Session initial) : root = PaneLeaf(initial), focused = initial;

  WorkspaceTab.tree({required this.root, required this.focused})
    : assert(root.contains(focused));

  final key = GlobalKey();
  PaneNode root;
  Session focused;

  List<Session> get sessions => root.sessions;
  int get count => root.count;
  bool get isSplit => root is PaneSplit;

  void split(Session target, Axis axis, Session added) {
    final next = root.split(target, axis, added);
    if (identical(next, root)) return;
    root = next;
    focused = added;
  }

  /// Menghapus [target]. Mengembalikan `true` bila tab menjadi kosong.
  bool remove(Session target) {
    if (!root.contains(target)) return false;
    final oldRects = focused == target ? root.layoutRects() : null;
    final next = root.remove(target);
    if (next == null) return true;
    root = next;
    if (!next.contains(focused)) {
      final remaining = next.sessions;
      if (oldRects != null && oldRects.containsKey(target)) {
        final targetCenter = oldRects[target]!.center;
        remaining.sort((a, b) {
          final da = (oldRects[a]!.center - targetCenter).distanceSquared;
          final db = (oldRects[b]!.center - targetCenter).distanceSquared;
          return da.compareTo(db);
        });
      }
      focused = remaining.first;
    }
    return false;
  }

  void resize(PaneSplit split, double ratio) {
    root = root.resize(split, ratio);
  }

  /// Menata ulang panel ke susunan [preset] tanpa menghapus sesi yang ada.
  bool applyPreset(PanePreset preset, Session Function() create) {
    final target = switch (preset) {
      PanePreset.twoHorizontal || PanePreset.twoVertical => 2,
      PanePreset.three => 3,
      PanePreset.fourGrid => 4,
    };
    final list = sessions;
    if (list.length > target) return false;
    while (list.length < target) {
      list.add(create());
    }
    root = switch (preset) {
      PanePreset.twoHorizontal => PaneSplit(
        axis: Axis.horizontal,
        first: PaneLeaf(list[0]),
        second: PaneLeaf(list[1]),
      ),
      PanePreset.twoVertical => PaneSplit(
        axis: Axis.vertical,
        first: PaneLeaf(list[0]),
        second: PaneLeaf(list[1]),
      ),
      PanePreset.three => PaneSplit(
        axis: Axis.horizontal,
        first: PaneLeaf(list[0]),
        second: PaneSplit(
          axis: Axis.vertical,
          first: PaneLeaf(list[1]),
          second: PaneLeaf(list[2]),
        ),
      ),
      PanePreset.fourGrid => PaneSplit(
        axis: Axis.vertical,
        first: PaneSplit(
          axis: Axis.horizontal,
          first: PaneLeaf(list[0]),
          second: PaneLeaf(list[1]),
        ),
        second: PaneSplit(
          axis: Axis.horizontal,
          first: PaneLeaf(list[2]),
          second: PaneLeaf(list[3]),
        ),
      ),
    };
    return true;
  }

  PaneNode cloneTree(Session Function(Session) clone) => root.clone(clone);

  /// Menemukan panel tetangga terdekat di arah [dir] dari panel aktif.
  Session? neighbor(MoveDirection dir) {
    final rects = root.layoutRects();
    final cur = rects[focused];
    if (cur == null) return null;
    const eps = 1e-6;

    final candidates =
        <({Session session, double primary, double perp, double overlap})>[];
    for (final entry in rects.entries) {
      if (entry.key == focused) continue;
      final r = entry.value;
      final double primary;
      final double perp;
      final double overlap;
      switch (dir) {
        case MoveDirection.left:
          if (r.right > cur.left + eps) continue;
          primary = cur.left - r.right;
          perp = (cur.center.dy - r.center.dy).abs();
          overlap = _overlap(cur.top, cur.bottom, r.top, r.bottom);
        case MoveDirection.right:
          if (r.left < cur.right - eps) continue;
          primary = r.left - cur.right;
          perp = (cur.center.dy - r.center.dy).abs();
          overlap = _overlap(cur.top, cur.bottom, r.top, r.bottom);
        case MoveDirection.up:
          if (r.bottom > cur.top + eps) continue;
          primary = cur.top - r.bottom;
          perp = (cur.center.dx - r.center.dx).abs();
          overlap = _overlap(cur.left, cur.right, r.left, r.right);
        case MoveDirection.down:
          if (r.top < cur.bottom - eps) continue;
          primary = r.top - cur.bottom;
          perp = (cur.center.dx - r.center.dx).abs();
          overlap = _overlap(cur.left, cur.right, r.left, r.right);
      }
      candidates.add((
        session: entry.key,
        primary: primary < 0 ? 0 : primary,
        perp: perp,
        overlap: overlap,
      ));
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final aOver = a.overlap > eps;
      final bOver = b.overlap > eps;
      if (aOver != bOver) return aOver ? -1 : 1;
      final pCmp = (a.primary - b.primary).abs() < eps
          ? 0
          : a.primary.compareTo(b.primary);
      if (pCmp != 0) return pCmp;
      final perpCmp = (a.perp - b.perp).abs() < eps
          ? 0
          : a.perp.compareTo(b.perp);
      if (perpCmp != 0) return perpCmp;
      return b.overlap.compareTo(a.overlap);
    });
    return candidates.first.session;
  }

  static double _overlap(double a0, double a1, double b0, double b1) {
    final start = a0 > b0 ? a0 : b0;
    final end = a1 < b1 ? a1 : b1;
    return end > start ? end - start : 0;
  }
}

/// Merender pohon [PaneNode] menjadi panel bersarang dengan pembatas geser.
class SplitPaneView extends StatelessWidget {
  const SplitPaneView({
    super.key,
    required this.node,
    required this.dividerColor,
    required this.activeDividerColor,
    required this.onResize,
    required this.paneBuilder,
  });

  static const _dividerExtent = 6.0;

  final PaneNode node;
  final Color dividerColor;
  final Color activeDividerColor;
  final void Function(PaneSplit split, double ratio) onResize;
  final Widget Function(BuildContext context, Session session) paneBuilder;

  @override
  Widget build(BuildContext context) {
    switch (node) {
      case PaneLeaf(:final session):
        return paneBuilder(context, session);
      case final PaneSplit split:
        final isHorizontal = split.axis == Axis.horizontal;
        final firstFlex = (split.ratio * 1000).round().clamp(1, 999);
        final secondFlex = ((1 - split.ratio) * 1000).round().clamp(1, 999);
        return LayoutBuilder(
          builder: (context, constraints) {
            final total = isHorizontal
                ? constraints.maxWidth
                : constraints.maxHeight;
            final available = total - _dividerExtent;
            final children = [
              Expanded(
                flex: firstFlex,
                child: SplitPaneView(
                  node: split.first,
                  dividerColor: dividerColor,
                  activeDividerColor: activeDividerColor,
                  onResize: onResize,
                  paneBuilder: paneBuilder,
                ),
              ),
              _SplitDivider(
                axis: split.axis,
                ratio: split.ratio,
                available: available,
                dividerColor: dividerColor,
                activeDividerColor: activeDividerColor,
                onRatioChanged: (ratio) => onResize(split, ratio),
              ),
              Expanded(
                flex: secondFlex,
                child: SplitPaneView(
                  node: split.second,
                  dividerColor: dividerColor,
                  activeDividerColor: activeDividerColor,
                  onResize: onResize,
                  paneBuilder: paneBuilder,
                ),
              ),
            ];
            return isHorizontal
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  );
          },
        );
    }
  }
}

class _SplitDivider extends StatefulWidget {
  const _SplitDivider({
    required this.axis,
    required this.ratio,
    required this.available,
    required this.dividerColor,
    required this.activeDividerColor,
    required this.onRatioChanged,
  });

  final Axis axis;
  final double ratio;
  final double available;
  final Color dividerColor;
  final Color activeDividerColor;
  final ValueChanged<double> onRatioChanged;

  @override
  State<_SplitDivider> createState() => _SplitDividerState();
}

class _SplitDividerState extends State<_SplitDivider> {
  bool _hovered = false;
  bool _dragging = false;
  double? _dragRatio;

  bool get _isHorizontal => widget.axis == Axis.horizontal;

  void _startDrag() {
    setState(() {
      _dragging = true;
      _dragRatio = widget.ratio;
    });
  }

  void _updateDrag(double delta) {
    if (widget.available <= 0) return;
    final current = _dragRatio ?? widget.ratio;
    final next = (current + delta / widget.available)
        .clamp(0.15, 0.85)
        .toDouble();
    _dragRatio = next;
    widget.onRatioChanged(next);
  }

  void _endDrag() {
    if (!_dragging && _dragRatio == null) return;
    setState(() {
      _dragging = false;
      _dragRatio = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _dragging;
    final lineThickness = active ? 2.0 : 1.0;
    final color = active ? widget.activeDividerColor : widget.dividerColor;
    return MouseRegion(
      cursor: _isHorizontal
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => widget.onRatioChanged(0.5),
        onHorizontalDragStart: _isHorizontal ? (_) => _startDrag() : null,
        onHorizontalDragUpdate: _isHorizontal
            ? (d) => _updateDrag(d.delta.dx)
            : null,
        onHorizontalDragEnd: _isHorizontal ? (_) => _endDrag() : null,
        onHorizontalDragCancel: _isHorizontal ? _endDrag : null,
        onVerticalDragStart: _isHorizontal ? null : (_) => _startDrag(),
        onVerticalDragUpdate: _isHorizontal
            ? null
            : (d) => _updateDrag(d.delta.dy),
        onVerticalDragEnd: _isHorizontal ? null : (_) => _endDrag(),
        onVerticalDragCancel: _isHorizontal ? null : _endDrag,
        child: SizedBox(
          width: _isHorizontal ? SplitPaneView._dividerExtent : double.infinity,
          height: _isHorizontal
              ? double.infinity
              : SplitPaneView._dividerExtent,
          child: Center(
            child: SizedBox(
              width: _isHorizontal ? lineThickness : double.infinity,
              height: _isHorizontal ? double.infinity : lineThickness,
              child: ColoredBox(color: color),
            ),
          ),
        ),
      ),
    );
  }
}
