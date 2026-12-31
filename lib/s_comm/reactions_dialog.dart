// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/text_size.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Who reacted with what to [event], like Discord's reactions window: a
/// tab for each emoji (with its count), each listing who used it. Opens on
/// [initialKey]'s tab.
Future<void> showSCommReactionsDialog(
  BuildContext context,
  Event event,
  Timeline timeline, {
  String? initialKey,
}) {
  final byKey = <String, List<User>>{};
  final reactions =
      event.aggregatedEvents(timeline, RelationshipTypes.reaction).toList()
        ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
  for (final r in reactions) {
    final key = r.content
        .tryGetMap<String, Object?>('m.relates_to')
        ?.tryGet<String>('key');
    if (key == null) continue;
    (byKey[key] ??= []).add(r.senderFromMemoryOrFallback);
  }
  if (byKey.isEmpty) return Future.value();
  final keys = byKey.keys.toList()
    ..sort((a, b) => byKey[b]!.length.compareTo(byKey[a]!.length));
  final initial = initialKey == null ? 0 : keys.indexOf(initialKey);
  return showDialog(
    context: context,
    builder: (context) => _ReactionsDialog(
      keys: keys,
      byKey: byKey,
      initial: initial < 0 ? 0 : initial,
    ),
  );
}

class _ReactionsDialog extends StatelessWidget {
  final List<String> keys;
  final Map<String, List<User>> byKey;
  final int initial;

  const _ReactionsDialog({
    required this.keys,
    required this.byKey,
    required this.initial,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 480),
        child: DefaultTabController(
          length: keys.length,
          initialIndex: initial,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 12, right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Reactions',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  for (final key in keys)
                    Tab(
                      height: SCommTextSize.height(context, 44, fontSize: 22),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          _Emoji(key, 22),
                          Text('${byKey[key]!.length}'),
                        ],
                      ),
                    ),
                ],
              ),
              Flexible(
                child: TabBarView(
                  children: [
                    for (final key in keys)
                      ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        children: [
                          if (!key.startsWith('mxc://') &&
                              SCommShortcodes.nameFor(key) != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 16,
                                right: 16,
                                bottom: 4,
                              ),
                              child: Text(
                                SCommShortcodes.nameFor(key)!,
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                          for (final user in byKey[key]!)
                            ListTile(
                              dense: true,
                              leading: Avatar(
                                mxContent: user.avatarUrl,
                                name: user.sCommName,
                                size: 32,
                              ),
                              title: Text(user.sCommName),
                              subtitle: Text(user.id),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A reaction's emoji or custom emote, [size] pixels tall.
class _Emoji extends StatelessWidget {
  final String reactionKey;
  final double size;

  const _Emoji(this.reactionKey, this.size);

  @override
  Widget build(BuildContext context) {
    final emote = reactionKey.startsWith('mxc://')
        ? Uri.tryParse(reactionKey)
        : null;
    return emote != null
        ? MxcImage(
            uri: emote,
            width: size,
            height: size,
            animated: true,
            isThumbnail: false,
          )
        : Text(reactionKey, style: TextStyle(fontSize: size * 0.85));
  }
}

/// Everyone who has read a message, for the "+3" under it.
Future<void> showSCommSeenByDialog(BuildContext context, List<User> users) =>
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Read by ${users.length}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360, maxHeight: 400),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final user in users)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Avatar(
                    mxContent: user.avatarUrl,
                    name: user.sCommName,
                    size: 32,
                  ),
                  title: Text(user.sCommName),
                  subtitle: Text(user.id),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );

/// The little "seen" avatars under the newest message: hovering lists
/// everyone who read it, and a click (or tap) opens the whole list, the
/// ones behind "+3" included.
class SCommSeenByTap extends StatelessWidget {
  final List<User> users;
  final Widget child;

  const SCommSeenByTap({super.key, required this.users, required this.child});

  @override
  Widget build(BuildContext context) {
    if (users.isEmpty) return child;
    final names = users.map((u) => u.sCommName).toList();
    return Tooltip(
      message:
          'Read by ${names.take(10).join(', ')}'
          '${names.length > 10 ? ' and ${names.length - 10} more' : ''}',
      waitDuration: const Duration(milliseconds: 300),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showSCommSeenByDialog(context, users),
        child: child,
      ),
    );
  }
}

extension SCommSeenByTapExtension on Widget {
  /// See [SCommSeenByTap].
  Widget sCommSeenByTap(List<User> users) =>
      SCommSeenByTap(users: users, child: this);
}
