// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// For the app's list of licences.
void addRunLicenses() => LicenseRegistry.addLicense(() async* {
  for (final (names, file) in [
    (['Python'], 'LICENSES/Python-2.0.1.txt'),
    (['Lua'], 'assets/lua/LICENSE.txt'),
    (
      ['Wasmtime', 'browser_wasi_shim', 'wasi-libc'],
      'assets/python/LICENSE-wasmtime.txt',
    ),
  ]) {
    yield LicenseEntryWithLineBreaks(names, await rootBundle.loadString(file));
  }
});
