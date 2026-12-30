// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

/// FluffyChat's [AnimatedPositioned] for the call, with the small window
/// dragged wherever it's in the way least. It stays there for later calls
/// while s-comm is open, at the same place in proportion when the window
/// changes size.
class SCommCallPositioned extends StatefulWidget {
  /// Whether it's the small window, which can be dragged.
  final bool mini;
  final Duration duration;
  final Curve curve;
  final double? top, left, right, bottom, width, height;
  final Widget child;

  const SCommCallPositioned({
    super.key,
    required this.mini,
    required this.duration,
    required this.curve,
    this.top,
    this.left,
    this.right,
    this.bottom,
    this.width,
    this.height,
    required this.child,
  });

  /// Where it was dragged to: 0 to 1 across the room there is, from the top
  /// left. Null until it's dragged.
  static final placed = ValueNotifier<Offset?>(null);

  @override
  State<SCommCallPositioned> createState() => _SCommCallPositionedState();
}

class _SCommCallPositionedState extends State<SCommCallPositioned> {
  /// While dragging it follows the finger at once, without animating.
  bool _dragging = false;

  Size get _window => Size(widget.width ?? 0, widget.height ?? 0);

  /// The room it can move in.
  Size _room(Size screen) => Size(
    (screen.width - _window.width).clamp(0, double.infinity),
    (screen.height - _window.height).clamp(0, double.infinity),
  );

  /// Its top left corner, as FluffyChat puts it or where it was dragged.
  Offset _topLeft(Size screen) {
    final room = _room(screen);
    final placed = SCommCallPositioned.placed.value;
    if (placed != null) {
      return Offset(placed.dx * room.width, placed.dy * room.height);
    }
    return Offset(
      widget.left ?? screen.width - (widget.right ?? 0) - _window.width,
      widget.top ?? 0,
    );
  }

  void _drag(DragUpdateDetails details, Size screen) {
    final room = _room(screen);
    final at = _topLeft(screen) + details.delta;
    SCommCallPositioned.placed.value = Offset(
      room.width == 0 ? 0 : (at.dx / room.width).clamp(0, 1),
      room.height == 0 ? 0 : (at.dy / room.height).clamp(0, 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mini = widget.mini && widget.width != null && widget.height != null;
    if (!mini) {
      return AnimatedPositioned(
        duration: widget.duration,
        curve: widget.curve,
        top: widget.top,
        left: widget.left,
        right: widget.right,
        bottom: widget.bottom,
        width: widget.width,
        height: widget.height,
        child: widget.child,
      );
    }
    final screen = MediaQuery.sizeOf(context);
    return ValueListenableBuilder(
      valueListenable: SCommCallPositioned.placed,
      builder: (context, _, _) {
        final at = _topLeft(screen);
        return AnimatedPositioned(
          duration: _dragging ? Duration.zero : widget.duration,
          curve: widget.curve,
          top: at.dy,
          left: at.dx,
          width: widget.width,
          height: widget.height,
          child: MouseRegion(
            cursor: _dragging
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            child: GestureDetector(
              onPanStart: (_) => setState(() => _dragging = true),
              onPanUpdate: (details) => _drag(details, screen),
              onPanEnd: (_) => setState(() => _dragging = false),
              onPanCancel: () => setState(() => _dragging = false),
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}
