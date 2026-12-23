// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/go_secure/cipher.dart';
import 'package:fluffychat/s_comm/go_secure/signal_view.dart';
import 'package:fluffychat/s_comm/go_secure/style.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:material_ui/material_ui.dart';

/// The Go Secure part of Settings > Chat, with a message to try it on.
class GoSecureSettings extends StatefulWidget {
  const GoSecureSettings({super.key});

  @override
  State<GoSecureSettings> createState() => _GoSecureSettingsState();
}

class _GoSecureSettingsState extends State<GoSecureSettings> {
  static const _context = 'settings';
  final _key = GoSecureCipher.randomBytes(GoSecureCipher.keyLength);
  late final _sample = GoSecureCipher.seal(
    'Meet at the harbour at nine. Bring the watermelon 🍉',
    key: _key,
    keyGroup: 'WSX',
    context: _context,
  );

  Future<void> _set<T>(SCommSetting<T> setting, T value) async {
    await setting.setItem(value);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reveal = GoSecureReveal.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: theme.dividerColor),
        ListTile(
          title: Text(
            'Go Secure',
            style: TextStyle(
              color: theme.colorScheme.secondary,
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: const Text(
            'Send "Go secure @alice @bob" in a chat, and only they can read '
            'what you all write. Everybody else sees letters, until somebody '
            'sends "Go insecure" and the keys are burned.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Material(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(AppConfig.borderRadius),
            clipBehavior: Clip.antiAlias,
            child: GoSecureSignalView(
              signal: GoSecureSignal.tryParse(_sample)!,
              hasKey: true,
              open: () =>
                  GoSecureCipher.open(_sample, key: _key, context: _context),
              textBuilder: (context, text, color) => Text(
                text.text,
                style: TextStyle(
                  color: color,
                  fontSize: AppConfig.messageFontSize,
                ),
              ),
              reveal: reveal,
              style: GoSecureStyle.current,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
        ListTile(
          title: const Text('Reading messages'),
          subtitle: Text(reveal.description),
        ),
        _Choices(
          values: GoSecureReveal.values,
          current: reveal,
          label: (r) => r.label,
          onSelected: (r) => _set(SCommSettings.goSecureReveal, r.name),
        ),
        const ListTile(title: Text('Look of sealed messages')),
        _Choices(
          values: GoSecureStyle.values,
          current: GoSecureStyle.current,
          label: (s) => s.label,
          onSelected: (s) => _set(SCommSettings.goSecureStyle, s.name),
        ),
        const SizedBox(height: 8),
        const SCommSwitchListTile(
          setting: SCommSettings.goSecureAnimations,
          title: 'Go Secure animations',
          subtitle: 'Turning rotors, decoding letters and burning keys',
        ),
      ],
    );
  }
}

class _Choices<T extends Enum> extends StatelessWidget {
  final List<T> values;
  final T current;
  final String Function(T) label;
  final void Function(T) onSelected;

  const _Choices({
    required this.values,
    required this.current,
    required this.label,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          ChoiceChip(
            label: Text(label(value)),
            selected: value == current,
            onSelected: (_) => onSelected(value),
          ),
      ],
    ),
  );
}
