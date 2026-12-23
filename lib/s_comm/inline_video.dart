// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:chewie/chewie.dart';
import 'package:fluffychat/s_comm/video_source.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// A video message that plays right where it is in the chat, like Element:
/// tap it and it plays inside its bubble, with the player's own controls,
/// including a button for full screen.
///
/// [child] is the bubble as FluffyChat draws it (thumbnail and play
/// button); a tap on it plays the video here instead of opening the viewer.
/// Where no player works, FluffyChat's own tap (download) is left as is.
class SCommInlineVideo extends StatefulWidget {
  final Event event;
  final double width;
  final double height;
  final Widget child;

  const SCommInlineVideo({
    super.key,
    required this.event,
    required this.width,
    required this.height,
    required this.child,
  });

  @override
  State<SCommInlineVideo> createState() => _SCommInlineVideoState();
}

class _SCommInlineVideoState extends State<SCommInlineVideo> {
  static const _minWidth = 340.0;
  static const _maxHeight = 480.0;

  SCommVideoSource? _source;
  ChewieController? _chewie;
  bool _loading = false;
  double? _progress;

  Future<void> _play() async {
    if (_loading || _chewie != null) return;
    setState(() {
      _loading = true;
      _progress = null;
    });
    try {
      final source = await SCommVideoSource.load(
        widget.event,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) {
        source.dispose();
        return;
      }
      _source = source;
      await source.controller.initialize();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _chewie = ChewieController(
          videoPlayerController: source.controller,
          autoPlay: true,
          looping: false,
          allowFullScreen: true,
          showControlsOnInitialize: false,
          aspectRatio: source.controller.value.aspectRatio > 0
              ? source.controller.value.aspectRatio
              : widget.width / widget.height,
        );
      });
    } catch (e) {
      Logs().w('s-comm: unable to play video', e);
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toLocalizedString(context))));
    }
  }

  @override
  void dispose() {
    _chewie?.dispose();
    _source?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chewie = _chewie;
    if (chewie != null) {
      // The player's control bar needs room for play, volume, time,
      // settings and full screen. A small or tall video's thumbnail is too
      // narrow for it and cut the full screen button off, so the player is
      // at least [_minWidth] wide (the video is letterboxed inside).
      return LayoutBuilder(
        builder: (context, constraints) {
          final aspect = chewie.aspectRatio ?? widget.width / widget.height;
          var width = max(widget.width, _minWidth);
          if (constraints.hasBoundedWidth) {
            width = min(width, constraints.maxWidth);
          }
          final height = max(widget.height, min(width / aspect, _maxHeight));
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              color: Colors.black,
              width: width,
              height: height,
              // Chewie sizes its controls by the window's shape, not the
              // space it has, which pushed the control bar (and its full
              // screen button) out of the bubble. Tell it the bubble is the
              // window.
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(size: Size(width, height)),
                child: Chewie(controller: chewie),
              ),
            ),
          );
        },
      );
    }
    if (!PlatformInfos.supportsVideoPlayer) return widget.child;
    final idle = Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _play,
            ),
          ),
        ),
      ],
    );
    if (!_loading) return idle;
    return Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(child: idle),
        SizedBox(
          width: 48,
          height: 48,
          child: CircularProgressIndicator(
            value: _progress,
            strokeWidth: 4,
            backgroundColor: Colors.black45,
          ),
        ),
      ],
    );
  }
}

extension SCommInlineVideoExtension on Widget {
  /// See [SCommInlineVideo].
  Widget sCommInlineVideo(Event event, double width, double height) =>
      SCommInlineVideo(event: event, width: width, height: height, child: this);
}
