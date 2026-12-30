// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:video_player_media_kit/src/media_kit_video_player.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Plays videos on Linux and Windows, through libmpv.
///
/// The plugin reports everything libmpv logs as an error as the end of the
/// video, and a "!" then takes the place of the controls. libmpv also logs
/// errors that it gets around itself: without hardware decoding it says
/// "Could not open codec." and goes on in software. The plugin only reports
/// them once the video is ready, so none of them means it can't be played.
class SCommDesktopVideoPlayer extends MediaKitVideoPlayer {
  static void ensureInitialized() {
    VideoPlayerMediaKit.ensureInitialized(linux: true, windows: true);
    VideoPlayerPlatform.instance = SCommDesktopVideoPlayer();
  }

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) =>
      withoutErrors(super.videoEventsFor(textureId));

  static Stream<VideoEvent> withoutErrors(Stream<VideoEvent> events) =>
      events.handleError(
        (Object e) => Logs().w('s-comm: the video player reports', e),
      );
}
