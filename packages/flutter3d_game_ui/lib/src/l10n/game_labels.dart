import 'dart:async' show unawaited;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_core/flutter3d_core.dart' show TextNode;

import 'game_strings.dart';

/// Labels in the scene that say a key of a [GameStrings] table, said again
/// in the player's language whenever it changes.
///
/// [GameText] is the same for a widget; a [TextNode] lives in the scene,
/// out of reach of the widget tree's locale, so something has to remember
/// which key each label says and tell it the words again. A sign that says
/// `sign.welcome` is added once, and every [apply] after that sets its text
/// to the words for that key in the locale applied, or to the key itself
/// when no row has it, as [GameStrings.resolve] answers.
///
///     final labels = GameLabels(strings)..add(sign, 'sign.welcome');
///     labels.applyIn(context); // in didChangeDependencies
final class GameLabels {
  /// Labels read through [strings].
  GameLabels(this._strings);

  GameStrings _strings;
  final Map<TextNode, String> _keys = <TextNode, String>{};
  Locale? _locale;

  /// Whether the locale was last applied through [applyLater]: the atlas's
  /// rasteriser answers later, so a label added or re-read afterwards is
  /// set with `TextNode.setText` too. Setting its text at once there asks
  /// the atlas for a run it does not have yet, which it refuses.
  bool _answersLater = false;

  /// The table every label is read through.
  GameStrings get strings => _strings;

  /// Reads every label through [table] from now on, said again at once in
  /// the locale last applied: a level's own words laid over the game's.
  set strings(GameStrings table) {
    _strings = table;
    if (_locale case final locale?) {
      _answersLater ? unawaited(applyLater(locale)) : apply(locale);
    }
  }

  /// The locale last applied, or null before the first [apply].
  Locale? get locale => _locale;

  /// The labels held, each to the key or text it says.
  Map<TextNode, String> get labels => Map<TextNode, String>.unmodifiable(_keys);

  /// [node] said as [keyOrText] from now on; in the words of the locale
  /// last applied at once, when there is one.
  void add(TextNode node, String keyOrText) {
    _keys[node] = keyOrText;
    if (_locale case final locale?) {
      final words = _strings.resolve(keyOrText, locale);
      _answersLater ? unawaited(node.setText(words)) : node.text = words;
    }
  }

  /// Lets go of [node], which keeps saying what it said last.
  void remove(TextNode node) => _keys.remove(node);

  /// Every label said in [locale]: region, then language, then the table's
  /// fallback, as [GameStrings.resolve] reads them.
  ///
  /// For an atlas whose rasteriser answers at once, a software one or a
  /// test's. Flutter's text engine answers later; use [applyLater] there.
  void apply(Locale locale) {
    _locale = locale;
    _answersLater = false;
    for (final MapEntry(key: node, value: keyOrText) in _keys.entries) {
      node.text = _strings.resolve(keyOrText, locale);
    }
  }

  /// [apply] for an atlas whose rasteriser answers later: each label keeps
  /// its old words until the new ones are drawn.
  Future<void> applyLater(Locale locale) async {
    _locale = locale;
    _answersLater = true;
    await Future.wait(<Future<void>>[
      for (final MapEntry(key: node, value: keyOrText) in _keys.entries)
        node.setText(_strings.resolve(keyOrText, locale)),
    ]);
  }

  /// [apply] in the language of [context]: its [Localizations]' locale,
  /// the platform's without one. For a game's widget that holds the labels
  /// and re-texts them from `didChangeDependencies` when the app's locale
  /// changes.
  void applyIn(BuildContext context) => apply(
    Localizations.maybeLocaleOf(context) ?? PlatformDispatcher.instance.locale,
  );
}
