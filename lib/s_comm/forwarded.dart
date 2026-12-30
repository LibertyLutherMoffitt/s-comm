// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/events/message_content.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Forwarded messages, like Discord's: a "↪ Forwarded · Alice, Dec 20"
/// line and a bar beside the message.
///
/// The marker follows MSC2723 (forwarded messages) under the unstable key
/// FluffyChat's makers proposed for it. It carries who first wrote the
/// message and when, never the room it came from, since people in the new
/// chat may not be in that room. Clients that don't know it show the
/// message as a plain one.
abstract final class SCommForwarded {
  static const key = 'com.famedly.app.forwarded';
  static const stableKey = 'm.forwarded';

  /// The furthest a DateTime can be from 1970, in milliseconds.
  static const _maxTs = 8640000000000000;

  /// [event]'s content for forwarding, with the marker (a message that was
  /// itself forwarded keeps its first sender).
  static Map<String, Object?> content(Event event) {
    final content = event.content.copy()..remove('m.relates_to');
    final earlier = of(event);
    content.remove(stableKey);
    content[key] =
        earlier?.toJson() ??
        {
          'sender': event.senderId.toString(),
          'origin_server_ts': event.originServerTs.millisecondsSinceEpoch,
          'displayname': event.senderFromMemoryOrFallback.calcDisplayname(),
        };
    return content;
  }

  static SCommForwardInfo? of(Event event) {
    final info =
        event.content.tryGetMap<String, Object?>(key) ??
        event.content.tryGetMap<String, Object?>(stableKey);
    if (info == null) return null;
    final ts = info.tryGet<int>('origin_server_ts');
    return SCommForwardInfo(
      sender: info.tryGet<String>('sender'),
      displayName: info.tryGet<String>('displayname'),
      // Anyone can write anything here, also what no DateTime can hold.
      originServerTs: ts == null || ts.abs() > _maxTs ? null : ts,
    );
  }
}

class SCommForwardInfo {
  final String? sender;
  final String? displayName;
  final int? originServerTs;

  const SCommForwardInfo({this.sender, this.displayName, this.originServerTs});

  Map<String, Object?> toJson() => {
    'sender': ?sender,
    'origin_server_ts': ?originServerTs,
    'displayname': ?displayName,
  };

  /// "Alice", from the name it was forwarded with, else the user id.
  String? get name {
    final display = displayName?.trim();
    if (display != null && display.isNotEmpty) return display;
    final id = sender;
    if (id == null) return null;
    return id.startsWith('@') ? id.substring(1).split(':').first : id;
  }
}

/// Puts the forwarded line and bar around a message's content when it was
/// forwarded; otherwise returns [child] as it is.
class SCommForwardedFrame extends StatelessWidget {
  final Event event;
  final Color textColor;
  final Widget child;

  const SCommForwardedFrame({
    super.key,
    required this.event,
    required this.textColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final info = SCommForwarded.of(event);
    if (info == null) return child;
    final ts = info.originServerTs;
    final when = ts == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ts).localizedTimeShort(context);
    final name = info.name;
    final muted = textColor.withAlpha(170);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16, top: 8, right: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Icon(Icons.shortcut, size: 14, color: muted),
              Flexible(
                child: Text(
                  [
                    'Forwarded',
                    if (name != null) when == null ? name : '$name, $when',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: muted,
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.only(left: 12, top: 4),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: muted, width: 3)),
          ),
          child: child,
        ),
      ],
    );
  }
}

extension SCommForwardedExtension on MessageContent {
  /// See [SCommForwardedFrame].
  Widget sCommForwarded(Color textColor) =>
      SCommForwardedFrame(event: event, textColor: textColor, child: this);
}
