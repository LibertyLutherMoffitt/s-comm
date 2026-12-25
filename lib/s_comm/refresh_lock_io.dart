// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Runs [action]. There are no tabs outside of a browser.
Future<void> oneTabAtATime(String name, Future<void> Function() action) =>
    action();
