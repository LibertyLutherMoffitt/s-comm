// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/custom_http_client.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

/// One picture of a GIF, as the GIF server gives it.
class SCommGifFile {
  final Uri url;
  final int? width;
  final int? height;
  final int? size;

  const SCommGifFile({required this.url, this.width, this.height, this.size});

  static SCommGifFile? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = Uri.tryParse(json['url'] as String? ?? '');
    if (url == null || url.scheme != 'https') return null;
    int? number(String key) => (json[key] as num?)?.toInt();
    return SCommGifFile(
      url: url,
      width: number('width'),
      height: number('height'),
      size: number('size'),
    );
  }
}

/// A GIF found on Klipy: a small [preview] for the picker, and the [gif]
/// that is sent.
class SCommGif {
  final String id;
  final String title;
  final SCommGifFile preview;
  final SCommGifFile gif;

  const SCommGif({
    required this.id,
    required this.title,
    required this.preview,
    required this.gif,
  });

  static SCommGif? fromJson(Object? json) {
    if (json is! Map) return null;
    final preview = SCommGifFile.fromJson(json['preview']);
    final gif = SCommGifFile.fromJson(json['gif']);
    final id = json['id']?.toString();
    if (preview == null || gif == null || id == null) return null;
    return SCommGif(
      id: id,
      title: json['title'] as String? ?? '',
      preview: preview,
      gif: gif,
    );
  }
}

class SCommGifPage {
  final List<SCommGif> gifs;
  final int? nextPage;

  const SCommGifPage(this.gifs, this.nextPage);
}

class SCommGifException implements Exception {
  final String message;
  const SCommGifException(this.message);
  @override
  String toString() => message;
}

/// Searches GIFs through s-comm's GIF server on ws42.top (malleum/nixos,
/// modules/services/gif-proxy). The server holds the Klipy key, so it isn't
/// in the app for anyone to take out, and it asks Klipy in its own name, so
/// Klipy never sees who searched or from where. The pictures come through
/// it too.
///
/// It proves who is asking with a Matrix OpenID token: the homeserver says
/// who the token belongs to, and the server only serves its own users. The
/// token proves nothing else and can't be used to act as the user.
class SCommGifSearch {
  SCommGifSearch(
    this.client, {
    http.Client? httpClient,
    Uri? server,
    @visibleForTesting Future<OpenIdCredentials> Function()? requestToken,
  }) : _http = httpClient ?? CustomHttpClient.createHTTPClient(),
       _server = server,
       _requestToken = requestToken;

  final Client client;
  final http.Client _http;
  final Uri? _server;
  final Future<OpenIdCredentials> Function()? _requestToken;

  static final _instances = Expando<SCommGifSearch>();
  static SCommGifSearch of(Client client) =>
      _instances[client] ??= SCommGifSearch(client);

  static const perPage = 24;

  Uri? get server =>
      _server ??
      Uri.tryParse(
        SCommSettings.gifServer.value.replaceFirst(RegExp(r'/$'), ''),
      );

  OpenIdCredentials? _token;
  DateTime? _tokenUntil;

  Future<OpenIdCredentials> _openId({bool fresh = false}) async {
    final token = _token;
    final until = _tokenUntil;
    if (!fresh &&
        token != null &&
        until != null &&
        DateTime.now().isBefore(until)) {
      return token;
    }
    final newToken =
        await (_requestToken?.call() ??
            client.requestOpenIdToken(client.userID!, {}));
    _token = newToken;
    // A minute early, so that it doesn't run out on the way.
    _tokenUntil = DateTime.now().add(
      Duration(seconds: newToken.expiresIn - 60),
    );
    return newToken;
  }

  Future<SCommGifPage> trending({int page = 1}) =>
      _get('trending', {'page': '$page'});

  Future<SCommGifPage> search(String query, {int page = 1}) =>
      _get('search', {'q': query, 'page': '$page'});

  Future<SCommGifPage> _get(String path, Map<String, String> params) async {
    final server = this.server;
    if (server == null) throw const SCommGifException('No GIF server is set.');
    final uri = server.replace(
      path: '${server.path}/$path',
      queryParameters: {...params, 'per_page': '$perPage'},
    );
    var response = await _send(uri, await _openId());
    if (response.statusCode == 401) {
      response = await _send(uri, await _openId(fresh: true));
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const SCommGifException(
        "The GIF server doesn't serve this account.",
      );
    }
    if (response.statusCode == 429) {
      throw const SCommGifException('Too many GIF searches. Try again soon.');
    }
    if (response.statusCode != 200) {
      throw SCommGifException(
        'The GIF server answered ${response.statusCode}.',
      );
    }
    return parseGifPage(response.body);
  }

  Future<http.Response> _send(Uri uri, OpenIdCredentials token) => _http
      .get(
        uri,
        headers: {
          'Authorization': 'Bearer ${token.accessToken}',
          'X-Matrix-Server': token.matrixServerName,
        },
      )
      .timeout(const Duration(seconds: 20));

  /// The picture itself, for sending or saving as a favourite.
  Future<Uint8List> download(SCommGifFile file) async {
    final response = await _http
        .get(file.url)
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw SCommGifException(
        "Couldn't load the GIF (${response.statusCode}).",
      );
    }
    return response.bodyBytes;
  }
}

@visibleForTesting
SCommGifPage parseGifPage(String body) {
  final json = jsonDecode(body);
  if (json is! Map) {
    throw const SCommGifException('The GIF server answered oddly.');
  }
  final gifs = (json['gifs'] as List? ?? const [])
      .map(SCommGif.fromJson)
      .nonNulls
      .toList();
  return SCommGifPage(gifs, (json['next_page'] as num?)?.toInt());
}
