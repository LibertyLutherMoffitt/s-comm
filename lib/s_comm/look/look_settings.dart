// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/look/color_picker.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/system_font.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:material_ui/material_ui.dart';

/// s-comm's part of Settings > Style: looks, colours, bubbles, layout and
/// avatars.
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

  Widget _swatch(Color? color) => Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Theme.of(context).colorScheme.outline),
    ),
    child: color == null ? const Icon(Icons.auto_awesome, size: 14) : null,
  );

  Widget _heading(String text) => ListTile(
    title: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.secondary,
        fontWeight: FontWeight.bold,
      ),
    ),
  );

  Widget _choice<T extends Enum>(
    String title,
    List<T> values,
    T current,
    String Function(T) label,
    SCommSetting<String> setting,
  ) => ListTile(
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
        await SCommSettings.themePreset.setItem('');
        setState(() {});
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final presetId = SCommSettings.themePreset.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('s-comm looks'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in SCommLook.presets)
                ChoiceChip(
                  label: Text(preset.name),
                  selected: preset.id == presetId,
                  avatar: preset.primary == null
                      ? null
                      : CircleAvatar(backgroundColor: preset.primary),
                  onSelected: (_) async {
                    await SCommLook.applyPreset(
                      preset,
                      setPrimaryColor: _setPrimary,
                    );
                    setState(() {});
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          title: const Text('Main colour'),
          subtitle: const Text('Any colour, or one of the presets'),
          trailing: _swatch(ThemeController.of(context).primaryColor),
          onTap: () => _pick(
            'Main colour',
            ThemeController.of(context).primaryColor,
            _setPrimary,
          ),
        ),
        ListTile(
          title: const Text('Background colour'),
          subtitle: const Text(
            'Used in dark mode if it is dark, in light mode if it is light',
          ),
          trailing: _swatch(SCommLook.backgroundColor),
          onTap: () => _pick(
            'Background colour',
            SCommLook.backgroundColor,
            (c) => SCommSettings.backgroundColor.setItem(c?.toARGB32() ?? 0),
          ),
        ),
        ListTile(
          title: const Text('Accent colour'),
          trailing: _swatch(SCommLook.accentColor),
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
        if (PlatformInfos.isLinux)
          SCommSwitchListTile(
            setting: SCommSettings.useSystemFont,
            title: 'Use the system font',
            subtitle: SCommSystemFont.family == null
                ? 'No system font found'
                : SCommSystemFont.family!,
          ),
        Divider(color: theme.dividerColor),
        _heading('Messages'),
        _choice(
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
        ),
        _choice(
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
        ),
        Divider(color: theme.dividerColor),
        _heading('Profile pictures'),
        const SCommSwitchListTile(
          setting: SCommSettings.showAvatars,
          title: 'Show profile pictures in chats',
        ),
        _choice(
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
        ),
        _choice(
          'Outline',
          AvatarOutline.values,
          SCommLook.avatarOutline,
          (v) => switch (v) {
            AvatarOutline.none => 'None',
            AvatarOutline.thin => 'Thin',
            AvatarOutline.thick => 'Thick',
          },
          SCommSettings.avatarOutline,
        ),
        ListTile(
          title: const Text('Size in chats'),
          trailing: Text('× ${SCommLook.avatarScale.toStringAsFixed(1)}'),
        ),
        Slider.adaptive(
          min: 0.6,
          max: 1.6,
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
