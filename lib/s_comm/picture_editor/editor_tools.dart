// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui' as ui;

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/picture_editor/marks.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Which of s-comm's tools the picture editor uses.
class SCommEditorTools {
  /// Null for FluffyChat's brush and eraser.
  SCommEditorTool? tool;

  /// The text that was used last, which the slider and the colours change.
  SCommTextMark? text;

  /// How the editor shows the picture now.
  int quarterTurns = 0;
  bool mirror = false;

  /// Text is tapped and dragged ([SCommTextLayer]), not drawn.
  bool get isText => tool == SCommEditorTool.text;

  void select(SCommEditorTool? tool) {
    this.tool = tool;
    text = null;
  }

  /// What a new stroke draws, or null for a line.
  SCommMark? markFor(ui.Image image) => switch (tool) {
    null || SCommEditorTool.text => null,
    final tool => SCommShape(tool, image),
  };

  void resize(double brush) {
    if (isText) text?.brush = brush;
  }

  void recolor(Color color) {
    if (isText) text?.color = color;
  }
}

/// The row of s-comm's tools, above FluffyChat's.
class SCommEditorToolbar extends StatelessWidget {
  final SCommEditorTools tools;
  final VoidCallback onChanged;

  const SCommEditorToolbar({
    required this.tools,
    required this.onChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final tool in SCommEditorTool.values)
        IconButton(
          tooltip: tool.label,
          isSelected: tools.tool == tool,
          color: tools.tool == tool
              ? Theme.of(context).colorScheme.primary
              : null,
          icon: Icon(tool.icon),
          onPressed: () {
            tools.select(tool);
            onChanged();
          },
        ),
    ],
  );
}

/// Over the picture while the text tool is chosen: a tap adds text or changes
/// what's there, dragging moves it, and two fingers on it resize it.
class SCommTextLayer extends StatelessWidget {
  final SCommEditorTools tools;

  /// The part of the picture that is shown, in its pixels.
  final Rect cropPx;
  final Color color;
  final double brush;
  final List<SCommTextMark> texts;
  final void Function(SCommTextMark text) onAdd;
  final void Function(SCommTextMark text) onRemove;
  final VoidCallback onChanged;

  const SCommTextLayer({
    required this.tools,
    required this.cropPx,
    required this.color,
    required this.brush,
    required this.texts,
    required this.onAdd,
    required this.onRemove,
    required this.onChanged,
    super.key,
  });

  Future<String?> _ask(BuildContext context, [String? initialText]) =>
      showTextInputDialog(
        context: context,
        title: 'Text',
        okLabel: L10n.of(context).ok,
        cancelLabel: L10n.of(context).cancel,
        initialText: initialText,
        maxLines: 4,
        minLines: 1,
      );

  Future<void> _add(BuildContext context, Offset position, double unit) async {
    final text = await _ask(context);
    if (!context.mounted || text == null || text.trim().isEmpty) return;
    final font = Theme.of(context).textTheme.bodyLarge;
    final mark = SCommTextMark(
      text: text.trim(),
      color: color,
      position: position,
      brush: brush,
      unit: unit,
      maxWidth: (tools.quarterTurns.isOdd ? cropPx.height : cropPx.width) * 0.9,
      quarterTurns: tools.quarterTurns,
      mirror: tools.mirror,
      // Not in rune letters: others couldn't read them.
      style: TextStyle(
        fontFamily: SCommLook.exactFont ?? font?.fontFamily,
        fontFamilyFallback: font?.fontFamilyFallback,
      ),
    );
    tools.text = mark;
    onAdd(mark);
  }

  Future<void> _change(BuildContext context, SCommTextMark mark) async {
    tools.text = mark;
    onChanged();
    final text = await _ask(context, mark.text);
    if (!context.mounted || text == null) return;
    if (text.trim().isEmpty) {
      tools.text = null;
      onRemove(mark);
      return;
    }
    mark.text = text.trim();
    onChanged();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final unit = cropPx.width / constraints.maxWidth;
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _add(
                context,
                cropPx.topLeft + details.localPosition * unit,
                unit,
              ),
            ),
          ),
          for (final mark in texts)
            Positioned.fromRect(
              rect: _onScreen(mark.bounds, unit),
              child: _TextHandle(
                key: ObjectKey(mark),
                mark: mark,
                unit: unit,
                selected: identical(mark, tools.text),
                onTap: () => _change(context, mark),
                onMoved: () {
                  tools.text = mark;
                  onChanged();
                },
              ),
            ),
        ],
      );
    },
  );

  /// Not smaller than a finger.
  Rect _onScreen(Rect bounds, double unit) {
    final rect = Rect.fromCenter(
      center: (bounds.center - cropPx.topLeft) / unit,
      width: bounds.width / unit,
      height: bounds.height / unit,
    );
    return Rect.fromCenter(
      center: rect.center,
      width: rect.width.clamp(40, double.infinity),
      height: rect.height.clamp(40, double.infinity),
    );
  }
}

class _TextHandle extends StatefulWidget {
  final SCommTextMark mark;
  final double unit;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onMoved;

  const _TextHandle({
    required this.mark,
    required this.unit,
    required this.selected,
    required this.onTap,
    required this.onMoved,
    super.key,
  });

  @override
  State<_TextHandle> createState() => _TextHandleState();
}

class _TextHandleState extends State<_TextHandle> {
  double _zoomAtStart = 1;
  Offset _positionAtStart = Offset.zero;
  Offset _fingerAtStart = Offset.zero;

  /// Where the finger went down. It has moved a bit by the time that it counts
  /// as a drag, and the text would lag behind it by that much.
  Offset? _down;

  /// On what's behind, as this moves with the finger.
  Offset _onLayer(Offset global) => context
      .findAncestorRenderObjectOfType<RenderStack>()!
      .globalToLocal(global);

  @override
  Widget build(BuildContext context) {
    final mark = widget.mark;
    return Semantics(
      label: mark.text,
      button: true,
      child: Listener(
        onPointerDown: (event) => _down = event.position,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onScaleStart: (details) {
            _zoomAtStart = mark.zoom;
            _positionAtStart = mark.position;
            final down = details.pointerCount == 1 ? _down : null;
            _fingerAtStart = _onLayer(down ?? details.focalPoint);
            _down = null;
          },
          onScaleUpdate: (details) {
            mark.position =
                _positionAtStart +
                (_onLayer(details.focalPoint) - _fingerAtStart) * widget.unit;
            mark.zoom = (_zoomAtStart * details.scale).clamp(0.3, 8);
            widget.onMoved();
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(
                color: widget.selected
                    ? Theme.of(context).colorScheme.primary
                    : Colors.transparent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
