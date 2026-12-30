// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/cards/card.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Draws an [SCommCard].
class SCommCardView extends StatelessWidget {
  final SCommCard card;
  final Room room;

  /// The thread the message is in, for what its buttons send.
  final String? thread;

  /// Only shows how it will look, so its buttons do nothing.
  final bool preview;

  const SCommCardView(
    this.card, {
    super.key,
    required this.room,
    this.thread,
    this.preview = false,
  });

  /// The card for [event], if it describes one and cards are on.
  static Widget? cardFor(Event event) {
    final card = SCommCard.of(event);
    return card == null
        ? null
        : SCommCardView(
            card,
            room: event.room,
            thread: event.relationshipType == RelationshipTypes.thread
                ? event.relationshipEventId
                : null,
          );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = card.color;
    final accent = color == null ? colors.primary : Color(color);
    final icon = card.icon;
    final title = card.title;
    final subtitle = card.subtitle;

    // Buttons after each other share a row.
    final rows = <Widget>[];
    var buttons = <Widget>[];
    void endButtons() {
      if (buttons.isEmpty) return;
      rows.add(Wrap(spacing: 8, runSpacing: 8, children: buttons));
      buttons = [];
    }

    for (final part in card.parts) {
      final widget = _CardPartView(
        part,
        accent: accent,
        room: room,
        thread: thread,
        preview: preview,
      );
      if (part is CardButton) {
        buttons.add(widget);
      } else {
        endButtons();
        rows.add(widget);
      }
    }
    endButtons();

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
            clipBehavior: Clip.antiAlias,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 360),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: accent, width: 4)),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  if (icon != null || title != null || subtitle != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: [
                        if (icon != null)
                          Text(icon, style: const TextStyle(fontSize: 26)),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (title != null)
                                Text(
                                  title,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: colors.onSurface,
                                  ),
                                ),
                              if (subtitle != null)
                                Text(
                                  subtitle,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ...rows,
                ],
              ),
            ),
          ),
          if (card.rest.isNotEmpty)
            _CardMarkdown(card.rest, room: room, preview: preview),
        ],
      ),
    );
  }
}

/// Text with Markdown, as in a message.
class _CardMarkdown extends StatelessWidget {
  final String text;
  final Room room;
  final bool quiet;
  final bool preview;

  const _CardMarkdown(
    this.text, {
    required this.room,
    this.quiet = false,
    required this.preview,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final size = AppConfig.messageFontSize * (quiet ? 0.8 : 1);
    return HtmlMessage(
      html: sCommMarkdown(text, getMention: room.getMention),
      room: room,
      textColor: quiet ? colors.onSurfaceVariant : colors.onSurface,
      fontSize: size,
      linkStyle: TextStyle(
        fontFamily: SCommLook.exactFont,
        color: colors.primary,
        fontSize: size,
        decoration: TextDecoration.underline,
      ),
      onOpen: (url) {
        if (!preview) UrlLauncher(context, url.url).launchUrl();
      },
    );
  }
}

class _CardPartView extends StatelessWidget {
  final CardPart part;
  final Color accent;
  final Room room;
  final String? thread;
  final bool preview;

  const _CardPartView(
    this.part, {
    required this.accent,
    required this.room,
    required this.thread,
    required this.preview,
  });

  Future<void> _press(BuildContext context, CardButton button) async {
    final message = button.message;
    if (message == null) {
      // With a name, it shows the address and asks before it opens it.
      return UrlLauncher(context, '${button.link}', button.label).launchUrl();
    }
    final answer = await showOkCancelAlertDialog(
      context: context,
      title: 'Send this as you?',
      message: message,
      okLabel: 'Send',
      cancelLabel: 'Cancel',
    );
    if (answer != OkCancelResult.ok || !context.mounted) return;
    if (!await confirmOutsideBubble(context, room, thread: thread)) return;
    if (!context.mounted) return;
    await sendOrExplain(
      context,
      () => GoSecure.of(room.client).sendText(
        room,
        message,
        parseCommands: false,
        threadRootEventId: thread == null ? null : EventId(thread!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final part = this.part;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final normal = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurface,
    );
    return switch (part) {
      CardText(:final text, :final quiet) => _CardMarkdown(
        text,
        room: room,
        quiet: quiet,
        preview: preview,
      ),
      CardImage(:final mxc, :final alt) => Semantics(
        label: alt,
        image: true,
        child: MxcImage(
          uri: mxc,
          client: room.client,
          width: 320,
          height: 180,
          fit: BoxFit.contain,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      CardField(:final name, :final value) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          if (name.isNotEmpty) Expanded(child: Text(name, style: small)),
          Expanded(flex: 2, child: Text(value, style: normal)),
        ],
      ),
      CardProgress(:final label, :final done, :final percent) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: small)),
              Text(percent, style: small),
            ],
          ),
          LinearProgressIndicator(
            value: done,
            color: accent,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
        ],
      ),
      CardTime(:final label, :final at) => Row(
        spacing: 8,
        children: [
          Icon(Icons.schedule_outlined, size: 18, color: accent),
          Expanded(
            child: Text(
              [
                if (label.isNotEmpty) label,
                sCommCapitalized(sCommWhen(context, at)),
              ].join(' · '),
              style: normal,
            ),
          ),
        ],
      ),
      CardDivider() => Divider(height: 1, color: colors.outlineVariant),
      CardButton(:final label, :final link) => OutlinedButton.icon(
        onPressed: preview ? null : () => _press(context, part),
        icon: Icon(
          link == null ? Icons.send_outlined : Icons.open_in_new_outlined,
          size: 18,
        ),
        label: Text(label, overflow: TextOverflow.ellipsis),
      ),
    };
  }
}

/// Turns cards on, in Settings > s-comm.
class SCommCardsSettings extends StatelessWidget {
  const SCommCardsSettings({super.key});

  @override
  Widget build(BuildContext context) => const SCommSwitchListTile(
    setting: SCommSettings.cards,
    title: 'Cards',
    subtitle:
        'Draws a message that starts with <card> as a card with pictures, '
        'fields and buttons, for bots and anyone who types one. CARDS.md in '
        "s-comm's repository has the tags.",
  );
}
