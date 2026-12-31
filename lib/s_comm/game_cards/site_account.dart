// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/browser_sign_in.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/sign_in_storage.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// The site wants you to sign in first.
class SiteSignInNeeded implements Exception {
  /// False when the site doesn't take s-comm's sign-in for this (yet).
  final bool possible;

  const SiteSignInNeeded({required this.possible});
}

/// Your rhysfuller.com account, for what needs one. You sign in once in
/// the browser ([BrowserSignInFlow]); after that the access token is renewed
/// by itself. It's only good for playing and for your feed.
abstract class SiteAccount {
  static final _oauth = Uri.parse('https://rhysfuller.com/o/');

  static BrowserSignInFlow get _flow => BrowserSignInFlow(
    tokenUrl: _oauth.resolve('token/'),
    revokeUrl: _oauth.resolve('revoke_token/'),
    clientId: 's-comm',
    client: GameApi.client,
    timeout: GameApi.timeout,
  );

  static Future<GameJson> get(Uri url) async => GameApi.read(
    await _request((headers) => GameApi.client.get(url, headers: headers)),
  );

  /// The same for what the site answers with a list.
  static Future<List<GameJson>> getList(Uri url) async => GameApi.readList(
    await _request((headers) => GameApi.client.get(url, headers: headers)),
  );

  static Future<GameJson> post(Uri url, GameJson body) async => GameApi.read(
    await _request(
      (headers) => GameApi.client.post(
        url,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(body),
      ),
    ),
  );

  static Future<http.Response> _request(
    Future<http.Response> Function(Map<String, String> headers) send,
  ) async {
    Future<http.Response> attempt(_Tokens? tokens) => send({
      if (tokens != null) 'Authorization': 'Bearer ${tokens.access}',
    }).timeout(GameApi.timeout);

    final tokens = await _load();
    var response = await attempt(tokens);
    if (response.statusCode == 401 && tokens != null) {
      final renewed = await _renew(tokens);
      if (renewed != null) response = await attempt(renewed);
    }
    if (response.statusCode == 401 || _lacksScope(response)) {
      throw SiteSignInNeeded(
        possible:
            response.statusCode == 403 || response.body.contains('"sign_in"'),
      );
    }
    return response;
  }

  /// Whether the sign-in is from before s-comm asked for this permission too.
  static bool _lacksScope(http.Response response) =>
      response.statusCode == 403 &&
      (response.body.contains('"sign_in"') ||
          (response.headers['www-authenticate'] ?? '').contains(
            'insufficient_scope',
          ));

  static Future<_Tokens?>? _renewing;

  /// New tokens after the site refused [refused], shared by requests that find
  /// out at the same time. Null when you have to sign in again.
  static Future<_Tokens?> _renew(_Tokens refused) async {
    final current = await _load();
    if (current?.access != refused.access) return current;
    return _renewing ??= _askForNew(
      refused,
    ).whenComplete(() => _renewing = null);
  }

  static Future<_Tokens?> _askForNew(_Tokens old) async {
    final SignInTokens? tokens;
    try {
      tokens = await _flow.renew(old.refresh);
    } on RenewalFailed catch (e) {
      // With the site's own words for why, if it has any.
      GameApi.read(e.response);
      rethrow;
    }
    final signedOut = (await _load())?.refresh != old.refresh;
    if (signedOut) return null;
    final renewed = tokens == null ? null : _Tokens.of(tokens);
    await _save(renewed);
    return renewed;
  }

  /// Throws a [BrowserSignInException] when it doesn't work out.
  static Future<void> signIn({
    required Uri redirectUrl,
    required BrowserSignIn openBrowser,
  }) async {
    final tokens = await _flow.signIn(
      authorizeUrl: _oauth.resolve('authorize/'),
      scope: 'play feed',
      redirectUrl: redirectUrl,
      openBrowser: openBrowser,
    );
    await signOut();
    await _save(_Tokens.of(tokens));
    _changes++;
  }

  static Future<bool> isSignedIn() async => await _load() != null;

  /// Forgets the sign-in, and tells the site to if it can be reached.
  static Future<void> signOut() async {
    final tokens = await _load();
    if (tokens == null) return;
    await _save(null);
    _changes++;
    await _flow.revoke(tokens.refresh);
  }

  static const _key = 'top.ws42.scomm.games.account';

  static Future<_Tokens?> _load() async {
    try {
      final stored = await SignInStorage.read(_key);
      if (stored != null) {
        return _Tokens.parse(jsonDecode(stored) as GameJson);
      }
    } catch (e, s) {
      // Unreadable storage counts as signed out.
      Logs().w('Unable to read the site sign-in', e, s);
    }
    return null;
  }

  /// Goes up when you sign in or out.
  static int get changes => _changes;
  static int _changes = 0;

  static Future<void> _save(_Tokens? tokens) => SignInStorage.write(
    _key,
    tokens == null ? null : jsonEncode(tokens.toJson()),
  );
}

class _Tokens {
  final String access;
  final String refresh;

  const _Tokens(this.access, this.refresh);

  _Tokens.of(SignInTokens tokens) : this(tokens.access, tokens.refresh);

  factory _Tokens.parse(GameJson json) =>
      _Tokens(json['access_token'] as String, json['refresh_token'] as String);

  GameJson toJson() => {'access_token': access, 'refresh_token': refresh};
}
