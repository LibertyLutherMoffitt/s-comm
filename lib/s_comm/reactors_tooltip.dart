// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Hovering a reaction shows who reacted, like Discord: the emoji large,
/// then "Alice, Bob and 3 others reacted with :heart:". Touch keeps
/// FluffyChat's long-press list of everyone.
class SCommReactorsTooltip extends StatelessWidget {
  final String reactionKey;
  final List<User> reactors;
  final Widget child;

  const SCommReactorsTooltip({
    super.key,
    required this.reactionKey,
    required this.reactors,
    required this.child,
  });

  /// "Alice", "Alice and Bob", "Alice, Bob and Carol",
  /// "Alice, Bob, Carol and 4 others".
  static String names(List<String> names) {
    if (names.isEmpty) return 'Nobody';
    if (names.length == 1) return names.single;
    if (names.length <= 3) {
      return '${names.sublist(0, names.length - 1).join(', ')} '
          'and ${names.last}';
    }
    final others = names.length - 3;
    return '${names.take(3).join(', ')} and $others '
        '${others == 1 ? 'other' : 'others'}';
  }

  @override
  Widget build(BuildContext context) {
    if (reactors.isEmpty) return child;
    final theme = Theme.of(context);
    final shortcode = reactionKey.startsWith('mxc://')
        ? null
        : SCommShortcodes.nameFor(reactionKey);
    final who = names(reactors.map((u) => u.calcDisplayname()).toList());
    final textStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
    );
    return Tooltip(
      triggerMode: TooltipTriggerMode.manual,
      waitDuration: const Duration(milliseconds: 250),
      preferBelow: false,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        boxShadow: kElevationToShadow[4],
      ),
      padding: const EdgeInsets.all(8),
      richMessage: WidgetSpan(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (reactionKey.startsWith('mxc://'))
                MxcImage(
                  uri: Uri.parse(reactionKey),
                  width: 40,
                  height: 40,
                  animated: true,
                  isThumbnail: false,
                )
              else
                Text(reactionKey, style: const TextStyle(fontSize: 36)),
              const SizedBox(width: 10),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    style: textStyle,
                    children: [
                      TextSpan(
                        text: who,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(
                        text: shortcode == null
                            ? ' reacted'
                            : ' reacted with $shortcode',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      child: child,
    );
  }
}

extension SCommReactorsTooltipExtension on Widget {
  Widget withSCommReactors(String reactionKey, List<User>? reactors) =>
      SCommReactorsTooltip(
        reactionKey: reactionKey,
        reactors: reactors ?? const [],
        child: this,
      );
}
