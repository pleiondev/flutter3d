import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LightType, WorldPosition;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:vector_math/vector_math.dart';

import 'json_reader.dart';
import 'json_write_through.dart';
import 'level_format_exception.dart';
import 'level_ids.dart';

/// A light placed by the level rather than by the renderer.
final class LevelLight {
  /// A light of [type] (point by default) at [position] (the world origin
  /// when null), pointing along [direction] (down by default, copied).
  /// [intensity] null is [defaultIntensityFor] the type, [castsShadow] null
  /// casts for a directional light only, and a null [id] is derived.
  LevelLight({
    String? id,
    this.type = LightType.point,
    WorldPosition? position,
    Vector3? direction,
    this.color = LinearColor.white,
    double? intensity,
    this.range = 0.0,
    bool? castsShadow,
    this.name,
    Map<String, Object?> source = const <String, Object?>{},
  }) : intensity = intensity ?? defaultIntensityFor(type),
       castsShadow = castsShadow ?? type == LightType.directional,
       position = position ?? WorldPosition.origin,
       direction = direction?.clone() ?? Vector3(0.0, -1.0, 0.0),
       // ignore: prefer_initializing_formals
       _source = source,
       id =
           id ??
           LevelIds.derive(<Object?>[
             'light',
             type.base.name,
             name,
             asFloat32(position?.x ?? 0.0),
             asFloat32(position?.y ?? 0.0),
             asFloat32(position?.z ?? 0.0),
           ]);

  /// Reads a light from its level row, keeping the row for [toJson].
  /// Throws a [LevelFormatException] for an unknown type or an `id` that is
  /// not text.
  factory LevelLight.fromJson(Map<String, Object?> json) {
    final word = json.textOrNull('type');
    final type = word == null
        ? LightType.point
        : LightType.byName(word) ??
              (throw LevelFormatException(
                'unknown light type "$word"; expected one of '
                '${LightType.values.map((LightType t) => t.name).join(', ')}',
              ));
    final id = json['id'];
    if (id != null && (id is! String || id.isEmpty)) {
      throw LevelFormatException('a light\'s "id" must be text, not $id');
    }
    return LevelLight(
      id: id as String?,
      type: type,
      position: json.worldPosition('at', fallback: WorldPosition.origin),
      direction: json.vector3('direction', fallback: Vector3(0.0, -1.0, 0.0)),
      color: json.linearColor('color', fallback: LinearColor.white),
      intensity: json.numberOr('intensity', absentIntensity),
      range: json.numberOr('range', 0.0),
      castsShadow: json.flagOr(
        'castsShadow',
        fallback: type == LightType.directional,
      ),
      name: json.textOrNull('name'),
      source: json,
    );
  }

  /// The document this light was read from. See [writeThrough].
  final Map<String, Object?> _source;

  /// What this light is called by the editor and by tools. See [LevelIds].
  final String id;

  /// What shape of light it is: point, spot, directional, or a plugin's
  /// kind written as the built-in shape it is lit as.
  final LightType type;

  /// Where a point or spot light stands, in world space: a [WorldPosition],
  /// in doubles, as the level file holds it.
  final WorldPosition position;

  /// Which way a spot or directional light points, in the level's frame;
  /// down unless the document says otherwise.
  final Vector3 direction;

  /// The light's colour, in linear light. Its brightness is [intensity]'s:
  /// white is `LinearColor.white`, and a colour brighter than white is a
  /// strength written in the wrong field.
  final LinearColor color;

  /// The light's strength: candela for a point or spot light, lux for a
  /// directional one — what the renderer's `LightNode.intensity` takes, with
  /// nothing in between.
  ///
  /// **Photometric since format 5.** A document of version 4 or older wrote
  /// a pre-1.0 unitless multiple, and is lifted by multiplying it by that
  /// unit (`π × 1843.2`, about 5 790.6), so every saved level draws as
  /// bright as it did.
  final double intensity;

  /// The strength a level document means by a light row with no
  /// `intensity`, in candela or lux: one pre-1.0 unit, so a light a
  /// document left at its default keeps the brightness it had across the
  /// lift. The file's constant, read and written by [toJson]; a light made
  /// in code takes [defaultIntensityFor] its type.
  static const double absentIntensity = 5790.583578; // π × 1843.2

  /// What a directional light made without an intensity shines with, in
  /// lux: 15 000, the sun through a thin haze, as the renderer's
  /// `LightNode.sunIlluminance`.
  static const double sunIlluminance = 15000.0;

  /// The flux any other light made without an intensity puts out, in
  /// lumens: an ordinary household bulb's 800, as the renderer's
  /// `LightNode.lampLumens`.
  static const double lampLumens = 800.0;

  /// A point light's [lampLumens] over the whole sphere, in candela: about
  /// 63.7, the intensity a point light made without one shines with.
  static const double lampIntensity = lampLumens / (4.0 * math.pi);

  /// The intensity a light of [type] is made with when none is given, the
  /// renderer's `LightNode.defaultIntensityFor` for the cone a level's spot
  /// light is drawn with: [sunIlluminance] lux for a directional light, and
  /// [lampLumens] in candela over the solid angle any other covers (about
  /// 63.7 cd for a point lamp). A plugin's own type takes its base's.
  static double defaultIntensityFor(LightType type) => switch (type.base) {
    LightType.directional => sunIlluminance,
    // The solid angle of the quarter-turn cone a level's spot light is
    // drawn with, `2π(1 − cos π/4)`, written out: a step asks no machine's
    // libm for a cosine.
    LightType.spot => lampLumens / 1.84030236902122,
    // One face, Lambertian: the flux is π times the axial candela.
    LightType.area => lampLumens / math.pi,
    _ => lampIntensity,
  };

  /// How far a point or spot light reaches, in metres; zero is unbounded.
  final double range;

  /// Whether this light is a candidate for a shadow map.
  ///
  /// A request, not a promise: shadows cost six passes per light, so the
  /// renderer grants it to the nearest couple and ignores the rest.
  ///
  /// **Absent, it depends on the type: true for a directional light, false
  /// for the others.** That is what a level has always drawn. The renderer
  /// used to cast the sun whatever this said and read the flag only for point
  /// and spot lights, so a level that never named it got a sun shadow and no
  /// torch shadows. The renderer reads it for the sun as well now, and this
  /// default keeps every existing level's picture.
  final bool castsShadow;

  /// What other entities call this light, a light fixture among them;
  /// null for none.
  final String? name;

  /// This light under another [id], everything else as it is.
  LevelLight withId(String id) =>
      LevelLight.fromJson(<String, Object?>{...toJson(), 'id': id});

  /// This light as a level row, written through the row it was read from.
  Map<String, Object?> toJson() => writeThrough(_source, <WriteThroughField>[
    WriteThroughField('id', id),
    WriteThroughField(
      'type',
      // A plugin's own kind is written as the built-in shape it is lit as:
      // a level names no plugin.
      type.base.name,
      whenAbsent: type != LightType.point,
    ),
    WriteThroughField(
      'at',
      position.toJson(),
      whenAbsent: position != WorldPosition.origin,
      exact: true,
    ),
    WriteThroughField(
      'direction',
      direction.toJson(),
      whenAbsent: type != LightType.point,
    ),
    WriteThroughField(
      'color',
      color.toJson(),
      whenAbsent: color != LinearColor.white,
    ),
    WriteThroughField(
      'intensity',
      intensity,
      whenAbsent: intensity != absentIntensity,
    ),
    WriteThroughField('range', range, whenAbsent: range != 0.0),
    WriteThroughField(
      'castsShadow',
      castsShadow,
      whenAbsent: castsShadow != (type == LightType.directional),
    ),
    WriteThroughField('name', name, whenAbsent: name != null),
  ]);
}
