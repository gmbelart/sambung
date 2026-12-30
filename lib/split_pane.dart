import 'package:flutter/widgets.dart';

import 'terminal_page.dart';

/// Pilihan susunan panel bawaan untuk satu tab.
enum PanePreset { twoHorizontal, twoVertical, three, fourGrid }

/// Arah perpindahan fokus antarpanel dalam satu tab.
enum MoveDirection { left, right, up, down }

/// Sisi panel saat menjatuhkan tab yang diseret.
enum DropSide { left, right, top, bottom }

/// Isi satu panel daun: sesi terminal atau pemilih sesi inline.
sealed class PaneItem {
  FocusNode get focus;
}

/// Panel yang berisi satu sesi terminal aktif.
class SessionItem extends PaneItem {
  SessionItem(this.session);

  final Session session;

  @override
  FocusNode get focus => session.focus;
}

/// Panel kosong berisi pemilih sesi inline.
class PickerItem extends PaneItem {
  PickerItem();

  final key = GlobalKey();

  @override
  final focus = FocusNode();

  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    focus.dispose();
  }
}

/// Simpul pohon tata letak panel dalam satu tab.
sealed class PaneNode {
  const PaneNode();

  List<PaneItem> get items;
  List<Session> get sessions => [
    for (final i in items)
      if (i is SessionItem) i.session,
  ];
  int get count;
  bool contains(PaneItem item);
  SessionItem? findSession(Session session);

  PaneNode split(
    PaneItem target,
    Axis axis,
    PaneNode added, {
    bool insertFirst = false,
  });
  PaneNode replace(PaneItem target, PaneNode replacement);
  PaneNode? remove(PaneItem target);
  PaneNode resize(PaneSplit target, double ratio);
  PaneNode clone(PaneItem Function(PaneItem) cloneItem);
  Map<PaneItem, Rect> layoutRects([
    Rect bounds = const Rect.fromLTWH(0, 0, 1, 1),
  ]);
}

/// Daun pohon yang berisi satu [PaneItem].
class PaneLeaf extends PaneNode {
  const PaneLeaf(this.item);

  final PaneItem item;

  @override
  List<PaneItem> get items => [item];

  @override
  int get count => 1;

  @override
  bool contains(PaneItem item) => this.item == item;

  @override
  SessionItem? findSession(Session session) =>
      item is SessionItem && (item as SessionItem).session == session
      ? item as SessionItem
      : null;

  @override
  PaneNode split(
    PaneItem target,
    Axis axis,
    PaneNode added, {
    bool insertFirst = false,
  }) {
    if (item != target) return this;
    return insertFirst
        ? PaneSplit(axis: axis, first: added, second: this)
        : PaneSplit(axis: axis, first: this, second: added);
  }

  @override
  PaneNode replace(PaneItem target, PaneNode replacement) =>
      item == target ? replacement : this;

  @override
  PaneNode? remove(PaneItem target) => item == target ? null : this;

  @override
  PaneNode resize(PaneSplit target, double ratio) => this;

  @override
  PaneNode clone(PaneItem Function(PaneItem) cloneItem) =>
      PaneLeaf(cloneItem(item));

  @override
  Map<PaneItem, Rect> layoutRects([
    Rect bounds = const Rect.fromLTWH(0, 0, 1, 1),
  ]) => {item: bounds};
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
  List<PaneItem> get items => [...first.items, ...second.items];

  @override
  int get count => first.count + second.count;

  @override
  bool contains(PaneItem item) => first.contains(item) || second.contains(item);

  @override
  SessionItem? findSession(Session session) =>
      first.findSession(session) ?? second.findSession(session);

  @override
  PaneNode split(
    PaneItem target,
    Axis axis,
    PaneNode added, {
    bool insertFirst = false,
  }) {
    final nextFirst = first.split(
      target,
      axis,
      added,
      insertFirst: insertFirst,
    );
    if (!identical(nextFirst, first)) {
      return PaneSplit._(
        _id,
        axis: this.axis,
        first: nextFirst,
        second: second,
        ratio: ratio,
      );
    }
    final nextSecond = second.split(
      target,
      axis,
      added,
      insertFirst: insertFirst,
    );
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
  PaneNode replace(PaneItem target, PaneNode replacement) {
    final nextFirst = first.replace(target, replacement);
    if (!identical(nextFirst, first)) {
      return PaneSplit._(
        _id,
        axis: axis,
        first: nextFirst,
        second: second,
        ratio: ratio,
      );
    }
    final nextSecond = second.replace(target, replacement);
    if (!identical(nextSecond, second)) {
      return PaneSplit._(
        _id,
        axis: axis,
        first: first,
        second: nextSecond,
        ratio: ratio,
      );
    }
    return this;
  }

  @override
  PaneNode? remove(PaneItem target) {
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
  PaneNode clone(PaneItem Function(PaneItem) cloneItem) => PaneSplit(
    axis: axis,
    first: first.clone(cloneItem),
    second: second.clone(cloneItem),
    ratio: ratio,
  );

  @override
  Map<PaneItem, Rect> layoutRects([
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

/// Satu tab ruang kerja yang menampung satu atau banyak panel.
class WorkspaceTab {
  WorkspaceTab(Session initial) : this.item(SessionItem(initial));

  WorkspaceTab.item(PaneItem initial)
    : root = PaneLeaf(initial),
      focused = initial;

  WorkspaceTab.tree({required this.root, required this.focused})
    : assert(root.contains(focused));

  final key = GlobalKey();
  PaneNode root;
  PaneItem focused;

  List<PaneItem> get items => root.items;
  List<Session> get sessions => root.sessions;
  int get count => root.count;
  bool get isSplit => root is PaneSplit;
  Session? get focusedSession =>
      focused is SessionItem ? (focused as SessionItem).session : null;

  SessionItem? itemOf(Session session) => root.findSession(session);

  void split(
    PaneItem target,
    Axis axis,
    PaneItem added, {
    bool insertFirst = false,
  }) => splitWithNode(
    target,
    axis,
    PaneLeaf(added),
    insertFirst: insertFirst,
    nextFocus: added,
  );

  void splitWithNode(
    PaneItem target,
    Axis axis,
    PaneNode added, {
    bool insertFirst = false,
    PaneItem? nextFocus,
  }) {
    final next = root.split(target, axis, added, insertFirst: insertFirst);
    if (identical(next, root)) return;
    root = next;
    final candidate = nextFocus ?? added.items.first;
    focused = next.contains(candidate) ? candidate : next.items.first;
  }

  void replace(PaneItem target, PaneItem replacement) =>
      replaceWithNode(target, PaneLeaf(replacement), nextFocus: replacement);

  void replaceWithNode(
    PaneItem target,
    PaneNode replacement, {
    PaneItem? nextFocus,
  }) {
    final next = root.replace(target, replacement);
    if (identical(next, root)) return;
    root = next;
    if (target is PickerItem) target.dispose();
    final candidate = nextFocus ?? replacement.items.first;
    focused = next.contains(candidate) ? candidate : next.items.first;
  }

  /// Menghapus [target]. Mengembalikan `true` bila tab menjadi kosong.
  bool remove(PaneItem target, {bool disposePicker = true}) {
    if (!root.contains(target)) return false;
    final oldRects = focused == target ? root.layoutRects() : null;
    final next = root.remove(target);
    if (disposePicker && target is PickerItem) {
      target.dispose();
    }
    if (next == null) return true;
    root = next;
    if (!next.contains(focused)) {
      final remaining = next.items;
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

  bool removeSession(Session session) {
    final item = itemOf(session);
    if (item == null) return false;
    return remove(item);
  }

  void disposePickers() {
    for (final item in items) {
      if (item is PickerItem) item.dispose();
    }
  }

  void resize(PaneSplit split, double ratio) {
    root = root.resize(split, ratio);
  }

  /// Menata ulang panel ke susunan [preset] tanpa menghapus item yang ada.
  bool applyPreset(PanePreset preset, PaneItem Function() create) {
    final target = switch (preset) {
      PanePreset.twoHorizontal || PanePreset.twoVertical => 2,
      PanePreset.three => 3,
      PanePreset.fourGrid => 4,
    };
    final list = items;
    if (list.length > target) return false;
    PaneItem? firstAdded;
    while (list.length < target) {
      final item = create();
      firstAdded ??= item;
      list.add(item);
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
    if (firstAdded != null) focused = firstAdded;
    return true;
  }

  PaneNode cloneTree(PaneItem Function(PaneItem) clone) => root.clone(clone);

  /// Menemukan panel tetangga terdekat di arah [dir] dari panel aktif.
  PaneItem? neighbor(MoveDirection dir) {
    final rects = root.layoutRects();
    final cur = rects[focused];
    if (cur == null) return null;
    const eps = 1e-6;

    final candidates =
        <({PaneItem item, double primary, double perp, double overlap})>[];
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
        item: entry.key,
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
    return candidates.first.item;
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
  final Widget Function(BuildContext context, PaneItem item) paneBuilder;

  @override
  Widget build(BuildContext context) {
    switch (node) {
      case PaneLeaf(:final item):
        return paneBuilder(context, item);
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
