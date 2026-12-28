// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/go_secure/glyphs.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/go_secure/rotors.dart';
import 'package:fluffychat/s_comm/go_secure/session.dart';
import 'package:fluffychat/s_comm/go_secure/style.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Over the chat when a bubble starts or ends while it is open: the rotors
/// run and lock onto the key's three letters, or the key goes up in flames.
class GoSecureCeremony extends StatefulWidget {
  final Room room;
  final String? thread;

  const GoSecureCeremony({super.key, required this.room, this.thread});

  @override
  State<GoSecureCeremony> createState() => _GoSecureCeremonyState();
}

class _GoSecureCeremonyState extends State<GoSecureCeremony>
    with SingleTickerProviderStateMixin {
  /// The bubbles that had theirs, as a thread can be opened again.
  static final _shown = <String>{};

  late final _controller = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status.isCompleted) setState(() => _letters = null);
    });
  late GoSecure _goSecure;
  String? _sessionId;
  String? _keyGroup;

  /// The key's letters while the animation runs.
  String? _letters;
  bool _burning = false;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(GoSecureCeremony old) {
    super.didUpdateWidget(old);
    final sameRoom =
        old.room.client == widget.room.client && old.room.id == widget.room.id;
    if (sameRoom && old.thread == widget.thread) return;
    _goSecure.changes.removeListener(_onChange);
    // Going insecure closes the thread, but its key still burns.
    if (!sameRoom || !_burning) {
      _letters = null;
      _controller.stop();
    }
    _follow();
  }

  void _follow() {
    _goSecure = GoSecure.of(widget.room.client);
    _goSecure.changes.addListener(_onChange);
    final session = _goSecure.activeIn(widget.room.id, widget.thread);
    _sessionId = session?.id;
    _keyGroup = session?.keyGroup;
    if (session == null) return;
    // Its thread opens right after it has started.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sessionId == session.id) _play(session, null);
    });
  }

  void _onChange() {
    final session = _goSecure.activeIn(widget.room.id, widget.thread);
    if (session?.id == _sessionId) return;
    final burned = _keyGroup;
    _sessionId = session?.id;
    _keyGroup = session?.keyGroup;
    _play(session, burned);
  }

  void _play(GoSecureSession? session, String? burned) {
    // Not for one that has been on for a while.
    if (session != null &&
        (DateTime.now().difference(session.created).inMinutes.abs() > 1 ||
            !_shown.add(session.id))) {
      return;
    }
    HapticFeedback.mediumImpact();
    if (!mounted || !goSecureAnimates(context)) return;
    setState(() {
      _burning = session == null;
      _letters = session?.keyGroup ?? burned;
    });
    _controller
      ..duration = Duration(milliseconds: _burning ? 2200 : 2400)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _goSecure.changes.removeListener(_onChange);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final letters = _letters;
    if (letters == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => GoSecureCeremonyFrame(
          progress: _controller.value,
          letters: letters,
          burning: _burning,
        ),
      ),
    );
  }
}

/// One moment of the ceremony, [progress] from 0 to 1.
class GoSecureCeremonyFrame extends StatelessWidget {
  final double progress;
  final String letters;
  final bool burning;

  const GoSecureCeremonyFrame({
    super.key,
    required this.progress,
    required this.letters,
    required this.burning,
  });

  @override
  Widget build(BuildContext context) {
    final t = progress;
    final appear = Curves.easeOutCubic.transform((t / 0.12).clamp(0.0, 1.0));
    final leave = Curves.easeInCubic.transform(
      ((t - 0.86) / 0.14).clamp(0.0, 1.0),
    );
    final target = GoSecureRotors.positionsOf(letters);
    final locked = [
      // From the left, each a beat after the one before.
      for (var i = 0; i < 3; i++) t >= 0.3 + i * 0.15,
    ];
    final positions = [
      for (var i = 0; i < 3; i++)
        burning
            // Running down out of control.
            ? target[i] - pow(t, 2) * 90 * (i + 1)
            : target[i] -
                  (1 -
                          Curves.easeOutQuart.transform(
                            (t / (0.3 + i * 0.15)).clamp(0.0, 1.0),
                          )) *
                      26 *
                      (i + 2),
    ];
    final done = burning ? t > 0.45 : locked.last;
    return Opacity(
      opacity: appear * (1 - leave),
      child: ColoredBox(
        color: const Color(0xB3000000),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: burning ? _EmbersPainter(t) : _LampsPainter(t),
            ),
            Center(
              child: Transform.scale(
                scale: 0.9 + 0.1 * appear + 0.08 * leave,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1A18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFF8C7B57),
                          width: 2,
                        ),
                        boxShadow: [
                          if (done)
                            BoxShadow(
                              color: burning
                                  ? const Color(0xCCD9480F)
                                  : const Color(0x99FFC94D),
                              blurRadius: 36,
                            ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Opacity(
                          opacity: burning
                              ? (1 - (t - 0.4) / 0.4).clamp(0.15, 1.0)
                              : 1,
                          child: GoSecureRotors(
                            positions: positions,
                            height: 72,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      done ? (burning ? 'KEYS BURNED' : 'SECURE') : '',
                      style: TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontWeight: FontWeight.bold,
                        fontSize: 22,
                        letterSpacing: 8,
                        color: burning
                            ? const Color(0xFFFF9A5C)
                            : const Color(0xFFFFC94D),
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The lampboard, in the order of the real one, flickering under the rotors.
class _LampsPainter extends CustomPainter {
  final double t;

  const _LampsPainter(this.t);

  static const _rows = ['QWERTZUIO', 'ASDFGHJK', 'PYXCVBNML'];

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = min(size.width / 10, 46.0);
    final top = size.height / 2 + 110;
    final lit = t > 0.62 ? -1 : Random((t * 34).floor()).nextInt(26);
    var index = 0;
    for (var r = 0; r < _rows.length; r++) {
      final row = _rows[r];
      for (var c = 0; c < row.length; c++) {
        final center = Offset(
          size.width / 2 + (c - (row.length - 1) / 2) * pitch,
          top + r * pitch,
        );
        // All of them once the last rotor has locked.
        final on = index == lit || t > 0.62;
        final color = on ? const Color(0xFFFFC94D) : const Color(0xFF8A8474);
        canvas
          ..drawCircle(
            center,
            pitch * 0.4,
            Paint()..color = const Color(0xFF1B1A18),
          )
          ..drawCircle(
            center,
            pitch * 0.4,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = color.withAlpha(on ? 255 : 120),
          );
        final glyph = GoSecureGlyphs.of(
          row.codeUnitAt(c),
          color: color,
          size: pitch * 0.42,
          bold: true,
          glow: on,
        );
        glyph.paint(canvas, center - Offset(glyph.width / 2, glyph.height / 2));
        index++;
      }
    }
  }

  @override
  bool shouldRepaint(_LampsPainter old) => old.t != t;
}

/// Letters rising like sparks from a fire.
class _EmbersPainter extends CustomPainter {
  final double t;

  const _EmbersPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(42);
    for (var i = 0; i < 70; i++) {
      final delay = random.nextDouble() * 0.45;
      final x = random.nextDouble();
      final speed = 0.7 + random.nextDouble() * 0.6;
      final sway = random.nextDouble() * 2 * pi;
      final char = 0x41 + random.nextInt(26);
      final letterSize = 12.0 + random.nextInt(3) * 6;
      final life = ((t - delay) / 0.55 * speed).clamp(0.0, 1.0);
      if (life <= 0 || life >= 1) continue;
      final color = Color.lerp(
        const Color(0xFFFFE08A),
        const Color(0xFFB8320A),
        (life * 8).round() / 8,
      )!;
      final glyph = GoSecureGlyphs.of(
        char,
        color: GoSecureGlyphs.faded(color, 1 - life),
        size: letterSize,
        bold: true,
        glow: true,
      );
      canvas
        ..save()
        ..translate(
          size.width * (0.1 + 0.8 * x) + sin(sway + life * 6) * 18,
          size.height * (0.95 - 0.8 * life),
        )
        ..rotate(sin(sway) * life * 1.5);
      glyph.paint(canvas, Offset(-glyph.width / 2, -glyph.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_EmbersPainter old) => old.t != t;
}
