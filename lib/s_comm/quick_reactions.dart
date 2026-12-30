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

  /// How many quick reactions there can be. A longer list saved before this
  /// limit stays as it is, but nothing more can be added to it.
  static const max = 5;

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

/// Picks one emoji in a bottom sheet, or a custom one that [room] can use
/// (its `mxc:` address).
Future<String?> pickEmoji(BuildContext context, {Room? room}) =>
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
          room: room,
          onEmojiSelected: (_, emoji) => Navigator.of(context).pop(emoji.emoji),
          config: sCommEmojiConfig(context),
        ),
      ),
    );
