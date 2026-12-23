// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/avatar_clip.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/string_color.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:fluffychat/widgets/presence_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class Avatar extends StatelessWidget {
  final Uri? mxContent;
  final String? name;
  final double size;
  final void Function()? onTap;
  static const double defaultSize = 48;
  final Client? client;
  final String? presenceUserId;
  final Color? presenceBackgroundColor;
  final BorderRadius? borderRadius;
  final IconData? icon;
  final ShapeBorder? shapeBorder;
  final Color? backgroundColor;
  final Color? textColor;
  final bool animated;

  const Avatar({
    this.mxContent,
    this.name,
    this.size = defaultSize,
    this.onTap,
    this.client,
    this.presenceUserId,
    this.presenceBackgroundColor,
    this.borderRadius,
    this.shapeBorder,
    this.icon,
    this.backgroundColor,
    this.textColor,
    this.animated = false,
    super.key,
  });

  String _calcFallbackLetters() {
    final name = this.name?.trim();
    if (name == null || name.isEmpty) return '@';
    final words = name.split(' ');
    if (words.length <= 1) return name.characters.first;
    return '${words.first.characters.first}${words.last.characters.first}';
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    // s-comm: redraw when the avatar shape or outline setting changes.
    valueListenable: SCommSettings.lookChanges,
    builder: (context, _, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final theme = Theme.of(context);

    final fallbackLetters = _calcFallbackLetters();
    // s-comm: the white text setting.
    final whiteText = SCommLook.whiteText(theme.brightness);

    final noPic =
        mxContent == null ||
        mxContent.toString().isEmpty ||
        mxContent.toString() == 'null';
    final borderRadius = this.borderRadius ?? BorderRadius.circular(size / 2);
    final presenceUserId = this.presenceUserId;
    final container = Stack(
      children: [
        SizedBox(
          width: size,
          height: size,
          child: Material(
            color: theme.brightness == Brightness.light
                ? Colors.white
                : Colors.black,
            shape:
                shapeBorder ??
                (this.borderRadius == null
                    // s-comm: the avatar shape and outline setting.
                    ? SCommLook.avatarBorder(size, theme.colorScheme.primary)
                    : RoundedSuperellipseBorder(
                        borderRadius: borderRadius,
                        side: BorderSide.none,
                      )),
            clipBehavior: Clip.antiAlias,
            // s-comm: the picture is clipped just under the outline.
            child: SCommAvatarPictureClip(
              enabled: shapeBorder == null && this.borderRadius == null,
              size: size,
              child: MxcImage(
                client: client,
                // s-comm: the Material's shape clips our avatar shapes.
                borderRadius: this.borderRadius == null
                    ? BorderRadius.zero
                    : borderRadius,
                key: ValueKey(mxContent.toString()),
                cacheKey:
                    '${mxContent}_${size}_${animated ? 'animated' : 'static'}',
                uri: mxContent,
                isThumbnail: !animated,
                animated: animated,
                fit: BoxFit.cover,
                width: size,
                height: size,
                placeholder: (_) => noPic
                    ? Container(
                        decoration: BoxDecoration(
                          color:
                              backgroundColor ??
                              (whiteText
                                  ? theme.colorScheme.primaryContainer
                                  : fallbackLetters
                                        .colorScheme
                                        .primaryContainer),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          fallbackLetters,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: SCommLook.showsRunes
                                ? SCommFonts.runic
                                : 'RobotoMono',
                            color:
                                textColor ??
                                (whiteText
                                    ? theme.colorScheme.onPrimaryContainer
                                    : fallbackLetters
                                          .colorScheme
                                          .onPrimaryContainer),
                            fontWeight: FontWeight.bold,
                            fontSize: (size / 2.5).roundToDouble(),
                          ),
                        ),
                      )
                    : Center(
                        child: Icon(
                          Icons.person_2,
                          color: theme.colorScheme.tertiary,
                          size: size / 1.5,
                        ),
                      ),
              ),
            ),
          ),
        ),
        if (presenceUserId != null)
          PresenceBuilder(
            client: client,
            userId: presenceUserId,
            builder: (context, presence) {
              if (presence == null ||
                  (presence.presence == PresenceType.offline &&
                      presence.lastActiveTimestamp == null)) {
                return const SizedBox.shrink();
              }
              final dotColor = presence.presence.isOnline
                  ? Colors.green
                  : presence.presence.isUnavailable
                  ? Colors.orange
                  : Colors.grey;
              return Positioned(
                bottom: -3,
                right: -3,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: presenceBackgroundColor ?? theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(32),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dotColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        width: 1,
                        color: theme.colorScheme.surface,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
    if (onTap == null) return container;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: container),
    );
  }
}
