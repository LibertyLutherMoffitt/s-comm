// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The things to send that aren't files, in a menu of their own behind
/// "S-Comm Extras" in the composer's + menu.
abstract class SCommExtrasMenu {
  static const title = 'S-Comm Extras';

  /// The line in the + menu.
  static PopupMenuItem<AddPopupMenuActions> entry(BuildContext context) =>
      _item(
        context,
        AddPopupMenuActions.extras,
        Icons.auto_awesome_outlined,
        title,
        trailing: const Icon(Icons.chevron_right_outlined),
      );

  static List<PopupMenuEntry<AddPopupMenuActions>> items(
    BuildContext context,
  ) => [
    if (PlatformInfos.isMobile)
      _item(
        context,
        AddPopupMenuActions.location,
        Icons.gps_fixed_outlined,
        L10n.of(context).shareLocation,
      ),
    _item(
      context,
      AddPopupMenuActions.poll,
      Icons.poll_outlined,
      L10n.of(context).startPoll,
    ),
    // A time for everyone's own time zone.
    if (SCommSettings.timestamps.value)
      _item(
        context,
        AddPopupMenuActions.time,
        Icons.schedule_outlined,
        'Insert a time',
      ),
    // Plan something with the people here.
    if (sCommEventsOn)
      _item(
        context,
        AddPopupMenuActions.event,
        Icons.event_outlined,
        'Create an event',
      ),
    // Play a rhysfuller.com game in the chat.
    if (SCommSettings.gameCards.value)
      _item(
        context,
        AddPopupMenuActions.game,
        Icons.casino_outlined,
        'Start a game',
      ),
    // Send an article from your rhysfuller.com feed. The web version can't
    // sign in there.
    if (!kIsWeb)
      _item(
        context,
        AddPopupMenuActions.article,
        Icons.article_outlined,
        'Share an article',
      ),
  ];

  /// Opens it where the + menu was, whose button has [context].
  static Future<void> open(
    BuildContext context,
    void Function(AddPopupMenuActions choice) onSelected,
  ) async {
    final button = context.findRenderObject() as RenderBox;
    final overlay =
        Navigator.of(
              context,
              rootNavigator: true,
            ).overlay!.context.findRenderObject()
            as RenderBox;
    final choice = await showMenu<AddPopupMenuActions>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size,
        Offset.zero & overlay.size,
      ),
      items: items(context),
    );
    if (choice != null && context.mounted) onSelected(choice);
  }

  static PopupMenuItem<AddPopupMenuActions> _item(
    BuildContext context,
    AddPopupMenuActions value,
    IconData icon,
    String text, {
    Widget? trailing,
  }) {
    final colors = Theme.of(context).colorScheme;
    return PopupMenuItem(
      value: value,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: colors.onPrimaryContainer,
          foregroundColor: colors.primaryContainer,
          child: Icon(icon),
        ),
        title: Text(text),
        trailing: trailing,
        contentPadding: const EdgeInsets.all(0),
      ),
    );
  }
}
