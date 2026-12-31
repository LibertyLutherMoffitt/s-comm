// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/browser_sign_in.dart';
import 'package:http/http.dart' as http;

/// How to sign in to a translation server, as the server describes it in the
/// `sign_in` part of its 401 answer (OAuth authorization code with PKCE).
class TranslationSignInInfo {
  const TranslationSignInInfo({
    required this.authorizeUrl,
    required this.tokenUrl,
    required this.revokeUrl,
    required this.clientId,
    required this.scope,
  });

  final Uri authorizeUrl;
  final Uri tokenUrl;
  final Uri? revokeUrl;
  final String clientId;
  final String scope;

  /// Null when [json] is incomplete, or points anywhere but [server] itself:
  /// a server must not be able to send the user to sign in somewhere else.
  static TranslationSignInInfo? parse(Object? json, Uri server) {
    if (json is! Map) return null;
    Uri? url(String key) {
      final uri = Uri.tryParse('${json[key]}');
      return uri != null && uri.hasScheme && uri.origin == server.origin
          ? uri
          : null;
    }

    final authorizeUrl = url('authorize_url');
    final tokenUrl = url('token_url');
    final clientId = json['client_id'];
    final scope = json['scope'];
    if (authorizeUrl == null ||
        tokenUrl == null ||
        clientId is! String ||
        scope is! String) {
      return null;
    }
    return TranslationSignInInfo(
      authorizeUrl: authorizeUrl,
      tokenUrl: tokenUrl,
      revokeUrl: url('revoke_url'),
      clientId: clientId,
      scope: scope,
    );
  }
}

/// Where the sign-in is kept: one string, or null when signed out.
abstract class TranslationSessionStore {
  Future<String?> read();
  Future<void> write(String? value);
}

/// The user's sign-in at a translation server that wants one. They sign in
/// once in the browser; after that the access token is renewed by itself.
class TranslationServerAccount {
  TranslationServerAccount({
    required this.store,
    required http.Client Function() createClient,
  }) : _createClient = createClient;

  static const _timeout = Duration(seconds: 15);

  final TranslationSessionStore store;
  final http.Client Function() _createClient;
  late final http.Client _client = _createClient();

  _Session? _session;
  bool _loaded = false;

  /// Shared by requests that find the token expired at the same time, because
  /// each refresh token works only once.
  Future<bool>? _renewing;

  Future<_Session?> _load() async {
    if (!_loaded) {
      try {
        _session = _Session.parse(await store.read());
      } catch (_) {
        // Unreadable storage counts as signed out.
      }
      _loaded = true;
    }
    return _session;
  }

  Future<void> _save(_Session? session) async {
    _session = session;
    _loaded = true;
    await store.write(session == null ? null : jsonEncode(session.toJson()));
  }

  /// The server the user is signed in to, if any.
  Future<Uri?> signedInServer() async => (await _load())?.server;

  /// The access token for [server], or null when not signed in there.
  Future<String?> accessToken(Uri server) async {
    final session = await _load();
    return session?.server == server ? session!.accessToken : null;
  }

  /// Gets a new access token after [server] refused [refused]. False when the
  /// user has to sign in again.
  Future<bool> renew(Uri server, String? refused) async {
    final session = await _load();
    if (session == null || session.server != server) return false;
    if (session.accessToken != refused) return true; // Renewed meanwhile.
    return _renewing ??= _renew(session).whenComplete(() => _renewing = null);
  }

  Future<bool> _renew(_Session session) async {
    final tokens = await _flow(session).renew(session.refreshToken);
    // Unless the user signed out while this was on its way.
    if (_session != session) return false;
    await _save(tokens == null ? null : session.withTokens(tokens));
    return tokens != null;
  }

  BrowserSignInFlow _flow(_Session session) => BrowserSignInFlow(
    tokenUrl: session.tokenUrl,
    revokeUrl: session.revokeUrl,
    clientId: session.clientId,
    client: _client,
    timeout: _timeout,
  );

  /// Signs in to [server] in the browser. Throws a [BrowserSignInException]
  /// when it doesn't work out.
  Future<void> signIn(
    Uri server,
    TranslationSignInInfo info, {
    required Uri redirectUrl,
    required BrowserSignIn openBrowser,
  }) async {
    final tokens =
        await BrowserSignInFlow(
          tokenUrl: info.tokenUrl,
          revokeUrl: info.revokeUrl,
          clientId: info.clientId,
          client: _client,
          timeout: _timeout,
        ).signIn(
          authorizeUrl: info.authorizeUrl,
          scope: info.scope,
          redirectUrl: redirectUrl,
          openBrowser: openBrowser,
        );
    await signOut();
    await _save(
      _Session(
        server: server,
        tokenUrl: info.tokenUrl,
        revokeUrl: info.revokeUrl,
        clientId: info.clientId,
        accessToken: tokens.access,
        refreshToken: tokens.refresh,
      ),
    );
  }

  /// Forgets the sign-in, and tells the server to if it can be reached.
  Future<void> signOut() async {
    final session = await _load();
    if (session == null) return;
    await _save(null);
    await _flow(session).revoke(session.refreshToken);
  }
}

class _Session {
  const _Session({
    required this.server,
    required this.tokenUrl,
    required this.revokeUrl,
    required this.clientId,
    required this.accessToken,
    required this.refreshToken,
  });

  static _Session? parse(String? stored) {
    if (stored == null) return null;
    final json = jsonDecode(stored) as Map<String, Object?>;
    final revokeUrl = json['revoke_url'] as String?;
    return _Session(
      server: Uri.parse(json['server'] as String),
      tokenUrl: Uri.parse(json['token_url'] as String),
      revokeUrl: revokeUrl == null ? null : Uri.parse(revokeUrl),
      clientId: json['client_id'] as String,
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
    );
  }

  final Uri server;
  final Uri tokenUrl;
  final Uri? revokeUrl;
  final String clientId;
  final String accessToken;
  final String refreshToken;

  _Session withTokens(SignInTokens tokens) => _Session(
    server: server,
    tokenUrl: tokenUrl,
    revokeUrl: revokeUrl,
    clientId: clientId,
    accessToken: tokens.access,
    refreshToken: tokens.refresh,
  );

  Map<String, Object?> toJson() => {
    'server': server.toString(),
    'token_url': tokenUrl.toString(),
    'revoke_url': revokeUrl?.toString(),
    'client_id': clientId,
    'access_token': accessToken,
    'refresh_token': refreshToken,
  };
}
