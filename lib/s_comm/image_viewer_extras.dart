// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/image_viewer/image_viewer.dart';
import 'package:fluffychat/s_comm/copy_image.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Makes Android's back button close the image viewer (or whatever sits on
/// top of it), like the close button does.
///
/// With Android's newer back handling, the system only hands the back
/// button to the app when the app says it wants it. Over the chat that is
/// not always so, and back then left the chat with the picture still open.
class SCommBackCloses extends StatefulWidget {
  final Widget child;

  const SCommBackCloses({super.key, required this.child});

  @override
  State<SCommBackCloses> createState() => _SCommBackClosesState();
}

class _SCommBackClosesState extends State<SCommBackCloses> {
  @override
  void initState() {
    super.initState();
    if (PlatformInfos.isAndroid) SystemNavigator.setFrameworkHandlesBack(true);
  }

  @override
  Widget build(BuildContext context) {
    if (Router.maybeOf(context) == null) return widget.child;
    return BackButtonListener(
      onBackButtonPressed: () async {
        if (!mounted) return false;
        Navigator.of(context).pop();
        return true;
      },
      child: widget.child,
    );
  }
}

/// An image in the image viewer: pinch or scroll to zoom as before, plus a
/// double tap (or double click) to zoom in where you tapped and again to
/// zoom out, and a long press (touch) or right-click (mouse) for a menu to
/// download, share or forward it.
class SCommViewerImage extends StatefulWidget {
  final ImageViewerController viewer;
  final Event event;

  const SCommViewerImage({
    super.key,
    required this.viewer,
    required this.event,
  });

  @override
  State<SCommViewerImage> createState() => _SCommViewerImageState();
}

class _SCommViewerImageState extends State<SCommViewerImage>
    with SingleTickerProviderStateMixin {
  static const _doubleTapScale = 2.5;

  final _transform = TransformationController();
  final _viewerKey = GlobalKey();
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Matrix4>? _zoom;
  Offset? _doubleTapAt;

  bool get _zoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
    _animation.addListener(() {
      final zoom = _zoom;
      if (zoom != null) _transform.value = zoom.value;
    });
  }

  @override
  void dispose() {
    _transform.removeListener(_onTransform);
    if (_zoomed) {
      final viewer = widget.viewer;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (viewer.mounted) viewer.sCommSetZoomed(false);
      });
    }
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }

  /// While zoomed in, a swipe pans the picture instead of turning the page.
  void _onTransform() => widget.viewer.sCommSetZoomed(_zoomed);

  void _onDoubleTap() {
    final Matrix4 target;
    if (_zoomed) {
      target = Matrix4.identity();
    } else {
      final box = _viewerKey.currentContext?.findRenderObject() as RenderBox?;
      final at = _doubleTapAt;
      final point = box == null || at == null
          ? Offset.zero
          : box.globalToLocal(at);
      const s = _doubleTapScale;
      target = Matrix4.identity()
        ..translateByDouble(-point.dx * (s - 1), -point.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
    _zoom = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).animate(CurveTween(curve: Curves.easeOutCubic).animate(_animation));
    _animation.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    return InteractiveViewer(
      key: _viewerKey,
      transformationController: _transform,
      minScale: 1.0,
      maxScale: 10.0,
      onInteractionEnd: widget.viewer.onInteractionEnds,
      child: Center(
        child: Hero(
          tag: event.eventId,
          child: GestureDetector(
            // Ignore taps to not go back here:
            onTap: () {},
            onDoubleTapDown: (details) => _doubleTapAt = details.globalPosition,
            onDoubleTap: _onDoubleTap,
            onLongPressStart: (details) =>
                _showMenu(details.globalPosition, touch: true),
            onSecondaryTapUp: (details) =>
                _showMenu(details.globalPosition, touch: false),
            child: MxcImage(
              key: ValueKey(event.eventId),
              event: event,
              fit: BoxFit.contain,
              isThumbnail: false,
              animated: true,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showMenu(Offset position, {required bool touch}) async {
    final l10n = L10n.of(context);
    final viewer = widget.viewer;
    final actions = <(_ImageAction, IconData, String)>[
      (_ImageAction.download, Icons.download_outlined, l10n.downloadFile),
      if (sCommCanCopyImage(widget.event))
        (_ImageAction.copy, Icons.copy_outlined, 'Copy image'),
      if (PlatformInfos.isMobile)
        (_ImageAction.share, Icons.adaptive.share_outlined, l10n.share),
      (_ImageAction.forward, Icons.forward_outlined, l10n.forward),
      (
        _ImageAction.zoom,
        _zoomed ? Icons.zoom_out_outlined : Icons.zoom_in_outlined,
        _zoomed ? 'Zoom out' : 'Zoom in',
      ),
    ];
    final _ImageAction? action;
    if (touch) {
      HapticFeedback.mediumImpact();
      action = await showModalBottomSheet<_ImageAction>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (value, icon, label) in actions)
                ListTile(
                  leading: Icon(icon),
                  title: Text(label),
                  onTap: () => Navigator.of(context).pop(value),
                ),
            ],
          ),
        ),
      );
    } else {
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()
              as RenderBox;
      action = await showMenu<_ImageAction>(
        context: context,
        position: RelativeRect.fromRect(
          overlay.globalToLocal(position) & const Size(1, 1),
          Offset.zero & overlay.size,
        ),
        items: [
          for (final (value, icon, label) in actions)
            PopupMenuItem(
              value: value,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon),
                  const SizedBox(width: 12),
                  Flexible(child: Text(label)),
                ],
              ),
            ),
        ],
      );
    }
    if (action == null || !mounted || !viewer.mounted) return;
    switch (action) {
      case _ImageAction.download:
        await widget.event.saveFile(viewer.context);
      case _ImageAction.copy:
        await sCommCopyImage(viewer.context, widget.event);
      case _ImageAction.share:
        await widget.event.shareFile(viewer.context);
      case _ImageAction.forward:
        viewer.forwardAction();
      case _ImageAction.zoom:
        _doubleTapAt = position;
        _onDoubleTap();
    }
  }
}

enum _ImageAction { download, copy, share, forward, zoom }

extension SCommBackClosesExtension on Widget {
  /// See [SCommBackCloses].
  Widget sCommBackCloses() => SCommBackCloses(child: this);
}
