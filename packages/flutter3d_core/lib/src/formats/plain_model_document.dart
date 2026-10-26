import 'animation/animation_clip.dart';
import 'model_document.dart';

/// A [ModelDocument] assembled by hand, from plain lists.
///
/// **The one fake every writer's test needs, so there is one of it.** A test
/// of a writer wants a document that came from nowhere in particular — no
/// decoder, no file — and before this each writer's test file declared its own
/// private `_Document` doing exactly that, field for field the same as the
/// next one's. Two copies of a class are two places a third field can be added
/// to one and forgotten in the other.
///
/// [nodes] defaults to empty rather than to [ModelDocument]'s own "one node per
/// surface" fallback, so a document built here has exactly the fields it was
/// given and nothing a later change to that fallback could move underneath a
/// test that never asked for it. A test of the fallback itself constructs
/// [ModelDocument] some other way.
///
/// **A second, real use: rebuilding a document with one field changed.**
/// `flutter3d_build`'s converter (`ap-07`) reads every field off a decoded
/// document and rebuilds one with [images] alone re-encoded to a compressed
/// format — every other decoder-specific override (a real node hierarchy, a
/// skin) already resolved to a plain value by the time it is read, so
/// copying the values rather than wrapping the original loses nothing and
/// needs no decorator that forwards every current and future getter.
final class PlainModelDocument extends ModelDocument {
  /// A document of exactly the fields given; every list not given is empty
  /// and [asset] null.
  const PlainModelDocument({
    this.surfaces = const <ModelSurface>[],
    this.materials = const <SurfaceMaterial>[],
    this.images = const <EncodedImage>[],
    this.nodes = const <ModelNode>[],
    this.animations = const <AnimationClip>[],
    this.skins = const <ModelSkin>[],
    this.lights = const <ModelLight>[],
    this.cameras = const <ModelCamera>[],
    this.warnings = const <String>[],
    this.asset,
    this.variants = const <String>[],
    this.lines = const <ModelLines>[],
  });

  @override
  final List<ModelSurface> surfaces;

  @override
  final List<SurfaceMaterial> materials;

  @override
  final List<EncodedImage> images;

  @override
  final List<ModelNode> nodes;

  @override
  final List<AnimationClip> animations;

  @override
  final List<ModelSkin> skins;

  @override
  final List<ModelLight> lights;

  @override
  final List<ModelCamera> cameras;

  @override
  final List<String> warnings;

  @override
  final DocumentAsset? asset;

  @override
  final List<String> variants;

  /// Since 1.0.0-rc.3: the lines and points given, as a scene with line
  /// sets hands them to a writer (`sceneToModelDocument`).
  @override
  final List<ModelLines> lines;
}
