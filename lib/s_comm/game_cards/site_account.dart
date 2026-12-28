// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// The site wants you to sign in first.
class SiteSignInNeeded implements Exception {
  /// False when the site doesn't take s-comm's sign-in for this (yet).
  final bool possible;

  const SiteSignInNeeded({required this.possible});
}

/// Signing in failed; [message] is short enough to show.
class SiteSignInException implements Exception {
  final String message;

  const SiteSignInException(this.message);

  @override
  String toString() => message;
}

/// Opens [url] in a browser and returns the address the site sent it back to,
/// which starts with [redirectUrl].
typedef BrowserSignIn = Future<Uri> Function(Uri url, Uri redirectUrl);

/// Your rhysfuller.com account, for what needs one. You sign in once in
/// the browser (OAuth authorization code with PKCE); after that the access
/// token is renewed by itself. It's only good for playing and
/// for your feed.
abstract class SiteAccount {
  static final _oauth = Uri.parse('https://rhysfuller.com/o/');
  static const _clientId = 's-comm';
  static const _scope = 'play feed';

  static Future<GameJson> get(Uri url) =>
      _request((headers) => GameApi.client.get(url, headers: headers));

  static Future<GameJson> post(Uri url, GameJson body) => _request(
    (headers) => GameApi.client.post(
      url,
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ),
  );

  static Future<GameJson> _request(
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
    return GameApi.read(response);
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
    final response = await _post('token/', {
      'grant_type': 'refresh_token',
      'refresh_token': old.refresh,
    });
    final signedOut = (await _load())?.refresh != old.refresh;
    if (signedOut) return null;
    // Only a clear "no" signs you out, not a site having a bad moment.
    if (response.statusCode == 400 || response.statusCode == 401) {
      await _save(null);
      return null;
    }
    final tokens = _Tokens.parse(GameApi.read(response), old.refresh);
    await _save(tokens);
    return tokens;
  }

  static Future<http.Response> _post(String path, Map<String, String> body) =>
      GameApi.client
          .post(_oauth.resolve(path), body: {...body, 'client_id': _clientId})
          .timeout(GameApi.timeout);

  /// Throws a [SiteSignInException] when it doesn't work out.
  static Future<void> signIn({
    required Uri redirectUrl,
    required BrowserSignIn openBrowser,
  }) async {
    final verifier = _randomString();
    final state = _randomString();
    final result = await openBrowser(
      _oauth
          .resolve('authorize/')
          .replace(
            queryParameters: {
              'response_type': 'code',
              'client_id': _clientId,
              'redirect_uri': redirectUrl.toString(),
              'scope': _scope,
              'state': state,
              'code_challenge': _base64(
                sha256.convert(ascii.encode(verifier)).bytes,
              ),
              'code_challenge_method': 'S256',
            },
          ),
      redirectUrl,
    );
    final answer = result.queryParameters;
    if (answer['state'] != state) {
      throw const SiteSignInException('Unexpected answer from the site');
    }
    final code = answer['code'];
    if (code == null) {
      throw SiteSignInException(
        answer['error'] == 'access_denied'
            ? 'You declined access'
            : 'The site refused (${answer['error']})',
      );
    }
    final _Tokens tokens;
    try {
      tokens = _Tokens.parse(
        GameApi.read(
          await _post('token/', {
            'grant_type': 'authorization_code',
            'code': code,
            'redirect_uri': redirectUrl.toString(),
            'code_verifier': verifier,
          }),
        ),
      );
    } catch (e, s) {
      Logs().w('Unable to finish signing in to the site', e, s);
      throw const SiteSignInException("Couldn't finish signing in");
    }
    await signOut();
    await _save(tokens);
    _changes++;
  }

  static Future<bool> isSignedIn() async => await _load() != null;

  /// Forgets the sign-in, and tells the site to if it can be reached.
  static Future<void> signOut() async {
    final tokens = await _load();
    if (tokens == null) return;
    await _save(null);
    _changes++;
    try {
      await _post('revoke_token/', {'token': tokens.refresh});
    } catch (e, s) {
      // It's gone from this device either way.
      Logs().w('Unable to tell the site about signing out', e, s);
    }
  }

  static String _randomString() {
    final random = Random.secure();
    return _base64(List.generate(32, (_) => random.nextInt(256)));
  }

  static String _base64(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');

  // Kept like the Matrix session backup: in the system's secure storage where
  // the app uses that, and in the app's settings elsewhere.

  static const _key = 'top.ws42.scomm.games.account';

  static bool get _secure =>
      PlatformInfos.isMobile ||
      (PlatformInfos.isLinux && PlatformInfos.canUseSecureStorage);

  static Future<_Tokens?> _load() async {
    try {
      final stored = _secure
          ? await const FlutterSecureStorage().read(key: _key)
          : AppSettings.store.getString(_key);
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

  static Future<void> _save(_Tokens? tokens) async {
    final value = tokens == null ? null : jsonEncode(tokens.toJson());
    if (_secure) {
      // Writing null deletes it.
      await const FlutterSecureStorage().write(key: _key, value: value);
    } else if (value == null) {
      await AppSettings.store.remove(_key);
    } else {
      await AppSettings.store.setString(_key, value);
    }
  }
}

class _Tokens {
  final String access;
  final String refresh;

  const _Tokens(this.access, this.refresh);

  factory _Tokens.parse(GameJson json, [String? oldRefresh]) => _Tokens(
    json['access_token'] as String,
    json['refresh_token'] as String? ?? oldRefresh!,
  );

  GameJson toJson() => {'access_token': access, 'refresh_token': refresh};
}
