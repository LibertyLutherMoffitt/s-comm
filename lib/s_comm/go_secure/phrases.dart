// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// What people type to start and end a bubble. Plain messages on purpose,
/// so that everyone in the room sees the announcement.
abstract class GoSecurePhrases {
  static const end = 'Go insecure';

  static final _start = RegExp(
    r'^\s*go\s+secure\b[\s:,]*(?:with\b)?(.*)$',
    caseSensitive: false,
    dotAll: true,
  );

  // As the SDK writes mentions: @name, @[Display Name], both with an
  // optional #number, or a full Matrix ID.
  static final _mention = RegExp(
    r'@\[[^\]]+\](?:#\d+)?|@[^\s:,]+:[^\s,]+|@[^\s,:]+',
  );

  static final _filler = RegExp(r'\band\b|[\s,&.!]', caseSensitive: false);

  static final _end = RegExp(
    r'^\s*go\s+insecure[\s.!]*$',
    caseSensitive: false,
  );

  /// The mentions in "Go secure @alice @bob". Empty for a bare "Go secure",
  /// null for anything else, such as "go secure the door @alice".
  static List<String>? parseStart(String text) {
    final rest = _start.firstMatch(text)?[1];
    if (rest == null) return null;
    final mentions = mentionsIn(rest).toList();
    final others = rest.replaceAll(_mention, '').replaceAll(_filler, '');
    return others.isEmpty ? mentions : null;
  }

  static Iterable<String> mentionsIn(String text) => _mention
      .allMatches(text)
      .map((m) => m[0]!.replaceFirst(RegExp(r'[.!?;)]+$'), ''));

  static bool isEnd(String text) => _end.hasMatch(text);
}
