// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

/// Browsers share a tab's sound themselves; this is never called there.
rtc.MediaStream localStreamFromMap(Map<Object?, Object?> response) =>
    throw UnsupportedError('No app sound in browsers');
