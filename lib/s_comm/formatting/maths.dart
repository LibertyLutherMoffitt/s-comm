// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/text_size.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/ast.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:html/dom.dart' as dom;
import 'package:material_ui/material_ui.dart';

/// LaTeX formulas in messages, as the Matrix spec has them: in the
/// `data-mx-maths` of a span, or of a div for one on its own line.
abstract class SCommMaths {
  static const attribute = 'data-mx-maths';

  /// More than anybody writes by hand, and slow to lay out.
  static const _maxLength = 4000;

  /// The formula in [node], or null if there's none or it isn't valid LaTeX.
  /// What's inside [node] then stands in for it.
  static InlineSpan? render(
    dom.Element node, {
    required double fontSize,
    required Color color,
  }) {
    final tex = node.attributes[attribute]?.trim();
    if (tex == null || tex.isEmpty || tex.length > _maxLength) return null;
    final block = node.localName == 'div';
    final maths = Math.tex(
      tex,
      mathStyle: block ? MathStyle.display : MathStyle.text,
      textStyle: TextStyle(fontSize: fontSize * 1.1, color: color),
      onErrorFallback: (_) => Text(
        tex,
        style: (SCommLook.exactText ?? const TextStyle()).copyWith(
          fontSize: fontSize,
          color: color,
        ),
      ),
    );
    if (maths.parseError != null) return null;
    if (block) {
      return SCommWidgetSpan(
        child: Semantics(
          label: tex,
          excludeSemantics: true,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _Measurable(child: maths),
          ),
        ),
      );
    }
    // In parts, so a long one goes on in the next line after a = or the like.
    // That loses the space after it, 5/18 em in TeX.
    final parts = _split(maths);
    return TextSpan(
      children: [
        for (final (i, part) in parts.indexed)
          SCommWidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Semantics(
              label: i == 0 ? tex : null,
              excludeSemantics: true,
              child: Padding(
                padding: EdgeInsets.only(
                  right: i == parts.length - 1 ? 0 : fontSize * 1.1 * 5 / 18,
                ),
                child: _Measurable(child: part),
              ),
            ),
          ),
      ],
    );
  }

  /// The package's own texBreak also splits sums, and gets their spaces wrong.
  static List<Math> _split(Math maths) {
    final row = maths.ast!.greenRoot;
    final children = row.flattenedChildList;
    final ends = [
      for (var i = 0; i < children.length - 1; i++)
        if (children[i].rightType == AtomType.rel &&
            children[i + 1].leftType != AtomType.rel)
          row.caretPositions[i + 1],
      row.caretPositions.last,
    ];
    if (ends.length == 1) return [maths];
    var start = row.caretPositions.first;
    final parts = <Math>[];
    for (final end in ends) {
      parts.add(
        Math(
          ast: SyntaxTree(
            greenRoot: row
                .clipChildrenBetween(start, end)
                .wrapWithEquationRow(),
          ),
          mathStyle: maths.mathStyle,
          textStyle: maths.textStyle,
          onErrorFallback: maths.onErrorFallback,
        ),
      );
      start = end;
    }
    return parts;
  }
}

/// Shrinks a formula that's too wide for the message, and guesses where its
/// baseline is before it's laid out, which tables ask and formulas can't say.
/// A guess is enough there: only the size counts.
class _Measurable extends SingleChildRenderObjectWidget {
  const _Measurable({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasurable();
}

class _RenderMeasurable extends RenderProxyBox {
  double _scale = 1;

  static double _fit(Size size, BoxConstraints constraints) =>
      size.width > constraints.maxWidth ? constraints.maxWidth / size.width : 1;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final size = child!.getDryLayout(const BoxConstraints());
    return constraints.constrain(size * _fit(size, constraints));
  }

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => getDryLayout(constraints).height * 0.75;

  @override
  void performLayout() {
    final child = this.child!
      ..layout(const BoxConstraints(), parentUsesSize: true);
    _scale = _fit(child.size, constraints);
    size = constraints.constrain(child.size * _scale);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final distance = child!.getDistanceToActualBaseline(baseline);
    return distance == null ? null : distance * _scale;
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.scaleByDouble(_scale, _scale, 1, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scale == 1) {
      layer = null;
      return context.paintChild(child!, offset);
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.diagonal3Values(_scale, _scale, 1),
      (context, offset) => context.paintChild(child!, offset),
      oldLayer: layer as TransformLayer?,
    );
  }

  /// Nothing in a formula can be tapped.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;
}
