// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/look.dart';
import 'package:material_ui/material_ui.dart';

/// Clips an avatar's picture a pixel inside the avatar's shape, under its
/// outline. The avatar's Material clips the picture and the outline to the
/// same edge, so the picture's anti-aliased rim used to show as a thin line
/// outside the outline, on every shape.
extension SCommAvatarPictureClip on Widget {
  /// [enabled] when the avatar uses s-comm's shapes, not a caller's own.
  Widget sCommClipUnderOutline(bool enabled) {
    if (!enabled || SCommLook.avatarPictureInset <= 0) return this;
    return Builder(
      builder: (context) => ClipPath(
        clipper: _InsetShapeClipper(
          SCommLook.avatarPictureInset,
          Directionality.maybeOf(context),
        ),
        child: this,
      ),
    );
  }
}

class _InsetShapeClipper extends CustomClipper<Path> {
  final double inset;
  final TextDirection? textDirection;

  const _InsetShapeClipper(this.inset, this.textDirection);

  @override
  Path getClip(Size size) =>
      SCommLook.avatarBorder(
        size.shortestSide,
        Colors.transparent,
      ).getOuterPath(
        (Offset.zero & size).deflate(inset),
        textDirection: textDirection,
      );

  @override
  bool shouldReclip(_InsetShapeClipper old) => true;
}
