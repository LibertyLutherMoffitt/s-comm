// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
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

/// Opens [url] in a browser and returns the address the server sent it back
/// to, which starts with [redirectUrl].
typedef BrowserSignIn = Future<Uri> Function(Uri url, Uri redirectUrl);

/// Signing in failed; [message] is short enough to show.
class TranslationSignInException implements Exception {
  const TranslationSignInException(this.message);

  final String message;

  @override
  String toString() => message;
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
    final response = await _client
        .post(
          session.tokenUrl,
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': session.refreshToken,
            'client_id': session.clientId,
          },
        )
        .timeout(_timeout);
    // Only a clear "no" signs the user out, not a server having a bad moment.
    if (response.statusCode == 400 || response.statusCode == 401) {
      if (_session == session) await _save(null);
      return false;
    }
    final tokens = _tokens(response);
    if (tokens == null) {
      throw const TranslationSignInException('could not renew the sign-in');
    }
    // Unless the user signed out while this was on its way.
    if (_session != session) return false;
    await _save(
      session.withTokens(tokens.access, tokens.refresh ?? session.refreshToken),
    );
    return true;
  }

  /// Signs in to [server] in the browser. Throws [TranslationSignInException]
  /// when it doesn't work out.
  Future<void> signIn(
    Uri server,
    TranslationSignInInfo info, {
    required Uri redirectUrl,
    required BrowserSignIn openBrowser,
  }) async {
    final verifier = _randomString();
    final state = _randomString();
    final result = await openBrowser(
      info.authorizeUrl.replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': info.clientId,
          'redirect_uri': redirectUrl.toString(),
          'scope': info.scope,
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
      throw const TranslationSignInException('unexpected answer from server');
    }
    final code = answer['code'];
    if (code == null) {
      throw TranslationSignInException(
        answer['error'] == 'access_denied'
            ? 'access was not approved'
            : 'the server refused (${answer['error']})',
      );
    }

    final http.Response response;
    try {
      response = await _client
          .post(
            info.tokenUrl,
            body: {
              'grant_type': 'authorization_code',
              'code': code,
              'redirect_uri': redirectUrl.toString(),
              'client_id': info.clientId,
              'code_verifier': verifier,
            },
          )
          .timeout(_timeout);
    } catch (_) {
      throw const TranslationSignInException('could not reach the server');
    }
    final tokens = _tokens(response);
    final refresh = tokens?.refresh;
    if (tokens == null || refresh == null) {
      throw const TranslationSignInException('unexpected answer from server');
    }
    await signOut();
    await _save(
      _Session(
        server: server,
        tokenUrl: info.tokenUrl,
        revokeUrl: info.revokeUrl,
        clientId: info.clientId,
        accessToken: tokens.access,
        refreshToken: refresh,
      ),
    );
  }

  /// Forgets the sign-in, and tells the server to if it can be reached.
  Future<void> signOut() async {
    final session = await _load();
    if (session == null) return;
    await _save(null);
    final revokeUrl = session.revokeUrl;
    if (revokeUrl == null) return;
    try {
      await _client
          .post(
            revokeUrl,
            body: {
              'token': session.refreshToken,
              'client_id': session.clientId,
            },
          )
          .timeout(_timeout);
    } catch (_) {
      // It's gone from this device either way.
    }
  }

  static ({String access, String? refresh})? _tokens(http.Response response) {
    if (response.statusCode != 200) return null;
    try {
      final json = jsonDecode(response.body);
      if (json case {'access_token': final String access}) {
        final refresh = json['refresh_token'];
        return (access: access, refresh: refresh is String ? refresh : null);
      }
    } on FormatException {
      // Not an answer from a token endpoint.
    }
    return null;
  }

  static String _randomString() {
    final random = Random.secure();
    return _base64(List.generate(32, (_) => random.nextInt(256)));
  }

  static String _base64(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');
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

  _Session withTokens(String access, String refresh) => _Session(
    server: server,
    tokenUrl: tokenUrl,
    revokeUrl: revokeUrl,
    clientId: clientId,
    accessToken: access,
    refreshToken: refresh,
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
