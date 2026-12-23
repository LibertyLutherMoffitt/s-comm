// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart' show IterableExtension;
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/reactions_dialog.dart';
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
            (r) =>
                _Reaction(
                  reactionKey: r.key,
                  count: r.count,
                  reactors: r.reactors ?? const [],
                  reacted: r.reacted,
                  sending: r.sending,
                  onTap: () {
                    if (r.reacted) {
                      final evt = allReactionEvents.firstWhereOrNull(
                        (e) =>
                            e.senderId == e.room.client.userID &&
                            e.content.tryGetMap('m.relates_to')?['key'] ==
                                r.key,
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
                ).withSCommReactors(
                  r.key,
                  r.reactors,
                  onShowAll: () => showSCommReactionsDialog(
                    context,
                    event,
                    timeline,
                    initialKey: r.key,
                  ),
                ),
          ),
        ],
      ),
    );
  }
}

class _Reaction extends StatelessWidget {
  final String reactionKey;
  final int count;
  final List<User> reactors;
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
              Padding(
                padding: EdgeInsets.only(left: 2 * scale),
                child: _ReactorStack(
                  reactors: reactors,
                  size: 18 * scale,
                  ring: theme.colorScheme.secondaryContainer,
                ),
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

/// Up to 5 overlapping pictures of who reacted: 5 people, or 4 and "+N".
class _ReactorStack extends StatelessWidget {
  final List<User> reactors;
  final double size;
  final Color ring;

  const _ReactorStack({
    required this.reactors,
    required this.size,
    required this.ring,
  });

  @override
  Widget build(BuildContext context) {
    const maxSlots = 5;
    final shown = reactors.length <= maxSlots
        ? reactors
        : reactors.take(maxSlots - 1).toList();
    final more = reactors.length - shown.length;
    final slots = shown.length + (more > 0 ? 1 : 0);
    final step = size * 0.7;
    final theme = Theme.of(context);
    Widget ringed(Widget child) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: ring),
      padding: const EdgeInsets.all(1),
      child: child,
    );
    return SizedBox(
      width: step * (slots - 1) + size,
      height: size,
      child: Stack(
        children: [
          for (final (i, user) in shown.indexed)
            Positioned(
              left: step * i,
              child: ringed(
                Avatar(
                  mxContent: user.avatarUrl,
                  name: user.calcDisplayname(),
                  size: size - 2,
                  borderRadius: BorderRadius.circular(size),
                ),
              ),
            ),
          if (more > 0)
            Positioned(
              left: step * shown.length,
              child: ringed(
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.surfaceContainerHighest,
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Text(
                        '+$more',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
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
