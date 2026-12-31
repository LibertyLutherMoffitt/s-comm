// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/daily_games/daily_result.dart';
import 'package:fluffychat/s_comm/games_page/games_page.dart';
import 'package:fluffychat/s_comm/games_page/my_games.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/start_push_foreground_service.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Your games on Android's Home screen. SCommHomeWidgets.kt draws the widgets
/// from what is sent there, and asks for it anew every half hour or so while
/// there are any.
abstract class SCommHomeWidgets {
  static const _channel = MethodChannel('top.ws42.scomm/home_widgets');

  static List<Client> _clients = const [];
  static bool _started = false;
  static bool _hasApp = false;

  /// Only these can be opened, as any app can send s-comm an address.
  static final _routes = {
    GamesPage.route,
    for (final game in DailyGame.values) game.route,
  };

  /// Without [app] it only runs in the background, with no pages to open.
  static void start(List<Client> clients, {required bool app}) {
    if (!PlatformInfos.isAndroid) return;
    _clients = clients;
    _hasApp = _hasApp || app;
    if (app) {
      _openSoon();
    }
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'refresh':
          await _refresh(startedApp: call.arguments == true);
        case 'tapped':
          _openSoon();
      }
    });
    MyGames.instance.addListener(_send);
    // The manifest has them on, see there.
    _call('setEnabled', SCommSettings.homeWidgets.value);
  }

  /// The pages may not be there yet when s-comm was just started.
  static void _openSoon() => WidgetsBinding.instance
    ..addPostFrameCallback((_) => _openTapped())
    ..ensureVisualUpdate();

  /// Opens what was tapped on the Home screen.
  static Future<void> _openTapped() async {
    if (!_hasApp) return;
    try {
      final route = await _channel.invokeMethod<String>('takeTapped');
      if (route == null) return;
      if (_routes.contains(Uri.tryParse(route)?.path)) {
        FluffyChatApp.router.go(route);
      }
    } catch (e, s) {
      Logs().w('Unable to open what was tapped on the Home screen', e, s);
    }
  }

  /// Android asks for news, and may have started s-comm for it.
  static Future<void> _refresh({required bool startedApp}) async {
    try {
      if (!SCommSettings.homeWidgets.value) return;
      await _daily();
      // It tells _send, but Android stops s-comm's process after this.
      await MyGames.instance.refresh(_clients);
      await _send();
    } finally {
      // main() starts this one for a push, which would also stop it.
      if (startedApp) await ForegroundServices.stopService('background_push');
    }
  }

  static List<Map<String, Object?>> _rounds = const [];

  /// Today's rounds of the daily games that are on.
  static Future<void> _daily() async {
    final rounds = await Future.wait([
      for (final game in DailyGame.values)
        if (game.isOn)
          game.load().then<Map<String, Object?>?>(
            (round) {
              final result = DailyResult.ofRound(game, round);
              final over = round['completed'] == true;
              return {
                'title': game.title,
                'status': round['skipped'] == true
                    ? 'Called off today'
                    : result != null
                    ? 'Done: ${result.score}'
                    : over
                    ? 'Done'
                    : 'Not finished today',
                'yourTurn': !over && round['skipped'] != true,
                'route': game.route,
              };
            },
            onError: (Object e, StackTrace s) {
              Logs().w('No ${game.title} for the Home screen', e, s);
              return null;
            },
          ),
    ]);
    _rounds = rounds.nonNulls.toList();
  }

  static Future<void> _send() async {
    if (!SCommSettings.homeWidgets.value) return;
    final mine = MyGames.instance;
    final rows = [
      for (final game in mine.games)
        {
          'title': [
            game.link.kind.title,
            if (game.against.isNotEmpty) game.against,
          ].join(' · '),
          'status': game.status,
          'yourTurn': game.yourTurn,
          'route': Uri(
            path: GamesPage.route,
            queryParameters: {'open': game.link.name},
          ).toString(),
        },
      ..._rounds,
    ];
    await _call('update', jsonEncode(rows));
  }

  static Future<bool> _call(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<bool>(method, arguments) ?? true;
    } catch (e, s) {
      Logs().w('Home screen widgets: $method failed', e, s);
      return false;
    }
  }

  /// Puts the widgets in Android's list, or takes them out and off the Home
  /// screen.
  static Future<void> turn({required bool on}) async {
    await SCommSettings.homeWidgets.setItem(on);
    await _call('setEnabled', on);
    if (on) unawaited(_refresh(startedApp: false));
  }

  /// Asks the launcher to add one. False if it doesn't take that.
  static Future<bool> add({required bool small}) => _call('add', small);
}

/// Turns the Games page and the widgets on, in Settings > s-comm.
class SCommGamesPageSettings extends StatelessWidget {
  const SCommGamesPageSettings({super.key});

  static Future<void> _add(BuildContext context, {required bool small}) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await SCommHomeWidgets.add(small: small)) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Hold an empty spot on your Home screen, then look for s-comm under '
          'Widgets.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommSettings.changes,
    builder: (context, _, _) => Column(
      children: [
        const SCommSwitchListTile(
          setting: SCommSettings.gamesPage,
          title: 'Games',
          subtitle:
              'All your games in one place, with a light when one waits for '
              'you. Open it from the menu behind your profile picture, or '
              'beside your spaces.',
        ),
        if (PlatformInfos.isAndroid) ...[
          SwitchListTile.adaptive(
            value: SCommSettings.homeWidgets.value,
            title: const Text('Home screen widgets'),
            subtitle: const Text(
              'Your games on the Home screen, and Wordle and Quotes if '
              "they're on. While there is one, this phone asks rhysfuller.com "
              'about twice an hour. Turning this off removes them.',
            ),
            onChanged: (on) => SCommHomeWidgets.turn(on: on),
          ),
          if (SCommSettings.homeWidgets.value) ...[
            ListTile(
              title: const Text('Add the list of games'),
              leading: const Icon(Icons.widgets_outlined),
              onTap: () => _add(context, small: false),
            ),
            ListTile(
              title: const Text('Add the number of games waiting for you'),
              leading: const Icon(Icons.looks_one_outlined),
              onTap: () => _add(context, small: true),
            ),
          ],
        ],
      ],
    ),
  );
}
