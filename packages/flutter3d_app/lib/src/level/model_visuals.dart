import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

import '../diagnostics/issues.dart';

/// `edu-07b`: the path `edu-07a`'s own doc comment names as the one `prop`
/// does not close — a real glTF/`.f3d` asset, loaded the way every other
/// modelled thing in this repo already loads one
/// (`decodeModelInIsolate` + `ModelAsset.fromDocument`, `fixture_visuals.dart`'s
/// own `_load`), rather than a box or a cylinder standing in for it.
///
/// **A `model` entity, not a second `PropVisuals`.** `doc/edu-00-interactive-format.md`
/// §6 and §11 already settle the shape: `{"type": "model", "name": "engine-body",
/// "at": [...], "asset": "assets/models/engine.f3d"}`. What changes between a
/// `prop` and this is not the entity's own contract — a name, a position, a
/// yaw — but what backs it: one procedural [MeshNode] there, a whole decoded
/// hierarchy of them here, most of them themselves named
/// (`ModelNode.name`) and therefore addressable a level layer deeper than a
/// `prop` ever needs to be — `"engine-body#valve_cover"`, not just
/// `"engine-body"`.
final class ModelVisuals {
  /// Models for [scene], uploaded through [device]; read from the bundle,
  /// reporting by printing, with the engine's own readers and lighting
  /// models, unless said otherwise.
  ModelVisuals(
    this.scene, {
    required this.device,
    AssetSource Function(String path)? source,
    IssueSink? onIssue,
    this.decoders,
    this.lightingModels,
  }) : _source = source ?? BundleAssetSource.new,
       onIssue = onIssue ?? printIssue;

  /// Where each model's root is added, in the order [add] was called.
  final Scene scene;

  /// What the models' meshes and textures are uploaded through.
  final GraphicsDevice device;

  /// Told about a `model` entity with no asset, or one whose file would not
  /// load; the entity is then left out.
  final IssueSink onIssue;

  /// What the engine's plugins read files with — their formats, schemes
  /// and image codecs (`Flutter3dEngine.decoders`) — or null for the
  /// engine's readers alone.
  final ModelDecoders? decoders;

  /// The engine's lighting models (`Renderer.lightingModels`) a model's
  /// materials are read against, or null for the built-in ones alone.
  final LightingModels? lightingModels;

  /// How [loadModelByPath] reads a `model` entity's `asset` out of the
  /// bundle. [BundleAssetSource] by default — the same source every
  /// shipping level in this repo loads a model through — swappable so a test
  /// can hand it [FileAssetSource] and read a real fixture off disk without
  /// faking Flutter's asset bundle.
  final AssetSource Function(String path) _source;

  /// The entity type [add] builds; every other type it leaves alone.
  static const String entityType = 'model';

  final List<ModelAsset> _assets = <ModelAsset>[];
  final List<ModelInstance> _instances = <ModelInstance>[];

  /// Every root this built, by [EntityDef.name] — what `applyLessonStepToCamera`'s
  /// `nodes` map already reaches a `prop` through, extended one level: a
  /// key of `"entity#node"` reaches a *named node inside* that entity's own
  /// model, for `offsets`/`attachTo` paths §6 of the format spells as
  /// `"engine-body#valve_cover"`.
  final Map<String, SceneNode> _nodes = <String, SceneNode>{};

  /// The roots and named sub-nodes by name, `entity` or `entity#node`; an
  /// unmodifiable copy.
  Map<String, SceneNode> get nodes =>
      Map<String, SceneNode>.unmodifiable(_nodes);

  /// Where each root stood as authored, the same contract [PropVisuals.restPositions]
  /// already keeps — built from the root only: a sub-node's rest pose is
  /// already carried by the model itself (`ModelNode.translation`), which is
  /// what an absent `offsets` entry for it already means.
  Map<String, Vector3> get restPositions => <String, Vector3>{
    for (final entry in _nodes.entries) entry.key: entry.value.readPosition(),
  };

  /// Decodes and instantiates [entity]'s `asset` if it names a `model`; null
  /// and no effect otherwise, [PropVisuals.add]'s own "not every entity is
  /// mine" contract. Awaited by the caller, not fired and forgotten the way
  /// `FixtureVisuals._addModel` is — a lesson's steps read a node's rest
  /// position the moment the level opens, so the model has to already be in
  /// the scene by the time [LevelReady]/[LessonReady] is emitted, not two
  /// frames later.
  ///
  /// **Into the scene in the order [add] was called, not the order the files
  /// arrive in** — see [Scene.reserveTurn]. A caller that started several
  /// adds and waited for them together had them go in in whichever order
  /// their isolates finished.
  Future<SceneNode?> add(EntityDef entity) async {
    if (entity.type != entityType) return null;

    final path = entity.string('asset');
    if (path == null) {
      onIssue(Issue('$entityType "${entity.name ?? '?'}" names no asset'));
      return null;
    }

    final turn = scene.reserveTurn();
    _turns.add(turn);
    try {
      return await _addInTurn(entity, path, turn.ready);
    } finally {
      _turns.remove(turn);
      turn.release();
    }
  }

  /// The turns [add]s still loading hold, released by [dispose]: a level let
  /// go of while a file is still being read must not keep whatever is asked
  /// of the scene next waiting on it.
  final Set<SceneTurn> _turns = <SceneTurn>{};

  Future<SceneNode?> _addInTurn(
    EntityDef entity,
    String path,
    Future<void> previous,
  ) async {
    final generation = _generation;
    final ModelAsset asset;
    try {
      // Whichever kind of path the level wrote: an `assets_src/` source goes
      // to the file the build hook converted it into, anything else is read
      // as it stands — see [loadModelByPath].
      final document = await loadModelByPath(
        path,
        bundleSource: _source,
        decoders: decoders,
        lightingModels: lightingModels,
      );
      asset = await ModelAsset.fromDocument(
        document,
        device: device,
        name: path,
        codecs: decoders?.textureCodecs,
      );
    } catch (error) {
      onIssue(
        Issue(
          '$entityType "${entity.name ?? '?'}" could not load "$path": $error',
        ),
      );
      return null;
    }
    await previous;
    // [dispose] ran while the file was being read: the upload is released
    // here, since no list [dispose] walks will ever hold it, and nothing goes
    // into a scene nobody draws any more.
    if (generation != _generation) {
      asset.dispose();
      return null;
    }
    _assets.add(asset);

    final instance = asset.instantiate(scene, name: entity.name);
    instance.root.setPositionFrom(
      entity.position.toVector3Relative(WorldPosition.origin),
    );
    // `tilt` is the rest of a rotation after `yaw`, applied first, and
    // `scale` the row's own: what `flutter3d convert` writes for a model a
    // scene placed at an angle a yaw cannot say. Both absent is every
    // hand-written level.
    final tilt = entity.properties['tilt'];
    if (tilt is List &&
        tilt.length == 4 &&
        tilt.every((Object? v) => v is num)) {
      final turn = Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), entity.yaw);
      final rest = Quaternion(
        (tilt[0] as num).toDouble(),
        (tilt[1] as num).toDouble(),
        (tilt[2] as num).toDouble(),
        (tilt[3] as num).toDouble(),
      ).normalized();
      instance.root.setRotation(turn * rest);
    } else {
      instance.root.setRotationYawPitchRoll(entity.yaw, 0.0, 0.0);
    }
    if (entity.vector('scale') case final Vector3 scale) {
      instance.root.setScale(scale.x, scale.y, scale.z);
    }
    _instances.add(instance);

    final entityName = entity.name;
    if (entityName != null) {
      _nodes[entityName] = instance.root;
      for (var i = 0; i < asset.nodes.length; i++) {
        final nodeName = asset.nodes[i].name;
        if (nodeName != null) {
          _nodes['$entityName#$nodeName'] = instance.nodes[i];
        }
      }
    }
    return instance.root;
  }

  /// Takes every model this built out of the scene and releases its
  /// uploads — [FixtureVisuals.dispose]'s own contract for the models it
  /// caches, kept here for the ones this class owns outright rather than
  /// shares.
  void dispose() {
    _generation++;
    for (final turn in _turns) {
      turn.release();
    }
    _turns.clear();
    for (final instance in _instances) {
      instance.removeFromScene();
    }
    for (final asset in _assets) {
      asset.dispose();
    }
    _instances.clear();
    _assets.clear();
    _nodes.clear();
  }

  /// Bumped by [dispose], so a model that arrives late can tell.
  int _generation = 0;
}
