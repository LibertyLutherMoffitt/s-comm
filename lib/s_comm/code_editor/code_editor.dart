// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/code_editor/shared_text_controller.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/utils/code_highlight_theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A small code editor: line numbers, syntax colours, and everyone's cursors.
class CodeEditor extends StatefulWidget {
  const CodeEditor({
    super.key,
    required this.controller,
    this.focusNode,
    this.readOnly = false,
  });

  final SharedTextController controller;
  final FocusNode? focusNode;
  final bool readOnly;

  @override
  State<CodeEditor> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<CodeEditor> {
  static const _style = TextStyle(
    fontFamily: SCommFonts.jetBrainsMono,
    fontSize: 14,
    height: 1.5,
    color: hightlightTextColor,
  );

  final _field = GlobalKey();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_showColors);
  }

  void _showColors() {
    final field = _editable;
    if (field == null || !field.hasSize) return;
    int at(Offset point) =>
        field.getPositionForPoint(field.localToGlobal(point)).offset;
    widget.controller.showColorsAround(
      at(Offset.zero),
      at(field.size.bottomRight(Offset.zero)),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  RenderEditable? get _editable {
    final field = _field.currentState;
    return field is TextSelectionGestureDetectorBuilderDelegate
        ? (field as TextSelectionGestureDetectorBuilderDelegate)
              .editableTextKey
              .currentState
              ?.renderEditable
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final textScaler = MediaQuery.textScalerOf(context);
    return Material(
      color: atomOneBackgroundColor,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, field) {
          final lines = '\n'.allMatches(controller.text).length + 1;
          final digit = TextPainter(
            text: const TextSpan(text: '0', style: _style),
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
          )..layout();
          final gutter = digit.width * max(2, '$lines'.length) + 24;
          digit.dispose();
          return CustomPaint(
            foregroundPainter: _CodeEditorPainter(
              controller: controller,
              scroll: _scroll,
              editable: () => _editable,
              gutter: gutter,
              style: _style,
              textScaler: textScaler,
            ),
            child: Padding(
              padding: EdgeInsets.only(left: gutter),
              child: field,
            ),
          );
        },
        child: Actions(
          // The field's own undo would take back what others typed, too.
          actions: {
            UndoTextIntent: CallbackAction<UndoTextIntent>(
              onInvoke: (_) => widget.readOnly ? null : controller.undo(),
            ),
            RedoTextIntent: CallbackAction<RedoTextIntent>(
              onInvoke: (_) => widget.readOnly ? null : controller.redo(),
            ),
          },
          child: CallbackShortcuts(
            // Shift+Tab still leaves the editor.
            bindings: {
              if (!widget.readOnly)
                const SingleActivator(LogicalKeyboardKey.tab):
                    controller.indent,
            },
            child: TextField(
              key: _field,
              controller: controller,
              focusNode: widget.focusNode,
              scrollController: _scroll,
              readOnly: widget.readOnly,
              expands: true,
              maxLines: null,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              style: _style,
              strutStyle: StrutStyle.fromTextStyle(
                _style,
                forceStrutHeight: true,
              ),
              cursorColor: Colors.white,
              inputFormatters: const [_KeepIndent()],
              decoration: const InputDecoration(
                filled: false,
                isCollapsed: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Starts a new line as far in as the one before.
class _KeepIndent extends TextInputFormatter {
  const _KeepIndent();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cursor = newValue.selection.baseOffset;
    final old = oldValue.selection;
    if (!old.isValid ||
        !newValue.selection.isCollapsed ||
        cursor != old.start + 1 ||
        newValue.text.length !=
            oldValue.text.length - (old.end - old.start) + 1 ||
        newValue.text[old.start] != '\n') {
      return newValue;
    }
    final before = newValue.text.substring(0, old.start);
    final line = before.substring(before.lastIndexOf('\n') + 1);
    final indent = RegExp(r'^[ \t]*').stringMatch(line) ?? '';
    return TextEditingValue(
      text: newValue.text.replaceRange(cursor, cursor, indent),
      selection: TextSelection.collapsed(offset: cursor + indent.length),
    );
  }
}

/// Draws the line numbers and the others' cursors where the field has put the
/// text.
class _CodeEditorPainter extends CustomPainter {
  _CodeEditorPainter({
    required this.controller,
    required ScrollController scroll,
    required this.editable,
    required this.gutter,
    required this.style,
    required this.textScaler,
  }) : super(repaint: Listenable.merge([controller, scroll]));

  final SharedTextController controller;
  final RenderEditable? Function() editable;
  final double gutter;
  final TextStyle style;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    final field = editable();
    if (field == null || !field.hasSize) return;
    final text = controller.text;
    final origin = Offset(
      gutter,
      // The space above the first line.
      8,
    );
    canvas.clipRect(Offset.zero & size);

    // Whole lines from the one at the top, which may have started above it.
    final top = field
        .getPositionForPoint(field.localToGlobal(Offset.zero))
        .offset;
    var start = top == 0 ? 0 : text.lastIndexOf('\n', top - 1) + 1;
    var number = '\n'.allMatches(text.substring(0, start)).length + 1;
    while (true) {
      final caret = field.getLocalRectForCaret(TextPosition(offset: start));
      if (origin.dy + caret.top > size.height) break;
      final label = _layout('$number', style.color!.withAlpha(120));
      label.paint(
        canvas,
        Offset(
          gutter - 12 - label.width,
          origin.dy + caret.center.dy - label.height / 2,
        ),
      );
      label.dispose();
      final end = text.indexOf('\n', start);
      if (end < 0) break;
      start = end + 1;
      number++;
    }

    canvas.clipRect(Rect.fromLTWH(gutter, 0, size.width - gutter, size.height));
    for (final other in controller.others.values) {
      final paint = Paint()..color = other.color.withAlpha(70);
      for (final box in field.getBoxesForSelection(other.selection)) {
        canvas.drawRect(box.toRect().shift(origin), paint);
      }
      final caret = field
          .getLocalRectForCaret(other.selection.extent)
          .shift(origin);
      if (caret.bottom < 0 || caret.top > size.height) continue;
      paint.color = other.color;
      canvas.drawRect(
        Rect.fromLTWH(caret.left, caret.top, 2, caret.height),
        paint,
      );
      final name = _layout(
        other.name,
        ThemeData.estimateBrightnessForColor(other.color) == Brightness.dark
            ? Colors.white
            : Colors.black,
        small: true,
      );
      // Above the cursor, or below it on the first line.
      final above = caret.top - name.height;
      final tag = Rect.fromLTWH(
        min(caret.left, max(gutter, size.width - name.width - 8)),
        above < 0 ? caret.bottom : above,
        name.width + 8,
        name.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(tag, const Radius.circular(3)),
        paint,
      );
      name.paint(canvas, tag.topLeft + const Offset(4, 0));
      name.dispose();
    }
  }

  TextPainter _layout(String text, Color color, {bool small = false}) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(
            color: color,
            fontSize: small ? 11 : null,
            height: small ? 1.3 : null,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
      )..layout(maxWidth: 200);

  @override
  bool shouldRepaint(_CodeEditorPainter old) => true;
}
