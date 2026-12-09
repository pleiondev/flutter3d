/// The types every flutter3d package shares, below the plugin contract and
/// below the simulation.
///
/// * [Flutter3dException] and its four families, the root of everything the
///   engine throws, [DocumentFormatException], and the leaves every layer
///   shares: [ShaderCompileException] with its [ShaderDiagnostic]s,
///   [AssetNotFoundException], and [UnsupportedCapabilityException], the refusal of
///   a [Capability];
/// * [Unit] and [Quantity], a unit as a vector of dimension exponents and a
///   value that refuses to cross dimensions;
/// * the expression language: [parseExpression] into a typed [Expression]
///   whose units are checked as it is read, [CompiledExpression] to run it
///   the same to the bit everywhere, [ExpressionCodec] for the text a
///   document stores, and [ExpressionVisitor] for a translator;
/// * [WorldPosition], a place in the world in double precision, and
///   [LinearColor], the one colour type, with their crossings into
///   `vector_math`'s float32 vectors ([WorldPositionVector],
///   [Vector3Foundation], [Vector4Foundation], [LinearColorVector]);
/// * [Issue], [IssueSink] and [Severity], how a library reports what it
///   could not do and how much it matters;
/// * [BackendId], the one name a backend is matched by, which a plugin
///   manifest, a shader compiler's refusal and the device registry share;
/// * [LightType], the kinds of light a scene, a level, a project and a
///   model file place;
/// * [FormatSpec] and [FormatDocument], the envelope every JSON file the
///   engine writes starts with, and the migrations that lift an old one;
/// * [Registration], what every registry hands back, and [PlacedEvent],
///   the shape of an event that says where it happened;
/// * [Portable], the transcendental functions a step may call, the same bits
///   on every platform;
/// * [LogicalPoint], [LogicalSize] and [LogicalRect], a place, an extent and
///   a rectangle on a view in logical pixels, where Flutter has `Offset`,
///   `Size` and `Rect`;
/// * [ValueSignal] and [SettableSignal], a value that says when it changes,
///   where Flutter has `ValueListenable` and `ValueNotifier`.
///
/// **It depends on `vector_math` and nothing else**, so a package that reads
/// a file, throws, or speaks a position needs neither the plugin API nor the
/// physics. `docs/CONTRACTS.md` gives the units every one of these is in.
///
/// Until 1.0.0-rc.1 these lived in `flutter3d_plugin_api` (which still
/// re-exports the ones it had) and `flutter3d_physics` (the crossings and
/// [Portable]).
library;

export 'src/backend_id.dart';
export 'src/exceptions.dart';
export 'src/expressions.dart';
export 'src/formats.dart';
export 'src/issues.dart';
export 'src/light_type.dart';
export 'src/linear_color.dart';
export 'src/log.dart';
export 'src/logical_geometry.dart';
export 'src/material_parameters.dart';
export 'src/placed_event.dart';
export 'src/portable_math.dart';
export 'src/registration.dart';
export 'src/rigid_pose.dart';
export 'src/units.dart';
export 'src/value_signal.dart';
export 'src/vectors.dart';
export 'src/world_position.dart';
