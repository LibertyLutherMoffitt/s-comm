// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// What s-comm adds to the brush and the eraser of FluffyChat's picture
/// editor (send_file_dialog.dart). Its strokes carry them, so undo, crop,
/// rotate and saving work as for a stroke.
enum SCommEditorTool {
  arrow('Arrow', Icons.arrow_outward),
  box('Box', Icons.crop_square),
  filledBox('Filled box', Icons.square),
  hide('Hide with coarse pixels', Icons.blur_on),
  text('Text', Icons.title);

  final String label;
  final IconData icon;

  const SCommEditorTool(this.label, this.icon);
}

/// What a stroke draws in place of a line along its points.
abstract class SCommMark {
  /// In the picture's pixels, as [points] and [width] are.
  void paint(Canvas canvas, List<Offset> points, Color color, double width);
}

/// A shape from where the finger went down to where it is now.
class SCommShape implements SCommMark {
  final SCommEditorTool tool;
  final ui.Image image;

  SCommShape(this.tool, this.image);

  (Rect, ui.Image)? _coarse;

  @override
  void paint(Canvas canvas, List<Offset> points, Color color, double width) {
    if (points.length < 2) return;
    final from = points.first;
    final to = points.last;
    final rect = Rect.fromPoints(from, to);
    final line = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    switch (tool) {
      case SCommEditorTool.arrow:
        final length = (to - from).distance;
        if (length == 0) return;
        final back = (from - to).direction;
        final head = min(width * 5, length * 0.7);
        canvas.drawLine(from, to, line);
        canvas.drawPath(
          Path()
            ..moveTo(
              to.dx + head * cos(back + pi / 6),
              to.dy + head * sin(back + pi / 6),
            )
            ..lineTo(to.dx, to.dy)
            ..lineTo(
              to.dx + head * cos(back - pi / 6),
              to.dy + head * sin(back - pi / 6),
            ),
          line,
        );
      case SCommEditorTool.box:
        canvas.drawRect(rect, line);
      case SCommEditorTool.filledBox:
        canvas.drawRect(rect, line..style = PaintingStyle.fill);
      case SCommEditorTool.hide:
        _hide(canvas, rect);
      case SCommEditorTool.text:
        break;
    }
  }

  /// How many coarse pixels cover something of [size]. So few that a face or
  /// a line of text can't be worked out from them, which a blur or a finer
  /// grid can allow.
  @visibleForTesting
  static (int, int) cellsFor(Size size) {
    final cell = max(size.shortestSide / 4, size.longestSide / 12);
    return (
      max(1, (size.width / cell).round()),
      max(1, (size.height / cell).round()),
    );
  }

  void _hide(Canvas canvas, Rect rect) {
    final area = rect.intersect(
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    );
    if (area.width < 1 || area.height < 1) return;
    var coarse = _coarse;
    if (coarse == null || coarse.$1 != area) {
      final (across, down) = cellsFor(area.size);
      var small = _scaled(image, area, area.size);
      // By half each time, so that every pixel counts towards the average.
      while (small.width > across || small.height > down) {
        small = _scaled(
          small,
          Rect.fromLTWH(0, 0, small.width.toDouble(), small.height.toDouble()),
          Size(
            max(across, (small.width / 2).ceil()).toDouble(),
            max(down, (small.height / 2).ceil()).toDouble(),
          ),
        );
      }
      coarse?.$2.dispose();
      coarse = _coarse = (area, small);
    }
    final small = coarse.$2;
    canvas.drawImageRect(
      small,
      Rect.fromLTWH(0, 0, small.width.toDouble(), small.height.toDouble()),
      area,
      Paint()
        ..filterQuality = FilterQuality.none
        ..isAntiAlias = false,
    );
  }

  static ui.Image _scaled(ui.Image image, Rect from, Size to) {
    final recorder = ui.PictureRecorder();
    final width = max(1, min(to.width.ceil(), 1024));
    final height = max(1, min(to.height.ceil(), 1024));
    Canvas(recorder).drawImageRect(
      image,
      from,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..filterQuality = FilterQuality.low,
    );
    final picture = recorder.endRecording();
    final result = picture.toImageSync(width, height);
    picture.dispose();
    return result;
  }
}

/// Text on the picture, which can still be moved, resized and changed.
class SCommTextMark implements SCommMark {
  String text;
  Color color;

  /// Its middle, in the picture's pixels.
  Offset position;

  /// The width chosen for the brush, which sets the size of the text.
  double brush;

  /// What pinching made of that size.
  double zoom = 1;

  /// The picture's pixels for one on the screen, when the text was added.
  final double unit;

  /// In the picture's pixels. Longer lines wrap.
  final double maxWidth;

  /// How the picture was turned when the text was added, as it is upright for
  /// who wrote it then.
  final int quarterTurns;
  final bool mirror;

  final TextStyle style;

  SCommTextMark({
    required this.text,
    required this.color,
    required this.position,
    required this.brush,
    required this.unit,
    required this.maxWidth,
    required this.quarterTurns,
    required this.mirror,
    required this.style,
  });

  TextPainter _layOut() {
    final size = (16 + brush * 3) * unit * zoom;
    final edge = color.computeLuminance() > 0.4 ? Colors.black : Colors.white;
    return TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
          color: color,
          fontSize: size,
          height: 1.2,
          fontWeight: FontWeight.w700,
          // Readable on anything.
          shadows: [
            for (final side in const [
              Offset(-1, -1),
              Offset(1, -1),
              Offset(-1, 1),
              Offset(1, 1),
            ])
              Shadow(color: edge, offset: side * (size / 24)),
          ],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
  }

  /// Where it is on the picture.
  Rect get bounds {
    final painter = _layOut();
    final size = quarterTurns.isOdd ? painter.size.flipped : painter.size;
    painter.dispose();
    return Rect.fromCenter(
      center: position,
      width: size.width,
      height: size.height,
    );
  }

  @override
  void paint(Canvas canvas, List<Offset> points, Color color, double width) {
    final painter = _layOut();
    canvas
      ..save()
      ..translate(position.dx, position.dy);
    // The editor mirrors first and then turns. This undoes both.
    if (mirror) canvas.scale(-1, 1);
    canvas.rotate(-quarterTurns * pi / 2);
    painter
      ..paint(canvas, -painter.size.center(Offset.zero))
      ..dispose();
    canvas.restore();
  }
}
