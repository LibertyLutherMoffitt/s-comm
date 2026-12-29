// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/keys/keyboard.dart';
import 'package:fluffychat/s_comm/keys/vim_macros.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:material_ui/material_ui.dart';

/// The Keyboard part of Settings > s-comm.
class SCommKeyboardSettings extends StatelessWidget {
  const SCommKeyboardSettings({super.key});

  Future<void> _editMacros(BuildContext context) async {
    final controller = TextEditingController(
      text: SCommSettings.vimMacros.value.isEmpty
          ? defaultVimMacros
          : SCommSettings.vimMacros.value,
    );
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Vim macros'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'One per line, as in iamb: keys = what they type. '
                'A right side starting with : runs a command; end it with '
                '<Enter> to run it at once, or leave a space to type more.',
              ),
              const SizedBox(height: 12),
              Flexible(
                child: TextField(
                  controller: controller,
                  maxLines: null,
                  minLines: 12,
                  style: TextStyle(
                    fontFamily: SCommLook.exactFont ?? 'monospace',
                  ),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(defaultVimMacros),
            child: const Text('Reset'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    await SCommSettings.vimMacros.setItem(
      result == defaultVimMacros ? '' : result,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SCommSwitchListTile(
          setting: SCommSettings.vimMode,
          title: 'Vim mode',
          subtitle:
              'Escape leaves the message field; then j/k, : commands and '
              'macros work like iamb.',
        ),
        ListTile(
          title: const Text('Vim macros'),
          subtitle: const Text('Your own key sequences, like iamb macros'),
          trailing: const Icon(Icons.chevron_right_outlined),
          onTap: () => _editMacros(context),
        ),
        ListTile(
          title: const Text('Keyboard shortcuts'),
          trailing: const Icon(Icons.keyboard_outlined),
          onTap: () => showKeyboardHelp(context),
        ),
      ],
    );
  }
}
