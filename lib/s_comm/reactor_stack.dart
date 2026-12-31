// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Up to 5 overlapping pictures of who reacted: 5 people, or 4 and "+N".
class SCommReactorStack extends StatelessWidget {
  final List<User> reactors;
  final double size;
  final Color ring;

  const SCommReactorStack({
    super.key,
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
    return SizedBox(
      width: step * (slots - 1) + size,
      height: size,
      child: Stack(
        children: [
          for (final (i, user) in shown.indexed)
            Positioned(
              left: step * i,
              child: _Ringed(
                size: size,
                ring: ring,
                child: Avatar(
                  mxContent: user.avatarUrl,
                  name: user.sCommName,
                  size: size - 2,
                  borderRadius: BorderRadius.circular(size),
                ),
              ),
            ),
          if (more > 0)
            Positioned(
              left: step * shown.length,
              child: _Ringed(
                size: size,
                ring: ring,
                child: Container(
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

/// A round picture with a thin ring in the chip's colour, so overlapping
/// ones stay apart.
class _Ringed extends StatelessWidget {
  final double size;
  final Color ring;
  final Widget child;

  const _Ringed({required this.size, required this.ring, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: ring),
    padding: const EdgeInsets.all(1),
    child: child,
  );
}
