// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/events/known_events.dart';
import 'package:fluffychat/s_comm/events/reminder_ui.dart';
import 'package:fluffychat/s_comm/events/reminders.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/rail_item.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The events to come in all chats, and your reminders.
class EventsPage extends StatelessWidget {
  static const route = '/rooms/events';

  const EventsPage({super.key});

  static void _open(
    BuildContext context,
    String clientName,
    String roomId,
    String eventId,
  ) => context.go(
    Uri(
      path: '/rooms/$roomId',
      queryParameters: {'client': clientName, 'event': eventId},
    ).toString(),
  );

  @override
  Widget build(BuildContext context) {
    final clients = Matrix.of(context).widget.clients;
    Room? roomOf(String? clientName, String roomId) => clients
        .where((client) => client.clientName == clientName)
        .firstOrNull
        ?.getRoomById(RoomId(roomId));
    String nameOf(Room? room) =>
        room?.sCommDisplayname(MatrixLocals(L10n.of(context))) ??
        "A chat you're no longer in";
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: FluffyThemes.isColumnMode(context)
              ? CloseButton(onPressed: () => context.go('/rooms'))
              : BackButton(onPressed: () => context.go('/rooms')),
        ),
        title: const Text('Events and reminders'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => sCommNewReminder(context),
        icon: const Icon(Icons.notification_add_outlined),
        label: const Text('New reminder'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([
            KnownEvents.changes,
            SCommReminders.changes,
          ]),
          builder: (context, _) {
            final events = [
              for (final known in KnownEvents.upcoming)
                if (roomOf(known.clientName, known.roomId) case final room?)
                  (known, room),
            ];
            final reminders = SCommReminders.all;
            return ListView(
              // Room for the button.
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                const _Heading('Coming up'),
                if (events.isEmpty)
                  const _Nothing(
                    'Nothing yet. To plan something, open a chat and pick '
                    '"Create an event" under S-Comm Extras in the + menu.',
                  ),
                for (final (known, room) in events)
                  ListTile(
                    leading: const Icon(Icons.event_outlined),
                    title: Text(known.event.title),
                    subtitle: Text(
                      [
                        sCommCapitalized(sCommWhen(context, known.event.start)),
                        ?known.event.place,
                        nameOf(room),
                      ].join(' · '),
                    ),
                    onTap: () => _open(
                      context,
                      known.clientName,
                      known.roomId,
                      known.eventId,
                    ),
                  ),
                const _Heading('Reminders on this device'),
                if (reminders.isEmpty)
                  const _Nothing(
                    'None set. Write one with the button here, or pick '
                    '"Remind me" on an event or in the menu of any message.',
                  ),
                for (final reminder in reminders)
                  ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: Text(
                      reminder.before == null ? reminder.text : reminder.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        sCommCapitalized(sCommWhen(context, reminder.at)),
                        if (reminder.roomId case final roomId?)
                          nameOf(roomOf(reminder.clientName, roomId)),
                      ].join(' · '),
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove this reminder',
                      icon: const Icon(Icons.close),
                      onPressed: () => SCommReminders.remove(reminder),
                    ),
                    onTap: switch (reminder) {
                      SCommReminder(
                        :final clientName?,
                        :final roomId?,
                        :final eventId?,
                      ) =>
                        () => _open(context, clientName, roomId, eventId),
                      _ => null,
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  final String text;

  const _Nothing(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Text(text),
  );
}

/// Events in the rail with the spaces, or nothing while they're off.
class SCommEventsRailItem extends StatelessWidget {
  const SCommEventsRailItem({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommSettings.changes,
    builder: (context, _, _) => sCommEventsOn
        ? const SCommRailItem(
            path: EventsPage.route,
            title: 'Events',
            icon: Icons.event_outlined,
          )
        : const SizedBox.shrink(),
  );
}

/// Turns events and reminders on, in Settings > s-comm.
class SCommEventsSettings extends StatelessWidget {
  const SCommEventsSettings({super.key});

  @override
  Widget build(BuildContext context) => const SCommSwitchListTile(
    setting: SCommSettings.events,
    title: 'Events and reminders',
    subtitle:
        'Plan something in a chat from S-Comm Extras in the + menu, and see '
        'who comes. '
        '"Remind me" is on events and in the menu of every message, and you '
        'can write reminders of your own on their page beside your spaces.',
  );
}
