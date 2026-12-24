// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/go_secure/cipher.dart';
import 'package:fluffychat/s_comm/go_secure/glyphs.dart';
import 'package:fluffychat/s_comm/go_secure/rotors.dart';
import 'package:fluffychat/s_comm/go_secure/style.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A sealed message: its letters, which turn into the text while it is
/// being revealed.
class GoSecureSignalView extends StatefulWidget {
  final GoSecureSignal signal;

  /// Whether this device has the key. When it turns false, the letters burn.
  final bool hasKey;

  /// Opens the message. Called only once somebody asks to read it, and the
  /// result is dropped again when they're done.
  final GoSecureText? Function() open;
  final Widget Function(
    BuildContext context,
    GoSecureText text,
    Color textColor,
  )
  textBuilder;
  final GoSecureReveal reveal;
  final GoSecureStyle style;

  /// The bubble's text colour.
  final Color color;

  /// Whether the message has just come in, and gets typed out.
  final bool fresh;

  const GoSecureSignalView({
    super.key,
    required this.signal,
    required this.hasKey,
    required this.open,
    required this.textBuilder,
    required this.reveal,
    required this.style,
    required this.color,
    this.fresh = false,
  });

  @override
  State<GoSecureSignalView> createState() => _GoSecureSignalViewState();
}

class _GoSecureSignalViewState extends State<GoSecureSignalView>
    with TickerProviderStateMixin {
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
    reverseDuration: const Duration(milliseconds: 320),
  )..addStatusListener(_onRevealStatus);
  late final _arrive = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );
  late final _burn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
    value: widget.hasKey ? 0 : 1,
  );
  late final _denied = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  GoSecureText? _text;
  bool _started = false;

  bool get _always => widget.reveal == GoSecureReveal.always;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.fresh && goSecureAnimates(context)) _arrive.forward(from: 0);
    if (_always) _show();
  }

  @override
  void didUpdateWidget(GoSecureSignalView old) {
    super.didUpdateWidget(old);
    if (old.hasKey && !widget.hasKey) {
      _text = null;
      _reveal.value = 0;
      goSecureAnimates(context) ? _burn.forward(from: 0) : _burn.value = 1;
      return;
    }
    if (!old.hasKey && widget.hasKey) _burn.value = 0;
    if (old.signal.letters != widget.signal.letters ||
        old.reveal != widget.reveal ||
        old.hasKey != widget.hasKey) {
      _text = null;
      _reveal.value = 0;
      if (_always) _show();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    _arrive.dispose();
    _burn.dispose();
    _denied.dispose();
    super.dispose();
  }

  void _onRevealStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _text != null) {
      setState(() => _text = null);
    }
  }

  void _show() {
    final text = widget.hasKey ? (_text ?? widget.open()) : null;
    if (text == null) {
      if (!_always) HapticFeedback.vibrate();
      if (goSecureAnimates(context)) _denied.forward(from: 0);
      return;
    }
    _arrive.value = 1;
    setState(() => _text = text);
    if (!_always) HapticFeedback.selectionClick();
    goSecureAnimates(context) ? _reveal.forward() : _reveal.value = 1;
  }

  void _hide() {
    if (_text == null) return;
    goSecureAnimates(context) ? _reveal.reverse() : _reveal.value = 0;
  }

  void _toggle() => _text == null || _reveal.status == AnimationStatus.reverse
      ? _show()
      : _hide();

  Map<Type, GestureRecognizerFactory> get _gestures => switch (widget.reveal) {
    // Shorter than a normal long press, so that it wins over selecting the
    // message. The header above the letters still selects it.
    GoSecureReveal.hold => {
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: const Duration(milliseconds: 130),
            ),
            (r) => r
              ..onLongPressStart = ((_) => _show())
              ..onLongPressEnd = ((_) => _hide())
              ..onLongPressCancel = _hide,
          ),
    },
    GoSecureReveal.tap => {
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (r) => r.onTap = _toggle,
          ),
    },
    GoSecureReveal.always => const {},
  };

  @override
  Widget build(BuildContext context) {
    final palette = widget.style.palette(widget.color);
    final text = _text;
    return Semantics(
      container: true,
      label: text == null ? 'Sealed message' : 'Sealed message, open',
      hint: widget.hasKey ? 'Reads it out or seals it again' : _hint,
      onTap: widget.hasKey && !_always ? _toggle : null,
      child: ColoredBox(
        color: palette.background,
        child: AnimatedBuilder(
          animation: Listenable.merge([_reveal, _arrive, _burn, _denied]),
          builder: (context, _) => Transform.translate(
            offset: Offset(
              sin(_denied.value * pi * 6) * 5 * (1 - _denied.value),
              0,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final grid = _Grid.fit(
                    constraints.maxWidth,
                    MediaQuery.textScalerOf(context),
                  );
                  return SizedBox(
                    width: grid.width,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ExcludeSemantics(
                          child: _Header(
                            signal: widget.signal,
                            style: widget.style,
                            palette: palette,
                            reveal: _reveal.value,
                            burn: _burn.value,
                            open: text != null,
                          ),
                        ),
                        const SizedBox(height: 8),
                        RawGestureDetector(
                          behavior: HitTestBehavior.opaque,
                          gestures: _gestures,
                          child: _Body(
                            letters: widget.signal.letters,
                            grid: grid,
                            palette: palette,
                            reveal: _reveal.value,
                            arrive: _arrive.value,
                            burn: _burn.value,
                            keepsPlace: widget.reveal == GoSecureReveal.hold,
                            open: text == null
                                ? null
                                : widget.textBuilder(
                                    context,
                                    text,
                                    palette.letters,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ExcludeSemantics(
                          child: Text(
                            _hint,
                            style: TextStyle(fontSize: 11, color: palette.dim),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _hint => !widget.hasKey
      ? 'No key on this device'
      : switch (widget.reveal) {
          GoSecureReveal.hold =>
            _text == null ? 'Hold to read' : 'Let go to seal',
          GoSecureReveal.tap => _text == null ? 'Tap to read' : 'Tap to seal',
          GoSecureReveal.always => 'Go Secure',
        };
}

/// Rotors and message details above the letters.
class _Header extends StatelessWidget {
  final GoSecureSignal signal;
  final GoSecureStyle style;
  final GoSecurePalette palette;
  final double reveal, burn;
  final bool open;

  const _Header({
    required this.signal,
    required this.style,
    required this.palette,
    required this.reveal,
    required this.burn,
    required this.open,
  });

  @override
  Widget build(BuildContext context) {
    final text = TextStyle(
      fontFamily: 'JetBrainsMono',
      fontSize: 11,
      color: palette.dim,
    );
    final [left, middle, right] = GoSecureRotors.positionsOf(
      signal.startPosition,
    );
    // Like an odometer: the right wheel turns with every letter.
    final turned = reveal * 26;
    return Row(
      children: [
        if (style != GoSecureStyle.paper) ...[
          Opacity(
            opacity: 1 - 0.55 * burn,
            child: GoSecureRotors(
              positions: [
                left + turned / 13,
                middle + turned / 4,
                right + turned,
              ],
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (style == GoSecureStyle.paper)
                  const TextSpan(
                    text: 'SIGNAL  ',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                TextSpan(text: '${signal.letters.length} = ${signal.keyGroup}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: text,
          ),
        ),
        Icon(
          burn > 0
              ? Icons.key_off_outlined
              : open
              ? Icons.lock_open_outlined
              : Icons.lock_outlined,
          size: 14,
          color: open ? palette.lamp : palette.dim,
        ),
      ],
    );
  }
}

/// The letters, and the text that shows through where they're decoded.
class _Body extends StatelessWidget {
  final String letters;
  final _Grid grid;
  final GoSecurePalette palette;
  final double reveal, arrive, burn;

  /// Whether the text takes no less room than the letters did.
  final bool keepsPlace;
  final Widget? open;

  const _Body({
    required this.letters,
    required this.grid,
    required this.palette,
    required this.reveal,
    required this.arrive,
    required this.burn,
    required this.keepsPlace,
    required this.open,
  });

  static const _maxRows = 8;

  @override
  Widget build(BuildContext context) {
    final open = this.open;
    // While holding, the letters keep their place, or the message would
    // move away from under the finger.
    if (open != null && reveal == 1 && !keepsPlace) {
      return Align(alignment: AlignmentDirectional.topStart, child: open);
    }
    final rows = min(grid.rowsFor(letters.length), _maxRows);
    final painted = CustomPaint(
      size: Size(grid.width, rows * grid.cell.height),
      painter: _LettersPainter(
        letters: letters,
        palette: palette,
        grid: grid,
        rows: rows,
        reveal: reveal,
        arrive: arrive,
        burn: burn,
      ),
    );
    if (open == null) return painted;
    return Stack(
      children: [
        painted,
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) {
            final edge = ((reveal - 0.2) / 0.8).clamp(0.0, 1.0) * 1.3;
            return LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: const [Colors.white, Colors.transparent],
              stops: [(edge - 0.3).clamp(0.0, 1.0), edge.clamp(0.001, 1.0)],
            ).createShader(rect);
          },
          child: open,
        ),
      ],
    );
  }
}

/// How the letters are laid out: as many groups to a row as fit. A signal is
/// always a multiple of twelve groups, so with 6, 4, 3, 2 or 1 of them every
/// row is full.
class _Grid {
  final int perRow;
  final double fontSize;

  const _Grid(this.perRow, this.fontSize);

  /// JetBrains Mono is this wide for its size.
  static const _aspect = 0.6;

  factory _Grid.fit(double width, TextScaler scaler) {
    final largest = scaler.scale(14);
    final smallest = scaler.scale(12.5);
    for (final perRow in const [6, 4, 3, 2]) {
      // Rounded down a little, or the last letter could wrap over the edge.
      final fontSize = width / (_columns(perRow) * _aspect) - 0.01;
      if (fontSize >= smallest) {
        return _Grid(perRow, min(fontSize, largest));
      }
    }
    return _Grid(1, smallest);
  }

  /// Letters and the spaces between groups.
  static int _columns(int perRow) =>
      perRow * (GoSecureCipher.groupLength + 1) - 1;

  Size get cell => Size(fontSize * _aspect, fontSize * 1.45);

  double get width => _columns(perRow) * cell.width;

  int rowsFor(int letters) =>
      (letters / (perRow * GoSecureCipher.groupLength)).ceil();
}

class _LettersPainter extends CustomPainter {
  final String letters;
  final GoSecurePalette palette;
  final _Grid grid;
  final int rows;
  final double reveal, arrive, burn;

  const _LettersPainter({
    required this.letters,
    required this.palette,
    required this.reveal,
    required this.arrive,
    required this.burn,
    required this.grid,
    required this.rows,
  });

  /// The same "random" number between 0 and 1 for the same input.
  static double _noise(int a, int b) {
    final x = sin(a * 12.9898 + b * 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const inGroup = GoSecureCipher.groupLength;
    final cell = grid.cell;
    final fontSize = grid.fontSize;
    final columns = grid.perRow * inGroup;
    final visible = min(letters.length, rows * columns);
    final cut = visible < letters.length;
    final typed = arrive * visible;

    for (var i = 0; i < visible; i++) {
      if (i > typed) break;
      final row = i ~/ columns;
      final column = i % columns;
      var char = letters.codeUnitAt(i);
      var color = palette.letters;
      var opacity = 1.0;
      var glow = false;
      var lift = 0.0;

      if (arrive < 1 && i > typed - 3) {
        color = palette.lamp;
        glow = palette.glow;
      }
      if (reveal > 0) {
        // A diagonal front runs over the letters. In it they spin.
        final along = (row / rows + column / columns * 0.5) / 1.5;
        final local = (reveal * 1.35 - along - 0.08 * _noise(i, 3)) / 0.35;
        if (local >= 1) continue;
        if (local > 0) {
          char = 0x41 + (_noise(i, (reveal * 45).floor()) * 26).floor();
          color = palette.lamp;
          glow = palette.glow;
          opacity = 1 - local * local;
        }
      }
      if (burn > 0) {
        // Letters catch fire in no particular order and leave ash.
        final local = burn >= 1
            ? 1.0
            : ((burn * 1.5 - _noise(i, 7)) / 0.5).clamp(0.0, 1.0);
        if (local > 0 && local < 1) {
          color = Color.lerp(
            const Color(0xFFFFE08A),
            const Color(0xFFD9480F),
            (local * 4).round() / 4,
          )!;
          glow = true;
          lift = sin(local * pi) * 3;
        } else if (local >= 1) {
          color = palette.dim;
          opacity = 0.3 + 0.4 * _noise(i, 11);
        }
      }
      // More than fits: the last row fades out.
      if (cut && row == rows - 1) opacity *= 1 - column / columns;

      final faded = GoSecureGlyphs.faded(color, opacity);
      if (faded.a == 0) continue;
      final glyph = GoSecureGlyphs.of(
        char,
        color: faded,
        size: fontSize,
        bold: glow,
        glow: glow,
      );
      glyph.paint(
        canvas,
        Offset(
          (column + column ~/ inGroup) * cell.width,
          row * cell.height + (cell.height - glyph.height) / 2 - lift,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_LettersPainter old) =>
      old.letters != letters ||
      old.palette != palette ||
      old.reveal != reveal ||
      old.arrive != arrive ||
      old.burn != burn ||
      old.rows != rows ||
      old.grid.fontSize != grid.fontSize ||
      old.grid.perRow != grid.perRow;
}
