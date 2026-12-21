// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// s-comm's own version: the FluffyChat version it's based on plus our
/// release number, e.g. `2.12.0-scomm.1`. The release workflow passes it in
/// with `--dart-define=SCOMM_VERSION=...`; dev and Nix builds leave it empty.
const String sCommBuildVersion = String.fromEnvironment('SCOMM_VERSION');

/// A version like `2.12.0`, `v2.12.0-scomm.3` or `2.12.0+3582`, parsed so
/// two can be compared. A plain FluffyChat version counts as s-comm release 0.
class SCommVersion implements Comparable<SCommVersion> {
  final List<int> numbers;
  final int release;

  const SCommVersion(this.numbers, this.release);

  static final _pattern = RegExp(
    r'^v?(\d+(?:\.\d+)*)(?:-scomm\.(\d+))?(?:\+.*)?$',
  );

  static SCommVersion? tryParse(String input) {
    final match = _pattern.firstMatch(input.trim());
    if (match == null) return null;
    return SCommVersion(
      match.group(1)!.split('.').map(int.parse).toList(),
      int.tryParse(match.group(2) ?? '') ?? 0,
    );
  }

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
    return release.compareTo(other.release);
  }

  bool operator >(SCommVersion other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is SCommVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(Object.hashAll(numbers), release);

  @override
  String toString() =>
      '${numbers.join('.')}${release == 0 ? '' : '-scomm.$release'}';
}
