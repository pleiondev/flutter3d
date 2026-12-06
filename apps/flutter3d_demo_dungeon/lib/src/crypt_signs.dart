/// What the crypt says in words: a sign over every locked door naming the
/// key it wants, one over the way out, and a caption for a footstep the
/// player cannot see, in English or Russian as the app is set.
///
/// **Words from one table** ([cryptStrings]), so a sign and a caption are
/// translated in the same place, and the signs are said again when the
/// app's language changes (`GameLabels`). The signs stand in the scene as
/// text the camera reads (`TextNode`); the captions are lines over the
/// game (`GameplayCaptions`), for a player who cannot hear which way the
/// monster is.
library;

import 'dart:ui' show Locale;

import 'package:flutter3d/flutter3d.dart'
    show
        BillboardMode,
        LinearColor,
        SceneNode,
        TextAtlas,
        TextNode,
        TextNodeStyle,
        WorldPosition,
        WorldPositionVector;
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart'
    show GameLabels, GameStrings;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Level;
import 'package:vector_math/vector_math.dart';

import 'fixture_looks.dart';

/// The crypt's words, by key, in each language it is played in.
final GameStrings cryptStrings = GameStrings(<String, Map<String, String>>{
  'en': <String, String>{
    'sign.exit': 'Way out',
    'sign.door.brass': 'Brass key',
    'sign.door.iron': 'Iron key',
    'sign.door.blue': 'Blue key',
    'sign.door.red': 'Red key',
    'sign.door.yellow': 'Yellow key',
    'caption.footsteps.ahead': '[Footsteps ahead]',
    'caption.footsteps.behind': '[Footsteps behind you]',
    'caption.footsteps.left': '[Footsteps to the left]',
    'caption.footsteps.right': '[Footsteps to the right]',
    'caption.shot.ahead': '[Gunshot ahead]',
    'caption.shot.behind': '[Gunshot behind you]',
    'caption.shot.left': '[Gunshot to the left]',
    'caption.shot.right': '[Gunshot to the right]',
  },
  'ru': <String, String>{
    'sign.exit': 'Выход',
    'sign.door.brass': 'Латунный ключ',
    'sign.door.iron': 'Железный ключ',
    'sign.door.blue': 'Синий ключ',
    'sign.door.red': 'Красный ключ',
    'sign.door.yellow': 'Жёлтый ключ',
    'caption.footsteps.ahead': '[Шаги впереди]',
    'caption.footsteps.behind': '[Шаги за спиной]',
    'caption.footsteps.left': '[Шаги слева]',
    'caption.footsteps.right': '[Шаги справа]',
    'caption.shot.ahead': '[Выстрел впереди]',
    'caption.shot.behind': '[Выстрел за спиной]',
    'caption.shot.left': '[Выстрел слева]',
    'caption.shot.right': '[Выстрел справа]',
  },
});

/// One sign: what it says, where it hangs, and in what colour.
typedef CryptSign = ({String key, Vector3 at, LinearColor color});

/// The signs of [level]: over each door that wants a key, at its lintel in
/// the key's colour, and over the exit.
List<CryptSign> signsFor(Level level) => <CryptSign>[
  for (final entity in level.entities)
    if ((entity.type, entity.string('key')) case ('door', final String key))
      (
        key: 'sign.door.$key',
        at: entity.position.toVector3Relative(WorldPosition.origin)
          ..y += _halfHeight(entity.properties['size']) + 0.35,
        color:
            DungeonFixtures.keyColours[key] ??
            LinearColor.fromSrgb(0.9, 0.85, 0.7),
      )
    else if (entity.type == 'exit')
      (
        key: 'sign.exit',
        at: entity.position.toVector3Relative(WorldPosition.origin)..y += 1.6,
        color: LinearColor.fromSrgb(0.45, 0.95, 0.55),
      ),
];

/// Half the height of a door whose size is [size], `[x, y, z]`; a door of
/// the default two and a half metres when it says none.
double _halfHeight(Object? size) => switch (size) {
  [_, final num y, _] => y * 0.5,
  _ => 1.25,
};

/// The signs of one level, standing in its scene and said in the app's
/// language.
final class CryptSigns {
  CryptSigns._(this.labels, this.nodes);

  /// [level]'s signs drawn from [atlas], in [locale]'s words from
  /// [strings]; every label drawn before this completes.
  ///
  /// **A table per level**, because a `GameLabels` that has applied a
  /// language sets a new label's words at once, which an atlas that answers
  /// later (the platform's text engine) refuses: each level's labels are
  /// added first and then said, through [relocale].
  static Future<CryptSigns> load({
    required TextAtlas atlas,
    required Level level,
    required Locale locale,
    GameStrings? strings,
  }) async {
    final table = strings ?? cryptStrings;
    final labels = GameLabels(table);
    final nodes = <TextNode>[];
    for (final sign in signsFor(level)) {
      final node = await TextNode.load(
        atlas: atlas,
        text: table.resolve(sign.key, locale),
        style: const TextNodeStyle(fontSize: 48.0),
        color: sign.color,
        size: 0.24,
        mode: BillboardMode.screen,
        name: sign.key,
      );
      node.setPositionFrom(sign.at);
      labels.add(node, sign.key);
      nodes.add(node);
    }
    return CryptSigns._(labels, List<TextNode>.unmodifiable(nodes));
  }

  /// What each sign says, by key, in the language last applied.
  final GameLabels labels;

  /// The signs, in the level's order.
  final List<TextNode> nodes;

  /// Every sign under [parent].
  void addTo(SceneNode parent) {
    for (final node in nodes) {
      parent.add(node);
    }
  }

  /// Every sign out of its scene.
  void remove() {
    for (final node in nodes) {
      node.removeFromParent();
    }
  }

  /// Every sign said again in [locale].
  Future<void> relocale(Locale locale) => labels.applyLater(locale);
}

/// The key of the caption for a gunshot at [at], by the same reckoning as
/// [footstepCaptionKey]: ahead, behind, to the left or to the right of a
/// player at [eye] facing [forward] with [right] to their right.
String shotCaptionKey(
  Vector3 eye,
  Vector3 forward,
  Vector3 right,
  Vector3 at,
) => footstepCaptionKey(
  eye,
  forward,
  right,
  at,
).replaceFirst('caption.footsteps.', 'caption.shot.');

/// The key of the caption for a footstep at [at], heard by a player at
/// [eye] facing [forward] with [right] to their right: ahead, behind, to
/// the left or to the right, whichever the step is most nearly.
String footstepCaptionKey(
  Vector3 eye,
  Vector3 forward,
  Vector3 right,
  Vector3 at,
) {
  final toward = at - eye;
  final ahead = toward.dot(forward);
  final aside = toward.dot(right);
  if (ahead.abs() >= aside.abs()) {
    return ahead >= 0.0
        ? 'caption.footsteps.ahead'
        : 'caption.footsteps.behind';
  }
  return aside >= 0.0 ? 'caption.footsteps.right' : 'caption.footsteps.left';
}
