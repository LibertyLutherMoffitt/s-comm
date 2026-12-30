// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:flutter/foundation.dart';

/// The games on rhysfuller.com that have a page of their own to link to.
enum GameKind {
  ttt3d('3D Tic-Tac-Toe', '/ttt/3d/', '/api/ttt3d/{id}/state/', parseTtt3d),
  ttti(
    'Infinite Tic-Tac-Toe',
    '/ttt/infinite/',
    '/api/ttti/{id}/state/',
    parseInfiniteTtt,
  ),
  qttt(
    'Quantum Tic-Tac-Toe',
    '/ttt/quantum/',
    '/api/qttt/{id}/state/',
    parseQuantumTtt,
  ),
  acquire('Acquire', '/acquire/', '/acquire/api/games/{id}/', parseAcquire),
  hnef('Hnefatafl', '/hnef/', '/api/hnef/{id}/public/', parseHnefatafl),
  senet('Senet', '/senet/', '/api/senet/{id}/public/', parseSenet),
  // The site only answers these games' own signed-in players (or, for MMM,
  // has no board to draw), so their cards have no board.
  powergrid('Power Grid', '/powergrid/'),
  valhalla('Valhalla', '/valhalla/'),
  strait('Strait', '/strait/'),
  diplomacy('Diplomacy', '/diplomacy/'),
  ravens('Ravenletters', '/ravens/'),
  mmm('MMM', '/mmm/');

  final String title;
  final String pagePath;

  /// Where anyone can read the game's state, without signing in.
  final String? statePath;
  final GameSnapshot Function(Map<String, Object?> json)? parse;

  /// Whether s-comm can play it itself. The other games open in the browser.
  /// The web version can't sign in to the site, which only knows the addresses
  /// of the installed apps to return to.
  bool get playsInApp => hasSeats || (needsAccount && !kIsWeb);

  /// Whether you play as your account on the site.
  bool get needsAccount => const {acquire, hnef, senet}.contains(this);

  /// Whether you play from a seat taken on one device (GameSeats), not with an
  /// account.
  bool get hasSeats => const {ttt3d, ttti, qttt}.contains(this);

  const GameKind(this.title, this.pagePath, [this.statePath, this.parse]);
}

/// A link to one game.
class GameLink {
  final GameKind kind;
  final String id;

  const GameLink(this.kind, this.id);

  /// How s-comm stores it, like "senet/12".
  String get name => '${kind.name}/$id';

  /// The game with a [GameLink.name], or null if that's something else.
  static GameLink? named(String name) {
    final slash = name.indexOf('/');
    if (slash < 0) return null;
    final kind = GameKind.values.asNameMap()[name.substring(0, slash)];
    if (kind == null) return null;
    final link = GameLink(kind, name.substring(slash + 1));
    // It has to look like an ID, as it goes into the site's addresses.
    return parseUrl('${link.page}') == link ? link : null;
  }

  static const _site = 'https://rhysfuller.com';

  /// Rebuilt from the game and its id, so a card can only ever open or ask
  /// rhysfuller.com, whatever else was in the message's link.
  Uri get page => Uri.parse('$_site${kind.pagePath}$id/');

  Uri? get state {
    final path = kind.statePath;
    return path == null
        ? null
        : Uri.parse('$_site${path.replaceFirst('{id}', id)}');
  }

  /// Where to send a move and the like.
  Uri action(String name) => Uri.parse('$_site/api/${kind.name}/$id/$name/');

  /// Your account, and the Matrix name linked to it.
  static final me = Uri.parse('$_site/api/play/me/');

  /// Your games of a kind, over or not. Only where you play as your account.
  static Uri mine(GameKind kind) => Uri.parse('$_site/api/${kind.name}/games/');

  static Uri create(GameKind kind) =>
      Uri.parse('$_site/api/${kind.name}/create/');

  static const _uuid =
      '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';

  /// The path of each kind of game, with its id as the only group. The
  /// Tic-Tac-Toe games also answer to an older, shorter path.
  static final Map<GameKind, RegExp> _paths = {
    GameKind.ttt3d: RegExp('^/(?:ttt/3d|ttt3d)/($_uuid)/?\$'),
    GameKind.ttti: RegExp('^/(?:ttt/infinite|ttti)/($_uuid)/?\$'),
    GameKind.qttt: RegExp('^/(?:ttt/quantum|qttt)/($_uuid)/?\$'),
    GameKind.mmm: RegExp(r'^/mmm/([0-9a-f]{10})/?$'),
    for (final kind in GameKind.values)
      if (!{
        GameKind.ttt3d,
        GameKind.ttti,
        GameKind.qttt,
        GameKind.mmm,
      }.contains(kind))
        kind: RegExp('^${kind.pagePath}([0-9]{1,9})/?\$'),
  };

  static final _url = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);
  static final _trailing = RegExp(r'''[.,;:!?'")\]}*_~]+$''');

  static GameLink? parseUrl(String url) {
    final uri = Uri.tryParse(url.replaceFirst(_trailing, ''));
    if (uri == null ||
        !{'https', 'http'}.contains(uri.scheme) ||
        !{'rhysfuller.com', 'www.rhysfuller.com'}.contains(uri.host)) {
      return null;
    }
    for (final MapEntry(key: kind, value: path) in _paths.entries) {
      final id = path.firstMatch(uri.path)?.group(1);
      if (id != null) return GameLink(kind, id);
    }
    return null;
  }

  /// The different games linked in a message, at most [max] of them.
  static List<GameLink> findAll(String text, {int max = 3}) => _url
      .allMatches(text)
      .map((match) => parseUrl(match.group(0)!))
      .nonNulls
      .toSet()
      .take(max)
      .toList();

  /// Whether [text] is a game link and nothing else. The Matrix SDK puts a
  /// chain in front of links in formatted messages.
  static bool isOnlyLink(String text) {
    final trimmed = text.trim().replaceFirst(RegExp('^🔗'), '');
    return _url.matchAsPrefix(trimmed)?.end == trimmed.length &&
        parseUrl(trimmed) != null;
  }

  @override
  bool operator ==(Object other) =>
      other is GameLink && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}
