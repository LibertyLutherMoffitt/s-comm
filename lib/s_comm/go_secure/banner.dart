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
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Above the composer while a bubble is on: who can read what is typed, and
/// rotors that step with every key, as on the real machine.
class GoSecureBanner extends StatelessWidget {
  final Room room;
  final TextEditingController composer;

  const GoSecureBanner({super.key, required this.room, required this.composer});

  String _names(Iterable<String> userIds) => userIds
      .map(
        (id) => room
            .unsafeGetUserFromMemoryOrFallback(UserId(id))
            .calcDisplayname(),
      )
      .join(', ');

  @override
  Widget build(BuildContext context) {
    final goSecure = GoSecure.of(room.client);
    return ListenableBuilder(
      listenable: goSecure.changes,
      builder: (context, _) {
        final session = goSecure.activeIn(room.id);
        final offered = goSecure.offeredIn(room.id);
        final others = session?.members.where((id) => id != room.client.userID);
        final waiting = others?.where((id) => !session!.joined.contains(id));
        return AnimatedSize(
          duration: FluffyThemes.animationDuration,
          curve: FluffyThemes.animationCurve,
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (offered != null)
                _Strip(
                  leading: const Icon(Icons.group_add_outlined),
                  title:
                      '${_names([offered.startedBy])} started another bubble',
                  subtitle:
                      'With ${_names(offered.members.where((id) => id != room.client.userID))}',
                  action: 'Switch',
                  onAction: () => goSecure.accept(offered),
                ),
              if (session != null && others != null && waiting != null)
                _Strip(
                  leading: _SteppingRotors(
                    start: session.keyGroup,
                    composer: composer,
                  ),
                  title: 'Secure with ${_names(others)}',
                  subtitle: waiting.isEmpty
                      ? 'Only text is scrambled, not files or reactions'
                      : 'No key confirmed yet: ${_names(waiting)}',
                  action: 'Go insecure',
                  onAction: () => confirmGoInsecure(context, room),
                )
              else if (goSecure.keyLostIn(room.id))
                _Strip(
                  leading: const Icon(Icons.key_off_outlined),
                  title: 'This device has lost the key',
                  subtitle: 'Nothing can be sent until you go insecure',
                  action: 'Go insecure',
                  onAction: () => confirmGoInsecure(context, room),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Strip extends StatelessWidget {
  final Widget leading;
  final String title, subtitle, action;
  final VoidCallback onAction;

  const _Strip({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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

  const GoSecureFileWarning({super.key, required this.room});

  @override
  Widget build(BuildContext context) {
    if (GoSecure.of(room.client).activeIn(room.id) == null) {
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
Future<void> confirmGoInsecure(BuildContext context, Room room) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.local_fire_department_outlined),
      title: const Text('Go insecure?'),
      content: const Text(
        'This ends the bubble for everyone in it and burns the keys. '
        'Nobody will be able to read its messages again, you included.',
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
  unawaited(goInsecure(context, room));
}
