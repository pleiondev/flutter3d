import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter3d_audio_core/flutter3d_audio_core.dart'
    show Heard, SoundDef;

/// Which sounds a game captions, and in what words: a footstep is
/// `[Footsteps]`, a door is `[A door creaks]`.
///
/// **Keyed by the sound's name**, the one a `SoundDef` is declared with, so
/// the table is beside the sound bank and a cue sheet that decides what a
/// step sounds like decides what it says with no second table of events.
/// A sound with no row is not captioned: wind, a hum, what is only colour.
///
/// [translate] reads each row's words through the game's strings, so a
/// row may hold a key (`caption.footsteps`) and the line is in the player's
/// language; without it the words are the row's own.
final class CaptionTable {
  /// A table from a sound's name to its caption, each read through
  /// [translate] when given. [bySound] is copied.
  CaptionTable(Map<String, String> bySound, {this.translate})
    : bySound = Map<String, String>.unmodifiable(bySound);

  /// The rows: a sound's name, and its caption or the key of it.
  final Map<String, String> bySound;

  /// What reads a row's words in the player's language, or null for the
  /// words as written.
  final String Function(String words)? translate;

  /// The caption for [sound], or null when it has none.
  String? captionOf(SoundDef sound) {
    final words = bySound[sound.name];
    if (words == null) return null;
    return translate?.call(words) ?? words;
  }

  /// What [heard] sounds like as one line: each caption once, in the order
  /// first heard, joined by a space; null when nothing in it is captioned.
  String? sentenceFor(Iterable<Heard> heard) {
    final captions = <String>{for (final one in heard) ?captionOf(one.sound)};
    return captions.isEmpty ? null : captions.join(' ');
  }
}

/// One line of a [CaptionLog]: its words and the step it was last said at.
final class Caption {
  /// [text], said at [step].
  const Caption(this.text, {required this.step});

  /// The words shown.
  final String text;

  /// The step it was last said at, which its hold runs from.
  final int step;

  @override
  bool operator ==(Object other) =>
      other is Caption && other.text == text && other.step == step;

  @override
  int get hashCode => Object.hash(text, step);

  @override
  String toString() => 'Caption($text @ $step)';
}

/// The captions on screen now: added as the game says them, dropped when
/// their hold is over.
///
/// **Held by step, not by clock**, as `SpokenEvents` keeps its quiet, so a
/// replay shows the same lines at the same steps and a paused game keeps
/// its captions up. A game calls [advance] with each step it runs; a step
/// behind the newest line (a scrub back) clears what was ahead of it.
///
/// The same line said again while it shows is held longer rather than
/// shown twice. At most [maxLines] show, the newest kept.
///
/// What a caption widget listens to: it tells its listeners when the lines
/// change.
final class CaptionLog extends ChangeNotifier {
  /// A log holding each line for [holdSteps] steps, at most [maxLines] at
  /// once.
  CaptionLog({this.holdSteps = 180, this.maxLines = 3})
    : assert(holdSteps > 0),
      assert(maxLines > 0);

  /// How many steps a line shows after it was last said.
  final int holdSteps;

  /// The most lines shown at once.
  final int maxLines;

  final List<Caption> _lines = <Caption>[];

  /// The lines showing, oldest first.
  List<Caption> get lines => List<Caption>.unmodifiable(_lines);

  /// Shows [text], said at [step]: a new line at the bottom, or the line
  /// already showing with the same words moved there and held from [step].
  void add(String text, {required int step}) {
    if (text.isEmpty) return;
    _lines
      ..removeWhere((line) => line.text == text)
      ..add(Caption(text, step: step));
    if (_lines.length > maxLines) {
      _lines.removeRange(0, _lines.length - maxLines);
    }
    notifyListeners();
  }

  /// Drops the lines whose hold is over at [step], and those said after it.
  void advance(int step) {
    final before = _lines.length;
    _lines.removeWhere(
      (line) => line.step > step || step - line.step >= holdSteps,
    );
    if (_lines.length != before) notifyListeners();
  }

  /// Drops every line.
  void clear() {
    if (_lines.isEmpty) return;
    _lines.clear();
    notifyListeners();
  }
}
