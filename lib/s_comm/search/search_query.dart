// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';

/// The filters a search understands, written `key:value`.
enum SearchKey {
  from('from', 'user', 'Sent by someone, or by me'),
  mentions('mentions', 'user', 'Mentions someone, me or room'),
  has('has', 'link, image, file…', 'Contains a link, picture, file or poll'),
  inRoom('in', 'room', 'In a room or space, or all'),
  before('before', 'date', 'Sent before a day'),
  during('during', 'date', 'Sent on a day, or in a month or year'),
  after('after', 'date', 'Sent after a day'),
  filename('filename', 'name', 'Files with this in their name'),
  ext('ext', 'pdf, png…', 'Files of one type'),
  isKind('is', 'pinned, reply…', 'Pinned, a reply, in a thread or edited');

  final String label;
  final String hint;
  final String description;

  const SearchKey(this.label, this.hint, this.description);

  bool get isPerson => this == from || this == mentions;

  bool get isDate => this == before || this == during || this == after;

  static const _aliases = {
    'by': from,
    'mention': mentions,
    'on': during,
    'date': during,
    'file': filename,
    'type': ext,
    'filetype': ext,
    'extension': ext,
  };

  static SearchKey? parse(String name) {
    final lower = name.toLowerCase();
    return values.firstWhereOrNull((k) => k.label == lower) ?? _aliases[lower];
  }
}

/// What `has:` can ask for.
enum SearchHas {
  link('Links'),
  image('Pictures'),
  gif('GIFs'),
  video('Videos'),
  file('Any attachment'),
  audio('Music and other sound files'),
  voice('Voice messages'),
  sticker('Stickers'),
  poll('Polls'),
  location('Places');

  final String description;
  const SearchHas(this.description);

  static const _aliases = {
    'links': link,
    'url': link,
    'embed': link,
    'images': image,
    'picture': image,
    'photo': image,
    'gifs': gif,
    'videos': video,
    'files': file,
    'attachment': file,
    'sound': audio,
    'stickers': sticker,
    'polls': poll,
  };

  static SearchHas? parse(String value) =>
      values.asNameMap()[value.toLowerCase()] ?? _aliases[value.toLowerCase()];
}

/// What `is:` can ask for.
enum SearchIs {
  pinned('Pinned in its room'),
  reply('Replies to another message'),
  thread('In a thread'),
  edited('Changed after it was sent');

  final String description;
  const SearchIs(this.description);

  static SearchIs? parse(String value) =>
      values.asNameMap()[value.toLowerCase()];
}

/// One word, "quoted phrase" or `key:value` of a search, with its place in
/// the text.
class SearchToken {
  final int start;
  final int end;

  /// `null` for words to look for in the message.
  final SearchKey? key;

  /// Without quotes.
  final String value;

  /// Where the value (with its quotes) starts.
  final int valueStart;

  /// Written with a `-` in front: leave these messages out.
  final bool negated;

  final bool quoted;

  const SearchToken({
    required this.start,
    required this.end,
    required this.key,
    required this.value,
    required this.valueStart,
    this.negated = false,
    this.quoted = false,
  });
}

/// A search as typed, split into words and filters:
///
///     report "exact words" from:alice in:general has:file -after:2026-11
///
/// Text that only looks like a filter (`https://…`, `note:`) stays text.
class SearchQuery {
  final List<SearchToken> tokens;

  const SearchQuery._(this.tokens);

  factory SearchQuery.parse(String input) =>
      SearchQuery._(_Scanner(input).scan());

  /// The words and phrases, which all have to be in the message.
  Iterable<SearchToken> get words =>
      tokens.where((t) => t.key == null && t.value.isNotEmpty);

  /// The filters that have a value.
  Iterable<SearchToken> get filters =>
      tokens.where((t) => t.key != null && t.value.isNotEmpty);

  bool get isEmpty => words.isEmpty && filters.isEmpty;

  /// The words to highlight in results.
  List<String> get highlights => [
    for (final word in words)
      if (!word.negated) word.value,
  ];

  /// What's wrong with the first filter that can't work, for the user.
  String? problem(DateTime now) {
    for (final token in filters) {
      final problem = problemWith(token, now);
      if (problem != null) return problem;
    }
    return null;
  }

  static String? problemWith(SearchToken token, DateTime now) {
    final value = token.value;
    if (value.isEmpty) return null;
    return switch (token.key) {
      SearchKey.has when SearchHas.parse(value) == null =>
        'has:$value doesn\'t exist. Try '
            '${SearchHas.values.map((v) => v.name).join(', ')}.',
      SearchKey.isKind when SearchIs.parse(value) == null =>
        'is:$value doesn\'t exist. Try '
            '${SearchIs.values.map((v) => v.name).join(', ')}.',
      SearchKey.before || SearchKey.during || SearchKey.after
          when SearchDates.parse(value, now) == null =>
        '"$value" isn\'t a date. Try 2026-12-24, 2026-12, yesterday, '
            'monday or 7d.',
      _ => null,
    };
  }

  /// [value] as it has to be written after a `key:`.
  static String quote(String value) =>
      value.contains(RegExp(r'\s')) || value.startsWith('"')
      ? '"${value.replaceAll('"', '')}"'
      : value;
}

class _Scanner {
  final String input;
  int _at = 0;

  _Scanner(this.input);

  // Phone keyboards like to write curly quotes.
  static const _quotes = {'"', '\u201c', '\u201d', '\u201e'};
  static final _space = RegExp(r'\s');
  static final _keyPattern = RegExp('([A-Za-z]+):');

  bool get _done => _at >= input.length;
  bool get _atSpace => _space.hasMatch(input[_at]);
  bool get _atQuote => _quotes.contains(input[_at]);

  List<SearchToken> scan() {
    final tokens = <SearchToken>[];
    while (true) {
      while (!_done && _atSpace) {
        _at++;
      }
      if (_done) return tokens;
      tokens.add(_token());
    }
  }

  SearchToken _token() {
    final start = _at;
    final negated =
        input[_at] == '-' &&
        _at + 1 < input.length &&
        input[_at + 1] != '-' &&
        !_space.hasMatch(input[_at + 1]);
    if (negated) _at++;

    final filter = _key();
    // "from: alice", with a space, is meant the same way.
    if (filter != null &&
        _at + 1 < input.length &&
        input[_at] == ' ' &&
        !_space.hasMatch(input[_at + 1])) {
      final afterKey = _at;
      final next = ++_at;
      final isFilter = input[next] == '-' || _key() != null;
      _at = isFilter ? afterKey : next;
    }
    final valueStart = _at;
    final quoted = !_done && _atQuote;
    var value = _value();
    var isNegated = negated;
    // Discord's spelling of is:pinned.
    if (filter?.pinned == true && value.isNotEmpty) {
      isNegated = negated != const {'false', 'no'}.contains(value);
      value = SearchIs.pinned.name;
    }
    return SearchToken(
      start: start,
      end: _at,
      key: filter?.key,
      value: value,
      valueStart: valueStart,
      negated: isNegated,
      quoted: quoted,
    );
  }

  /// Reads a known `key:` and moves past it.
  ({SearchKey key, bool pinned})? _key() {
    final match = _keyPattern.matchAsPrefix(input, _at);
    if (match == null) return null;
    final name = match[1]!;
    // file:///home/… is a link.
    if (input.startsWith('//', match.end)) return null;
    final pinned = name.toLowerCase() == 'pinned';
    final key = pinned ? SearchKey.isKind : SearchKey.parse(name);
    if (key == null) return null;
    _at = match.end;
    return (key: key, pinned: pinned);
  }

  String _value() {
    if (_done || _atSpace) return '';
    if (_atQuote) {
      final from = ++_at;
      while (!_done && !_atQuote) {
        _at++;
      }
      final value = input.substring(from, _at);
      if (!_done) _at++;
      return value.trim();
    }
    final from = _at;
    while (!_done && !_atSpace) {
      _at++;
    }
    return input.substring(from, _at);
  }
}

/// A stretch of time, from [start] up to but not including [end].
typedef DateRange = ({DateTime start, DateTime end});

abstract class SearchDates {
  static const _weekdays = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  static const _months = [
    'january',
    'february',
    'march',
    'april',
    'may',
    'june',
    'july',
    'august',
    'september',
    'october',
    'november',
    'december',
  ];

  static final _numeric = RegExp(
    r'^(\d{4})(?:[-/.](\d{1,2})(?:[-/.](\d{1,2}))?)?$',
  );
  static final _ago = RegExp(r'^(\d{1,4})\s*(h|d|w|m|mo|y)$');
  static final _monthYear = RegExp(r'^([a-z]+)[\s-](\d{4})$');

  /// The time that [value] covers: a day, month or year, or for `7d` the time
  /// from then to [now]. `null` if it isn't a date.
  static DateRange? parse(String value, DateTime now) {
    final text = value.trim().toLowerCase();
    // Whole days through the constructor, so a clock change doesn't shift them.
    DateRange day(int year, int month, int day) => (
      start: DateTime(year, month, day),
      end: DateTime(year, month, day + 1),
    );
    DateRange month(int year, int month) =>
        (start: DateTime(year, month), end: DateTime(year, month + 1));

    if (text == 'today') return day(now.year, now.month, now.day);
    if (text == 'yesterday') return day(now.year, now.month, now.day - 1);

    final numeric = _numeric.firstMatch(text);
    if (numeric != null) {
      final y = int.parse(numeric[1]!);
      final m = int.tryParse(numeric[2] ?? '');
      final d = int.tryParse(numeric[3] ?? '');
      if (m == null) return (start: DateTime(y), end: DateTime(y + 1));
      if (m < 1 || m > 12) return null;
      if (d == null) return month(y, m);
      if (d < 1 || DateTime(y, m, d).month != m) return null;
      return day(y, m, d);
    }

    final ago = _ago.firstMatch(text);
    if (ago != null) {
      final n = int.parse(ago[1]!);
      DateTime back({int years = 0, int months = 0, int days = 0}) => DateTime(
        now.year - years,
        now.month - months,
        now.day - days,
        now.hour,
        now.minute,
        now.second,
      );
      final start = switch (ago[2]!) {
        'h' => now.subtract(Duration(hours: n)),
        'd' => back(days: n),
        'w' => back(days: 7 * n),
        'y' => back(years: n),
        _ => back(months: n),
      };
      return (start: start, end: now);
    }

    // The last one, not counting a weekday's today.
    final weekday = _named(_weekdays, text);
    if (weekday != null) {
      final back = (now.weekday - weekday - 1) % 7 + 1;
      return day(now.year, now.month, now.day - back);
    }
    final monthYear = _monthYear.firstMatch(text);
    final named = _named(_months, monthYear?[1] ?? text);
    if (named != null) {
      if (monthYear != null) return month(int.parse(monthYear[2]!), named);
      return month(named > now.month ? now.year - 1 : now.year, named);
    }
    return null;
  }

  /// The place, from 1, of a name or its first three letters.
  static int? _named(List<String> names, String text) {
    final index = names.indexWhere(
      (name) => name == text || name.substring(0, 3) == text,
    );
    return index == -1 ? null : index + 1;
  }

  static bool isRelative(String value) =>
      _ago.hasMatch(value.trim().toLowerCase());

  static String format(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
