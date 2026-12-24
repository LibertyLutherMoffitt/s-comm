// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/go_secure/glyphs.dart';
import 'package:material_ui/material_ui.dart';

/// The windows of an Enigma: one wheel per entry of [positions], turned to
/// that letter (0 is A). Positions count on past 25, so that a wheel can make
/// whole turns; in between two letters it shows part of both.
class GoSecureRotors extends StatelessWidget {
  final List<double> positions;
  final double height;

  const GoSecureRotors({super.key, required this.positions, this.height = 22});

  static List<double> positionsOf(String letters) => [
    for (final c in letters.codeUnits) (c - 0x41).toDouble(),
  ];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size((height * 0.82) * positions.length, height),
      painter: _RotorPainter(positions),
    ),
  );
}

/// [GoSecureRotors] that turn by themselves whenever [positions] change.
class GoSecureTurningRotors extends StatelessWidget {
  final List<double> positions;
  final double height;
  final Duration duration;

  const GoSecureTurningRotors({
    super.key,
    required this.positions,
    this.height = 22,
    this.duration = const Duration(milliseconds: 160),
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<List<double>>(
    tween: _PositionsTween(positions),
    duration: duration,
    curve: Curves.easeOutBack,
    builder: (context, value, _) =>
        GoSecureRotors(positions: value, height: height),
  );
}

class _PositionsTween extends Tween<List<double>> {
  _PositionsTween(List<double> end) : super(begin: end, end: end);

  @override
  List<double> lerp(double t) => [
    for (var i = 0; i < end!.length; i++) begin![i] + (end![i] - begin![i]) * t,
  ];
}

class _RotorPainter extends CustomPainter {
  final List<double> positions;

  const _RotorPainter(this.positions);

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / positions.length;
    for (var i = 0; i < positions.length; i++) {
      final rect = Rect.fromLTWH(
        i * slot + slot * 0.06,
        0,
        slot * 0.88,
        size.height,
      );
      final window = RRect.fromRectAndRadius(
        rect,
        Radius.circular(size.height * 0.14),
      );
      canvas.save();
      canvas.clipRRect(window);
      canvas.drawRect(rect, Paint()..color = const Color(0xFFEDE3C8));

      final position = positions[i];
      final base = position.floor();
      final radius = size.height * 0.62;
      for (var step = -1; step <= 2; step++) {
        final angle = (base + step - position) * 0.95;
        if (angle.abs() >= pi / 2) continue;
        final squash = cos(angle);
        final painter = GoSecureGlyphs.of(
          0x41 + (base + step) % 26,
          color: const Color(0xFF1B1A18),
          size: size.height * 0.66,
          bold: true,
        );
        canvas
          ..save()
          ..translate(rect.center.dx, rect.center.dy + sin(angle) * radius)
          ..scale(1, squash);
        painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
        canvas.restore();
      }
      // The wheel curves away at the top and bottom.
      canvas
        ..drawRect(
          rect,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xD9000000),
                Color(0x00000000),
                Color(0x00000000),
                Color(0xD9000000),
              ],
              stops: [0, 0.32, 0.68, 1],
            ).createShader(rect),
        )
        ..restore()
        ..drawRRect(
          window,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(1, size.height * 0.045)
            ..color = const Color(0xFF8C7B57),
        );
    }
  }

  @override
  bool shouldRepaint(_RotorPainter old) => old.positions != positions;
}
