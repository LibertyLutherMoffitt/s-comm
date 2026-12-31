// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/search/search_filter.dart';
import 'package:fluffychat/s_comm/search/search_query.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

/// Something to complete the search with, offered while typing.
class SearchSuggestion {
  /// What it puts in the text, e.g. `from:` or `alice`.
  final String insert;
  final String title;
  final String subtitle;

  /// The part of the text it replaces.
  final TextRange range;

  /// Set for filters, people and rooms, to draw their icon or avatar.
  final SearchKey? key;
  final User? user;
  final Room? room;

  /// Opens a calendar instead.
  final bool pickDate;

  const SearchSuggestion({
    required this.insert,
    required this.title,
    required this.range,
    this.subtitle = '',
    this.key,
    this.user,
    this.room,
    this.pickDate = false,
  });

  /// [value] with this suggestion put in, ready to type on.
  TextEditingValue applyTo(TextEditingValue value, {String? insert}) {
    final text = value.text;
    // After a filter comes its value; after a value, the next word.
    final added = (insert ?? this.insert) + (key == null ? ' ' : '');
    final after = text.substring(range.end);
    final result =
        text.substring(0, range.start) +
        added +
        (key == null ? after.trimLeft() : after);
    return TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: range.start + added.length),
    );
  }

  static const _max = 8;

  /// The suggestions for the word that the cursor is in.
  static List<SearchSuggestion> forValue(
    TextEditingValue value, {
    required Client client,
    required List<Room> rooms,
    required String Function(Room room) nameOf,
  }) {
    if (!value.selection.isValid || !value.selection.isCollapsed) return [];
    final cursor = value.selection.baseOffset;
    final token = SearchQuery.parse(
      value.text,
    ).tokens.where((t) => t.start < cursor && cursor <= t.end).firstOrNull;
    if (token == null) return [];

    final key = token.key;
    if (key == null) {
      if (token.quoted) return [];
      final range = TextRange(start: token.valueStart, end: token.end);
      final typed = token.value.toLowerCase();
      return [
        for (final key in SearchKey.values)
          if (key.label.startsWith(typed)) ofKey(key, range),
      ];
    }

    if (cursor < token.valueStart) return [];
    final range = TextRange(start: token.valueStart, end: token.end);
    final typed = token.value.toLowerCase();
    final suggestions = switch (key) {
      SearchKey.from ||
      SearchKey.mentions => _people(key, typed, range, client, rooms),
      SearchKey.inRoom => _rooms(typed, range, client, nameOf),
      SearchKey.has => [
        for (final has in SearchHas.values)
          if (has.name.startsWith(typed))
            SearchSuggestion(
              insert: has.name,
              title: has.name,
              subtitle: has.description,
              range: range,
            ),
      ],
      SearchKey.isKind => [
        for (final kind in SearchIs.values)
          if (kind.name.startsWith(typed))
            SearchSuggestion(
              insert: kind.name,
              title: kind.name,
              subtitle: kind.description,
              range: range,
            ),
      ],
      SearchKey.before ||
      SearchKey.during ||
      SearchKey.after => _dates(key, typed, range),
      SearchKey.ext => [
        for (final ext in const ['pdf', 'png', 'jpg', 'gif', 'mp4', 'zip'])
          if (ext.startsWith(typed))
            SearchSuggestion(insert: ext, title: ext, range: range),
      ],
      SearchKey.filename => <SearchSuggestion>[],
    };
    // Nothing left to complete.
    if (suggestions.length == 1 &&
        suggestions.single.insert.toLowerCase() == typed) {
      return [];
    }
    return suggestions;
  }

  static SearchSuggestion ofKey(SearchKey key, TextRange range) =>
      SearchSuggestion(
        insert: '${key.label}:',
        title: '${key.label}: ${key.hint}',
        subtitle: key.description,
        range: range,
        key: key,
      );

  static List<SearchSuggestion> _people(
    SearchKey key,
    String typed,
    TextRange range,
    Client client,
    List<Room> rooms,
  ) {
    final name = typed.startsWith('@') ? typed.substring(1) : typed;
    final people = <String, User>{
      for (final room in rooms)
        for (final user in room.getParticipants()) user.id: user,
    };
    final localparts = <String, int>{};
    for (final id in people.keys) {
      final localpart = UserId(id).localpart;
      localparts[localpart] = (localparts[localpart] ?? 0) + 1;
    }
    bool starts(User user) =>
        user.id.localpart.toLowerCase().startsWith(name) ||
        user.sCommName.toLowerCase().startsWith(name);
    final found =
        people.values
            .where((user) => SearchPerson.isCalled(user, name))
            .toList()
          ..sort((a, b) {
            if (starts(a) != starts(b)) return starts(a) ? -1 : 1;
            return a.sCommName.toLowerCase().compareTo(
              b.sCommName.toLowerCase(),
            );
          });
    return [
      if ('me'.startsWith(name))
        SearchSuggestion(insert: 'me', title: 'me', range: range),
      if (key == SearchKey.mentions && 'room'.startsWith(name))
        SearchSuggestion(
          insert: 'room',
          title: 'room',
          subtitle: 'Everyone, with @room',
          range: range,
        ),
      for (final user in found.take(_max))
        SearchSuggestion(
          // The short name, unless two servers have one.
          insert: localparts[user.id.localpart] == 1
              ? user.id.localpart
              : user.id,
          title: user.sCommName,
          subtitle: user.id,
          user: user,
          range: range,
        ),
    ];
  }

  static List<SearchSuggestion> _rooms(
    String typed,
    TextRange range,
    Client client,
    String Function(Room room) nameOf,
  ) {
    final name = typed.startsWith('#') ? typed.substring(1) : typed;
    final joined = client.rooms
        .where((r) => r.membership == Membership.join)
        .toList();
    final names = <String, int>{};
    for (final room in joined) {
      final name = nameOf(room).toLowerCase();
      names[name] = (names[name] ?? 0) + 1;
    }
    return [
      if ('all'.startsWith(name))
        SearchSuggestion(
          insert: 'all',
          title: 'all',
          subtitle: 'Every room you are in',
          range: range,
        ),
      for (final room
          in joined
              .where(
                (r) =>
                    nameOf(r).toLowerCase().contains(name) ||
                    r.canonicalAlias.toLowerCase().contains(name),
              )
              .take(_max))
        SearchSuggestion(
          insert: _addressOf(room, nameOf(room), names),
          title: nameOf(room),
          subtitle: room.isSpace ? 'Every room in this space' : '',
          room: room,
          range: range,
        ),
    ];
  }

  /// The shortest text that finds just this room again.
  static String _addressOf(Room room, String name, Map<String, int> names) {
    final isUnique =
        names[name.toLowerCase()] == 1 &&
        !name.contains('"') &&
        !SearchScope.everywhere.contains(name.toLowerCase());
    if (isUnique) return SearchQuery.quote(name);
    return room.canonicalAlias.isNotEmpty ? room.canonicalAlias : room.id;
  }

  static List<SearchSuggestion> _dates(
    SearchKey key,
    String typed,
    TextRange range,
  ) => [
    for (final (insert, subtitle) in [
      if (key != SearchKey.after) ('today', ''),
      ('yesterday', ''),
      ('7d', key == SearchKey.before ? 'Over a week ago' : 'The last 7 days'),
      ('1m', key == SearchKey.before ? 'Over a month ago' : 'The last month'),
      ('1y', key == SearchKey.before ? 'Over a year ago' : 'The last year'),
    ])
      if (insert.startsWith(typed))
        SearchSuggestion(
          insert: insert,
          title: insert,
          subtitle: subtitle,
          range: range,
        ),
    if (typed.isEmpty || RegExp(r'^\d').hasMatch(typed))
      SearchSuggestion(
        insert: '',
        title: 'Pick a day…',
        subtitle: 'Or type 2026, 2026-12 or 2026-12-24',
        range: range,
        pickDate: true,
      ),
  ];
}
