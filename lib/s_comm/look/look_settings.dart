// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/look/color_picker.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/shared_theme.dart';
import 'package:fluffychat/s_comm/look/system_font.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:material_ui/material_ui.dart';

/// The Look part of Settings > s-comm, also in Settings > Style:
/// looks, colours, bubbles, layout and avatars.
class SCommLookSettings extends StatefulWidget {
  const SCommLookSettings({super.key});

  @override
  State<SCommLookSettings> createState() => _SCommLookSettingsState();
}

class _SCommLookSettingsState extends State<SCommLookSettings> {
  Future<void> _setPrimary(Color? color) async {
    await AppSettings.colorSchemeSeedInt.setItem(
      color?.toARGB32() ?? AppSettings.colorSchemeSeedInt.defaultValue,
    );
    if (!mounted) return;
    await ThemeController.of(context).setPrimaryColor(color);
  }

  Future<void> _pick(
    String title,
    Color? current,
    Future<void> Function(Color? color) save,
  ) async {
    final color = await showSCommColorPicker(
      context,
      title: title,
      initial: current,
    );
    if (color == null) return;
    await save(color == Colors.transparent ? null : color);
    await SCommSettings.themePreset.setItem('');
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final presetId = SCommSettings.themePreset.value;
    final primary =
        ThemeController.of(context).primaryColor ??
        Color(AppSettings.colorSchemeSeedInt.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading('s-comm looks'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in SCommLook.presets)
                ChoiceChip(
                  label: Text(preset.name, style: SCommLook.exactText),
                  selected: preset.id == presetId,
                  avatar: preset.primary == null
                      ? null
                      : CircleAvatar(backgroundColor: preset.primary),
                  onSelected: (_) async {
                    final themeController = ThemeController.of(context);
                    await SCommLook.applyPreset(
                      preset,
                      setPrimaryColor: _setPrimary,
                    );
                    // White text and pure black only exist in dark mode.
                    if (preset.whiteText || preset.amoled) {
                      await themeController.setThemeMode(ThemeMode.dark);
                    }
                    if (mounted) setState(() {});
                  },
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.share_outlined),
          title: const Text('Share this theme'),
          subtitle: const Text(
            'Send your look to a chat, where s-comm users can tap to use it',
          ),
          onTap: () => SCommSharedTheme.share(context),
        ),
        const SizedBox(height: 8),
        ListTile(
          title: const Text('Main colour'),
          subtitle: const Text('Any colour, or one of the presets'),
          trailing: _Swatch(primary),
          onTap: () => _pick('Main colour', primary, _setPrimary),
        ),
        ListTile(
          title: const Text('Background colour'),
          subtitle: const Text(
            'Used in dark mode if it is dark, in light mode if it is light',
          ),
          trailing: _Swatch(SCommLook.backgroundColor),
          onTap: () => _pick(
            'Background colour',
            SCommLook.backgroundColor,
            (c) => SCommSettings.backgroundColor.setItem(c?.toARGB32() ?? 0),
          ),
        ),
        ListTile(
          title: const Text('Accent colour'),
          trailing: _Swatch(SCommLook.accentColor),
          onTap: () => _pick(
            'Accent colour',
            SCommLook.accentColor,
            (c) => SCommSettings.accentColor.setItem(c?.toARGB32() ?? 0),
          ),
        ),
        const SCommSwitchListTile(
          setting: SCommSettings.amoled,
          title: 'AMOLED black',
          subtitle: 'Pure black backgrounds in dark mode',
        ),
        const SCommSwitchListTile(
          setting: SCommSettings.whiteText,
          title: 'White text',
          subtitle: 'White and grey instead of colours in dark mode',
        ),
        // The way back out of the runes stays in Latin letters.
        SwitchListTile.adaptive(
          value: SCommLook.runes,
          title: Text('Rune letters', style: SCommLook.exactText),
          subtitle: Text(
            'Draws letters as runes, with any theme. The eye button at the top '
            'of a chat shows Latin letters',
            style: SCommLook.exactText,
          ),
          onChanged: (on) async {
            await SCommLook.setRunes(on);
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          title: const Text('Font'),
          trailing: DropdownButton<SCommFont>(
            value: SCommLook.font,
            underline: const SizedBox.shrink(),
            items: [
              for (final font in SCommFont.values)
                // The runes have a switch of their own.
                if (font != SCommFont.runic)
                  DropdownMenuItem(
                    value: font,
                    child: Text(
                      font == SCommFont.system
                          ? SCommSystemFont.family ?? 'System font'
                          : 'JetBrains Mono',
                      style: SCommLook.exactText,
                    ),
                  ),
            ],
            onChanged: (font) async {
              if (font == null) return;
              await SCommLook.setFont(font);
              if (mounted) setState(() {});
            },
          ),
        ),
        Divider(color: theme.dividerColor),
        _Heading('Message style'),
        _Choice(
          'Bubble shape',
          BubbleShape.values,
          SCommLook.bubbleShape,
          (v) => switch (v) {
            BubbleShape.round => 'Round',
            BubbleShape.square => 'Square',
            BubbleShape.hexagonal => 'Hexagonal',
            BubbleShape.none => 'No bubbles',
          },
          SCommSettings.bubbleShape,
          () => setState(() {}),
        ),
        _Choice(
          'Layout',
          MessageLayout.values,
          SCommLook.layout,
          (v) => switch (v) {
            MessageLayout.split => 'Mine on the right',
            MessageLayout.mirrored => 'Mine on the left',
            MessageLayout.left => 'All on the left',
            MessageLayout.right => 'All on the right',
            MessageLayout.center => 'All in the middle',
          },
          SCommSettings.messageLayout,
          () => setState(() {}),
        ),
        const SCommSwitchListTile(
          setting: SCommSettings.fullWidthChat,
          title: 'Use the whole width',
          subtitle:
              'Messages and the message field stretch across the chat, '
              'with messages at its edges, instead of a column in the middle',
        ),
        _Choice(
          'Reaction size',
          ReactionSize.values,
          SCommLook.reactionSize,
          (v) => switch (v) {
            ReactionSize.normal => 'Normal',
            ReactionSize.large => 'Large',
            ReactionSize.huge => 'Huge',
          },
          SCommSettings.reactionSize,
          () => setState(() {}),
          partOfPreset: false,
        ),
        const SCommSwitchListTile(
          setting: SCommSettings.reactionAvatars,
          title: 'Show who reacted on reactions',
          subtitle: 'The count and the pictures of who reacted (up to 5)',
        ),
        Divider(color: theme.dividerColor),
        _Heading('Profile pictures'),
        const SCommSwitchListTile(
          setting: SCommSettings.showAvatars,
          title: 'Show profile pictures in chats',
        ),
        ValueListenableBuilder(
          valueListenable: SCommSettings.changes,
          builder: (context, _, _) => SCommSettings.showAvatars.value
              ? const SizedBox.shrink()
              : const SCommSwitchListTile(
                  setting: SCommSettings.namesBeside,
                  title: 'Names to the left of messages',
                  subtitle: 'Like Discord: each name in a column of its own',
                ),
        ),
        _Choice(
          'Shape',
          AvatarShape.values,
          SCommLook.avatarShape,
          (v) => switch (v) {
            AvatarShape.circle => 'Circle',
            AvatarShape.squircle => 'Squircle',
            AvatarShape.rounded => 'Rounded square',
            AvatarShape.square => 'Square',
            AvatarShape.hexagon => 'Hexagon',
          },
          SCommSettings.avatarShape,
          () => setState(() {}),
        ),
        _Choice(
          'Outline',
          AvatarOutline.values,
          SCommLook.avatarOutline,
          (v) => switch (v) {
            AvatarOutline.none => 'None',
            AvatarOutline.thin => 'Thin',
            AvatarOutline.thick => 'Thick',
          },
          SCommSettings.avatarOutline,
          () => setState(() {}),
        ),
        ListTile(
          title: const Text('Size in chats'),
          trailing: Text('× ${SCommLook.avatarScale.toStringAsFixed(1)}'),
        ),
        Slider.adaptive(
          min: SCommLook.minAvatarScale,
          max: SCommLook.maxAvatarScale,
          divisions: 10,
          value: SCommLook.avatarScale,
          onChanged: (v) async {
            await SCommSettings.avatarScale.setItem(v);
            setState(() {});
          },
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color? color;
  const _Swatch(this.color);

  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Theme.of(context).colorScheme.outline),
    ),
    child: color == null ? const Icon(Icons.auto_awesome, size: 14) : null,
  );
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.secondary,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

class _Choice<T extends Enum> extends StatelessWidget {
  final String title;
  final List<T> values;
  final T current;
  final String Function(T) label;
  final SCommSetting<String> setting;
  final VoidCallback onChanged;
  final bool partOfPreset;

  const _Choice(
    this.title,
    this.values,
    this.current,
    this.label,
    this.setting,
    this.onChanged, {
    this.partOfPreset = true,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    trailing: DropdownButton<T>(
      value: current,
      underline: const SizedBox.shrink(),
      items: [
        for (final v in values)
          DropdownMenuItem(value: v, child: Text(label(v))),
      ],
      onChanged: (v) async {
        if (v == null) return;
        await setting.setItem(v.name);
        if (partOfPreset) await SCommSettings.themePreset.setItem('');
        onChanged();
      },
    ),
  );
}
