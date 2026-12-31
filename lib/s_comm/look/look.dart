// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/peek.dart';
import 'package:fluffychat/s_comm/look/system_font.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:material_ui/material_ui.dart';

enum BubbleShape { round, square, hexagonal, none }

enum MessageLayout {
  /// Others on the left, mine on the right (the default).
  split,

  /// Mine on the left, others on the right.
  mirrored,
  left,
  right,
  center,
}

enum MessageSide { left, right, center }

enum AvatarShape { circle, squircle, rounded, square, hexagon }

enum AvatarOutline { none, thin, thick }

/// How big emoji reactions are under messages.
enum ReactionSize {
  normal(1.0),
  large(1.4),
  huge(1.8);

  final double scale;
  const ReactionSize(this.scale);
}

/// A named look, applied in one tap from Settings > s-comm.
class LookPreset {
  final String id;
  final String name;
  final Color? primary;
  final Color? background;
  final Color? accent;
  final bool amoled;
  final bool whiteText;

  /// Null keeps the font that was chosen by hand.
  final SCommFont? font;
  final BubbleShape bubbleShape;
  final MessageLayout layout;
  final bool showAvatars;
  final AvatarShape avatarShape;

  /// Null keeps the outline that was chosen by hand.
  final AvatarOutline? avatarOutline;

  const LookPreset({
    required this.id,
    required this.name,
    this.primary,
    this.background,
    this.accent,
    this.amoled = false,
    this.whiteText = false,
    this.font,
    this.bubbleShape = BubbleShape.round,
    this.layout = MessageLayout.split,
    this.showAvatars = true,
    this.avatarShape = AvatarShape.circle,
    this.avatarOutline,
  });
}

/// s-comm's theming, kept in its own files so FluffyChat updates don't
/// conflict with it. Upstream code calls in at a few places only.
abstract class SCommLook {
  static const colorPresets = <(String, Color)>[
    ('Watermelon', Color(0xFFE5484D)),
    ('Rind', Color(0xFF2F9E44)),
    ('ws42 grey', Color(0xFF6B7A8F)),
    ('Budgie', Color(0xFF8FB339)),
    ('Ocean', Color(0xFF1E88E5)),
    ('Grape', Color(0xFF7048E8)),
    ('Sunset', Color(0xFFF76707)),
    ('Gold', Color(0xFFF2C94C)),
    ('Teal', Color(0xFF0CA678)),
    ('Rose', Color(0xFFE64980)),
    ('Brass', brass),
    ('FluffyChat', AppConfig.primaryColor),
  ];

  /// FluffyChat's own default colour, before s-comm's brass.
  static const fluffyChatSeed = 0xFF5625BA;

  /// The colours of s-comm's icon: the brass of its hexagon, the red of
  /// the watermelon, and the dark plum ground behind it.
  static const brass = Color(0xFFD6AE57);
  static const melon = Color(0xFFD01D38);
  static const ground = Color(0xFF120A16);

  /// The look a new install starts with.
  static const defaultPresetId = 's-comm';

  static const presets = <LookPreset>[
    LookPreset(
      id: defaultPresetId,
      name: 's-comm (default)',
      primary: brass,
      background: ground,
      accent: melon,
      avatarShape: AvatarShape.hexagon,
      avatarOutline: AvatarOutline.thin,
    ),
    LookPreset(
      id: 'fluffychat',
      name: 'FluffyChat',
      primary: Color(fluffyChatSeed),
      avatarOutline: AvatarOutline.none,
    ),
    LookPreset(
      id: 'ws42',
      name: 'ws42 (watermelon)',
      primary: Color(0xFFE5484D),
      accent: Color(0xFF2F9E44),
      avatarShape: AvatarShape.squircle,
    ),
    LookPreset(
      id: 'discord',
      name: 'Discord',
      primary: Color(0xFF5865F2),
      background: Color(0xFF313338),
      bubbleShape: BubbleShape.none,
      layout: MessageLayout.left,
    ),
    LookPreset(
      id: 'signal',
      name: 'Signal',
      primary: Color(0xFF3A76F0),
      background: Color(0xFF121212),
    ),
    LookPreset(
      id: 'google_messages',
      name: 'Google Messages',
      primary: Color(0xFF0B57D0),
      accent: Color(0xFF00639B),
    ),
    LookPreset(
      id: 'telegram',
      name: 'Telegram',
      primary: Color(0xFF2AABEE),
      background: Color(0xFF17212B),
      bubbleShape: BubbleShape.square,
    ),
    LookPreset(
      id: 'terminal',
      name: 'Terminal (iamb)',
      primary: Color(0xFF2F9E44),
      accent: Color(0xFF1E88E5),
      amoled: true,
      bubbleShape: BubbleShape.none,
      layout: MessageLayout.left,
      showAvatars: false,
    ),
    LookPreset(id: 'amoled', name: 'AMOLED', amoled: true, showAvatars: false),
    LookPreset(
      id: 'amoled_runic',
      name: 'AMOLED Runic',
      primary: Colors.white,
      amoled: true,
      whiteText: true,
      font: SCommFont.runic,
      bubbleShape: BubbleShape.hexagonal,
      showAvatars: false,
    ),
  ];

  static Color? _color(SCommSetting<int> setting) =>
      setting.value == 0 ? null : Color(setting.value);

  static Color? get backgroundColor => _color(SCommSettings.backgroundColor);
  static Color? get accentColor => _color(SCommSettings.accentColor);
  static bool get amoled => SCommSettings.amoled.value;

  /// White text and greys in place of every colour, in dark mode only.
  static bool whiteText(Brightness brightness) =>
      brightness == Brightness.dark && SCommSettings.whiteText.value;

  static T _enum<T extends Enum>(List<T> values, String name, T fallback) =>
      values.where((v) => v.name == name).firstOrNull ?? fallback;

  static BubbleShape get bubbleShape => _enum(
    BubbleShape.values,
    SCommSettings.bubbleShape.value,
    BubbleShape.round,
  );

  static MessageLayout get layout => _enum(
    MessageLayout.values,
    SCommSettings.messageLayout.value,
    MessageLayout.split,
  );

  static AvatarShape get avatarShape => _enum(
    AvatarShape.values,
    SCommSettings.avatarShape.value,
    AvatarShape.circle,
  );

  static AvatarOutline get avatarOutline => _enum(
    AvatarOutline.values,
    SCommSettings.avatarOutline.value,
    AvatarOutline.none,
  );

  static bool get showAvatarsInChat => SCommSettings.showAvatars.value;

  /// Names in a column to the left of the messages (Discord's compact
  /// mode). Only with profile pictures off, whose place it takes.
  static bool get namesBeside =>
      !showAvatarsInChat && SCommSettings.namesBeside.value;

  /// The width of that column.
  static const namesBesideWidth = 112.0;

  /// How wide the messages and the message field may get: FluffyChat's
  /// limit, or the whole width of the chat, where messages go to its edges.
  static double get timelineMaxWidth => SCommSettings.fullWidthChat.value
      ? double.infinity
      : FluffyThemes.maxTimelineWidth;

  /// How wide one message bubble may get. With the whole width on, text
  /// runs as far as the chat goes before it wraps.
  static double get bubbleMaxWidth => SCommSettings.fullWidthChat.value
      ? double.infinity
      : FluffyThemes.columnWidth * 1.5;

  static ReactionSize get reactionSize => _enum(
    ReactionSize.values,
    SCommSettings.reactionSize.value,
    ReactionSize.normal,
  );

  /// What the slider in Settings > s-comm goes from and to.
  static const minAvatarScale = 0.6, maxAvatarScale = 1.6;

  /// Kept within the slider's range: a theme somebody sent, or another
  /// device's settings, can hold any number.
  static double get avatarScale =>
      SCommSettings.avatarScale.value.clamp(minAvatarScale, maxAvatarScale);

  static SCommFont get _storedFont =>
      _enum(SCommFont.values, SCommSettings.font.value, SCommFont.system);

  /// Whether the look brought the runes, as its font. They leave with it.
  static bool get _runesFromLook => _storedFont == SCommFont.runic;

  /// Whether letters are drawn as runes, from the switch or the look.
  static bool get runes => SCommSettings.runes.value || _runesFromLook;

  static Future<void> setRunes(bool on) async {
    SCommPeek.reset();
    await SCommSettings.runes.setItem(on);
    if (!on && _runesFromLook) {
      await SCommSettings.font.setItem(SCommFont.system.name);
      await SCommSettings.themePreset.setItem('');
    }
  }

  /// The font behind the runes, or the only one without them.
  static SCommFont get font => _runesFromLook ? SCommFont.system : _storedFont;

  /// Changes the font, but keeps the runes if they are on.
  static Future<void> setFont(SCommFont font) async {
    if (runes) await SCommSettings.runes.setItem(true);
    await SCommSettings.font.setItem(font.name);
  }

  /// The font to draw with: the chosen one, unless peeking behind the runes.
  static SCommFont get _shownFont =>
      runes && !SCommPeek.active ? SCommFont.runic : font;

  /// Whether text shows as runes right now.
  static bool get showsRunes => _shownFont == SCommFont.runic;

  static String? get textFontFamily => switch (_shownFont) {
    SCommFont.system => SCommSystemFont.family,
    SCommFont.jetBrainsMono => SCommFonts.jetBrainsMono,
    SCommFont.runic => SCommFonts.runic,
  };

  /// For links, addresses, code, keys, passwords and the way back out of the
  /// runes: runes have no upper and lower case, so these stay in Latin
  /// letters. Null with any other font. Doesn't depend on peeking, so these
  /// don't change while the rest does.
  static String? get exactFont => runes ? SCommFonts.jetBrainsMono : null;

  static TextStyle? get exactText =>
      exactFont == null ? null : TextStyle(fontFamily: exactFont);

  /// For code in messages, where columns have to line up.
  static const codeText = TextStyle(fontFamily: SCommFonts.jetBrainsMono);

  /// Colour emoji first where we bring them, then the text font.
  static String? get fontFamily =>
      SCommFonts.emojiLoaded ? SCommFonts.emojiFamily : textFontFamily;

  static List<String>? get fontFamilyFallback {
    final text = textFontFamily;
    return SCommFonts.emojiLoaded && text != null ? [text] : null;
  }

  /// Our colours on top of the seed-generated scheme.
  static ColorScheme adjust(ColorScheme scheme) {
    final adjusted = _adjustColors(scheme);
    if (!whiteText(scheme.brightness)) return adjusted;
    const container = Color(0xFF242424);
    return adjusted.copyWith(
      primary: Colors.white,
      onPrimary: Colors.black,
      primaryContainer: container,
      onPrimaryContainer: Colors.white,
      primaryFixed: Colors.white,
      onPrimaryFixed: Colors.black,
      secondary: Colors.white,
      onSecondary: Colors.black,
      secondaryContainer: container,
      onSecondaryContainer: Colors.white,
      tertiary: Colors.white,
      onTertiary: Colors.black,
      tertiaryContainer: container,
      onTertiaryContainer: Colors.white,
      onSurface: Colors.white,
      onSurfaceVariant: Colors.white,
      outline: const Color(0xFF8A8A8A),
      outlineVariant: const Color(0xFF3A3A3A),
      surfaceTint: Colors.transparent,
    );
  }

  static ColorScheme _adjustColors(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final accent = accentColor;
    if (accent != null) {
      final a = ColorScheme.fromSeed(
        seedColor: accent,
        brightness: scheme.brightness,
      );
      scheme = scheme.copyWith(
        secondary: a.primary,
        onSecondary: a.onPrimary,
        secondaryContainer: a.primaryContainer,
        onSecondaryContainer: a.onPrimaryContainer,
        tertiary: a.tertiary,
        onTertiary: a.onTertiary,
        tertiaryContainer: a.tertiaryContainer,
        onTertiaryContainer: a.onTertiaryContainer,
      );
    }
    if (dark && amoled) {
      return scheme.copyWith(
        surface: Colors.black,
        surfaceDim: Colors.black,
        surfaceBright: const Color(0xFF1A1A1A),
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF060606),
        surfaceContainer: const Color(0xFF0C0C0C),
        surfaceContainerHigh: const Color(0xFF121212),
        surfaceContainerHighest: const Color(0xFF181818),
        onSurface: Colors.white,
        primaryContainer: Color.lerp(scheme.primaryContainer, Colors.black, .5),
        secondaryContainer: Color.lerp(
          scheme.secondaryContainer,
          Colors.black,
          .5,
        ),
        tertiaryContainer: Color.lerp(
          scheme.tertiaryContainer,
          Colors.black,
          .5,
        ),
      );
    }
    final background = backgroundColor;
    // A background only fits the mode with the same brightness, or the text
    // would vanish: a dark background is used in dark mode, a light one in
    // light mode.
    if (background != null &&
        (ThemeData.estimateBrightnessForColor(background) ==
            scheme.brightness)) {
      final towards = dark ? Colors.white : Colors.black;
      Color step(double t) => Color.lerp(background, towards, t)!;
      return scheme.copyWith(
        surface: background,
        surfaceDim: Color.lerp(background, Colors.black, .06),
        surfaceBright: step(.08),
        surfaceContainerLowest: Color.lerp(background, Colors.black, .04),
        surfaceContainerLow: step(.025),
        surfaceContainer: step(.05),
        surfaceContainerHigh: step(.08),
        surfaceContainerHighest: step(.11),
      );
    }
    return scheme;
  }

  /// Which side a message goes on.
  static MessageSide sideOf({required bool ownMessage}) => switch (layout) {
    MessageLayout.split => ownMessage ? MessageSide.right : MessageSide.left,
    MessageLayout.mirrored => ownMessage ? MessageSide.left : MessageSide.right,
    MessageLayout.left => MessageSide.left,
    MessageLayout.right => MessageSide.right,
    MessageLayout.center => MessageSide.center,
  };

  /// The bubble's outline. [rounded] is FluffyChat's shape, with the flat
  /// corner towards the sender.
  static ShapeBorder bubbleBorder(BorderRadius rounded) =>
      bubbleBorderFor(bubbleShape, rounded);

  static ShapeBorder bubbleBorderFor(BubbleShape shape, BorderRadius rounded) =>
      switch (shape) {
        BubbleShape.round ||
        BubbleShape.none => RoundedRectangleBorder(borderRadius: rounded),
        BubbleShape.square => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(3),
        ),
        BubbleShape.hexagonal => BeveledRectangleBorder(
          borderRadius: BorderRadius.circular(AppConfig.borderRadius * 0.8),
        ),
      };

  /// Whether messages are drawn without a bubble, like Discord.
  static bool get noBubbles => bubbleShape == BubbleShape.none;

  /// Whether your own messages already stand apart, on a side and in a
  /// bubble colour of their own, so they can skip the avatar and name as in
  /// FluffyChat. Otherwise they need them, or they read as someone else's.
  static bool get ownMessagesStandApart =>
      !noBubbles &&
      (layout == MessageLayout.split || layout == MessageLayout.mirrored);

  /// How far inside the avatar's edge its picture is clipped: under the
  /// outline, so the picture's anti-aliased rim never shows outside it.
  static double get avatarPictureInset =>
      avatarOutline == AvatarOutline.none ? 0 : 1;

  /// The avatar outline shape for a [size]-pixel avatar.
  static ShapeBorder avatarBorder(double size, Color outlineColor) =>
      avatarBorderFor(avatarShape, avatarOutline, size, outlineColor);

  /// [avatarBorder] for a given shape and outline (previews, tests).
  static ShapeBorder avatarBorderFor(
    AvatarShape avatarShape,
    AvatarOutline avatarOutline,
    double size,
    Color outlineColor,
  ) {
    final side = switch (avatarOutline) {
      AvatarOutline.none => BorderSide.none,
      AvatarOutline.thin => BorderSide(
        color: outlineColor,
        width: max(1, size / 32),
      ),
      AvatarOutline.thick => BorderSide(
        color: outlineColor,
        width: max(2, size / 16),
      ),
    };
    return switch (avatarShape) {
      AvatarShape.circle => CircleBorder(side: side),
      AvatarShape.squircle => RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(size / 3),
        side: side,
      ),
      AvatarShape.rounded => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(size / 5),
        side: side,
      ),
      AvatarShape.square => RoundedRectangleBorder(side: side),
      AvatarShape.hexagon => _HexagonBorder(side: side),
    };
  }

  static Future<void> applyPreset(
    LookPreset preset, {
    required Future<void> Function(Color? color) setPrimaryColor,
  }) async {
    SCommPeek.reset();
    await SCommSettings.themePreset.setItem(preset.id);
    await setPrimaryColor(preset.primary);
    await SCommSettings.backgroundColor.setItem(
      preset.background?.toARGB32() ?? 0,
    );
    await SCommSettings.accentColor.setItem(preset.accent?.toARGB32() ?? 0);
    await SCommSettings.amoled.setItem(preset.amoled);
    await SCommSettings.whiteText.setItem(preset.whiteText);
    // Leaving a preset that brought the runes also leaves the runes, unless
    // they were turned on by hand.
    final font =
        preset.font ?? (SCommLook._runesFromLook ? SCommFont.system : null);
    if (font != null) await SCommSettings.font.setItem(font.name);
    await SCommSettings.bubbleShape.setItem(preset.bubbleShape.name);
    await SCommSettings.messageLayout.setItem(preset.layout.name);
    await SCommSettings.showAvatars.setItem(preset.showAvatars);
    await SCommSettings.avatarShape.setItem(preset.avatarShape.name);
    final outline = preset.avatarOutline;
    if (outline != null) {
      await SCommSettings.avatarOutline.setItem(outline.name);
    }
  }
}

/// A pointy-top hexagon, for avatars.
class _HexagonBorder extends OutlinedBorder {
  const _HexagonBorder({super.side});

  Path _path(Rect rect) {
    final c = rect.center;
    final r = min(rect.width, rect.height) / 2;
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final angle = pi / 6 + i * pi / 3;
      final p = Offset(c.dx + r * cos(angle), c.dy + r * sin(angle));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  // The outline is drawn as a band just inside the hexagon's own edge (the
  // avatar clips its picture a pixel further in, see [avatarPictureInset]).
  bool get _outlined => side.style != BorderStyle.none && side.width > 0;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(_outlined ? side.width * 2 / sqrt(3) : 0));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (!_outlined) return;
    final outer = _path(rect);
    canvas
      ..save()
      ..clipPath(outer)
      ..drawPath(
        outer,
        side.toPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = side.width * 2
          ..strokeJoin = StrokeJoin.miter,
      )
      ..restore();
  }

  @override
  ShapeBorder scale(double t) => _HexagonBorder(side: side.scale(t));

  @override
  _HexagonBorder copyWith({BorderSide? side}) =>
      _HexagonBorder(side: side ?? this.side);
}

extension SCommLatinLetters on Widget {
  /// For dialogs that ask to confirm something: Latin letters in the system
  /// font instead of runes.
  Widget withLatinLetters() => Builder(
    builder: (context) {
      if (!SCommLook.showsRunes) return this;
      final theme = Theme.of(context);
      final system =
          SCommSystemFont.family ??
          Typography.material2021(
            platform: theme.platform,
          ).white.bodyMedium?.fontFamily;
      final emoji = SCommFonts.emojiLoaded;
      final family = emoji ? SCommFonts.emojiFamily : system;
      final fallback = [if (emoji && system != null) system];
      return Theme(
        data: theme.copyWith(
          textTheme: theme.textTheme.apply(
            fontFamily: family,
            fontFamilyFallback: fallback,
          ),
        ),
        child: this,
      );
    },
  );
}
