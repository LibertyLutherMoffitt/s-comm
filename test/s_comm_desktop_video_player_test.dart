// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/desktop_video_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  test('an error libmpv got around does not end the video', () async {
    final player = StreamController<VideoEvent>();
    final seen = <VideoEventType>[];
    final errors = <Object>[];
    final done = SCommDesktopVideoPlayer.withoutErrors(player.stream)
        .listen((e) => seen.add(e.eventType), onError: errors.add)
        .asFuture<void>();
    player
      ..add(VideoEvent(eventType: VideoEventType.initialized))
      ..addError(PlatformException(code: '', message: 'Could not open codec.'))
      ..add(VideoEvent(eventType: VideoEventType.completed));
    unawaited(player.close());
    await done;
    expect(seen, [VideoEventType.initialized, VideoEventType.completed]);
    expect(errors, isEmpty);
  });
}
