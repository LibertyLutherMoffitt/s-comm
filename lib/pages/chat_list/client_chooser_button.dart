// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:async/async.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/branding.dart';
import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/desktop_tray.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/events/events_page.dart';
import 'package:fluffychat/s_comm/feed/feed_entry.dart';
import 'package:fluffychat/s_comm/games_page/games_page.dart';
import 'package:fluffychat/s_comm/nearby/nearby.dart';
import 'package:fluffychat/s_comm/nearby/nearby_page.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Result;
import 'package:url_launcher/url_launcher_string.dart';

import '../../utils/fluffy_share.dart';
import 'chat_list.dart';

class ClientChooserButton extends StatelessWidget {
  final ChatListController controller;

  const ClientChooserButton(this.controller, {super.key});

  List<PopupMenuEntry<Object>> _bundleMenuItems(BuildContext context) {
    final matrix = Matrix.of(context);
    final bundles = matrix.accountBundles.keys.toList()
      ..sort(
        (a, b) => a!.isValidMatrixIdStrict() == b!.isValidMatrixIdStrict()
            ? 0
            : a.isValidMatrixIdStrict() && !b.isValidMatrixIdStrict()
            ? -1
            : 1,
      );
    return <PopupMenuEntry<Object>>[
      PopupMenuItem(
        value: SettingsAction.newGroup,
        child: Row(
          children: [
            const Icon(Icons.group_add_outlined),
            const SizedBox(width: 18),
            Flexible(child: Text(L10n.of(context).createGroup)),
          ],
        ),
      ),
      PopupMenuItem(
        value: SettingsAction.setStatus,
        child: Row(
          children: [
            const Icon(Icons.edit_outlined),
            const SizedBox(width: 18),
            Flexible(child: Text(L10n.of(context).setStatus)),
          ],
        ),
      ),
      PopupMenuItem(
        value: SettingsAction.invite,
        child: Row(
          children: [
            Icon(Icons.adaptive.share_outlined),
            const SizedBox(width: 18),
            Flexible(child: Text(L10n.of(context).inviteContact)),
          ],
        ),
      ),
      // s-comm: the Feed, if it's on.
      if (sCommFeedOn)
        const PopupMenuItem(
          value: SettingsAction.feed,
          child: Row(
            children: [
              Icon(Icons.rss_feed_outlined),
              SizedBox(width: 18),
              Flexible(child: Text('Feed')),
            ],
          ),
        ),
      // s-comm: the daily games that are on.
      for (final game in DailyGame.values)
        if (game.isOn)
          PopupMenuItem(
            value: SettingsAction.values.byName(game.name),
            child: Row(
              children: [
                Icon(game.icon),
                const SizedBox(width: 18),
                Flexible(child: Text(game.title)),
              ],
            ),
          ),
      // s-comm: all your games, and events, if they're on.
      if (SCommSettings.gamesPage.value)
        const PopupMenuItem(
          value: SettingsAction.games,
          child: Row(
            children: [
              Icon(Icons.casino_outlined),
              SizedBox(width: 18),
              Flexible(child: Text('Games')),
            ],
          ),
        ),
      if (sCommEventsOn)
        const PopupMenuItem(
          value: SettingsAction.events,
          child: Row(
            children: [
              Icon(Icons.event_outlined),
              SizedBox(width: 18),
              Flexible(child: Text('Events')),
            ],
          ),
        ),
      // s-comm: chat over Bluetooth, if it's on.
      if (SCommNearby.isOn)
        const PopupMenuItem(
          value: SettingsAction.nearby,
          child: Row(
            children: [
              Icon(Icons.bluetooth_outlined),
              SizedBox(width: 18),
              Flexible(child: Text('Nearby')),
            ],
          ),
        ),
      PopupMenuItem(
        value: SettingsAction.archive,
        child: Row(
          children: [
            const Icon(Icons.archive_outlined),
            const SizedBox(width: 18),
            Flexible(child: Text(L10n.of(context).archive)),
          ],
        ),
      ),
      PopupMenuItem(
        value: SettingsAction.settings,
        child: Row(
          children: [
            const Icon(Icons.settings_outlined),
            const SizedBox(width: 18),
            Flexible(child: Text(L10n.of(context).settings)),
          ],
        ),
      ),
      // s-comm: quits, also out of the tray.
      if (SCommTray.canExit)
        const PopupMenuItem(
          value: SettingsAction.exit,
          child: Row(
            children: [
              Icon(Icons.power_settings_new_outlined),
              SizedBox(width: 18),
              Flexible(child: Text('Exit s-comm')),
            ],
          ),
        ),
      // s-comm: no FluffyChat donation link in the menu.
      if (sCommShowsUpstreamDonation)
        PopupMenuItem(
          value: SettingsAction.support,
          child: Row(
            children: [
              Icon(Icons.favorite, color: Colors.red),
              const SizedBox(width: 18),
              Flexible(child: Text(L10n.of(context).supportFluffyChat)),
            ],
          ),
        ),
      const PopupMenuDivider(),
      for (final bundle in bundles) ...[
        if (matrix.accountBundles[bundle]!.length != 1 ||
            matrix.accountBundles[bundle]!.single!.userID != bundle)
          PopupMenuItem(
            value: null,
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                Text(
                  bundle!,
                  style: TextStyle(
                    color: Theme.of(context).textTheme.titleMedium!.color,
                    fontSize: 14,
                  ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
        ...matrix.accountBundles[bundle]!
            .whereType<Client>()
            .where((client) => client.isLogged())
            .map(
              (client) => PopupMenuItem(
                value: client,
                child: FutureBuilder<Profile?>(
                  future: client.fetchOwnProfile(),
                  builder: (context, snapshot) {
                    final displayname =
                        snapshot.data?.displayName ?? client.userID!.localpart;
                    return Row(
                      key: ValueKey('switch_account_$displayname'),
                      children: [
                        Avatar(
                          mxContent: snapshot.data?.avatarUrl,
                          name: displayname,
                          size: 32,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            displayname,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => controller.editBundlesForAccount(
                            client.userID,
                            bundle,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
      ],
      PopupMenuItem(
        value: SettingsAction.addAccount,
        child: Row(
          children: [
            const Icon(Icons.person_add_outlined),
            const SizedBox(width: 18),
            Flexible(child: Text(L10n.of(context).addAccount)),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final matrix = Matrix.of(context);
    final client = Result(() => matrix.client).asValue?.value;

    var clientCount = 0;
    matrix.accountBundles.forEach((key, value) => clientCount += value.length);
    return FutureBuilder<Profile>(
      future: client?.isLogged() == true ? client?.fetchOwnProfile() : null,
      builder: (context, snapshot) => Material(
        clipBehavior: Clip.hardEdge,
        borderRadius: BorderRadius.circular(99),
        color: Colors.transparent,
        child: PopupMenuButton<Object>(
          key: Key('accounts_and_settings_buttons'),
          tooltip: L10n.of(context).accountsAndSettings,
          onSelected: (o) => _clientSelected(o, context),
          itemBuilder: _bundleMenuItems,
          icon: Avatar(
            mxContent: snapshot.data?.avatarUrl,
            name: snapshot.data?.displayName ?? client?.userID?.localpart,
            size: 32,
          ),
        ),
      ),
    );
  }

  Future<void> _clientSelected(Object object, BuildContext context) async {
    if (object is Client) {
      controller.setActiveClient(object);
    } else if (object is String) {
      controller.setActiveBundle(object);
    } else if (object is SettingsAction) {
      switch (object) {
        case SettingsAction.addAccount:
          if (!context.mounted) return;
          context.go('/rooms/settings/addaccount');
          break;
        case SettingsAction.newGroup:
          context.go('/rooms/newgroup');
          break;
        case SettingsAction.invite:
          FluffyShare.shareInviteLink(context);
          break;
        case SettingsAction.support:
          launchUrlString(
            'https://ko-fi.com/post/How-can-I-support-FluffyChat-J2G325WE6I',
          );
          break;
        case SettingsAction.settings:
          context.go('/rooms/settings');
          break;
        case SettingsAction.archive:
          context.go('/rooms/archive');
          break;
        case SettingsAction.feed: // s-comm
          context.go('/rooms/feed');
          break;
        case SettingsAction.wordle: // s-comm
          context.go(DailyGame.wordle.route);
          break;
        case SettingsAction.quotes: // s-comm
          context.go(DailyGame.quotes.route);
          break;
        case SettingsAction.games: // s-comm
          context.go(GamesPage.route);
          break;
        case SettingsAction.events: // s-comm
          context.go(EventsPage.route);
          break;
        case SettingsAction.nearby: // s-comm
          context.go(NearbyPage.route);
          break;
        case SettingsAction.setStatus:
          controller.setStatus();
          break;
        case SettingsAction.exit: // s-comm
          await SCommTray.exitApp();
          break;
      }
    }
  }
}

enum SettingsAction {
  addAccount,
  newGroup,
  setStatus,
  invite,
  support,
  settings,
  archive,
  feed, // s-comm
  wordle, // s-comm
  quotes, // s-comm
  exit, // s-comm
  games, // s-comm
  events, // s-comm
  nearby, // s-comm
}
