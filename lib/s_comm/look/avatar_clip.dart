// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/look.dart';
import 'package:material_ui/material_ui.dart';

/// Clips an avatar's picture a pixel inside the avatar's shape, under its
/// outline. The avatar's Material clips the picture and the outline to the
/// same edge, so the picture's anti-aliased rim used to show as a thin line
/// outside the outline, on every shape.
class SCommAvatarPictureClip extends StatelessWidget {
  final bool enabled;
  final double size;
  final Widget child;

  const SCommAvatarPictureClip({
    super.key,
    required this.enabled,
    required this.size,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final inset = enabled ? SCommLook.avatarPictureInset(size) : 0.0;
    if (inset <= 0) return child;
    return ClipPath(
      clipper: _InsetShapeClipper(
        SCommLook.avatarBorder(size, Colors.transparent),
        inset,
        Directionality.maybeOf(context),
      ),
      child: child,
    );
  }
}

class _InsetShapeClipper extends CustomClipper<Path> {
  final ShapeBorder shape;
  final double inset;
  final TextDirection? textDirection;

  const _InsetShapeClipper(this.shape, this.inset, this.textDirection);

  @override
  Path getClip(Size size) => shape.getOuterPath(
    (Offset.zero & size).deflate(inset),
    textDirection: textDirection,
  );

  @override
  bool shouldReclip(_InsetShapeClipper old) =>
      old.shape != shape || old.inset != inset;
}
