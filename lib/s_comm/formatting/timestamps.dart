// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// How a timestamp is shown. The letters are Discord's.
enum TimestampStyle {
  relative('R'),
  dateTime('f'),
  weekdayDateTime('F'),
  time('t'),
  timeSeconds('T'),
  shortDate('d'),
  date('D');

  final String letter;

  const TimestampStyle(this.letter);

  static TimestampStyle of(String? letter) =>
      values.where((style) => style.letter == letter).firstOrNull ?? dateTime;

  String format(BuildContext context, DateTime time) {
    if (this == relative) return sCommRelativeTime(time, DateTime.now());
    final locale = Localizations.localeOf(context).languageCode;
    final clock = time.localizedTimeOfDay(context);
    return switch (this) {
      relative ||
      dateTime => '${DateFormat.yMMMMd(locale).format(time)} $clock',
      weekdayDateTime => '${DateFormat.yMMMMEEEEd(locale).format(time)} $clock',
      TimestampStyle.time => clock,
      timeSeconds =>
        (time.use24HourFormat(context)
                ? DateFormat.Hms(locale)
                : DateFormat('h:mm:ss a', locale))
            .format(time),
      shortDate => DateFormat.yMd(locale).format(time),
      date => DateFormat.yMMMMd(locale).format(time),
    };
  }
}

/// Like "in 3 hours" or "2 days ago".
String sCommRelativeTime(DateTime time, DateTime now) {
  final seconds = (time.difference(now).inMilliseconds / 1000).round();
  if (seconds == 0) return 'now';
  final away = seconds.abs();
  final (count, unit) = switch ((
    (away / 60).round(),
    (away / 3600).round(),
    (away / 86400).round(),
  )) {
    _ when away < 60 => (away, 'second'),
    (final minutes, _, _) when minutes < 60 => (minutes, 'minute'),
    (_, final hours, _) when hours < 24 => (hours, 'hour'),
    (_, _, final days) when days < 30 => (days, 'day'),
    (_, _, final days) when days < 345 => ((days / 30.44).round(), 'month'),
    (_, _, final days) => ((days / 365.25).round(), 'year'),
  };
  final span = '$count $unit${count == 1 ? '' : 's'}';
  return seconds > 0 ? 'in $span' : '$span ago';
}

/// Times in messages, typed as on Discord: `<t:1798914600:R>`. Everyone sees
/// them in their own time zone. The message has them as `<time datetime>` in
/// its HTML, with the time in UTC for apps that don't know it.
abstract class SCommTimestamps {
  static const _attribute = 'data-scomm-time';

  /// The years 1 to 9999. Dart has no dates for much bigger numbers.
  static const _most = 253402300799;
  static const _least = -62135596800;

  static final _typed = RegExp(r'<t:(-?\d{1,13})(?::([tTdDfFR]))?>');

  /// One in HTML. Or code or a tag, which stay as they are.
  static final _inHtml = RegExp(
    r'<(pre|code)\b.*?</\1>|<[^>]*>|'
    r'&lt;t:(-?\d{1,13})(?::([tTdDfFR]))?(?:&gt;|>)',
    dotAll: true,
  );

  static DateTime? _timeOf(String seconds) {
    final number = int.parse(seconds);
    return number < _least || number > _most
        ? null
        : DateTime.fromMillisecondsSinceEpoch(number * 1000, isUtc: true);
  }

  static String write(DateTime time, TimestampStyle style) =>
      '<t:${time.millisecondsSinceEpoch ~/ 1000}:${style.letter}>';

  /// [html] with the typed timestamps in it as `<time>`, while they're on.
  static String mark(String html) =>
      !html.contains('&lt;t:') || !SCommSettings.timestamps.value
      ? html
      : html.replaceAllMapped(_inHtml, (match) {
          final time = match[2] == null ? null : _timeOf(match[2]!);
          if (time == null) return match[0]!;
          return '<time datetime="${time.toIso8601String()}" '
              '$_attribute="${TimestampStyle.of(match[3]).letter}">'
              '${DateFormat('d MMM y, HH:mm', 'en_US').format(time)} UTC'
              '</time>';
        });

  /// The time in [node], or null if there's none, or they're off. What's
  /// inside [node] then stands in for it.
  static InlineSpan? render(
    dom.Element node, {
    required double fontSize,
    required Color color,
  }) {
    if (node.localName != 'time' || !SCommSettings.timestamps.value) {
      return null;
    }
    final time = DateTime.tryParse(node.attributes['datetime'] ?? '');
    // Without a zone it could be any time.
    if (time == null || !time.isUtc) return null;
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: SCommTimestamp(
        time.toLocal(),
        style: TimestampStyle.of(node.attributes[_attribute]),
        fontSize: fontSize,
        color: color,
      ),
    );
  }

  /// [event] in plain text, for the chat list and notifications, if it has
  /// timestamps in it. These say when, as nothing updates them there.
  static String? previewOf(Event event) {
    if (event.redacted ||
        event.type != EventTypes.Message ||
        !const {
          MessageTypes.Text,
          MessageTypes.Notice,
        }.contains(event.messageType) ||
        !event.body.contains(_typed) ||
        !SCommSettings.timestamps.value) {
      return null;
    }
    final now = DateTime.now();
    final text = event
        .calcUnlocalizedBody(hideReply: true, hideEdit: true)
        .replaceAllMapped(_typed, (match) {
          final time = _timeOf(match[1]!)?.toLocal();
          if (time == null) return match[0]!;
          return DateFormat(
            time.year == now.year ? 'd MMM, HH:mm' : 'd MMM y, HH:mm',
            'en_US',
          ).format(time);
        });
    return parseFragment(
      sCommMarkdown(text).replaceAll(RegExp('<br ?/?>'), '\n'),
    ).text?.trim();
  }

  /// Asks for a time and how to show it, and puts it in [text], the text of
  /// the field with [focus], to go on typing there.
  static Future<void> insert(
    BuildContext context,
    TextEditingController text,
    FocusNode focus,
  ) async {
    final time = await sCommPickDateAndTime(context, past: true);
    if (time == null || !context.mounted) return;
    final style = await showAdaptiveBottomSheet<TimestampStyle>(
      context: context,
      builder: (context) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('Insert a time'),
              subtitle: Text('Everyone sees it in their own time zone.'),
            ),
            for (final style in TimestampStyle.values)
              ListTile(
                title: Text(style.format(context, time)),
                subtitle: style == TimestampStyle.relative
                    ? const Text('Keeps itself up to date')
                    : null,
                onTap: () => Navigator.of(context).pop(style),
              ),
          ],
        ),
      ),
    );
    if (style == null || !context.mounted) return;
    final written = write(time, style);
    final selection = text.selection.isValid
        ? text.selection
        : TextSelection.collapsed(offset: text.text.length);
    text.value = TextEditingValue(
      text: text.text.replaceRange(selection.start, selection.end, written),
      selection: TextSelection.collapsed(
        offset: selection.start + written.length,
      ),
    );
    focus.requestFocus();
  }
}

/// A time in a message. Its tooltip is the whole date.
class SCommTimestamp extends StatefulWidget {
  final DateTime time;
  final TimestampStyle style;
  final double fontSize;
  final Color color;

  const SCommTimestamp(
    this.time, {
    super.key,
    required this.style,
    required this.fontSize,
    required this.color,
  });

  @override
  State<SCommTimestamp> createState() => _SCommTimestampState();
}

class _SCommTimestampState extends State<SCommTimestamp> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  @override
  void didUpdateWidget(SCommTimestamp old) {
    super.didUpdateWidget(old);
    _wait();
  }

  /// Until what it says changes: seconds count while it's that close.
  void _wait() {
    _timer?.cancel();
    if (widget.style != TimestampStyle.relative) return;
    final away = widget.time.difference(DateTime.now()).abs();
    _timer = Timer(
      away < const Duration(seconds: 90)
          ? const Duration(seconds: 1)
          : const Duration(seconds: 30),
      () {
        if (!mounted) return;
        setState(() {});
        _wait();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: TimestampStyle.weekdayDateTime.format(context, widget.time),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: widget.color.withAlpha(32),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        widget.style.format(context, widget.time),
        style: TextStyle(fontSize: widget.fontSize, color: widget.color),
      ),
    ),
  );
}
