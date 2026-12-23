// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart' show IterableExtension;
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/reactions_dialog.dart';
import 'package:fluffychat/s_comm/reactor_stack.dart';
import 'package:fluffychat/s_comm/reactors_tooltip.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class MessageReactions extends StatelessWidget {
  final Event event;
  final Timeline timeline;

  const MessageReactions(this.event, this.timeline, {super.key});

  @override
  Widget build(BuildContext context) {
    final allReactionEvents = event.aggregatedEvents(
      timeline,
      RelationshipTypes.reaction,
    );
    final reactionMap = <String, _ReactionEntry>{};
    // s-comm: unused since the reactions dialog; kept for upstream merges.
    // ignore: unused_local_variable
    final client = Matrix.of(context).client;

    final reactionsByTime = allReactionEvents.toList()
      ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
    for (final e in reactionsByTime) {
      final key = e.content
          .tryGetMap<String, Object?>('m.relates_to')
          ?.tryGet<String>('key');
      if (key != null) {
        if (!reactionMap.containsKey(key)) {
          reactionMap[key] = _ReactionEntry(
            key: key,
            count: 0,
            reacted: false,
            reactors: [],
          );
        }
        reactionMap[key]!.count++;
        reactionMap[key]!.reactors!.add(e.senderFromMemoryOrFallback);
        reactionMap[key]!.reacted |= e.senderId == e.room.client.userID;
        reactionMap[key]!.sending |= e.status.isSending;
      }
    }

    // Most-used reaction first; ties keep the order they were first used in.
    // (The old comparator never returned 0, so equal counts jumped around.)
    final firstSeen = {for (final (i, key) in reactionMap.keys.indexed) key: i};
    final reactionList = reactionMap.values.toList()
      ..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        return byCount != 0
            ? byCount
            : firstSeen[a.key]!.compareTo(firstSeen[b.key]!);
      });
    final ownMessage = event.senderId == event.room.client.userID;
    return SelectionContainer.disabled(
      child: Wrap(
        spacing: 4.0,
        runSpacing: 4.0,
        alignment: ownMessage ? WrapAlignment.end : WrapAlignment.start,
        children: [
          ...reactionList.map(
            (r) => _Reaction(
              reactionKey: r.key,
              count: r.count,
              reactors: r.reactors ?? const [], // s-comm
              reacted: r.reacted,
              sending: r.sending,
              onTap: () {
                if (r.reacted) {
                  final evt = allReactionEvents.firstWhereOrNull(
                    (e) =>
                        e.senderId == e.room.client.userID &&
                        e.content.tryGetMap('m.relates_to')?['key'] == r.key,
                  );
                  if (evt != null) {
                    if (evt.status.isSending) return;
                    showFutureLoadingDialog(
                      context: context,
                      future: evt.status.isSent
                          ? evt.redactEvent
                          : evt.cancelSend,
                    );
                  }
                } else {
                  event.room.sendReaction(event.eventId, r.key);
                }
              },
              // s-comm: everyone, a tab per emoji (like Discord).
              onLongPress: () => showSCommReactionsDialog(
                context,
                event,
                timeline,
                initialKey: r.key,
              ),
            ).withSCommReactors(r.key, r.reactors, event, timeline),
          ),
        ],
      ),
    );
  }
}

class _Reaction extends StatelessWidget {
  final String reactionKey;
  final int count;
  final List<User> reactors; // s-comm
  final bool? reacted;
  final bool sending;
  final void Function()? onTap;
  final void Function()? onLongPress;

  const _Reaction({
    required this.reactionKey,
    required this.count,
    required this.reactors,
    required this.reacted,
    required this.sending,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // s-comm: the reaction size setting.
    final scale = SCommLook.reactionSize.scale;
    final textStyle = TextStyle(fontSize: 14 * scale);
    Widget content;
    if (reactionKey.startsWith('mxc://')) {
      content = MxcImage(
        uri: Uri.parse(reactionKey),
        width: 20 * scale,
        height: 20 * scale,
        animated: false,
        isThumbnail: false,
      );
    } else {
      var renderKey = Characters(reactionKey);
      if (renderKey.length > 10) {
        renderKey = renderKey.getRange(0, 9) + Characters('…');
      }
      content = Text(renderKey.toString(), style: textStyle);
    }
    final reaction = InkWell(
      onTap: () => onTap != null ? onTap!() : null,
      onLongPress: () => onLongPress != null ? onLongPress!() : null,
      borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.secondaryContainer,
          border: Border.all(
            color: reacted == true
                ? theme.colorScheme.secondary
                : theme.colorScheme.secondaryContainer,
            width: 1,
          ),
          borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
        ),
        height: 24 * scale,
        padding: EdgeInsets.symmetric(horizontal: 3 * scale),
        child: Row(
          mainAxisSize: .min,
          spacing: 2,
          children: [
            content,
            // s-comm: optionally the count and who reacted (Settings > Style).
            if (count > 1 || SCommSettings.reactionAvatars.value)
              Text(count.toString(), style: textStyle),
            if (SCommSettings.reactionAvatars.value && reactors.isNotEmpty)
              SCommReactorStack(
                reactors: reactors,
                size: 18 * scale,
                ring: theme.colorScheme.secondaryContainer,
              ),
          ],
        ),
      ),
    );
    return sending
        ? Tooltip(message: L10n.of(context).sending, child: reaction)
        : reaction;
  }
}

class _ReactionEntry {
  String key;
  int count;
  bool reacted;
  bool sending = false;
  List<User>? reactors;

  _ReactionEntry({
    required this.key,
    required this.count,
    required this.reacted,
    this.reactors,
  });
}

// s-comm: replaced by showSCommReactionsDialog; kept for upstream merges.
// ignore: unused_element
class _AdaptableReactorsDialog extends StatelessWidget {
  final Client? client;
  final _ReactionEntry? reactionEntry;

  // ignore: unused_element_parameter
  const _AdaptableReactorsDialog({this.client, this.reactionEntry});

  Future<bool?> show(BuildContext context) => showDialog(
    context: context,
    builder: (context) => this,
    barrierDismissible: true,
    useRootNavigator: false,
  );

  @override
  Widget build(BuildContext context) {
    final body = SingleChildScrollView(
      child: Wrap(
        spacing: 8.0,
        runSpacing: 4.0,
        alignment: WrapAlignment.center,
        children: <Widget>[
          for (final reactor in reactionEntry!.reactors!)
            Chip(
              avatar: Avatar(
                mxContent: reactor.avatarUrl,
                name: reactor.displayName,
                client: client,
                presenceUserId: reactor.stateKey,
              ),
              label: Text(reactor.calcDisplayname()),
            ),
        ],
      ),
    );

    final title = Center(child: Text(reactionEntry!.key));

    return AlertDialog(title: title, content: body);
  }
}
