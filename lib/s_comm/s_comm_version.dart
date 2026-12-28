// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// s-comm's own version, separate from FluffyChat's, e.g. `0.1.0`, or
/// `0.2.1-unstable.3` for an unstable build. The
/// release workflow passes it in with `--dart-define=SCOMM_VERSION=...`; dev
/// and Nix builds leave it empty.
const String sCommBuildVersion = String.fromEnvironment('SCOMM_VERSION');

/// The commit a dev build was made from: passed in by the build workflow
/// (`SCOMM_COMMIT`) or by Nix (`SCOMM_NIX_REV`). Empty for releases and
/// local builds.
const String sCommBuildCommit = String.fromEnvironment(
  'SCOMM_COMMIT',
  defaultValue: String.fromEnvironment('SCOMM_NIX_REV'),
);

/// The FluffyChat version this build is based on, from pubspec.yaml. Empty
/// when the build didn't pass it in (Nix): the app version is then
/// FluffyChat's anyway.
const String sCommFluffyChatVersion = String.fromEnvironment(
  'SCOMM_FLUFFYCHAT_VERSION',
);

/// `FluffyChat 2.12.0`, or just `FluffyChat` when the build didn't say which.
String get sCommBasedOn => sCommFluffyChatVersion.isEmpty
    ? 'FluffyChat'
    : 'FluffyChat $sCommFluffyChatVersion';

/// A version like `0.1.0`, `v1.2.3`, `0.1.0+1000100` or an unstable build's
/// `v0.2.1-unstable.3`, parsed so two can be compared.
///
/// An unstable build counts toward the release it leads up to: 0.2.1-unstable.3
/// comes after 0.2.0 and 0.2.1-unstable.2, and before 0.2.1.
class SCommVersion implements Comparable<SCommVersion> {
  final List<int> numbers;

  /// The number of an unstable build, e.g. 3 in `0.2.1-unstable.3`. Null for
  /// a release.
  final int? unstable;

  const SCommVersion(this.numbers, [this.unstable]);

  static final _pattern = RegExp(
    r'^v?(\d+(?:\.\d+)*)(?:-unstable\.(\d+))?(?:\+.*)?$',
  );

  static SCommVersion? tryParse(String input) {
    final match = _pattern.firstMatch(input.trim());
    if (match == null) return null;
    final unstable = match.group(2);
    return SCommVersion(
      match.group(1)!.split('.').map(int.parse).toList(),
      unstable == null ? null : int.parse(unstable),
    );
  }

  bool get isUnstable => unstable != null;

  @override
  int compareTo(SCommVersion other) {
    final length = numbers.length > other.numbers.length
        ? numbers.length
        : other.numbers.length;
    for (var i = 0; i < length; i++) {
      final a = i < numbers.length ? numbers[i] : 0;
      final b = i < other.numbers.length ? other.numbers[i] : 0;
      if (a != b) return a.compareTo(b);
    }
    final a = unstable, b = other.unstable;
    if (a == b) return 0;
    // The release comes after all of its unstable builds.
    if (a == null) return 1;
    if (b == null) return -1;
    return a.compareTo(b);
  }

  bool operator >(SCommVersion other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is SCommVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(
      numbers.reversed.skipWhile((number) => number == 0).toList().reversed,
    ),
    unstable,
  );

  @override
  String toString() =>
      '${numbers.join('.')}${unstable == null ? '' : '-unstable.$unstable'}';
}
