import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show DocumentFormatException;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Level;

/// A game's own words, by key and by language: what its levels, cues and
/// labels say, in the player's language.
///
/// [Flutter3dGameLocalizations] is the engine's words — the settings panel,
/// the credits. This is the game's: `sign.welcome`, `door.locked`, the
/// caption of a footstep. A level, a cue or a label holds a key where it
/// would hold text, and the text is read through this table in the locale
/// Flutter resolved for the app.
///
/// **A key or the text itself.** [resolve] answers the words for a key the
/// table knows and the string unchanged otherwise, so a level written with
/// plain English still reads, and moving it to keys is one row at a time.
///
/// **Region, then language, then the table's own.** `pt_BR` reads its row,
/// else `pt`'s, else [fallback]'s, so a language the game does not ship
/// shows the fallback's words rather than its keys.
///
/// **Kept in the level that names them**, under its `strings` key —
/// `{"en": {"sign.welcome": "Welcome"}, "ru": {…}}` — which the level reader
/// keeps and writes back as a key it does not know ([inLevel]); or in a
/// file of the game's own, read with [GameStrings.fromJson]. [merged] lays
/// one over the other.
final class GameStrings {
  /// A table of [byLanguage] — a language tag (`en`, `pt_BR`) to its keys
  /// and words — falling back to [fallback]'s rows. Copied.
  GameStrings(
    Map<String, Map<String, String>> byLanguage, {
    this.fallback = 'en',
  }) : byLanguage = Map<String, Map<String, String>>.unmodifiable(
         <String, Map<String, String>>{
           for (final MapEntry(:key, :value) in byLanguage.entries)
             key: Map<String, String>.unmodifiable(value),
         },
       );

  /// The table [json] holds: an object of language tags, each an object of
  /// keys and their words. Throws a [FormatException] for anything else.
  factory GameStrings.fromJson(
    Map<String, Object?> json, {
    String fallback = 'en',
  }) => GameStrings(<String, Map<String, String>>{
    for (final MapEntry(:key, :value) in json.entries)
      key: switch (value) {
        final Map<Object?, Object?> rows => <String, String>{
          for (final MapEntry(key: k, value: v) in rows.entries)
            '$k': v is String
                ? v
                : throw DocumentFormatException(
                    'the words for "$k" in "$key" must be text, not $v',
                  ),
        },
        _ => throw DocumentFormatException(
          'a string table\'s "$key" must be an object of keys, not $value',
        ),
      },
  }, fallback: fallback);

  /// The table [level]'s document keeps under `strings`, or null when it
  /// keeps none.
  static GameStrings? inLevel(Level level, {String fallback = 'en'}) =>
      switch (level.unknown['strings']) {
        null => null,
        final Map<Object?, Object?> json => GameStrings.fromJson(
          <String, Object?>{
            for (final MapEntry(:key, :value) in json.entries) '$key': value,
          },
          fallback: fallback,
        ),
        final other => throw DocumentFormatException(
          'a level\'s "strings" must be an object of languages, not $other',
        ),
      };

  /// Each language's keys and words.
  final Map<String, Map<String, String>> byLanguage;

  /// The language whose rows answer when the one asked has none.
  final String fallback;

  /// The languages the table has rows for.
  Set<String> get languages => byLanguage.keys.toSet();

  /// The words for [keyOrText] in [locale], or [keyOrText] itself when no
  /// row of the region, the language or [fallback] has it.
  String resolve(String keyOrText, Locale locale) {
    final region = locale.countryCode;
    final tried = <String>[
      if (region != null && region.isNotEmpty) '${locale.languageCode}_$region',
      locale.languageCode,
      fallback,
    ];
    for (final tag in tried) {
      final words = byLanguage[tag]?[keyOrText];
      if (words != null) return words;
    }
    return keyOrText;
  }

  /// [resolve] in [locale], as a function: what a `CaptionTable` takes as
  /// its `translate`.
  String Function(String keyOrText) translatorFor(Locale locale) =>
      (String keyOrText) => resolve(keyOrText, locale);

  /// The keys [fallback] has and [language] does not, sorted: what a
  /// translator still owes.
  List<String> missingIn(String language) {
    final have = byLanguage[language] ?? const <String, String>{};
    return <String>[
      for (final key in byLanguage[fallback]?.keys ?? const <String>[])
        if (!have.containsKey(key)) key,
    ]..sort();
  }

  /// This table with [over]'s rows laid over it, language by language: a
  /// level's own words over the game's.
  GameStrings merged(GameStrings over) =>
      GameStrings(<String, Map<String, String>>{
        for (final tag in <String>{...byLanguage.keys, ...over.byLanguage.keys})
          tag: <String, String>{...?byLanguage[tag], ...?over.byLanguage[tag]},
      }, fallback: fallback);

  /// The table [context] is under, or null.
  static GameStrings? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GameStringsScope>()?.strings;

  /// [keyOrText] in the language of [context] — its [Localizations]' locale,
  /// the platform's without one — through the table it is under; itself
  /// when it is under none.
  static String textOf(BuildContext context, String keyOrText) {
    final strings = maybeOf(context);
    if (strings == null) return keyOrText;
    final locale =
        Localizations.maybeLocaleOf(context) ??
        PlatformDispatcher.instance.locale;
    return strings.resolve(keyOrText, locale);
  }
}

/// Puts a [GameStrings] over a subtree: the game's words for every
/// [GameText], cutscene subtitle and caption under it.
final class GameStringsScope extends InheritedWidget {
  /// [strings] over [child].
  const GameStringsScope({
    super.key,
    required this.strings,
    required super.child,
  });

  /// The game's words.
  final GameStrings strings;

  @override
  bool updateShouldNotify(GameStringsScope oldWidget) =>
      !identical(strings, oldWidget.strings);
}

/// A [Text] of a key or a text, read through the [GameStrings] it is under
/// in the app's language.
final class GameText extends StatelessWidget {
  /// [keyOrText] read through the table, drawn in [style].
  const GameText(
    this.keyOrText, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
  });

  /// A key of the table, or text shown as written.
  final String keyOrText;

  /// See [Text.style].
  final TextStyle? style;

  /// See [Text.textAlign].
  final TextAlign? textAlign;

  /// See [Text.maxLines].
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Text(
    GameStrings.textOf(context, keyOrText),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
  );
}
