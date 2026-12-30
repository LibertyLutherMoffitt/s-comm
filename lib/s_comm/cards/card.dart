// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/scheduled_send.dart';
import 'package:matrix/matrix.dart';

/// A part of an [SCommCard], from the top down.
sealed class CardPart {
  const CardPart();
}

/// Text with Markdown. A [quiet] one is small print.
class CardText extends CardPart {
  final String text;
  final bool quiet;

  const CardText(this.text, {this.quiet = false});
}

/// A picture on a homeserver. Others aren't loaded, as their site would see
/// who reads the message.
class CardImage extends CardPart {
  final Uri mxc;
  final String alt;

  const CardImage(this.mxc, this.alt);
}

class CardField extends CardPart {
  final String name;
  final String value;

  const CardField(this.name, this.value);
}

class CardProgress extends CardPart {
  final String label;

  /// From 0 to 1.
  final double done;

  const CardProgress(this.label, this.done);

  String get percent => '${(done * 100).round()}%';
}

/// A moment, shown in the reader's own time zone.
class CardTime extends CardPart {
  final String label;
  final DateTime at;

  const CardTime(this.label, this.at);
}

class CardDivider extends CardPart {
  const CardDivider();
}

/// Opens [link], or sends [message] to the chat as you, after asking.
class CardButton extends CardPart {
  final String label;
  final Uri? link;
  final String? message;

  const CardButton.link(this.label, Uri this.link) : message = null;
  const CardButton.message(this.label, String this.message) : link = null;
}

/// A message that starts with `<card>` and describes a card. CARDS.md has the
/// tags. It's read leniently: what isn't a known tag is text.
class SCommCard {
  final String? title;
  final String? subtitle;
  final String? icon;

  /// 0xAARRGGBB
  final int? color;
  final List<CardPart> parts;

  /// What the message says after the card.
  final String rest;

  const SCommCard({
    this.title,
    this.subtitle,
    this.icon,
    this.color,
    this.parts = const [],
    this.rest = '',
  });

  static const _maxLength = 16000;
  static const _maxParts = 40;

  static final _start = RegExp(r'^\s*<card(?=[\s>])', caseSensitive: false);
  static final _tag = RegExp(
    '<(card|title|subtitle|text|footer|image|field|progress|time|divider|'
    r'button)((?:\s+[a-z]+\s*=\s*(?:"[^"]*"|'
    r"'[^']*'))*)\s*(/?)>",
    caseSensitive: false,
  );
  static final _attribute = RegExp(
    r'''([a-z]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
    caseSensitive: false,
  );
  static final _color = RegExp(r'^#[0-9a-f]{6}$', caseSensitive: false);

  /// The card in [text], or null when there's none.
  static SCommCard? parse(String text) {
    if (!_start.hasMatch(text) || text.length > _maxLength) return null;
    final opening = _tag.firstMatch(text);
    if (opening == null || opening[1]!.toLowerCase() != 'card') return null;
    if (text.substring(0, opening.start).trim().isNotEmpty) return null;
    final lower = text.toLowerCase();
    final closing = lower.indexOf('</card>', opening.end);
    final end = closing < 0 ? text.length : closing;

    final attributes = _attributes(opening[2]!);
    String? title;
    String? subtitle;
    final parts = <CardPart>[];
    void addText(String raw) {
      final text = _plain(raw);
      if (text.isNotEmpty) parts.add(CardText(text));
    }

    var at = opening.end;
    while (at < end && parts.length < _maxParts) {
      final tag = _tag.allMatches(text, at).firstOrNull;
      if (tag == null || tag.start >= end) break;
      addText(text.substring(at, tag.start));
      final name = tag[1]!.toLowerCase();
      var content = '';
      at = tag.end;
      // Dividers and pictures have nothing in them, closed or not.
      final closed =
          tag[3] == '/' || const {'divider', 'image', 'card'}.contains(name);
      final close = lower.indexOf('</$name>', tag.end);
      if (!closed) {
        final contentEnd = close < 0 || close > end ? end : close;
        content = _plain(text.substring(tag.end, contentEnd));
        at = contentEnd;
      }
      if (lower.startsWith('</$name>', at)) at += name.length + 3;
      switch (name) {
        case 'title':
          title ??= _line(content);
        case 'subtitle':
          subtitle ??= _line(content);
        default:
          final part = _part(name, _attributes(tag[2]!), content);
          if (part != null) parts.add(part);
      }
    }
    if (at < end && parts.length < _maxParts) addText(text.substring(at, end));
    if (title == null && subtitle == null && parts.isEmpty) return null;
    final color = attributes['color'];
    final icon = attributes['icon']?.trim();
    return SCommCard(
      title: title,
      subtitle: subtitle,
      // An emoji. More than that would push the title away.
      icon: icon == null || icon.isEmpty || icon.runes.length > 8 ? null : icon,
      color: color != null && _color.hasMatch(color)
          ? 0xFF000000 | int.parse(color.substring(1), radix: 16)
          : null,
      parts: parts,
      rest: closing < 0 ? '' : text.substring(closing + 7).trim(),
    );
  }

  static CardPart? _part(
    String name,
    Map<String, String> attributes,
    String content,
  ) {
    switch (name) {
      case 'text' || 'footer':
        return content.isEmpty
            ? null
            : CardText(content, quiet: name == 'footer');
      case 'image':
        final uri = Uri.tryParse(attributes['src'] ?? '');
        return uri == null || !uri.isScheme('mxc') || uri.host.isEmpty
            ? null
            : CardImage(uri, attributes['alt'] ?? '');
      case 'field':
        final field = _line(attributes['name'] ?? '');
        return field == null && content.isEmpty
            ? null
            : CardField(field ?? '', content);
      case 'progress':
        final value = double.tryParse(attributes['value'] ?? '');
        final max = double.tryParse(attributes['max'] ?? '100');
        if (value == null || max == null || !value.isFinite || !(max > 0)) {
          return null;
        }
        return CardProgress(content, (value / max).clamp(0, 1).toDouble());
      case 'time':
        final time = DateTime.tryParse(attributes['at'] ?? '');
        return time == null ? null : CardTime(content, time.toLocal());
      case 'divider':
        return const CardDivider();
      case 'button':
        final label = _line(content);
        if (label == null) return null;
        final link = Uri.tryParse(attributes['href'] ?? '');
        if (link != null &&
            const {'https', 'http'}.contains(link.scheme) &&
            link.host.isNotEmpty) {
          return CardButton.link(label, link);
        }
        final message = attributes['send']?.trim() ?? '';
        // Commands and going secure would do something else than it says.
        return message.isEmpty ||
                message.startsWith('/') ||
                SCommScheduledSend.whyNot(message) != null
            ? null
            : CardButton.message(label, message);
    }
    return null;
  }

  static Map<String, String> _attributes(String text) => {
    for (final match in _attribute.allMatches(text))
      match[1]!.toLowerCase(): _unescape(match[2] ?? match[3]!),
  };

  static String? _line(String text) {
    final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return line.isEmpty ? null : line;
  }

  /// Without the indentation of the tags around it.
  static String _plain(String text) => _unescape(
    text.split('\n').map((line) => line.trimRight()).join('\n').trim(),
  );

  static String _unescape(String text) => text
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');

  /// The card in [event], while cards are on.
  static SCommCard? of(Event event) {
    if (!SCommSettings.cards.value ||
        event.redacted ||
        event.type != EventTypes.Message ||
        !const {
          MessageTypes.Text,
          MessageTypes.Notice,
        }.contains(event.messageType)) {
      return null;
    }
    // Quick for the messages that have none, which is nearly all.
    if (!event.body.contains(_anywhere)) return null;
    return parse(event.calcUnlocalizedBody(hideReply: true, hideEdit: true));
  }

  static final _anywhere = RegExp('<card', caseSensitive: false);

  /// One line that says what it is, for the chat list and notifications.
  String get summary => [
    ?icon,
    title ??
        subtitle ??
        parts
            .whereType<CardText>()
            .map((part) => part.text.replaceAll('\n', ' '))
            .firstOrNull ??
        'Card',
  ].join(' ');

  /// The same for apps that don't know cards, in the message next to it.
  String get html {
    final escape = const HtmlEscape(HtmlEscapeMode.element).convert;
    final attribute = const HtmlEscape(HtmlEscapeMode.attribute).convert;
    final title = this.title;
    final subtitle = this.subtitle;
    final head = [
      if (title != null || icon != null)
        '<strong>${escape([?icon, ?title].join(' '))}</strong>',
      if (subtitle != null) '<em>${escape(subtitle)}</em>',
    ];
    return [
      if (head.isNotEmpty) '<p>${head.join('<br>')}</p>',
      for (final part in parts)
        switch (part) {
          CardText(:final text) => '<p>${sCommMarkdown(text)}</p>',
          CardImage(:final mxc, :final alt) =>
            '<p><img src="${attribute('$mxc')}" alt="${attribute(alt)}"></p>',
          CardField(:final name, :final value) =>
            '<p><strong>${escape(name)}:</strong> ${escape(value)}</p>',
          CardProgress(:final label, :final percent) =>
            '<p>${escape('$label $percent'.trim())}</p>',
          CardTime(:final label, :final at) =>
            '<p>${escape('$label ${_utc(at)}'.trim())}</p>',
          CardDivider() => '<hr>',
          CardButton(:final label, :final link?) =>
            '<p><a href="${attribute('$link')}">${escape(label)}</a></p>',
          CardButton(:final label, :final message) =>
            '<p>${escape(label)}: <code>${escape(message ?? '')}</code></p>',
        },
      if (rest.isNotEmpty) '<p>${sCommMarkdown(rest)}</p>',
    ].join();
  }

  static String _utc(DateTime time) =>
      '${time.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')}'
      ' UTC';
}

/// How [event] reads in one line if it's a card, or else null.
String? sCommCardPreview(Event event) => SCommCard.of(event)?.summary;
