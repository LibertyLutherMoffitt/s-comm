// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';
import 'dart:ui' as ui;

import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:fluffychat/s_comm/hollow_purple.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Something that happens over the whole chat when a message arrives. It's an
/// ordinary message with the emoji in it, so other apps show that. Element's
/// web app has effects of its own for the first two emoji.
enum SCommEffect {
  confetti('🎉', 'Send your message with confetti', Duration(seconds: 4)),
  snow('❄️', 'Send your message with snow', Duration(seconds: 8)),
  explosion('💥', 'Send your message with an explosion', Duration(seconds: 2)),
  rain('💧', 'Send your message with raining emoji', Duration(seconds: 5));

  final String emoji;
  final String hint;
  final Duration duration;

  const SCommEffect(this.emoji, this.hint, this.duration);

  /// In the message, next to its text.
  static const key = 'top.ws42.scomm.effect';

  /// What [rain] is made of: an emoji, or the `mxc:` address of a custom one.
  static const dropKey = 'top.ws42.scomm.effect_drop';

  /// The rain that is Gojo's Hollow Purple instead: blue and red come
  /// together and the purple mass that they make tears through the chat.
  static const hollowPurple = '🟣';

  static const _hollowPurpleTime = Duration(milliseconds: 6500);

  /// How to use it, for the message field's suggestions.
  String get example =>
      this == rain ? '/rain :emoji: <message>' : '/$name <message>';

  static SCommEffect? named(Object? name) =>
      values.where((effect) => effect.name == name).firstOrNull;

  static SCommEffect? of(Event event) =>
      event.redacted ? null : named(event.content[key]);

  static final _command = RegExp(r'^/(\w+)(?:\s+|$)');

  static final _firstWord = RegExp(r'^(\S+)(?:\s+|$)');
  static final _shortcode = RegExp(r'^:([^\s:]+):$');

  /// The message to send for [text] with an effect, like "/confetti Well
  /// done!" or "/rain :watermelon:", and the effect to put in its content.
  /// Null if it's anything else.
  static ({String text, Map<String, Object?> content})? parse(
    String text,
    Room room,
  ) {
    final command = _command.firstMatch(text);
    final effect = named(command?[1]!.toLowerCase());
    if (effect == null) return null;
    text = text.substring(command!.end).trimRight();
    var emoji = effect.emoji;
    var drop = emoji;
    if (effect == rain) {
      final word = _firstWord.firstMatch(text);
      final found = word == null ? null : _dropFor(word[1]!, room);
      if (found != null) {
        (emoji, drop) = found;
        text = text.substring(word!.end);
      }
    }
    return (
      text: _withEmoji(text, emoji),
      content: {key: effect.name, if (effect == rain) dropKey: drop},
    );
  }

  /// The emoji [word] is, as it goes into the message, and as a [dropKey].
  static (String, String)? _dropFor(String word, Room room) {
    if (SCommShortcodes.isEmoji(word)) return (word, word);
    final name = _shortcode.firstMatch(word)?[1];
    if (name == null) return null;
    final packs = room.getImagePacksFlat(ImagePackUsage.emoticon);
    // From a certain pack it's `:pack~name:`.
    final parts = name.split('~');
    final custom = [
      for (final MapEntry(key: pack, value: emotes) in packs.entries)
        if (parts.length != 2)
          ?emotes[name]
        else if (pack == parts.first)
          ?emotes[parts.last],
    ].firstOrNull;
    if (custom != null) return (word, custom);
    final emoji = SCommShortcodes.emojiFor(name);
    return emoji == null ? null : (emoji, emoji);
  }

  /// What [event] lets rain. Others can write anything there.
  static String dropOf(Event event) {
    final drop = event.content[dropKey];
    return drop is String &&
            (_mxcOf(drop) != null || SCommShortcodes.isEmoji(drop))
        ? drop
        : rain.emoji;
  }

  static Uri? _mxcOf(String drop) {
    final uri = Uri.tryParse(drop);
    return uri != null && uri.isScheme('mxc') && uri.host.isNotEmpty
        ? uri
        : null;
  }

  static String _withEmoji(String text, String emoji) => text.isEmpty
      ? emoji
      : text.contains(emoji)
      ? text
      // On its own line it can't end up in a list or a block of code.
      : '$text${text.contains('\n') ? '\n\n' : ' '}$emoji';

  /// Makes the commands known, so the message field suggests them. GoSecure's
  /// sendText deals with them, and never leaves it to [client].
  static void register(Client client) {
    for (final effect in values) {
      client.addCommand(
        effect.name,
        (args, _) => throw UnsupportedError('Sent without GoSecure.sendText'),
      );
    }
  }
}

/// Plays the effects of messages that come in, over the chat.
class SCommEffects extends StatefulWidget {
  final Room room;
  final Timeline? timeline;
  final String? threadId;

  /// The last message read before the chat was opened, or empty if all were.
  final String readUpTo;

  const SCommEffects({
    super.key,
    required this.room,
    required this.timeline,
    required this.threadId,
    required this.readUpTo,
  });

  @override
  State<SCommEffects> createState() => _SCommEffectsState();
}

class _SCommEffectsState extends State<SCommEffects>
    with SingleTickerProviderStateMixin {
  /// How old a message may be when it comes in, or when you open a chat with
  /// it unread.
  static const _fresh = Duration(minutes: 1);
  static const _unread = Duration(days: 2);

  /// Older ones aren't on screen.
  static const _newest = 50;

  late final _controller = AnimationController(vsync: this);
  final _seen = <String>{};
  bool _opened = false;
  _Scene? _scene;

  /// Counts them, so that one whose picture comes late can't replace a newer.
  int _plays = 0;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status.isCompleted && mounted) _show(null);
    });
    _lookSoon();
  }

  @override
  void didUpdateWidget(SCommEffects old) {
    super.didUpdateWidget(old);
    if (old.room.id != widget.room.id) {
      _seen.clear();
      _opened = false;
      _plays++;
      _controller.reset();
      _scene?.drop?.dispose();
      _scene = null;
    }
    _lookSoon();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scene?.drop?.dispose();
    super.dispose();
  }

  void _lookSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _look();
  });

  void _look() {
    final timeline = widget.timeline;
    if (timeline == null) return;
    final now = DateTime.now();
    var unread = !_opened && widget.readUpTo.isNotEmpty;
    _opened = true;
    Event? newest;
    for (final event in timeline.events.take(_newest)) {
      if (event.eventId == widget.readUpTo) unread = false;
      final effect = SCommEffect.of(event);
      if (effect == null) continue;
      final inThread = event.relationshipType == RelationshipTypes.thread
          ? event.relationshipEventId
          : null;
      if (inThread != widget.threadId) continue;
      // Yours has another ID once it's sent.
      final isNew = _seen.add(event.transactionId ?? event.eventId);
      final own = event.senderId == widget.room.client.userID;
      final limit = unread && !own ? _unread : _fresh;
      if (isNew && now.difference(event.originServerTs) < limit) {
        newest ??= event;
      }
    }
    if (newest != null) _play(newest);
  }

  void _show(_Scene? scene) {
    final old = _scene;
    setState(() => _scene = scene);
    old?.drop?.dispose();
  }

  Future<void> _play(Event event) async {
    if (!SCommSettings.messageEffects.value ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final effect = SCommEffect.of(event)!;
    final play = ++_plays;
    _Drop? drop;
    if (effect == SCommEffect.rain) {
      final style = Theme.of(context).textTheme.bodyLarge;
      final emoji = SCommEffect.dropOf(event);
      final mxc = SCommEffect._mxcOf(emoji);
      final image = mxc == null ? null : await _load(mxc);
      if (!mounted || play != _plays) {
        image?.dispose();
        return;
      }
      drop = image == null
          ? _EmojiDrop(mxc == null ? emoji : effect.emoji, style)
          : _ImageDrop(image);
    }
    final purple =
        effect == SCommEffect.rain &&
        SCommEffect.dropOf(event).replaceAll('\u{FE0F}', '') ==
            SCommEffect.hollowPurple;
    _show(_Scene(effect, drop, hollowPurple: purple));
    _controller
      ..duration = purple ? SCommEffect._hollowPurpleTime : effect.duration
      ..forward(from: 0);
  }

  /// Null if it can't be had, or is no picture.
  Future<ui.Image?> _load(Uri mxc) async {
    try {
      final bytes = await widget.room.client
          .downloadMxcCached(mxc)
          .timeout(const Duration(seconds: 10));
      final codec = await ui.instantiateImageCodec(bytes, targetHeight: 96);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (e) {
      Logs().w('s-comm: no picture for the rain', e);
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    if (scene == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _EffectPainter(scene, _controller),
          ),
        ),
      ),
    );
  }
}

/// One run of an effect, and where its pieces go.
class _Scene {
  final SCommEffect effect;
  final _Drop? drop;
  final List<SCommEffectPiece> pieces;

  /// Played as [SCommEffect.hollowPurple].
  final bool hollowPurple;

  factory _Scene(SCommEffect effect, _Drop? drop, {bool hollowPurple = false}) {
    final random = Random();
    // Emoji are larger, so there are fewer of them.
    final count = drop == null || hollowPurple ? 140 : 70;
    return _Scene._(effect, drop, [
      for (var i = 0; i < count; i++) SCommEffectPiece(random),
    ], hollowPurple);
  }

  const _Scene._(this.effect, this.drop, this.pieces, this.hollowPurple);
}

/// What rains, painted around the canvas's origin, about 32 pixels high.
sealed class _Drop {
  void paint(Canvas canvas);
  void dispose();
}

class _EmojiDrop implements _Drop {
  final TextPainter _text;

  _EmojiDrop(String emoji, TextStyle? style)
    : _text = TextPainter(
        text: TextSpan(
          text: emoji,
          style: (style ?? const TextStyle()).copyWith(fontSize: 26),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas) =>
      _text.paint(canvas, -_text.size.center(Offset.zero));

  @override
  void dispose() => _text.dispose();
}

class _ImageDrop implements _Drop {
  final ui.Image _image;

  _ImageDrop(this._image);

  @override
  void paint(Canvas canvas) => paintImage(
    canvas: canvas,
    rect: Rect.fromCenter(center: Offset.zero, width: 32, height: 32),
    image: _image,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.medium,
  );

  @override
  void dispose() => _image.dispose();
}

class _EffectPainter extends CustomPainter {
  final _Scene scene;
  final Animation<double> time;

  _EffectPainter(this.scene, this.time) : super(repaint: time);

  static const _confetti = [
    Color(0xFFD01D38),
    Color(0xFFF2B632),
    Color(0xFF3FA34D),
    Color(0xFF3D7DD8),
    Color(0xFFB14FC5),
    Color(0xFFF27F3D),
  ];
  static const _fire = [
    Color(0xFFFFF1B8),
    Color(0xFFFFC53D),
    Color(0xFFFF7A1A),
    Color(0xFFD9310F),
    Color(0xFF5B4A45),
  ];

  static Color _pick(List<Color> colors, double at) =>
      colors[(at * colors.length).floor()];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    switch (scene.effect) {
      case SCommEffect.confetti:
        _paintConfetti(canvas, size);
      case SCommEffect.snow:
        _paintSnow(canvas, size);
      case SCommEffect.explosion:
        _paintExplosion(canvas, size);
      case SCommEffect.rain when scene.hollowPurple:
        SCommHollowPurple(canvas, size, time.value, scene.pieces).paint();
      case SCommEffect.rain:
        _paintRain(canvas, size);
    }
  }

  void _paintConfetti(Canvas canvas, Size size) {
    final t = time.value;
    final paint = Paint();
    for (final piece in scene.pieces) {
      final y =
          -20 -
          piece.y * size.height * 0.6 +
          t * size.height * (1.8 + piece.speed);
      final sway = sin((t * 3 + piece.turn) * 2 * pi) * 24;
      canvas.save();
      canvas.translate(piece.x * size.width + sway, y);
      canvas.rotate((t * 4 * (piece.speed - 0.5) + piece.turn) * 2 * pi);
      // Flat pieces turning over.
      canvas.scale(1, cos((t * 6 + piece.turn) * 2 * pi));
      final width = 6 + piece.size * 7;
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: width, height: width * 0.6),
        paint..color = _pick(_confetti, piece.color),
      );
      canvas.restore();
    }
  }

  void _paintSnow(Canvas canvas, Size size) {
    final t = time.value;
    // It thins out instead of stopping.
    final fade = t < 0.8 ? 1.0 : (1 - t) / 0.2;
    final flake = Paint()..color = Colors.white.withValues(alpha: 0.9 * fade);
    // For light themes, where white alone wouldn't show.
    final edge = Paint()
      ..color = const Color(0xFF7FA6C9).withValues(alpha: 0.7 * fade)
      ..style = PaintingStyle.stroke;
    for (final piece in scene.pieces) {
      final y =
          -10 -
          piece.y * size.height +
          t * size.height * (1.4 + piece.speed * 1.2);
      final sway = sin((t * 2 + piece.turn) * 2 * pi) * 18;
      final at = Offset(piece.x * size.width + sway, y);
      final radius = 1.5 + piece.size * 3;
      canvas.drawCircle(at, radius, flake);
      canvas.drawCircle(at, radius, edge);
    }
  }

  void _paintRain(Canvas canvas, Size size) {
    final t = time.value;
    for (final piece in scene.pieces) {
      // Even the last and slowest one is out at the bottom in the end.
      final y =
          -30 -
          piece.y * size.height * 0.9 +
          t * (size.height * (1.95 + piece.speed) + 60);
      if (y > size.height + 30) continue;
      canvas.save();
      canvas.translate(piece.x * size.width, y);
      canvas.rotate(sin((t * 2 + piece.turn) * 2 * pi) * 0.35);
      canvas.scale(0.7 + piece.size * 0.6);
      scene.drop?.paint(canvas);
      canvas.restore();
    }
  }

  void _paintExplosion(Canvas canvas, Size size) {
    final t = time.value;
    final center = size.center(Offset.zero);
    final reach = size.longestSide * 0.6;
    final out = Curves.easeOutCubic.transform(t);
    // The fireball, gone after the first third. One flash, never a flicker.
    if (t < 0.35) {
      final fade = 1 - t / 0.35;
      final radius = reach * (0.15 + out * 0.6);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              _fire.first.withValues(alpha: 0.8 * fade),
              _fire[2].withValues(alpha: 0.5 * fade),
              _fire[3].withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
    canvas.drawCircle(
      center,
      reach * out,
      Paint()
        ..color = _fire[1].withValues(alpha: 0.5 * (1 - t))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14 * (1 - t),
    );
    final paint = Paint();
    for (final piece in scene.pieces) {
      final angle = piece.turn * 2 * pi;
      final distance = reach * out * (0.2 + piece.speed);
      final at =
          center +
          Offset(cos(angle), sin(angle)) * distance +
          Offset(0, size.height * 0.35 * t * t);
      canvas.drawCircle(
        at,
        (2 + piece.size * 6) * (1 - t * 0.7),
        paint..color = _pick(_fire, piece.color).withValues(alpha: 1 - t),
      );
    }
  }

  @override
  bool shouldRepaint(_EffectPainter old) => old.scene != scene;
}
