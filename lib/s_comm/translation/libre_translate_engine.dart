// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_server_account.dart';
import 'package:http/http.dart' as http;

/// Parses the address of a LibreTranslate server as typed by the user, adding
/// `https://` when there is no scheme. Null when it isn't usable.
///
/// Plain http is only allowed for this very machine, because message text
/// would otherwise cross the network unencrypted.
Uri? parseTranslationServer(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty) return null;
  final isThisMachine = const {
    'localhost',
    '127.0.0.1',
    '::1',
  }.contains(uri.host);
  if (uri.scheme != 'https' && !(uri.scheme == 'http' && isThisMachine)) {
    return null;
  }
  return uri.replace(path: uri.path.replaceFirst(RegExp(r'/+$'), ''));
}

/// Something went wrong talking to the server. [message] is short enough to
/// show, and never contains the text being translated.
class LibreTranslateException implements Exception {
  const LibreTranslateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Translation and language detection on a LibreTranslate server
/// (https://github.com/LibreTranslate/LibreTranslate), on every platform.
///
/// The server sees the text, so [keepsTextOnDevice] is false.
///
/// A server may want the user to sign in (as rhysfuller.com does): it then
/// answers 401 with a `sign_in` part, see [TranslationSignInInfo].
class LibreTranslateEngine
    implements TranslationEngine, TranslationLanguageDetector {
  LibreTranslateEngine({
    required Uri? Function() server,
    required http.Client Function() createClient,
    this.account,
  }) : _server = server,
       _createClient = createClient;

  static const engineId = 'libretranslate';
  static const _languagesTimeout = Duration(seconds: 5);
  static const _translateTimeout = Duration(seconds: 30);
  static const _languagesMaxAge = Duration(minutes: 5);

  /// Reads the address each time, so changing the setting works at once.
  final Uri? Function() _server;
  final http.Client Function() _createClient;

  /// The user's sign-in, for servers that want one.
  final TranslationServerAccount? account;
  late final http.Client _client = _createClient();

  /// The server's language list, kept briefly so translating several messages
  /// doesn't fetch it for each one.
  /// Not used after signing in or out, so that a server which wants a sign-in
  /// is asked again before it gets any text.
  ({
    Uri server,
    bool signedIn,
    DateTime fetched,
    LibreTranslateLanguages languages,
  })?
  _cache;

  Future<bool> _signedIn(Uri server) async =>
      await account?.accessToken(server) != null;

  @override
  String get id => engineId;

  @override
  bool get keepsTextOnDevice => false;

  /// True on every platform, once a server is set.
  @override
  bool get isSupportedPlatform => _server() != null;

  @override
  Future<Map<TranslationPair, PairAvailability>> availability() async {
    final server = _server();
    if (server == null) return const {};
    final languages = await fetchLanguages(server);
    return {for (final pair in languages.pairs) pair: PairAvailability.ready};
  }

  /// Asks [server] for its languages; also how a new address is checked.
  /// Pass [fresh] to ask even if the answer is still remembered.
  ///
  /// Throws [TranslationSignInRequired] or [LibreTranslateException].
  Future<LibreTranslateLanguages> fetchLanguages(
    Uri server, {
    bool fresh = false,
  }) async {
    final cache = _cache;
    if (!fresh &&
        cache != null &&
        cache.server == server &&
        cache.signedIn == await _signedIn(server) &&
        DateTime.now().difference(cache.fetched) < _languagesMaxAge) {
      return cache.languages;
    }
    final body = await _send(
      server,
      (auth) => _client.get(_endpoint(server, 'languages'), headers: auth),
      _languagesTimeout,
    );
    final languages = LibreTranslateLanguages.parse(body);
    _cache = (
      server: server,
      signedIn: await _signedIn(server),
      fetched: DateTime.now(),
      languages: languages,
    );
    return languages;
  }

  @override
  Future<String> translate(String text, TranslationPair pair) async {
    final server = _server();
    if (server == null) throw TranslationUnsupportedException(pair);
    try {
      final codes = (await fetchLanguages(server)).codes;
      final body = await _post(server, 'translate', {
        'q': text,
        'source': codes[pair.source] ?? pair.source.code,
        'target': codes[pair.target] ?? pair.target.code,
        'format': 'text',
      });
      final translated = body is Map ? body['translatedText'] : null;
      if (translated is! String) {
        throw const LibreTranslateException('unexpected answer from server');
      }
      return translated;
    } on TranslationSignInRequired catch (e) {
      throw TranslationNeedsSignInException(pair, id, e);
    } on LibreTranslateException catch (e) {
      throw TranslationFailedException(pair, id, e.message);
    }
  }

  @override
  Future<List<LanguageGuess>> detect(String text) async {
    final server = _server();
    if (server == null || text.trim().isEmpty) return const [];
    // Throws unless the server lets the user in, before it gets any text.
    await fetchLanguages(server);
    final body = await _post(server, 'detect', {'q': text});
    if (body is! List) return const [];
    return [
      for (final row in body.whereType<Map>())
        // Confidence runs from 0 to 100. The server says English with 0 when it
        // can't tell, so that isn't a guess.
        if ((
              TranslationLanguage.fromCode('${row['language']}'),
              row['confidence'],
            )
            case (final language?, final num confidence) when confidence > 0)
          LanguageGuess(language, confidence / 100),
    ]..sort((a, b) => b.confidence.compareTo(a.confidence));
  }

  static Uri _endpoint(Uri server, String name) =>
      server.replace(path: '${server.path}/$name');

  Future<Object?> _post(Uri server, String name, Map<String, String> body) =>
      _send(
        server,
        (auth) => _client.post(
          _endpoint(server, name),
          headers: {'Content-Type': 'application/json', ...auth},
          body: jsonEncode(body),
        ),
        _translateTimeout,
      );

  Future<Object?> _send(
    Uri server,
    Future<http.Response> Function(Map<String, String> auth) request,
    Duration timeout,
  ) async {
    Future<http.Response> send(String? token) => request({
      if (token != null) 'Authorization': 'Bearer $token',
    }).timeout(timeout);

    http.Response response;
    try {
      final token = await account?.accessToken(server);
      response = await send(token);
      if (response.statusCode == 401 &&
          token != null &&
          await account!.renew(server, token)) {
        response = await send(await account!.accessToken(server));
      }
    } on TimeoutException {
      throw const LibreTranslateException('server took too long to answer');
    } catch (_) {
      throw const LibreTranslateException('could not reach the server');
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      body = null;
    }
    if (response.statusCode == 401 && account != null && body is Map) {
      final info = TranslationSignInInfo.parse(body['sign_in'], server);
      if (info != null) {
        _cache = null;
        throw TranslationSignInRequired(server, info);
      }
    }
    if (response.statusCode != 200) {
      final error = body is Map ? body['error'] : null;
      throw LibreTranslateException(
        error is String && error.length <= 200
            ? error
            : 'server error ${response.statusCode}',
      );
    }
    if (body == null) {
      throw const LibreTranslateException('not a LibreTranslate server');
    }
    return body;
  }
}

/// Which of our languages a server has, under which codes, and in which pairs.
class LibreTranslateLanguages {
  const LibreTranslateLanguages(this.codes, this.pairs);

  factory LibreTranslateLanguages.parse(Object? body) {
    if (body is! List) {
      throw const LibreTranslateException('not a LibreTranslate server');
    }
    final codes = <TranslationLanguage, String>{};
    final targets = <TranslationLanguage, Set<TranslationLanguage>?>{};
    for (final row in body.whereType<Map>()) {
      final code = row['code'];
      if (code is! String) continue;
      final language = TranslationLanguage.fromCode(code);
      if (language == null) continue;
      codes[language] = code;
      final list = row['targets'];
      targets[language] = list is List
          ? {
              for (final target in list)
                ?TranslationLanguage.fromCode('$target'),
            }
          : null; // Old servers list no targets and translate every pair.
    }
    return LibreTranslateLanguages(codes, {
      for (final pair in TranslationPair.all)
        if (codes.containsKey(pair.source) &&
            codes.containsKey(pair.target) &&
            (targets[pair.source]?.contains(pair.target) ?? true))
          pair,
    });
  }

  final Map<TranslationLanguage, String> codes;
  final Set<TranslationPair> pairs;
}
