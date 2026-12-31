// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Numbers from 0 to 1, which each effect reads in its own way.
class SCommEffectPiece {
  final double x, y, speed, size, turn, color;

  SCommEffectPiece(Random random)
    : x = random.nextDouble(),
      y = random.nextDouble(),
      speed = random.nextDouble(),
      size = random.nextDouble(),
      turn = random.nextDouble(),
      color = random.nextDouble();
}

/// Gojo's Hollow Purple, over [t] from 0 to 1: Blue pulls in and Red pushes
/// out on either side, they circle each other and meet, and the imaginary
/// mass that they make hangs in the middle for a moment before it tears up
/// through the chat, leaving nothing behind it for a while.
class SCommHollowPurple {
  final Canvas canvas;
  final Size size;
  final double t;
  final List<SCommEffectPiece> pieces;

  SCommHollowPurple(this.canvas, this.size, this.t, this.pieces);

  static const _blue = Color(0xFF3D8BFF);
  static const _lightBlue = Color(0xFFB9DCFF);
  static const _red = Color(0xFFFF2A3D);
  static const _lightRed = Color(0xFFFFC2C2);
  static const _purple = Color(0xFF8A2BE2);
  static const _violet = Color(0xFFC77DFF);
  static const _lilac = Color(0xFFF1DDFF);
  static const _void = Color(0xFF050009);

  // When each part happens.
  static const _meet = 0.40;
  static const _launch = 0.62;
  static const _gone = 0.78;

  /// From 0 to 1 while [t] goes from [from] to [to].
  double _part(double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  late final double _unit = min(size.width, size.height);
  late final Offset _center = Offset(size.width / 2, size.height * 0.58);
  late final double _radius = _unit * 0.11;

  void paint() {
    _shake();
    _dim();
    if (t < _meet) {
      _gather();
    } else {
      _channel();
      _mass();
      _meeting();
    }
    _embers();
  }

  /// The whole chat shakes when they meet and while it flies.
  void _shake() {
    final meet = 1 - _part(_meet, _meet + 0.08);
    final fly = t > _launch && t < _gone ? sin(pi * _part(_launch, _gone)) : 0;
    final strength = max(t >= _meet ? meet * 9 : 0, fly * 12.0);
    if (strength <= 0) return;
    final random = Random((t * 2000).floor());
    canvas.translate(
      (random.nextDouble() - 0.5) * 2 * strength,
      (random.nextDouble() - 0.5) * 2 * strength,
    );
  }

  /// The chat goes dark around it.
  void _dim() {
    final dim = min(_part(0, 0.12), 1 - _part(0.9, 1));
    canvas.drawRect(
      (Offset.zero & size).inflate(24),
      Paint()..color = _void.withValues(alpha: 0.72 * dim),
    );
  }

  Paint get _light => Paint()..blendMode = BlendMode.plus;

  /// A ball of light, white in the middle.
  void _orb(Offset at, double radius, Color color, Color core) {
    canvas.drawCircle(
      at,
      radius * 3.2,
      _light
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.55),
            color.withValues(alpha: 0.18),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.35, 1],
        ).createShader(Rect.fromCircle(center: at, radius: radius * 3.2)),
    );
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white, core, color, color.withValues(alpha: 0)],
          stops: const [0, 0.35, 0.75, 1],
        ).createShader(Rect.fromCircle(center: at, radius: radius)),
    );
  }

  /// Blue and Red on either side, circling closer and faster.
  void _gather() {
    final p = _part(0, _meet);
    final grow = Curves.easeOutBack.transform(_part(0, 0.14));
    final close = Curves.easeInCubic.transform(p);
    final distance = _unit * 0.34 * (1 - close);
    final turn = p * p * 3.2 * pi;
    // Flattened, as if seen from the side.
    Offset at(double angle) =>
        _center + Offset(cos(angle), sin(angle) * 0.42) * distance;
    final blue = at(pi + turn);
    final red = at(turn);
    final radius = _radius * 0.55 * grow * (1 + 0.08 * sin(t * 90));

    final dot = _light;
    for (final (i, piece) in pieces.indexed) {
      final phase = (t * 1.6 + piece.y) % 1;
      final angle = piece.turn * 2 * pi + phase * 2.5;
      final direction = Offset(cos(angle), sin(angle));
      if (i.isEven) {
        // Pulled into Blue, faster as they get close.
        final reach = _unit * 0.28 * pow(1 - phase, 1.6);
        dot.color = _lightBlue.withValues(alpha: 0.85 * phase * grow);
        canvas.drawCircle(blue + direction * reach, 1 + piece.size * 2, dot);
      } else {
        // Thrown out of Red.
        final reach = _unit * 0.3 * Curves.easeOut.transform(phase);
        dot.color = _lightRed.withValues(alpha: 0.85 * (1 - phase) * grow);
        canvas.drawCircle(red + direction * reach, 1 + piece.size * 2, dot);
      }
    }

    // Purple lightning once they're close.
    final arcs = _part(_meet * 0.55, _meet);
    if (arcs > 0) _lightning(blue, red, arcs, 3);

    _orb(blue, radius, _blue, _lightBlue);
    _orb(red, radius, _red, _lightRed);
  }

  /// A jagged line from [from] to [to], [count] times over.
  void _lightning(Offset from, Offset to, double strength, int count) {
    final random = Random((t * 40).floor());
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5
      ..color = _violet.withValues(alpha: 0.35 * strength)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final core = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4
      ..color = _lilac.withValues(alpha: 0.9 * strength);
    final across = (to - from);
    final side = Offset(-across.dy, across.dx) / max(across.distance, 1);
    for (var n = 0; n < count; n++) {
      final path = Path()..moveTo(from.dx, from.dy);
      const steps = 9;
      for (var i = 1; i < steps; i++) {
        final along = from + across * (i / steps);
        final jag = (random.nextDouble() - 0.5) * across.distance * 0.35;
        path.lineTo(along.dx + side.dx * jag, along.dy + side.dy * jag);
      }
      path.lineTo(to.dx, to.dy);
      canvas.drawPath(path, glow);
      canvas.drawPath(path, core);
    }
  }

  /// Where the mass is: still in the middle, then up and out at the top.
  Offset get _massAt {
    final fly = Curves.easeInQuart.transform(_part(_launch, _gone));
    return _center.translate(0, -(_center.dy + _radius * 4) * fly);
  }

  double get _massRadius {
    final born = Curves.elasticOut.transform(_part(_meet, _meet + 0.12));
    final fly = Curves.easeIn.transform(_part(_launch, _gone));
    return _radius * born * (1 + 2.2 * fly) * (1 + 0.05 * sin(t * 140));
  }

  /// The flash and the ring of air when Blue and Red meet.
  void _meeting() {
    final flash = 1 - _part(_meet, _meet + 0.07);
    if (flash > 0) {
      canvas.drawRect(
        (Offset.zero & size).inflate(24),
        _light..color = _lilac.withValues(alpha: 0.55 * flash * flash),
      );
    }
    for (final (delay, width) in [(0.0, 10.0), (0.05, 5.0)]) {
      final ring = _part(_meet + delay, _meet + delay + 0.3);
      if (ring <= 0 || ring >= 1) continue;
      canvas.drawCircle(
        _center,
        _unit * 1.3 * Curves.easeOutCubic.transform(ring),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * (1 - ring) + 1
          ..color = _violet.withValues(alpha: 0.8 * (1 - ring))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
  }

  /// The purple mass: hollow and dark inside, its edge burning, with blue
  /// and red still turning around it.
  void _mass() {
    if (t > _gone + 0.02) return;
    final at = _massAt;
    final radius = _massRadius;
    if (radius <= 0) return;
    // Its light on everything around it.
    canvas.drawCircle(
      at,
      radius * 4,
      _light
        ..shader = RadialGradient(
          colors: [
            _purple.withValues(alpha: 0.6),
            _purple.withValues(alpha: 0.15),
            _purple.withValues(alpha: 0),
          ],
          stops: const [0, 0.4, 1],
        ).createShader(Rect.fromCircle(center: at, radius: radius * 4)),
    );
    // Sucked into it while it waits.
    if (t < _launch) {
      final dot = _light;
      for (final piece in pieces) {
        final phase = (t * 2.2 + piece.y) % 1;
        final angle = piece.turn * 2 * pi - phase * 3;
        final reach = radius * (1.1 + 3.5 * pow(1 - phase, 1.4));
        dot.color = Color.lerp(
          _lightBlue,
          _lightRed,
          piece.color,
        )!.withValues(alpha: 0.9 * phase);
        canvas.drawCircle(
          at + Offset(cos(angle), sin(angle)) * reach,
          0.8 + piece.size * 1.8,
          dot,
        );
      }
    }
    // The body.
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            _void,
            Color(0xFF2A0657),
            _purple,
            _lilac,
            Color(0x00C77DFF),
          ],
          stops: [0, 0.45, 0.78, 0.92, 1],
        ).createShader(Rect.fromCircle(center: at, radius: radius)),
    );
    // Blue and red, still turning the other way round each other.
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = max(2, radius * 0.09)
      ..blendMode = BlendMode.plus
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(1, radius * 0.05));
    final box = Rect.fromCircle(center: at, radius: radius * 1.12);
    for (var i = 0; i < 3; i++) {
      final spin = t * 26 + i * 2 * pi / 3;
      canvas.drawArc(
        box,
        spin,
        1.2,
        false,
        band..color = _blue.withValues(alpha: 0.85),
      );
      canvas.drawArc(
        box.inflate(radius * 0.08),
        -spin * 1.3,
        0.9,
        false,
        band..color = _red.withValues(alpha: 0.75),
      );
    }
    // It crackles at the edge.
    final random = Random((t * 30).floor());
    for (var i = 0; i < 4; i++) {
      final angle = random.nextDouble() * 2 * pi;
      final out = Offset(cos(angle), sin(angle));
      _lightning(
        at + out * radius * 0.95,
        at + out * radius * (1.5 + random.nextDouble()),
        0.8,
        1,
      );
    }
  }

  /// What it tore through: nothing at all, edged in purple, until the world
  /// closes up again.
  void _channel() {
    final open = _part(_launch, _launch + 0.04);
    if (open <= 0) return;
    final heal = Curves.easeInCubic.transform(_part(_gone, 1));
    final top = t < _gone ? _massAt.dy : -_radius * 4;
    final bottom = _center.dy + _radius;
    final width = _radius * 2.6 * (1 - heal) * open;
    if (width <= 0.5 || bottom <= top) return;
    final rect = Rect.fromLTRB(
      _center.dx - width,
      top,
      _center.dx + width,
      bottom,
    );
    canvas.drawRect(
      rect.inflate(width * 0.6),
      _light
        ..shader = LinearGradient(
          colors: [
            _purple.withValues(alpha: 0),
            _violet.withValues(alpha: 0.7),
            _lilac,
            _violet.withValues(alpha: 0.7),
            _purple.withValues(alpha: 0),
          ],
          stops: const [0, 0.32, 0.5, 0.68, 1],
        ).createShader(rect.inflate(width * 0.6)),
    );
    // The erased middle.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          rect.left + width * 0.35,
          rect.top,
          rect.right - width * 0.35,
          rect.bottom,
        ),
        Radius.circular(width),
      ),
      Paint()
        ..color = _void.withValues(alpha: 0.95)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.12),
    );
    // Where it started, a scorched ring.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(_center.dx, bottom),
        width: width * 3.2,
        height: width * 0.9,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = _violet.withValues(alpha: 0.8 * (1 - heal))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
  }

  /// Sparks blown off the channel's edges, drifting and going out.
  void _embers() {
    final p = _part(_launch, 1);
    if (p <= 0) return;
    final dot = _light;
    for (final piece in pieces) {
      final start = piece.y * 0.5;
      if (p < start) continue;
      final age = ((p - start) / 0.5).clamp(0.0, 1.0);
      if (age >= 1) continue;
      final side = piece.turn < 0.5 ? -1 : 1;
      final from = Offset(
        _center.dx + side * _radius * 1.6,
        size.height * (0.05 + piece.x * 0.6),
      );
      final at =
          from +
          Offset(
            side * _unit * 0.25 * age * (0.4 + piece.speed),
            40 * age * age,
          );
      dot.color = Color.lerp(
        _violet,
        _lilac,
        piece.color,
      )!.withValues(alpha: 0.9 * (1 - age));
      canvas.drawCircle(at, (1 + piece.size * 2.2) * (1 - age * 0.6), dot);
    }
  }
}
