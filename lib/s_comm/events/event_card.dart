// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/events/event_sheet.dart';
import 'package:fluffychat/s_comm/events/known_events.dart';
import 'package:fluffychat/s_comm/events/reminder_ui.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// An event in a chat: what, when and where, and who comes.
class ChatEventCard extends StatefulWidget {
  /// The message as it was first sent, which the answers belong to.
  final Event message;

  /// The message with its last changes.
  final Event shown;
  final ChatEvent event;
  final Timeline timeline;

  const ChatEventCard({
    super.key,
    required this.message,
    required this.shown,
    required this.event,
    required this.timeline,
  });

  /// The card for [event], if there's an event in it and they are on.
  static Widget? cardFor(Event event, Timeline timeline) {
    if (!sCommEventsOn) return null;
    final about = ChatEvent.of(event);
    if (about == null) return null;
    return ChatEventCard(
      message: _original(event, timeline),
      shown: event,
      event: about,
      timeline: timeline,
    );
  }

  /// A changed message is drawn with the ID of the change.
  static Event _original(Event event, Timeline timeline) {
    for (final message in timeline.events) {
      if (message.eventId == event.eventId) return message;
      if (message
          .aggregatedEvents(timeline, RelationshipTypes.edit)
          .any((edit) => edit.eventId == event.eventId)) {
        return message;
      }
    }
    return event;
  }

  @override
  State<ChatEventCard> createState() => _ChatEventCardState();
}

class _ChatEventCardState extends State<ChatEventCard> {
  @override
  void initState() {
    super.initState();
    _remember();
  }

  @override
  void didUpdateWidget(ChatEventCard old) {
    super.didUpdateWidget(old);
    if (old.shown.eventId != widget.shown.eventId) _remember();
  }

  /// An event from before s-comm was here is only known once it's seen.
  void _remember() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => KnownEvents.remember(
      widget.shown,
      widget.event,
      eventId: widget.message.eventId,
    ),
  );

  Future<void> _answer(EventAnswer answer) => showFutureLoadingDialog(
    context: context,
    future: () => answer.give(widget.message, widget.timeline),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final event = widget.event;
    final room = widget.message.room;
    final answers = EventAnswer.to(widget.message, widget.timeline);
    final mine = answers[room.client.userID]?.$1;
    final passed = event.start.isBefore(DateTime.now());
    final sent = widget.message.status.isSent;
    final canAnswer = sent && room.canSendDefaultMessages;
    final place = event.place;
    final notes = event.notes;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                event.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
              _Line(
                Icons.schedule_outlined,
                sCommCapitalized(sCommWhen(context, event.start)),
              ),
              if (place != null) _Line(Icons.place_outlined, place),
              if (notes != null)
                Text(
                  notes,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final answer in EventAnswer.values)
                    ChoiceChip(
                      label: Text(answer.label),
                      selected: mine == answer,
                      onSelected: canAnswer ? (_) => _answer(answer) : null,
                    ),
                ],
              ),
              for (final answer in EventAnswer.values)
                if ([
                      for (final (given, reaction) in answers.values)
                        if (given == answer)
                          reaction.senderFromMemoryOrFallback.sCommName,
                    ]
                    case final names when names.isNotEmpty)
                  Text(
                    '${answer.label} (${names.length}): ${names.join(', ')}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
              if (passed)
                Text('This has started', style: small)
              else if (sent)
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.notification_add_outlined),
                      label: const Text('Remind me'),
                      onPressed: () =>
                          sCommRemindOfEvent(context, widget.message, event),
                    ),
                    if (widget.message.senderId == room.client.userID)
                      TextButton.icon(
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Change'),
                        onPressed: () =>
                            EventSheet.edit(context, widget.message, event),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Line(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
