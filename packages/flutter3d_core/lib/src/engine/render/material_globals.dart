/// The values a material's `globals` block reads — version 5 of the
/// material language.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dFormatException;

import 'render_settings.dart' show RenderSettings, SettingsSlot;

/// What every material's `globals { … }` block reads for one frame, by the
/// name the block declares — version 5 of the material language.
///
/// **One value, every material.** A wind, a wetness, a season, the hour a
/// world is lit for: a value many materials read and the application sets
/// once a frame, rather than in each material's parameters. A material
/// declares the globals it reads, each with a default:
///
/// ```text
/// f3dmat 5
/// material Grass {
///   globals { float wind = 0.0; }
///   vertex { out world = world + vec3(wind * position.y, 0.0, 0.0); }
///   fragment { return vec4(albedo, alpha); }
/// }
/// ```
///
/// and the frame's settings carry the value:
///
/// ```dart
/// settings.withExtension(
///   MaterialGlobals.slot,
///   const MaterialGlobals(<String, List<double>>{'wind': <double>[0.4]}),
/// )
/// ```
///
/// A global the settings leave out reads the default the material declared.
/// A value is as many numbers as the global's type has components; a value
/// of another width is not bound, and the material reads its default.
final class MaterialGlobals {
  /// The globals [values], by name.
  const MaterialGlobals(this.values);

  /// Each global's value, by the name a `globals` block declares it under.
  final Map<String, List<double>> values;

  /// No globals: every material reads the defaults it declares.
  static const MaterialGlobals none = MaterialGlobals(
    <String, List<double>>{},
  );

  /// Where [RenderSettings] carries the frame's [MaterialGlobals], and a
  /// level's `renderSettings` section writes them, each global a list of
  /// numbers under its name.
  static const SettingsSlot<MaterialGlobals> slot =
      SettingsSlot<MaterialGlobals>(
        'flutter3d_core.materialGlobals',
        defaults: none,
        toJson: toJsonOf,
        fromJson: fromJsonOf,
      );

  /// These globals with [name] set to [value].
  MaterialGlobals withValue(String name, List<double> value) => MaterialGlobals(
    <String, List<double>>{...values, name: List<double>.unmodifiable(value)},
  );

  /// [globals] as JSON: each global's numbers under its name.
  static Object? toJsonOf(MaterialGlobals globals) => <String, Object?>{
    for (final MapEntry(:key, :value) in globals.values.entries) key: value,
  };

  /// The globals [json] holds, as [toJsonOf] writes them. Throws a
  /// [MaterialGlobalsFormatException] for anything else.
  static MaterialGlobals fromJsonOf(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const MaterialGlobalsFormatException(
        'material globals are an object',
      );
    }
    return MaterialGlobals(<String, List<double>>{
      for (final MapEntry(:key, :value) in json.entries)
        key: switch (value) {
          final List<Object?> numbers when numbers.every((n) => n is num) =>
            List<double>.unmodifiable(<double>[
              for (final n in numbers) (n! as num).toDouble(),
            ]),
          _ => throw MaterialGlobalsFormatException(
            'the material global "$key" is a list of numbers',
          ),
        },
    });
  }

  @override
  bool operator ==(Object other) {
    if (other is! MaterialGlobals || other.values.length != values.length) {
      return false;
    }
    for (final MapEntry(:key, :value) in values.entries) {
      final theirs = other.values[key];
      if (theirs == null || theirs.length != value.length) return false;
      for (var i = 0; i < value.length; i++) {
        if (theirs[i] != value[i]) return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(<Object>[
    for (final MapEntry(:key, :value) in values.entries)
      Object.hash(key, Object.hashAll(value)),
  ]);

  @override
  String toString() => 'MaterialGlobals($values)';
}

/// Material globals written as JSON that [MaterialGlobals.fromJsonOf]
/// cannot read: not an object, or a global that is not a list of numbers.
final class MaterialGlobalsFormatException extends Flutter3dFormatException {
  /// A refusal whose [message] says what in the JSON is wrong.
  const MaterialGlobalsFormatException(this.message);

  @override
  final String message;

  @override
  String toString() => 'MaterialGlobalsFormatException: $message';
}
