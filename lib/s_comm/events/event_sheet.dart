// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Writes an event, or changes one.
class EventSheet extends StatefulWidget {
  final ChatEvent? event;

  const EventSheet({super.key, this.event});

  /// Asks for an event and sends it to [room].
  static Future<void> create(
    BuildContext context,
    Room room, {
    EventId? threadRootEventId,
  }) async {
    if (!await showTrustUserInRoomDialog(context, room)) return;
    if (!context.mounted ||
        !await goSecureReady(context, room, thread: threadRootEventId)) {
      return;
    }
    if (!context.mounted) return;
    final event = await _ask(context, null);
    if (event == null || !context.mounted) return;
    await sendOrExplain(
      context,
      () => event.send(room, thread: threadRootEventId),
    );
  }

  /// Changes [event], sent in [message], for everyone.
  static Future<void> edit(
    BuildContext context,
    Event message,
    ChatEvent event,
  ) async {
    final changed = await _ask(context, event);
    if (changed != null) await changed.send(message.room, edited: message);
  }

  static Future<ChatEvent?> _ask(BuildContext context, ChatEvent? event) =>
      showAdaptiveBottomSheet<ChatEvent>(
        context: context,
        builder: (context) => EventSheet(event: event),
      );

  @override
  State<EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends State<EventSheet> {
  late final _title = TextEditingController(text: widget.event?.title);
  late final _place = TextEditingController(text: widget.event?.place);
  late final _notes = TextEditingController(text: widget.event?.notes);
  late DateTime? _start = widget.event?.start;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final start = await sCommPickDateAndTime(context, initial: _start);
    if (start != null && mounted) setState(() => _start = start);
  }

  static String? _textOf(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  @override
  Widget build(BuildContext context) {
    final start = _start;
    final passed = start != null && start.isBefore(DateTime.now());
    return Scaffold(
      appBar: AppBar(
        leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
        title: Text(widget.event == null ? 'New event' : 'Change event'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _title,
              autofocus: widget.event == null,
              maxLength: ChatEvent.maxTitle,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'What',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_outlined),
              title: Text(
                start == null
                    ? 'Pick a date and time'
                    : sCommCapitalized(sCommWhen(context, start)),
              ),
              subtitle: passed ? const Text('That time has passed') : null,
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: _pickStart,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _place,
              maxLength: ChatEvent.maxPlace,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Where (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              maxLength: ChatEvent.maxNotes,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 24),
            ListenableBuilder(
              listenable: _title,
              builder: (context, _) => FilledButton(
                onPressed: _textOf(_title) == null || start == null || passed
                    ? null
                    : () => Navigator.of(context).pop(
                        ChatEvent(
                          title: _textOf(_title)!,
                          start: start,
                          place: _textOf(_place),
                          notes: _textOf(_notes),
                        ),
                      ),
                child: Text(widget.event == null ? 'Send' : 'Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
