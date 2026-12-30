// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';

/// Only the web build has a browser clipboard; see copy_image_web.dart.
Future<void> sCommCopyPngOnWeb(Future<Uint8List> png) =>
    throw UnsupportedError('Only on the web');
