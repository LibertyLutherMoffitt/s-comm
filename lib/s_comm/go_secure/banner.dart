// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/go_secure/rotors.dart';
import 'package:fluffychat/s_comm/go_secure/style.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Above the composer: who can read what is typed in a secure thread, with
/// rotors that step with every key, as on the real machine. Elsewhere, the way
/// into a secure thread that hasn't been open yet.
class GoSecureBanner extends StatefulWidget {
  final Room room;
  final TextEditingController composer;

  /// The open thread.
  final String? thread;
  final ValueChanged<EventId> onOpen;

  /// After "Go insecure" has ended [thread].
  final VoidCallback onEnded;

  const GoSecureBanner({
    super.key,
    required this.room,
    required this.composer,
    required this.thread,
    required this.onOpen,
    required this.onEnded,
  });

  @override
  State<GoSecureBanner> createState() => _GoSecureBannerState();
}

class _GoSecureBannerState extends State<GoSecureBanner> {
  Room get room => widget.room;
  GoSecure get _goSecure => GoSecure.of(room.client);

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(GoSecureBanner old) {
    super.didUpdateWidget(old);
    if (old.thread != widget.thread) _look();
  }

  /// The message that started the thread may not be on screen, and it says
  /// whether this is a secure one.
  Future<void> _look() async {
    final thread = widget.thread;
    if (thread == null) return;
    try {
      final root = await room.getEventById(EventId(thread));
      if (root != null) _goSecure.learn(root);
    } catch (e, s) {
      Logs().w('[Go Secure] Unable to load the start of a thread', e, s);
    }
    if (mounted) setState(() {});
  }

  String _names(Iterable<String> userIds) => userIds
      .where((id) => id != room.client.userID)
      .map((id) => room.unsafeGetUserFromMemoryOrFallback(UserId(id)).sCommName)
      .join(', ');

  Future<void> _end() async {
    final thread = widget.thread;
    if (thread == null) return;
    await confirmGoInsecure(context, room, EventId(thread));
    if (mounted &&
        widget.thread == thread &&
        _goSecure.noKeyFor(room.id, thread)) {
      widget.onEnded();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _goSecure.changes,
    builder: (context, _) {
      final thread = widget.thread;
      final session = _goSecure.activeIn(room.id, thread);
      final unopened = _goSecure.unopenedIn(room.id);
      final root = unopened?.thread;
      if (session != null && !session.opened) {
        _goSecure.markOpened(room.id, session.thread!).ignore();
      }
      final waiting = session?.members.where(
        (id) => id != room.client.userID && !session.joined.contains(id),
      );
      return AnimatedSize(
        duration: FluffyThemes.animationDuration,
        curve: FluffyThemes.animationCurve,
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (unopened != null && root != null && root != thread)
              _Strip(
                leading: const Icon(Icons.lock_outlined),
                title: unopened.startedBy == room.client.userID
                    ? 'You started a secure thread'
                    : '${_names([unopened.startedBy])} started a secure thread',
                subtitle: 'With ${_names(unopened.members)}',
                action: 'Open',
                onAction: () => widget.onOpen(EventId(root)),
              ),
            if (session != null && waiting != null)
              _Strip(
                leading: _SteppingRotors(
                  start: session.keyGroup,
                  composer: widget.composer,
                ),
                title: 'Secure with ${_names(session.members)}',
                subtitle: waiting.isEmpty
                    ? 'Only text is scrambled, not files or reactions'
                    : 'No key confirmed yet: ${_names(waiting)}',
                action: 'Go insecure',
                onAction: _end,
              )
            else if (_goSecure.keyLostIn(room.id, thread))
              _Strip(
                leading: const Icon(Icons.key_off_outlined),
                title: 'This device has lost the key',
                subtitle: 'Nothing can be sent until you go insecure',
                action: 'Go insecure',
                onAction: _end,
              )
            else if (_goSecure.noKeyFor(room.id, thread))
              const _Strip(
                leading: Icon(Icons.lock_open_outlined),
                title: 'Not secure for you',
                subtitle:
                    'No key on this device. Everyone in this chat can read '
                    'what you write here.',
              ),
          ],
        ),
      );
    },
  );
}

class _Strip extends StatelessWidget {
  final Widget leading;
  final String title, subtitle;
  final String? action;
  final VoidCallback? onAction;

  const _Strip({
    required this.leading,
    required this.title,
    required this.subtitle,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final action = this.action;
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: IconTheme.merge(
          data: IconThemeData(color: theme.colorScheme.onSecondaryContainer),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: theme.colorScheme.onSecondaryContainer),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (action != null)
                  TextButton(onPressed: onAction, child: Text(action)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SteppingRotors extends StatefulWidget {
  final String start;
  final TextEditingController composer;

  const _SteppingRotors({required this.start, required this.composer});

  @override
  State<_SteppingRotors> createState() => _SteppingRotorsState();
}

class _SteppingRotorsState extends State<_SteppingRotors> {
  late List<double> _positions = GoSecureRotors.positionsOf(widget.start);
  late String _lastText = widget.composer.text;

  @override
  void initState() {
    super.initState();
    widget.composer.addListener(_onTyped);
  }

  @override
  void didUpdateWidget(_SteppingRotors old) {
    super.didUpdateWidget(old);
    if (old.composer != widget.composer) {
      old.composer.removeListener(_onTyped);
      widget.composer.addListener(_onTyped);
    }
    if (old.start != widget.start) {
      _positions = GoSecureRotors.positionsOf(widget.start);
    }
  }

  @override
  void dispose() {
    widget.composer.removeListener(_onTyped);
    super.dispose();
  }

  void _onTyped() {
    final text = widget.composer.text;
    if (text == _lastText) return;
    _lastText = text;
    setState(() {
      // The right wheel steps each time, and takes the next one with it when
      // it passes Z.
      final next = [..._positions];
      for (var i = next.length - 1; i >= 0; i--) {
        next[i]++;
        if (next[i] % 26 != 0) break;
      }
      _positions = next;
    });
  }

  @override
  Widget build(BuildContext context) => GoSecureTurningRotors(
    positions: _positions,
    height: 28,
    duration: goSecureAnimates(context)
        ? const Duration(milliseconds: 160)
        : Duration.zero,
  );
}

/// In the dialog for sending files.
class GoSecureFileWarning extends StatelessWidget {
  final Room room;
  final String? thread;

  const GoSecureFileWarning({super.key, required this.room, this.thread});

  @override
  Widget build(BuildContext context) {
    if (GoSecure.of(room.client).activeIn(room.id, thread) == null) {
      return const SizedBox.shrink();
    }
    return const Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Icon(Icons.lock_open_outlined),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Go Secure doesn\'t cover files. Everyone in this chat will see '
              'this and its caption.',
            ),
          ),
        ],
      ),
    );
  }
}

/// "Go insecure" is final, so the button asks first.
Future<void> confirmGoInsecure(
  BuildContext context,
  Room room,
  EventId thread,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.local_fire_department_outlined),
      title: const Text('Go insecure?'),
      content: const Text(
        'This ends the bubble for everyone in it, with the ones started '
        'inside it, and burns the keys. Nobody will be able to read their '
        'messages again, you included.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Stay secure'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Burn the keys'),
        ),
      ],
    ).withLatinLetters(),
  );
  if (confirmed != true || !context.mounted) return;
  await goInsecure(context, room, thread: thread);
}
