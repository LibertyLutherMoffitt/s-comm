// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/copy_image.dart';
import 'package:fluffychat/s_comm/custom_emoji.dart';
import 'package:fluffychat/s_comm/events/reminder_ui.dart';
import 'package:fluffychat/s_comm/formatting/maths.dart';
import 'package:fluffychat/s_comm/gifs/gif_sending.dart';
import 'package:fluffychat/s_comm/quick_reactions.dart';
import 'package:fluffychat/s_comm/reactions_dialog.dart';
import 'package:fluffychat/s_comm/translation/chat_translation_actions.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The right-click menu for a message on desktop and web: the quick
/// reactions, then the actions the select mode's app bar offers.
Future<void> showMessageContextMenu(
  BuildContext context,
  ChatController controller,
  Event event,
  Offset position,
) async {
  if (event.redacted) return;
  final l10n = L10n.of(context);

  // The actions below work on the selection. Select just this message long
  // enough to ask what it allows, then put the selection back at once, so
  // select mode never shows while the menu is open.
  final previousSelection = List.of(controller.selectedEvents);
  void selectOnly() => controller.selectedEvents
    ..clear()
    ..add(event);
  void restoreSelection() => controller.selectedEvents
    ..clear()
    ..addAll(previousSelection);
  selectOnly();
  final canEdit = controller.canEditSelectedEvents;
  final canRedact = controller.canRedactSelectedEvents;
  final canPin = controller.canPinSelectedEvents;
  final canSave = controller.canSaveSelectedEvent;
  restoreSelection();
  // Text selected with the mouse inside the messages, which the menu can
  // copy in place of the selection area's own toolbar.
  final copySelection = _selectionArea(context)?.contextMenuButtonItems
      .where((item) => item.type == ContextMenuButtonType.copy)
      .firstOrNull;
  // The formula under the pointer, or else all of them.
  final latex =
      SCommMaths.sourceAt(context, position) ??
      SCommMaths.sourceIn(event, controller.timeline!);
  final isPinned = controller.room.pinnedEventIds.contains(event.eventId);
  final canThread =
      controller.activeThreadId == null &&
      controller.room.canSendDefaultMessages;
  final canReact =
      event.status.isSent && controller.room.canSendDefaultMessages;
  final hasReactions = event.hasAggregatedEvents(
    controller.timeline!,
    RelationshipTypes.reaction,
  );
  final ownReactions = event
      .aggregatedEvents(controller.timeline!, RelationshipTypes.reaction)
      .where((e) => e.senderId == e.room.client.userID)
      .map((e) => e.content.tryGetMap<String, Object?>('m.relates_to')?['key'])
      .toSet();

  // showMenu lays out in the navigator's overlay (the whole window in the
  // two-column layout), so measure against that one.
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
  final action = await showMenu<_Action>(
    context: context,
    position: RelativeRect.fromRect(
      overlay.globalToLocal(position) & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: [
      if (canReact)
        _ReactionsMenuEntry(
          reactions: controller.room.client.quickReactions,
          alreadyReacted: ownReactions,
          onReact: (emoji) => event.room.sendReaction(event.eventId, emoji),
          customReactionTooltip: '${l10n.customReaction} (=)',
        ),
      if (canReact) const PopupMenuDivider(),
      if (controller.room.canSendDefaultMessages)
        _Item(_Action.reply, Icons.reply_outlined, l10n.reply, 'R'),
      if (canThread)
        _Item(_Action.thread, Icons.message_outlined, l10n.replyInThread),
      if (canEdit) _Item(_Action.edit, Icons.edit_outlined, l10n.edit, 'E'),
      if (copySelection != null)
        _Item(_Action.copySelection, Icons.content_copy_outlined, l10n.copy),
      _Item(_Action.copy, Icons.copy_outlined, l10n.copyToClipboard),
      if (controller.canTranslateEvent(event))
        _Item(_Action.translate, Icons.translate, l10n.translate),
      if (latex != null)
        _Item(_Action.copyLatex, Icons.functions, 'Copy LaTeX'),
      _Item(_Action.forward, Icons.forward_outlined, l10n.forward),
      if (sCommCanRemind(event))
        _Item(_Action.remind, Icons.notification_add_outlined, 'Remind me'),
      if (canPin)
        _Item(
          _Action.pin,
          Icons.push_pin_outlined,
          isPinned ? l10n.unpin : l10n.pinMessage,
        ),
      if (sCommCanCopyImage(event))
        _Item(_Action.copyImage, Icons.image_outlined, 'Copy image'),
      if (sCommIsGifEvent(event) && !sCommIsFavoriteGifEvent(event))
        _Item(_Action.favoriteGif, Icons.star_outline, 'Add to favourite GIFs'),
      if (canSave)
        _Item(_Action.save, Icons.download_outlined, l10n.downloadFile),
      if (hasReactions)
        _Item(_Action.reactions, Icons.emoji_emotions_outlined, 'Reactions'),
      _Item(_Action.select, Icons.check_circle_outline, l10n.select),
      _Item(_Action.info, Icons.info_outlined, l10n.messageInfo),
      if (canRedact)
        _Item(
          _Action.redact,
          Icons.delete_outlined,
          l10n.redactMessage,
          null,
          Theme.of(context).colorScheme.error,
        ),
    ],
  );

  if (!controller.mounted || action == null) return;
  if (action == _Action.copyLatex) {
    await Clipboard.setData(ClipboardData(text: latex!));
    return;
  }
  if (action == _Action.remind) {
    if (context.mounted) {
      await sCommRemindOfMessage(context, event, controller.timeline!);
    }
    return;
  }
  if (action == _Action.copySelection) {
    copySelection?.onPressed?.call();
    return;
  }
  if (action == _Action.copyImage) {
    if (context.mounted) await sCommCopyImage(context, event);
    return;
  }
  if (action == _Action.favoriteGif) {
    if (!context.mounted) return;
    if (sCommFavoriteGifUploadsCopy(event)) {
      final ok = await showOkCancelAlertDialog(
        context: context,
        title: 'Add to favourite GIFs?',
        message:
            'This GIF is from an encrypted chat. To keep it as a favourite, '
            's-comm uploads a copy to your homeserver that is not encrypted, '
            "so the server's admins could see it.",
        okLabel: 'Add',
        cancelLabel: l10n.cancel,
      );
      if (ok != OkCancelResult.ok || !context.mounted) return;
    }
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => sCommFavoriteGifEvent(event),
    );
    if (result.error == null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Added to your favourite GIFs')),
      );
    }
    return;
  }
  if (action == _Action.translate) {
    await controller.translateEventAction(event);
    return;
  }
  selectOnly();
  switch (action) {
    case _Action.copySelection ||
        _Action.copyLatex ||
        _Action.copyImage ||
        _Action.favoriteGif ||
        _Action.remind ||
        _Action.translate:
      break;
    case _Action.reactions:
      controller.clearSelectedEvents();
      if (!context.mounted) return;
      await showSCommReactionsDialog(context, event, controller.timeline!);
    case _Action.reply:
      controller.replyAction(replyTo: event);
    case _Action.thread:
      controller.clearSelectedEvents();
      controller.enterThread(event.eventId);
    case _Action.edit:
      controller.editSelectedEventAction();
    case _Action.react:
      controller.clearSelectedEvents();
      if (!context.mounted) return;
      final emoji = await pickEmoji(context, room: event.room);
      if (emoji != null) await event.room.sendReaction(event.eventId, emoji);
    case _Action.copy:
      controller.copyEventsAction();
    case _Action.forward:
      await controller.forwardEventsAction();
    case _Action.pin:
      controller.pinEvent();
      controller.clearSelectedEvents();
    case _Action.save:
      controller.saveSelectedEvent(controller.context);
      controller.clearSelectedEvents();
    case _Action.select:
      // Entering select mode on purpose: keep the message selected.
      controller.refreshSelection();
    case _Action.info:
      controller.clearSelectedEvents();
      controller.showEventInfo(event);
    case _Action.redact:
      await controller.redactEventsAction();
      controller.clearSelectedEvents();
  }
}

enum _Action {
  copySelection,
  copyImage,
  favoriteGif,
  reply,
  thread,
  edit,
  react,
  copy,
  translate,
  copyLatex,
  forward,
  remind,
  pin,
  save,
  select,
  reactions,
  info,
  redact,
}

class _Item extends PopupMenuItem<_Action> {
  _Item(
    _Action value,
    IconData icon,
    String label, [
    String? shortcut,
    Color? color,
  ]) : super(
         value: value,
         child: _ItemRow(
           icon: icon,
           label: label,
           shortcut: shortcut,
           color: color,
         ),
       );
}

class _ItemRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? shortcut;
  final Color? color;

  const _ItemRow({
    required this.icon,
    required this.label,
    this.shortcut,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final color = this.color;
    final shortcut = this.shortcut;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            label,
            style: color == null ? null : TextStyle(color: color),
          ),
        ),
        if (shortcut != null) ...[
          const SizedBox(width: 24),
          Opacity(opacity: 0.5, child: Text(shortcut)),
        ],
      ],
    );
  }
}

class _ReactionsMenuEntry extends PopupMenuEntry<_Action> {
  final List<String> reactions;
  final Set<Object?> alreadyReacted;
  final void Function(String emoji) onReact;
  final String customReactionTooltip;

  const _ReactionsMenuEntry({
    required this.reactions,
    required this.alreadyReacted,
    required this.onReact,
    required this.customReactionTooltip,
  });

  @override
  double get height => 48;

  @override
  bool represents(_Action? value) => false;

  @override
  State<_ReactionsMenuEntry> createState() => _ReactionsMenuEntryState();
}

class _ReactionsMenuEntryState extends State<_ReactionsMenuEntry> {
  @override
  Widget build(BuildContext context) {
    // The quick reactions scroll when there are more than the menu is wide.
    // The button for any other emoji stays at the end, within reach.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final emoji in widget.reactions)
                  IconButton(
                    onPressed: widget.alreadyReacted.contains(emoji)
                        ? null
                        : () {
                            widget.onReact(emoji);
                            Navigator.of(context).pop();
                          },
                    icon: Opacity(
                      opacity: widget.alreadyReacted.contains(emoji) ? 0.33 : 1,
                      child: SCommEmojiGlyph(emoji),
                    ),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: widget.customReactionTooltip,
          icon: const Icon(Icons.add_reaction_outlined),
          onPressed: () => Navigator.of(context).pop(_Action.react),
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

/// The kind of the last pointer that touched a message: a phone browser
/// running the web app uses touch, a laptop with a touch screen may use both.
PointerDeviceKind? _lastPointerKind;

/// Whether the message was just used with a mouse or trackpad rather than a
/// finger. Before any pointer event, go by the platform.
bool get _usesMouse => switch (_lastPointerKind) {
  PointerDeviceKind.mouse || PointerDeviceKind.trackpad => true,
  null => !PlatformInfos.isMobile,
  _ => false,
};

/// On desktop and web a plain click no longer selects a message, so select
/// mode only starts on purpose: Ctrl- or Shift-click, or Select in the
/// right-click menu. Once something is selected, clicks toggle as before.
void sCommOnSelectMessage(ChatController controller, Event event) {
  if (_usesMouse &&
      controller.selectedEvents.isEmpty &&
      !HardwareKeyboard.instance.isControlPressed &&
      !HardwareKeyboard.instance.isMetaPressed &&
      !HardwareKeyboard.instance.isShiftPressed) {
    return;
  }
  controller.onSelectMessage(event);
}

/// Opens [showMessageContextMenu] on right-click (desktop and web).
class SCommMessageGestures extends StatelessWidget {
  final ChatController controller;
  final Event event;
  final Widget child;

  const SCommMessageGestures({
    super.key,
    required this.controller,
    required this.event,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (pointer) {
        _lastPointerKind = pointer.kind;
        _rightClickOnMessage = pointer.buttons & kSecondaryButton != 0;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (details) {
          // A right-click held a moment also reaches the selection area
          // around the messages, which then opens its own Copy/Select all
          // toolbar. Ours is the only menu.
          _selectionArea(context)?.hideToolbar();
          showMessageContextMenu(
            context,
            controller,
            event,
            details.globalPosition,
          );
        },
        child: child,
      ),
    );
  }
}

/// Whether the last press on a message was a right-click.
bool _rightClickOnMessage = false;

SelectableRegionState? _selectionArea(BuildContext context) =>
    context.findAncestorStateOfType<SelectableRegionState>();

/// The toolbar of the selection area around the messages: none for a
/// right-click on a message, which opens [showMessageContextMenu] instead.
class SCommSelectionToolbar extends StatelessWidget {
  final SelectableRegionState state;

  const SCommSelectionToolbar(this.state, {super.key});

  @override
  Widget build(BuildContext context) => _rightClickOnMessage
      ? const SizedBox.shrink()
      : AdaptiveTextSelectionToolbar.selectableRegion(
          selectableRegionState: state,
        );
}

/// `Message(...).withSCommGestures(controller, event)`: wraps without
/// re-indenting FluffyChat's code, which keeps upstream merges small.
extension SCommMessageGesturesExtension on Widget {
  Widget withSCommGestures(ChatController controller, Event event) =>
      SCommMessageGestures(controller: controller, event: event, child: this);
}
