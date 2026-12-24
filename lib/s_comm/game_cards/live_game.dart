// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// A game open on screen: asks the site how it stands every few seconds, and
/// sends moves.
abstract class LiveGame extends ChangeNotifier {
  static const _every = Duration(seconds: 2);

  /// What went wrong last, in words for the player.
  String? problem;

  /// Sending something that changes the game.
  bool busy = false;

  Timer? _timer;
  bool _disposed = false;
  bool _refreshing = false;

  /// Counts what was sent, so an answer asked for before a move doesn't put
  /// the old board back.
  int _sent = 0;

  /// Whether [problem] is only that the last refresh failed. Why a move failed
  /// stays until the next one.
  bool _offline = false;

  @protected
  Future<GameJson> load();

  /// Takes over what the site answered.
  @protected
  void show(GameJson json);

  /// Asks the site regularly until [pause].
  Future<void> follow() async {
    _timer?.cancel();
    _timer = Timer.periodic(_every, (_) => refresh());
    await refresh();
  }

  void pause() => _timer?.cancel();

  Future<void> refresh() async {
    if (_refreshing || busy) return;
    _refreshing = true;
    final sent = _sent;
    try {
      final json = await load();
      if (_disposed || sent != _sent) return;
      show(json);
      if (_offline) problem = null;
      _offline = false;
    } catch (e, s) {
      if (_disposed || sent != _sent) return;
      _offline = true;
      failed(e, s, 'Unable to reach the game. Trying again…');
    } finally {
      _refreshing = false;
    }
    notifyListeners();
  }

  @protected
  void failed(Object e, StackTrace s, String message) {
    Logs().w('Something went wrong in a game', e, s);
    problem = e is GameApiException && e.status < 500 ? e.message : message;
  }

  /// Runs something that changes the game, then shows how it stands. When it
  /// fails, the site is asked again, since the move may have arrived anyway.
  @protected
  Future<void> send(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    problem = null;
    _offline = false;
    _sent++;
    notifyListeners();
    try {
      await action();
    } catch (e, s) {
      failed(e, s, "Couldn't reach the site. Check the board and try again.");
    }
    busy = false;
    if (_disposed) return;
    notifyListeners();
    if (problem != null) await refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    pause();
    super.dispose();
  }
}
