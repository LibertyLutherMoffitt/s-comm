// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/s_comm_emoji_picker.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The quick reactions for [event]'s account. Short, so swapping it in for
/// `AppConfig.defaultReactions` in message.dart doesn't re-wrap that code.
List<String> quickReactionsOf(Event event) => event.room.client.quickReactions;

/// The quick reactions shown above a selected message. Stored in Matrix
/// account data, so they follow you to every device.
extension SCommQuickReactions on Client {
  static const accountDataKey = 'top.ws42.scomm.quick_reactions';

  List<String> get quickReactions {
    final list = accountData[accountDataKey]?.content.tryGetList<String>(
      'reactions',
    );
    return (list == null || list.isEmpty)
        ? AppConfig.defaultReactions.toList()
        : list;
  }

  Future<void> setQuickReactions(List<String> reactions) =>
      setAccountData(userID!, accountDataKey, {'reactions': reactions});
}

/// Picks one emoji in a bottom sheet.
Future<String?> pickEmoji(BuildContext context) =>
    showAdaptiveBottomSheet<String>(
      context: context,
      builder: (context) => Scaffold(
        appBar: AppBar(
          title: const Text('Pick an emoji'),
          leading: CloseButton(
            onPressed: () => Navigator.of(context).pop(null),
          ),
        ),
        body: SCommEmojiPicker(
          autofocusSearch: true,
          onEmojiSelected: (_, emoji) => Navigator.of(context).pop(emoji.emoji),
          config: Config(
            locale: Localizations.localeOf(context),
            bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
          ),
        ),
      ),
    );

/// Edits, reorders and resets the quick reactions.
class QuickReactionsEditor extends StatefulWidget {
  final Client client;
  const QuickReactionsEditor({super.key, required this.client});

  static Future<void> show(BuildContext context, Client client) => showDialog(
    context: context,
    builder: (_) => QuickReactionsEditor(client: client),
  );

  @override
  State<QuickReactionsEditor> createState() => _QuickReactionsEditorState();
}

class _QuickReactionsEditorState extends State<QuickReactionsEditor> {
  late final List<String> _reactions = widget.client.quickReactions;

  Future<void> _add() async {
    final emoji = await pickEmoji(context);
    if (emoji == null || _reactions.contains(emoji)) return;
    setState(() => _reactions.add(emoji));
  }

  Future<void> _save() async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => widget.client.setQuickReactions(_reactions),
    );
    if (result.error == null && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Quick reactions'),
      content: SizedBox(
        width: 320,
        height: 360,
        child: ReorderableListView(
          onReorderItem: (from, to) =>
              setState(() => _reactions.insert(to, _reactions.removeAt(from))),
          footer: ListTile(
            leading: const Icon(Icons.add_reaction_outlined),
            title: const Text('Add a reaction'),
            onTap: _add,
          ),
          children: [
            for (final (i, emoji) in _reactions.indexed)
              ListTile(
                key: ValueKey(emoji),
                leading: Text(emoji, style: const TextStyle(fontSize: 24)),
                trailing: Padding(
                  padding: const EdgeInsets.only(right: 24),
                  child: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove',
                    onPressed: _reactions.length <= 1
                        ? null
                        : () => setState(() => _reactions.removeAt(i)),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _reactions
              ..clear()
              ..addAll(AppConfig.defaultReactions);
          }),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// The settings row that shows and edits the quick reactions.
class QuickReactionsTile extends StatefulWidget {
  const QuickReactionsTile({super.key});

  @override
  State<QuickReactionsTile> createState() => _QuickReactionsTileState();
}

class _QuickReactionsTileState extends State<QuickReactionsTile> {
  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    return ListTile(
      title: const Text('Quick reactions'),
      subtitle: Text(
        client.quickReactions.join(' '),
        style: const TextStyle(fontSize: 20),
      ),
      trailing: const Icon(Icons.chevron_right_outlined),
      onTap: () async {
        await QuickReactionsEditor.show(context, client);
        if (mounted) setState(() {});
      },
    );
  }
}
