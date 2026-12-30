// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/cards/card.dart';
import 'package:fluffychat/s_comm/cards/card_view.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/formatting/maths.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/live_messages/live_message_view.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/message_effects.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// How the message in the message field will look, above it. Only there while
/// the message has formatting that changes how it looks. Nothing leaves the
/// device for it.
class SCommComposerPreview extends StatefulWidget {
  final Room room;
  final TextEditingController text;

  /// What a live message will know when it's sent.
  final String? thread;
  final Event? replyTo;
  final Event? editing;
  final Timeline? timeline;

  const SCommComposerPreview({
    super.key,
    required this.room,
    required this.text,
    this.thread,
    this.replyTo,
    this.editing,
    this.timeline,
  });

  /// What [text] will look like, or null if that's how it already looks.
  static String? htmlOf(Room room, String text) {
    // Nobody writes that much, and it would make typing slow.
    if (text.trim().isEmpty || text.length > 8000) return null;
    if (SCommSettings.cards.value) {
      if (SCommCard.parse(text) case final card?) return card.html;
    }
    if (text.startsWith('/')) {
      final sent =
          SCommEffect.parse(text, room)?.text ??
          RegExp(r'^/me\s+(.+)', dotAll: true).firstMatch(text)?[1];
      if (sent == null) return null;
      text = sent;
    }
    final html = sCommMarkdown(
      text,
      getMention: room.getMention,
      convertLinebreaks: room.client.convertLinebreaksInFormatting,
      enableLatex: room.client.enableLatexMarkdown,
    );
    return _formatting.hasMatch(html) ? html : null;
  }

  static final _formatting = RegExp(
    '<(?:strong|em|del|code|pre|h[1-6]|ul|ol|blockquote|table|hr|'
    'span|div|sup|sub|u|time)[ >/]',
  );

  @override
  State<SCommComposerPreview> createState() => _SCommComposerPreviewState();
}

class _SCommComposerPreviewState extends State<SCommComposerPreview> {
  Timer? _timer;
  String? _html;
  SCommCard? _card;
  String? _mistake;

  /// [_html] is what a live message's code came to.
  bool _live = false;

  @override
  void initState() {
    super.initState();
    widget.text.addListener(_onChanged);
    _render();
  }

  @override
  void didUpdateWidget(SCommComposerPreview old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      old.text.removeListener(_onChanged);
      widget.text.addListener(_onChanged);
    }
    if (old.text != widget.text ||
        old.room.id != widget.room.id ||
        old.thread != widget.thread ||
        old.replyTo?.eventId != widget.replyTo?.eventId ||
        old.editing?.eventId != widget.editing?.eventId) {
      _render();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.text.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    _timer?.cancel();
    // It was sent.
    if (widget.text.text.isEmpty) {
      if (_html != null) setState(() => _html = null);
      return;
    }
    _timer = Timer(const Duration(milliseconds: 150), () {
      final before = (_html, _mistake);
      _render();
      if (before != (_html, _mistake)) setState(() {});
    });
  }

  /// A live message's text, or why it won't be one. False if it isn't meant
  /// to be one.
  bool _renderLive() {
    _card = null;
    final text = widget.text.text.trim();
    _live = false;
    if (!SCommSettings.composerPreview.value ||
        !text.startsWith(LiveMessages.start)) {
      return false;
    }
    final code = LiveMessages.codeIn(text);
    _html = '';
    if (!SCommSettings.sendLiveMessages.value) {
      // Nothing to say about it until it's a whole one.
      if (code == null) return false;
      _mistake =
          'Sent as ordinary text. Turn on "Send live messages" in '
          'Settings > s-comm > Messages to run it.';
      return true;
    }
    if (code == null) {
      _mistake = 'Not live yet: it has to end with ${LiveMessages.end}';
      return true;
    }
    final timeline = widget.timeline;
    final editing = widget.editing;
    if (goSecureKeepsDraft(
      widget.room,
      thread: widget.thread,
      editEvent: editing,
      timeline: timeline,
    )) {
      _mistake = 'Go Secure messages are sent as ordinary text.';
      return true;
    }
    final result = LiveMessages.run(
      code,
      editing != null && timeline != null
          ? LiveMessages.contextOf(
              editing,
              timeline,
              replyTo: LiveMessages.replyToOf(editing, timeline),
            )
          : LiveMessages.draftContext(
              widget.room,
              replyTo: widget.replyTo,
              timeline: timeline,
            ),
      room: LiveMessages.roomContext(widget.room),
    );
    final shown = result.text;
    if (shown != null) {
      _live = true;
      _html = LiveText.htmlOf(
        shown,
        latex: widget.room.client.enableLatexMarkdown,
      );
    }
    _mistake = result.error == null ? null : 'Not live: ${result.error}';
    return true;
  }

  void _render() {
    if (_renderLive()) return;
    final html =
        SCommSettings.composerPreview.value && AppSettings.renderHtml.value
        ? SCommComposerPreview.htmlOf(widget.room, widget.text.text)
        : null;
    _html = html;
    _card = html != null && SCommSettings.cards.value
        ? SCommCard.parse(widget.text.text)
        : null;
    _mistake = html == null
        ? null
        : SCommMaths.sourcesIn(html)
              .where((tex) => !SCommMaths.isValid(tex))
              .map((tex) => 'Not valid LaTeX: $tex')
              .firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final html = _html;
    final mistake = _mistake;
    final card = _card;
    return AnimatedSize(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.hardEdge,
      child: html == null
          ? const SizedBox(width: double.infinity)
          : Material(
              color: theme.colorScheme.surfaceContainer,
              child: Container(
                width: double.infinity,
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.heightOf(context) / 5,
                ),
                child: SingleChildScrollView(
                  // At the end, where you're writing.
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (html.isNotEmpty)
                        Semantics(
                          label: 'Preview',
                          child: card != null
                              ? SCommCardView(
                                  card,
                                  room: widget.room,
                                  preview: true,
                                )
                              : HtmlMessage(
                                  html: html,
                                  room: widget.room,
                                  textColor: theme.colorScheme.onSurface,
                                  fontSize: AppConfig.messageFontSize,
                                  linkStyle: TextStyle(
                                    fontFamily: SCommLook.exactFont,
                                    color: theme.colorScheme.primary,
                                    fontSize: AppConfig.messageFontSize,
                                    decoration: TextDecoration.underline,
                                  ),
                                  // Not sent yet, so there's nothing to open.
                                  onOpen: (_) {},
                                  sCommLinks: !_live,
                                ),
                        ),
                      if (mistake != null)
                        Text(
                          mistake,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: SCommLook.exactFont,
                            color: theme.colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
