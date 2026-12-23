// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:chewie/chewie.dart';
import 'package:fluffychat/s_comm/video_source.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// A video message that plays right where it is in the chat, like Element:
/// tap it and it plays inside its bubble, with the player's own controls,
/// including a button for full screen.
///
/// [idle] is the bubble as FluffyChat draws it (thumbnail and play
/// button); its tap calls the given `play`.
class SCommInlineVideo extends StatefulWidget {
  final Event event;
  final double width;
  final double height;
  final Widget Function(VoidCallback play) idle;

  const SCommInlineVideo({
    super.key,
    required this.event,
    required this.width,
    required this.height,
    required this.idle,
  });

  @override
  State<SCommInlineVideo> createState() => _SCommInlineVideoState();
}

class _SCommInlineVideoState extends State<SCommInlineVideo> {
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
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          color: Colors.black,
          width: widget.width,
          height: widget.height,
          child: Chewie(controller: chewie),
        ),
      );
    }
    final idle = widget.idle(_play);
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
