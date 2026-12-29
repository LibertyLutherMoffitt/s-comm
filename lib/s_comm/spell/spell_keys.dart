// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/keys/chat_target.dart';
import 'package:fluffychat/s_comm/keys/composer_vim.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/spell/spell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The keys for spell checking, the same as in the user's iamb:
///
/// - vim normal mode on the draft: `z=` suggestions for the word at the
///   cursor, misspelled or not (then 1–9 picks one, Escape closes), and
///   `za` adds the word to your own words;
/// - without vim mode: Ctrl+. for the suggestions, and the suggestions at
///   the top of the right-click menu on a misspelled word.
abstract class SCommSpellKeys {
  static void init() {
    SCommComposerVim.onSpell = _vimCommand;
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks([
        's-comm spell checking (SCOWL word list)',
      ], await rootBundle.loadString('LICENSES/LicenseRef-SCOWL.txt'));
    });
  }

  static void _vimCommand(String command, int cursor) {
    final chat = SCommChat.active;
    if (chat == null || !SCommSpell.supported) return;
    final text = chat.sendController.text;
    switch (command) {
      case 'z=':
        suggest(chat, cursor: cursor);
      case 'za':
        final range = SCommSpell.wordAt(text, cursor);
        if (range == null) return _tell(chat, 'No word at cursor');
        final word = range.textInside(text);
        SCommSpell.addWord(word);
        _tell(chat, "Added '$word' to your dictionary");
    }
  }

  static void _tell(ChatController chat, String message) {
    if (!chat.mounted) return;
    ScaffoldMessenger.of(chat.context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  /// Ctrl+. in the message field without vim mode.
  static KeyEventResult onKey(ChatController chat, KeyEvent event) {
    if (event is! KeyDownEvent ||
        !SCommSpell.enabled ||
        SCommSettings.vimMode.value ||
        event.logicalKey != LogicalKeyboardKey.period ||
        !HardwareKeyboard.instance.isControlPressed) {
      return KeyEventResult.ignored;
    }
    final sel = chat.sendController.selection;
    suggest(chat, cursor: sel.isValid ? sel.baseOffset : null);
    return KeyEventResult.handled;
  }

  /// iamb's `z=`: a numbered list of replacements for the word at [cursor];
  /// 1–9 (or a click) puts one in its place.
  static Future<void> suggest(ChatController chat, {int? cursor}) async {
    final controller = chat.sendController;
    final text = controller.text;
    final range = SCommSpell.wordAt(text, cursor ?? text.length);
    if (range == null) return _tell(chat, 'No word at cursor');
    final word = range.textInside(text);
    // Also for a word spelled right: a near word may be the one meant.
    final suggestions = SCommSpell.suggest(word);
    if (suggestions.isEmpty) return _tell(chat, "No suggestions for '$word'");
    final choice = await showDialog<String>(
      context: chat.context,
      barrierColor: Colors.black26,
      builder: (context) => _Suggestions(word: word, suggestions: suggestions),
    );
    if (choice == null || !chat.mounted) return;
    replace(chat, range, choice);
  }

  /// Puts [replacement] in place of [range] in the draft.
  static void replace(
    ChatController chat,
    TextRange range,
    String replacement,
  ) {
    final controller = chat.sendController;
    if (range.end > controller.text.length) return;
    if (SCommComposerVim.isNormalFor(controller)) {
      SCommComposerVim.replace(range.start, range.end, replacement);
      return;
    }
    final text = controller.text.replaceRange(
      range.start,
      range.end,
      replacement,
    );
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: range.start + replacement.length,
      ),
    );
    chat.onDraftEdited(text);
  }

  /// Right-click menu entries for the word at [offset] in the message
  /// field [controller], if it's misspelled: up to five replacements and
  /// "Add to dictionary".
  static List<ContextMenuButtonItem> menuItems(
    TextEditingController controller,
    int offset,
  ) {
    final chat = SCommChat.active;
    if (!SCommSpell.enabled ||
        chat == null ||
        chat.sendController != controller) {
      return const [];
    }
    final text = controller.text;
    final range = SCommSpell.wordAt(text, offset);
    if (range == null) return const [];
    final word = range.textInside(text);
    if (SCommSpell.check(word)) return const [];
    return [
      for (final s in SCommSpell.suggest(word).take(5))
        ContextMenuButtonItem(
          label: s,
          onPressed: () {
            ContextMenuController.removeAny();
            replace(chat, range, s);
          },
        ),
      ContextMenuButtonItem(
        label: 'Add "$word" to dictionary',
        onPressed: () {
          ContextMenuController.removeAny();
          SCommSpell.addWord(word);
        },
      ),
    ];
  }
}

class _Suggestions extends StatelessWidget {
  final String word;
  final List<String> suggestions;

  const _Suggestions({required this.word, required this.suggestions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < suggestions.length && i < 9; i++) ...{
          SingleActivator(LogicalKeyboardKey(0x31 + i)): () =>
              Navigator.of(context).pop(suggestions[i]),
          SingleActivator(
            [
              LogicalKeyboardKey.numpad1,
              LogicalKeyboardKey.numpad2,
              LogicalKeyboardKey.numpad3,
              LogicalKeyboardKey.numpad4,
              LogicalKeyboardKey.numpad5,
              LogicalKeyboardKey.numpad6,
              LogicalKeyboardKey.numpad7,
              LogicalKeyboardKey.numpad8,
              LogicalKeyboardKey.numpad9,
            ][i],
          ): () =>
              Navigator.of(context).pop(suggestions[i]),
        },
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          alignment: Alignment.bottomCenter,
          insetPadding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    "'$word'",
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
                for (final (i, s) in suggestions.indexed)
                  ListTile(
                    dense: true,
                    leading: Text(
                      '${i + 1}',
                      style: TextStyle(color: theme.colorScheme.primary),
                    ),
                    title: Text(s),
                    onTap: () => Navigator.of(context).pop(s),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings > s-comm: spell checking on or off, and its language.
class SCommSpellSettings extends StatefulWidget {
  const SCommSpellSettings({super.key});

  @override
  State<SCommSpellSettings> createState() => _SCommSpellSettingsState();
}

class _SCommSpellSettingsState extends State<SCommSpellSettings> {
  @override
  Widget build(BuildContext context) {
    if (!SCommSpell.supported) return const SizedBox.shrink();
    return Column(
      children: [
        SwitchListTile.adaptive(
          value: SCommSettings.spellCheck.value,
          title: const Text('Spell checking'),
          subtitle: const Text(
            'Underlines misspelled words. Ctrl+. (or z= in vim mode) '
            'for suggestions, or right-click the word.',
          ),
          onChanged: (on) async {
            await SCommSettings.spellCheck.setItem(on);
            SCommSpell.changes.value++;
            SCommSpell.warmUp();
            setState(() {});
          },
        ),
      ],
    );
  }
}
