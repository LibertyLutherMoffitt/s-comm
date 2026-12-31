// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// Opens [url] in a browser and returns the address the site sent it back to,
/// which starts with [redirectUrl].
typedef BrowserSignIn = Future<Uri> Function(Uri url, Uri redirectUrl);

/// The user's own browser, where they may already be signed in. [urlScheme]
/// is that of the redirect URL.
BrowserSignIn ownBrowser(String urlScheme) =>
    (url, _) async => Uri.parse(
      await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: urlScheme,
        options: const FlutterWebAuth2Options(useWebview: false),
      ),
    );

/// Signing in failed; [message] is short enough to show.
class BrowserSignInException implements Exception {
  final String message;

  const BrowserSignInException(this.message);

  @override
  String toString() => message;
}

/// Neither new tokens nor a clear "no", such as a site having a bad moment.
class RenewalFailed implements Exception {
  final http.Response response;

  const RenewalFailed(this.response);

  @override
  String toString() => 'Unable to renew the sign-in (${response.statusCode})';
}

typedef SignInTokens = ({String access, String refresh});

/// Signs in to a site in the browser (OAuth authorization code with PKCE), for
/// the accounts s-comm has besides Matrix. Keeping the tokens is up to them.
class BrowserSignInFlow {
  final Uri tokenUrl;
  final Uri? revokeUrl;
  final String clientId;
  final http.Client client;
  final Duration timeout;

  const BrowserSignInFlow({
    required this.tokenUrl,
    required this.revokeUrl,
    required this.clientId,
    required this.client,
    required this.timeout,
  });

  /// Throws a [BrowserSignInException] when it doesn't work out.
  Future<SignInTokens> signIn({
    required Uri authorizeUrl,
    required String scope,
    required Uri redirectUrl,
    required BrowserSignIn openBrowser,
  }) async {
    final verifier = _randomString();
    final state = _randomString();
    final result = await openBrowser(
      authorizeUrl.replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'redirect_uri': redirectUrl.toString(),
          'scope': scope,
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
      throw const BrowserSignInException('Unexpected answer from the site');
    }
    final code = answer['code'];
    if (code == null) {
      throw BrowserSignInException(
        answer['error'] == 'access_denied'
            ? 'You declined access'
            : 'The site refused (${answer['error']})',
      );
    }
    SignInTokens? tokens;
    try {
      tokens = _tokens(
        await _post(tokenUrl, {
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': redirectUrl.toString(),
          'code_verifier': verifier,
        }),
      );
    } catch (e, s) {
      Logs().w('Unable to finish signing in to ${tokenUrl.host}', e, s);
    }
    if (tokens == null) {
      throw const BrowserSignInException("Couldn't finish signing in");
    }
    return tokens;
  }

  /// New tokens for [refresh], or null when the user has to sign in again.
  /// Throws [RenewalFailed] when that isn't clear.
  Future<SignInTokens?> renew(String refresh) async {
    final response = await _post(tokenUrl, {
      'grant_type': 'refresh_token',
      'refresh_token': refresh,
    });
    if (response.statusCode == 400 || response.statusCode == 401) return null;
    return _tokens(response, oldRefresh: refresh) ??
        (throw RenewalFailed(response));
  }

  /// Tells the site that the user signed out, if it can be reached.
  Future<void> revoke(String refresh) async {
    final revokeUrl = this.revokeUrl;
    if (revokeUrl == null) return;
    try {
      await _post(revokeUrl, {'token': refresh});
    } catch (e, s) {
      // It's gone from this device either way.
      Logs().w('Unable to tell ${revokeUrl.host} about signing out', e, s);
    }
  }

  Future<http.Response> _post(Uri url, Map<String, String> body) =>
      client.post(url, body: {...body, 'client_id': clientId}).timeout(timeout);

  static SignInTokens? _tokens(http.Response response, {String? oldRefresh}) {
    if (response.statusCode != 200) return null;
    try {
      final json = jsonDecode(response.body);
      if (json case {'access_token': final String access}) {
        final refresh = json['refresh_token'] ?? oldRefresh;
        if (refresh is String) return (access: access, refresh: refresh);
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
