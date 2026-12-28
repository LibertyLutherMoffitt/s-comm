// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

/// The squares of Senet with a rule of their own, and the symbol on each.
enum SenetHouse {
  rebirth(15, 'Rebirth', 'A piece that fell in the water starts again here.'),
  beauty(26, 'Beauty', 'Every piece has to stop here before it goes on.'),
  water(27, 'Water', 'A piece that lands here goes back to Rebirth.'),
  threeTruths(28, 'Three Truths', 'A piece leaves only when you throw a 3.'),
  twoTruths(29, 'Two Truths', 'A piece leaves only when you throw a 2.'),
  horus(30, 'Horus', 'Any throw takes a piece off the board.');

  /// The square, counted from 1 along the path.
  final int square;
  final String title;
  final String rule;

  const SenetHouse(this.square, this.title, this.rule);

  static SenetHouse? on(int square) =>
      values.where((house) => house.square == square).firstOrNull;

  /// Its symbol, on a square of 24 by 24.
  Path get _symbol {
    final path = Path();
    void line(List<(double, double)> points) {
      path.moveTo(points.first.$1, points.first.$2);
      for (final (x, y) in points.skip(1)) {
        path.lineTo(x, y);
      }
    }

    switch (this) {
      case rebirth: // An ankh.
        path.addOval(const Rect.fromLTRB(8.4, 2, 15.6, 11));
        line([(12, 11), (12, 22)]);
        line([(6, 13.5), (18, 13.5)]);
      case beauty: // A nefer.
        path.addOval(const Rect.fromLTRB(8, 2, 16, 10));
        line([(12, 10), (12, 22)]);
        line([(8, 14), (16, 14)]);
        line([(8, 18), (16, 18)]);
      case water:
        for (final y in [6.0, 12.0, 18.0]) {
          line([
            for (var i = 0; i <= 8; i++)
              (2 + i * 2.5, i.isEven ? y + 1 : y - 1),
          ]);
        }
      case threeTruths:
        for (final x in [7.0, 12.0, 17.0]) {
          line([(x, 5), (x, 19)]);
        }
      case twoTruths:
        for (final x in [9.0, 15.0]) {
          line([(x, 5), (x, 19)]);
        }
      case horus: // An eye.
        path
          ..moveTo(3, 10)
          ..cubicTo(7, 5.5, 17, 5.5, 21, 10)
          ..cubicTo(17, 13.5, 7, 13.5, 3, 10)
          ..addOval(const Rect.fromLTRB(10.5, 8, 13.5, 11));
        line([(10.5, 13.5), (8.5, 19.5)]);
        line([(13.5, 13.5), (17, 16.5), (17.5, 19.5)]);
    }
    return path;
  }

  /// Draws the symbol around [center], [size] wide.
  void paint(Canvas canvas, Offset center, double size, Color color) {
    final scale = size / 24;
    canvas
      ..save()
      ..translate(center.dx - size / 2, center.dy - size / 2)
      ..scale(scale)
      ..drawPath(
        _symbol,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  /// Explains them all.
  static Future<void> explain(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('The houses of Senet'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final house in values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CustomPaint(
                  size: const Size.square(28),
                  painter: _HousePainter(
                    house,
                    Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                title: Text(house.title),
                subtitle: Text(house.rule),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    ),
  );
}

class _HousePainter extends CustomPainter {
  final SenetHouse house;
  final Color color;

  const _HousePainter(this.house, this.color);

  @override
  void paint(Canvas canvas, Size size) =>
      house.paint(canvas, size.center(Offset.zero), size.width, color);

  @override
  bool shouldRepaint(_HousePainter old) =>
      old.house != house || old.color != color;
}
