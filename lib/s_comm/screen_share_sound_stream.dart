// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
// ignore: implementation_imports
import 'package:flutter_webrtc/src/native/media_stream_impl.dart';

/// A local stream that flutter_webrtc's native code described, as
/// getDisplayMedia does.
rtc.MediaStream localStreamFromMap(Map<dynamic, dynamic> response) =>
    MediaStreamNative(response['streamId'] as String, 'local')..setMediaTracks(
      response['audioTracks'] as List<dynamic>? ?? const [],
      response['videoTracks'] as List<dynamic>? ?? const [],
    );
