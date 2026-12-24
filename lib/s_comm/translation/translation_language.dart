// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// The languages s-comm's translator works with. Any one can be translated
/// into any other.
enum TranslationLanguage {
  norwegian('nb', aliases: {'no'}),
  latin('la'),
  esperanto('eo'),
  german('de'),
  english('en');

  const TranslationLanguage(this.code, {this.aliases = const {}});

  /// BCP 47 language subtag, as engines expect it.
  final String code;

  /// Other subtags that mean this language. Engines differ in whether they
  /// call Bokmål `nb` or `no`. Nynorsk (`nn`) is a different written language
  /// and is deliberately not an alias.
  final Set<String> aliases;

  /// Parses a language code or locale tag such as `nb`, `no-NO`, `en_US` or
  /// `DE`. Returns null for anything that isn't one of our languages.
  static TranslationLanguage? fromCode(String tag) {
    final language = tag.trim().split(RegExp('[-_]')).first.toLowerCase();
    if (language.isEmpty) return null;
    for (final value in values) {
      if (value.code == language || value.aliases.contains(language)) {
        return value;
      }
    }
    return null;
  }
}

/// A translation direction, from [source] into [target].
class TranslationPair {
  const TranslationPair(this.source, this.target)
    : assert(source != target, 'source and target must differ');

  final TranslationLanguage source;
  final TranslationLanguage target;

  /// Every pair of two different languages (20 for five languages).
  static List<TranslationPair> get all => [
    for (final source in TranslationLanguage.values)
      for (final target in TranslationLanguage.values)
        if (source != target) TranslationPair(source, target),
  ];

  TranslationPair get reversed => TranslationPair(target, source);

  @override
  bool operator ==(Object other) =>
      other is TranslationPair &&
      other.source == source &&
      other.target == target;

  @override
  int get hashCode => Object.hash(source, target);

  @override
  String toString() => '${source.code}->${target.code}';
}
