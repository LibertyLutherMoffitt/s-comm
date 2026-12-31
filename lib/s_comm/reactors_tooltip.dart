// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/reactions_dialog.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Hovering a reaction shows who reacted, like Discord: the emoji large,
/// then "Alice, Bob and 3 others reacted with :heart:". The card stays while
/// the mouse is on it, and a click on it (or on "3 others") opens the list
/// of everyone, a tab per emoji (showSCommReactionsDialog). Touch keeps the
/// long press for that list.
class SCommReactorsTooltip extends StatefulWidget {
  final String reactionKey;
  final List<User> reactors;
  final Widget child;

  /// The message and timeline whose reactions a click on the card lists.
  final Event? event;
  final Timeline? timeline;

  const SCommReactorsTooltip({
    super.key,
    required this.reactionKey,
    required this.reactors,
    required this.child,
    this.event,
    this.timeline,
  });

  /// "Alice", "Alice and Bob", "Alice, Bob and Carol",
  /// "Alice, Bob, Carol and 4 others".
  static String names(List<String> names) {
    final (shown, others) = _split(names);
    if (others == null) return shown;
    return '$shown and $others';
  }

  static (String, String?) _split(List<String> names) {
    if (names.isEmpty) return ('Nobody', null);
    if (names.length == 1) return (names.single, null);
    if (names.length <= 3) {
      return (
        '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}',
        null,
      );
    }
    final others = names.length - 3;
    return (
      names.take(3).join(', '),
      '$others ${others == 1 ? 'other' : 'others'}',
    );
  }

  @override
  State<SCommReactorsTooltip> createState() => _SCommReactorsTooltipState();
}

class _SCommReactorsTooltipState extends State<SCommReactorsTooltip> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _timer;

  /// -1: the card starts at the reaction's left edge, 1: ends at its
  /// right edge, 0: centred on it.
  double _side = 0;

  void _show() {
    final box = context.findRenderObject() as RenderBox?;
    final width = MediaQuery.sizeOf(context).width;
    if (box != null && box.hasSize) {
      final left = box.localToGlobal(Offset.zero).dx;
      final right = left + box.size.width;
      const half = 140.0; // about half the card's width
      _side = left < half
          ? -1
          : right > width - half
          ? 1
          : 0;
    }
    _portal.show();
  }

  void _hoverChild(bool inside) {
    _timer?.cancel();
    _timer = Timer(
      inside
          ? const Duration(milliseconds: 250)
          : const Duration(milliseconds: 200),
      inside ? _show : _portal.hide,
    );
  }

  void _hoverCard(bool inside) {
    _timer?.cancel();
    if (!inside) {
      _timer = Timer(const Duration(milliseconds: 200), _portal.hide);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _canShowAll => widget.event != null && widget.timeline != null;

  void _showAll() {
    _timer?.cancel();
    _portal.hide();
    final event = widget.event;
    final timeline = widget.timeline;
    if (event == null || timeline == null) return;
    showSCommReactionsDialog(
      context,
      event,
      timeline,
      initialKey: widget.reactionKey,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reactors.isEmpty) return widget.child;
    return CompositedTransformTarget(
      link: _link,
      // The window's own overlay, so the card is drawn over the chat list
      // column too instead of being cut off at the chat's edge.
      child: OverlayPortal(
        controller: _portal,
        overlayLocation: OverlayChildLocation.rootOverlay,
        overlayChildBuilder: (context) => Positioned(
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            // Near a window edge the card grows away from it.
            targetAnchor: Alignment(_side, -1),
            followerAnchor: Alignment(_side, 1),
            offset: const Offset(0, -6),
            child: MouseRegion(
              onEnter: (_) => _hoverCard(true),
              onExit: (_) => _hoverCard(false),
              child: _ReactorsCard(
                reactionKey: widget.reactionKey,
                reactors: widget.reactors,
                onTap: _canShowAll ? _showAll : null,
              ),
            ),
          ),
        ),
        child: MouseRegion(
          onEnter: (_) => _hoverChild(true),
          onExit: (_) => _hoverChild(false),
          child: widget.child,
        ),
      ),
    );
  }
}

/// The hover card itself.
class _ReactorsCard extends StatelessWidget {
  final String reactionKey;
  final List<User> reactors;
  final VoidCallback? onTap;

  const _ReactorsCard({
    required this.reactionKey,
    required this.reactors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = reactionKey;
    final shortcode = key.startsWith('mxc://')
        ? null
        : SCommShortcodes.nameFor(key);
    final (shown, others) = SCommReactorsTooltip._split(
      reactors.map((u) => u.sCommName).toList(),
    );
    final textStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
    );
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final emote = key.startsWith('mxc://') ? Uri.tryParse(key) : null;
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      elevation: 4,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (emote != null)
                  MxcImage(
                    uri: emote,
                    width: 40,
                    height: 40,
                    animated: true,
                    isThumbnail: false,
                  )
                else
                  Text(key, style: const TextStyle(fontSize: 36)),
                const SizedBox(width: 10),
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      style: textStyle,
                      children: [
                        TextSpan(text: shown, style: bold),
                        if (others != null) ...[
                          const TextSpan(text: ' and '),
                          TextSpan(
                            text: others,
                            style: bold.copyWith(
                              decoration: onTap == null
                                  ? null
                                  : TextDecoration.underline,
                            ),
                          ),
                        ],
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
      ),
    );
  }
}

extension SCommReactorsTooltipExtension on Widget {
  /// See [SCommReactorsTooltip].
  Widget withSCommReactors(
    String reactionKey,
    List<User>? reactors,
    Event event,
    Timeline timeline,
  ) => SCommReactorsTooltip(
    reactionKey: reactionKey,
    reactors: reactors ?? const [],
    event: event,
    timeline: timeline,
    child: this,
  );
}
