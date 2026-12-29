// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Themes you can send as a message: Settings > s-comm > Look > Share this theme
/// sends your look to a chat (another person, or a room of your own to keep
/// it in), and s-comm shows such a message as a card with a preview and a
/// button to use it. Other clients see the theme's name and its JSON.
abstract final class SCommSharedTheme {
  static const key = 'top.ws42.scomm.theme';
  static const _version = 1;

  /// The look settings a theme carries.
  static const settings = <SCommSetting<Object>>[
    SCommSettings.backgroundColor,
    SCommSettings.accentColor,
    SCommSettings.amoled,
    SCommSettings.whiteText,
    SCommSettings.font,
    SCommSettings.bubbleShape,
    SCommSettings.messageLayout,
    SCommSettings.fullWidthChat,
    SCommSettings.reactionSize,
    SCommSettings.reactionAvatars,
    SCommSettings.showAvatars,
    SCommSettings.namesBeside,
    SCommSettings.avatarShape,
    SCommSettings.avatarOutline,
    SCommSettings.avatarScale,
  ];

  /// The look in use now, as a theme called [name].
  static Map<String, Object?> current(String name) => {
    'version': _version,
    'name': name,
    'primary': AppSettings.colorSchemeSeedInt.value,
    'settings': {
      for (final s in settings) _short(s): s.value,
      // As the font, so whoever uses the theme leaves the runes with it.
      if (SCommLook.runes) _short(SCommSettings.font): SCommFont.runic.name,
    },
  };

  static String _short(SCommSetting<Object> setting) =>
      setting.key.substring(setting.key.lastIndexOf('.') + 1);

  /// A message carrying [theme].
  static Map<String, Object?> content(Map<String, Object?> theme) {
    final name = theme['name'];
    final json = const JsonEncoder.withIndent('  ').convert(theme);
    return {
      'msgtype': MessageTypes.Text,
      'body': 's-comm theme: $name\n```json\n$json\n```',
      'format': 'org.matrix.custom.html',
      'formatted_body':
          '<p>s-comm theme: ${htmlEscape.convert('$name')}</p>'
          '<pre><code class="language-json">${htmlEscape.convert(json)}'
          '</code></pre>',
      key: theme,
    };
  }

  /// The theme [event] carries, if it carries one s-comm understands.
  static Map<String, Object?>? of(Event event) {
    final theme = event.content.tryGetMap<String, Object?>(key);
    if (theme == null || theme['settings'] is! Map) return null;
    return theme;
  }

  /// The card for [event], when it carries a theme.
  static Widget? cardFor(Event event, Color textColor) {
    final theme = of(event);
    if (theme == null || event.redacted) return null;
    return SCommThemeCard(event: event, theme: theme, textColor: textColor);
  }

  /// Asks for a name, then for a chat to send the current look to.
  static Future<void> share(BuildContext context) async {
    final name = await showTextInputDialog(
      context: context,
      title: 'Share this theme',
      message:
          'Send your look to a chat. In s-comm, anyone there can tap '
          'it to use it. Send it to a room of your own to keep it.',
      labelText: 'Theme name',
      okLabel: 'Choose a chat',
      validator: (text) => text.trim().isEmpty ? 'Give it a name' : null,
    );
    if (name == null || !context.mounted) return;
    await showScaffoldDialog(
      context: context,
      builder: (context) => ShareScaffoldDialog(
        items: [ContentShareItem(content(current(name.trim())))],
      ),
    );
  }

  /// Uses [theme]: its colours and every look setting it carries.
  static Future<void> apply(
    BuildContext context,
    Map<String, Object?> theme,
  ) async {
    final values = theme['settings'] as Map;
    final themeController = ThemeController.of(context);
    for (final setting in settings) {
      final value = values[_short(setting)];
      // Only values of the setting's own type; a theme from a newer s-comm
      // may carry more, which are skipped.
      if (value == null) continue;
      final typed = setting.defaultValue is double && value is num
          ? value.toDouble()
          : value;
      if (typed.runtimeType != setting.defaultValue.runtimeType) continue;
      await setting.setItem(typed);
    }
    await SCommSettings.themePreset.setItem('');
    final primary = theme['primary'];
    if (primary is int) {
      await AppSettings.colorSchemeSeedInt.setItem(primary);
      await themeController.setPrimaryColor(Color(primary));
    }
    // White text and pure black only exist in dark mode.
    if (values['white_text'] == true || values['amoled'] == true) {
      await themeController.setThemeMode(ThemeMode.dark);
    }
  }
}

/// A theme message: its name, a small preview of the look and a button to
/// use it.
class SCommThemeCard extends StatelessWidget {
  final Event event;
  final Map<String, Object?> theme;
  final Color textColor;

  const SCommThemeCard({
    super.key,
    required this.event,
    required this.theme,
    required this.textColor,
  });

  T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
      values.firstWhere((v) => v.name == name, orElse: () => fallback);

  Color? _color(Object? value) =>
      value is int && value != 0 ? Color(value) : null;

  @override
  Widget build(BuildContext context) {
    final values = theme['settings'] as Map;
    final name = theme['name']?.toString() ?? 'Theme';
    final primary = _color(theme['primary']) ?? Theme.of(context).primaryColor;
    final dark = values['amoled'] == true || values['white_text'] == true;
    final background =
        _color(values['background']) ??
        (dark ? Colors.black : const Color(0xFF1C1B1F));
    final accent = _color(values['accent']) ?? primary;
    final bubble = _enum(
      BubbleShape.values,
      values['bubble_shape'],
      BubbleShape.round,
    );
    final avatar = _enum(
      AvatarShape.values,
      values['avatar_shape'],
      AvatarShape.circle,
    );
    final outline = _enum(
      AvatarOutline.values,
      values['avatar_outline'],
      AvatarOutline.none,
    );
    final showAvatars = values['avatars'] != false;
    final onBackground =
        ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : Colors.black;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 6,
              children: [
                Icon(Icons.palette_outlined, size: 18, color: textColor),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                color: background,
                padding: const EdgeInsets.all(10),
                child: Column(
                  spacing: 8,
                  children: [
                    _PreviewMessage(
                      own: false,
                      width: 110,
                      primary: primary,
                      accent: accent,
                      onBackground: onBackground,
                      bubble: bubble,
                      avatar: avatar,
                      outline: outline,
                      showAvatars: showAvatars,
                    ),
                    _PreviewMessage(
                      own: true,
                      width: 80,
                      primary: primary,
                      accent: accent,
                      onBackground: onBackground,
                      bubble: bubble,
                      avatar: avatar,
                      outline: outline,
                      showAvatars: showAvatars,
                    ),
                  ],
                ),
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: const Text('Use this theme'),
              onPressed: () async {
                await SCommSharedTheme.apply(context, theme);
                if (!context.mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text('Now using $name')));
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// One message in a theme's preview: a bubble with a line for its text,
/// and the sender's avatar on others' messages.
class _PreviewMessage extends StatelessWidget {
  final bool own;
  final double width;
  final Color primary;
  final Color accent;
  final Color onBackground;
  final BubbleShape bubble;
  final AvatarShape avatar;
  final AvatarOutline outline;
  final bool showAvatars;

  const _PreviewMessage({
    required this.own,
    required this.width,
    required this.primary,
    required this.accent,
    required this.onBackground,
    required this.bubble,
    required this.avatar,
    required this.outline,
    required this.showAvatars,
  });

  @override
  Widget build(BuildContext context) {
    final color = own ? primary : accent.withAlpha(90);
    final shape = bubble == BubbleShape.none
        ? null
        : SCommLook.bubbleBorderFor(
            bubble,
            BorderRadius.circular(12).copyWith(
              topLeft: own ? null : const Radius.circular(3),
              topRight: own ? const Radius.circular(3) : null,
            ),
          );
    final line = Container(
      width: width,
      height: 6,
      decoration: BoxDecoration(
        color:
            (shape == null
                    ? onBackground
                    : ThemeData.estimateBrightnessForColor(color) ==
                          Brightness.dark
                    ? Colors.white
                    : Colors.black)
                .withAlpha(150),
        borderRadius: BorderRadius.circular(3),
      ),
    );
    final body = shape == null
        ? Padding(padding: const EdgeInsets.all(6), child: line)
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: ShapeDecoration(color: color, shape: shape),
            child: line,
          );
    return Row(
      mainAxisAlignment: own ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 6,
      children: [
        if (!own && showAvatars)
          Container(
            width: 22,
            height: 22,
            decoration: ShapeDecoration(
              color: accent,
              shape: SCommLook.avatarBorderFor(avatar, outline, 22, primary),
            ),
          ),
        body,
      ],
    );
  }
}
