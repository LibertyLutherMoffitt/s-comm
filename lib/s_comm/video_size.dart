// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

/// The size in MB to compress a phone video to: 25 MB for good quality,
/// less where the server's upload limit is smaller, with 10% to spare.
int sCommVideoTargetMb(int? maxUploadSize) {
  const preferred = 25;
  if (maxUploadSize == null) return preferred;
  final limitMb = maxUploadSize * 0.9 / (1024 * 1024);
  return max(1, min(preferred, limitMb.floor()));
}
