// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/utils/custom_http_client.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The site refused something, with its own words for why.
class GameApiException implements Exception {
  final int status;
  final String message;

  /// All it said, if that was JSON.
  final GameJson? json;

  const GameApiException(this.status, this.message, [this.json]);

  @override
  String toString() => message;
}

/// Talks to rhysfuller.com's game API.
abstract class GameApi {
  @visibleForTesting
  static http.Client? testClient;
  static final _client = CustomHttpClient.createHTTPClient();
  static http.Client get client => testClient ?? _client;

  static const timeout = Duration(seconds: 20);

  static Future<GameJson> get(Uri url) async =>
      read(await client.get(url).timeout(timeout));

  static Future<GameJson> post(Uri url, GameJson body) async => read(
    await client
        .post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(timeout),
  );

  /// The JSON in [response], or a [GameApiException] when it's an error.
  static GameJson read(http.Response response) {
    final json = _decode(response);
    if (response.statusCode == 200 && json is GameJson) return json;
    throw _problem(response, json);
  }

  /// The same for a list.
  static List<GameJson> readList(http.Response response) {
    final json = _decode(response);
    if (response.statusCode == 200 && json is List) {
      return json.whereType<GameJson>().toList();
    }
    throw _problem(response, json);
  }

  static Object? _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  static GameApiException _problem(http.Response response, Object? json) =>
      GameApiException(
        response.statusCode,
        json is GameJson && json['error'] is String
            ? json['error'] as String
            : 'The site answered with an error (${response.statusCode})',
        json is GameJson ? json : null,
      );
}
