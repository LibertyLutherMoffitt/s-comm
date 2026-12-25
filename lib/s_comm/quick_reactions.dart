// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/s_comm_emoji_picker.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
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
    // An empty list is one that the user emptied.
    return list ?? AppConfig.defaultReactions.toList();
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
          config: sCommEmojiConfig(context),
        ),
      ),
    );
