import 'package:vector_math/vector_math.dart' show Aabb3;

import '../../geometry/intersections.dart' show LocalRay;
import '../scene/projection.dart' show ProjectionRequest;
import 'clipping.dart' show ClippingSettings;
import 'pass_contributor.dart';
import 'pick.dart';
import 'render_view.dart';

/// Something that draws inside a pass it does not own.
///
/// The seam exists because `render()` was growing a parameter per feature —
/// first the weapon view model, then the particles — and positional audio,
/// decals and a fog volume would each have added another. A parameter list is
/// a registry with no ordering and no way for an application to add to it.
///
/// Modelled on Flame's components: the engine owns the loop and the
/// contributor owns what it draws. What it does *not* have any more is a
/// stage, because the two stages turned out to be two different things. A
/// contributor draws into the scene's pass, before it is submitted. Anything
/// that wanted its own pass was never a contributor at all — it is a
/// `RenderNode`, and the weapon view model has moved.
abstract base class PassContributor {
  /// Lets a subclass be const.
  const PassContributor();

  /// What this contributor is called where a fault names it — a
  /// [ContributorFailure] and the `PluginFaulted` its owner hears — since
  /// 1.0.0-rc.3.
  ///
  /// The class's name by default, which a release build for the web may
  /// shorten. A plugin that wants its fault read in a crash report says a
  /// name of its own, under its namespace (`acme.splats`).
  ///
  /// Not `name`: a contributor written against 1.0.0-rc.2 may hold a static
  /// `name` of its own, and an instance member of that name would break it.
  String get contributorName => runtimeType.toString();

  /// Lower encodes first. Ties keep registration order.
  int get order => 0;

  /// Whether there is anything to draw this frame. Checked before [encode] so
  /// a contributor with nothing to say costs no pass setup.
  bool get isActive => true;

  /// Whether [encode] wants the opaque scene's depth to read —
  /// [ContributorFrame.sceneDepth]. False by default, and false costs
  /// nothing.
  ///
  /// **True changes how the frame is drawn**, which is why it is asked
  /// rather than offered to everyone. A contributor draws inside the scene
  /// pass, and the depth it would read is an attachment of that same pass, so
  /// it cannot be sampled there. A frame with a contributor that says true
  /// splits as a frame with glass does (`M3`): the opaque half first, and
  /// this contributor in a pass of its own after the transparent half, with
  /// the surface buffer bound instead of attached. That gives up
  /// multisampling for the frame, as any reader of the surface buffer does.
  bool get readsSceneDepth => false;

  /// Whether what [encode] draws is an overlay on the picture rather than
  /// part of it — a wireframe, a grid, a gizmo — `A5.22`. False by default.
  ///
  /// True confines it to the side of a debug wipe that
  /// `DebugViewSettings.overlays` names: the scene pass narrows the scissor
  /// before [encode] and widens it after, so a contributor that draws
  /// through `PassState` without a scissor of its own needs nothing else.
  bool get isOverlay => false;

  /// Encodes this contributor's draws into the scene's open pass for
  /// [frame].
  void encode(ContributorFrame frame);

  /// Where [encode] will draw in [ContributorBoundsContext.view] this frame,
  /// in scene space (float32, relative to `Scene.origin`, the space the
  /// view's camera and every node's `sceneMatrix` are in), or null when this
  /// contributor cannot say.
  ///
  /// Asked while `RenderSettings.reversedDepth` fits the view's near plane
  /// to what the view draws, and only of a contributor that [isActive]. The
  /// near plane is moved out to just in front of the nearest box anything
  /// drawn in the view gives, so a contributor that draws nearer than every
  /// mesh — smoke at the lens, a muzzle flash — has to be counted or it is
  /// cut away. **Null is the safe answer, and the default**: the view keeps
  /// the camera's own near plane, which is the picture before fitting
  /// existed. A box whose minimum lies past its maximum on any axis says the
  /// contributor draws nothing in the view.
  Aabb3? boundsFor(ContributorBoundsContext context) => null;

  /// What this contributor drew under a pick's point, as a [ContributorHit],
  /// or null for nothing — the answer `PickRequest.contributors` gathers.
  ///
  /// Asked by the frame that answers a pick whose request holds a
  /// `ContributorHits`, of every contributor that [isActive] then, with the
  /// ray through the point in the view that drew it. The id pass draws
  /// meshes only, so this is how a splat, a point of a cloud or anything
  /// else a contributor draws is picked at all. **Null is the default**: a
  /// contributor that cannot say is never hit, which is rc.2's pick.
  ///
  /// The nearest of what it drew along [ContributorHitContext.ray], where
  /// it can tell. It is not asked whether a mesh hides the hit or the cut
  /// took it away: the frame takes those away itself, by the hit's
  /// `distance` or `position` and its `occludable` and `clippable`.
  ContributorHit? hitTest(ContributorHitContext context) => null;

  /// Marks where this contributor's draws cover the frame, for the temporal
  /// resolve to keep less history there — `R4`. Called only while the
  /// resolve runs with `TemporalSettings.reactive` above nought, after
  /// [encode] has drawn the same frame.
  ///
  /// Nothing by default: a contributor that draws solid geometry, which the
  /// velocity can follow, has nothing to mark. One that draws what blends —
  /// particles, splats, anything without a depth of its own — redraws it here
  /// through [ReactiveFrame.spriteStage] or a stage of its own.
  void encodeReactive(ReactiveFrame frame) {}

  /// Drops every pipeline this contributor has linked, so its next frame
  /// links them again from whatever the stages are now.
  ///
  /// `Renderer.relinkShaders` calls it on each contributor after dropping its
  /// own: a hot reload swaps the code behind a stage and keeps the handle,
  /// and a pipeline built from the old code would go on drawing it. Nothing
  /// by default, for a contributor that links nothing of its own.
  ///
  /// A contributor that drops its pipelines here gives them back too, once
  /// the frames in flight are done with them (`PipelineHandle.dispose`), as
  /// the renderer does with its own: on a backend whose pipelines are driver
  /// objects, a reload that only forgets them leaks a set per reload.
  void relinkShaders() {}

  /// Drops every handle this contributor made on the device **without giving
  /// any back**: the device lost them, and a restore leaves it empty
  /// (`Renderer.recoverFromLoss`) — since 1.0.0-rc.4.
  ///
  /// What a lost handle is given back to is a device that never made it, so
  /// a contributor that releases in [relinkShaders] forgets here instead.
  /// [relinkShaders] by default, which is what the renderer called before
  /// this existed, and is right for a contributor that only forgets.
  void forgetDeviceObjects() => relinkShaders();
}

/// What a [PassContributor] is told when the frame asks where it will draw
/// ([PassContributor.boundsFor]): one object that can gain members rather
/// than the application's [CameraView], which a contributor has no say in.
final class ContributorBoundsContext {
  /// The question for [view], the frame's view at [viewIndex].
  const ContributorBoundsContext({required this.view, this.viewIndex = 0});

  /// The view the near plane is fitted for.
  final CameraView view;

  /// Which of the frame's views [view] is, from nought: the index
  /// `FrameContext.viewIndex` gives the same view when it is drawn.
  final int viewIndex;
}

/// What a [PassContributor] is told when a pick asks what it drew
/// ([PassContributor.hitTest]): one object that can gain members — an
/// instance filter, a radius, a depth the meshes reached — rather than a
/// parameter list.
final class ContributorHitContext {
  /// The question [request] asks of [view], the frame's view at
  /// [viewIndex], along [ray]; the view is [viewportWidth] by
  /// [viewportHeight] pixels.
  ContributorHitContext({
    required this.ray,
    required this.view,
    required this.request,
    required this.viewportWidth,
    required this.viewportHeight,
    this.viewIndex = 0,
    this.clipping = const ClippingSettings(),
  });

  /// The ray through the pick's point, in scene space (float32, relative to
  /// `Scene.origin`, the space every node's `sceneMatrix` is in): from the
  /// camera's near plane, along a unit direction, so a distance along it is
  /// in the scene's metres. The engine's; a contributor reads it and does
  /// not change it.
  final LocalRay ray;

  /// The view whose pixel is under the point — the last of the frame's views
  /// drawn there.
  final CameraView view;

  /// Which of the frame's views [view] is, from nought.
  final int viewIndex;

  /// The pick being answered.
  final PickRequest request;

  /// How wide [view]'s viewport is, in the frame's pixels.
  final double viewportWidth;

  /// How tall [view]'s viewport is, in the frame's pixels.
  final double viewportHeight;

  /// The frame's section cut (`RenderSettings.clipping`) — since
  /// 1.0.0-rc.3. The frame takes away a hit the cut removed (see
  /// `ContributorHit.clippable`); a contributor with many elements along the
  /// ray reads it to step past the cut-away ones to the nearest that is left,
  /// as `PointCloudContributor` does. Nothing is cut by default.
  final ClippingSettings clipping;

  /// How many of the scene's metres one pixel of [view] spans at [depth]
  /// metres in front of its camera, measured along the camera's view axis:
  /// what a contributor that draws a size in pixels — a point cloud's
  /// points — widens its test by. The same at every depth for an
  /// orthographic camera.
  double metersPerPixel(double depth) {
    final p = _projection.storage;
    // Clip w is `−p[11]·depth + p[15]`, and a pixel is `w / focal` metres
    // across, with focal half the viewport's height times `p[5]` — the
    // reading `SplatLens.of` takes of the same matrix.
    final focal = 0.5 * p[5].abs() * viewportHeight;
    if (focal == 0.0) return 0.0;
    return (-p[11] * depth + p[15]) / focal;
  }

  late final _projection = view.camera.drawnProjection.toMatrix(
    ProjectionRequest(aspect: viewportWidth / viewportHeight),
  );
}

/// A [PassContributor] that threw while the engine asked it something, and
/// is quarantined for it — since 1.0.0-rc.3.
///
/// The contributor is left out of every frame after, as a node that throws
/// is: the frame it threw in goes on without it, and so does every frame
/// after, until whoever added it takes it out and adds it again.
final class ContributorFailure {
  /// [contributor] threw [error] at [stackTrace] in [member], added by
  /// [owner].
  const ContributorFailure({
    required this.contributor,
    required this.member,
    required this.owner,
    required this.error,
    required this.stackTrace,
    this.plugin,
  });

  /// The contributor's [PassContributor.contributorName].
  final String contributor;

  /// What the engine was asking when it threw, by the member's name:
  /// `encode`, `boundsFor`, `hitTest` or `encodeReactive`, or one of the
  /// getters the frame reads first — `isActive`, `isOverlay`,
  /// `readsSceneDepth`. A later version may ask in more places, and name
  /// them the same way.
  final String member;

  /// Who added it, as a person reads it: `plugin "acme.splats"`, or `the
  /// application`.
  final String owner;

  /// The id of the plugin that added it, or null for the application's.
  final String? plugin;

  /// What it threw.
  final Object error;

  /// Where.
  final StackTrace stackTrace;

  @override
  String toString() => '"$contributor" of $owner threw in $member: $error';
}

/// The contributors a renderer draws, and the order it draws them in.
///
/// Its own class rather than three fields on `Renderer` because ordering is
/// the whole substance of a registry and the only part worth testing — and
/// testing it through the renderer would need a GPU context to ask a question
/// that is pure list arithmetic.
///
/// It also keeps which contributors are quarantined: one that throws in any
/// of the engine's questions ([ask]) is passed over from then on, so one
/// broken plugin costs its own draws and not the frame.
final class ContributorRegistry {
  /// A registry that tells [onQuarantine] of each contributor it
  /// quarantines, once.
  ContributorRegistry({this.onQuarantine});

  /// Who hears a contributor quarantined, once, when it first throws.
  final void Function(ContributorFailure failure)? onQuarantine;

  final List<PassContributor> _plugins = <PassContributor>[];
  List<PassContributor> _ordered = const <PassContributor>[];
  final Map<PassContributor, (String, String?)> _owners =
      Map<PassContributor, (String, String?)>.identity();
  final Map<PassContributor, ContributorFailure> _failed =
      Map<PassContributor, ContributorFailure>.identity();
  final List<ContributorFailure> _fresh = <ContributorFailure>[];

  /// Registration order, which is not drawing order — see [active].
  List<PassContributor> get all => List<PassContributor>.unmodifiable(_plugins);

  /// How many contributors are registered, a count.
  int get length => _plugins.length;

  /// Registers [plugin], added by [owner] (as a person reads it) for the
  /// plugin [pluginId], re-sorts the drawing order and returns [plugin].
  T add<T extends PassContributor>(
    T plugin, {
    String owner = 'the application',
    String? pluginId,
  }) {
    _plugins.add(plugin);
    _owners[plugin] = (owner, pluginId);
    _reorder();
    return plugin;
  }

  /// Unregisters [plugin] and re-sorts the drawing order; returns false when
  /// it was not registered. Its quarantine goes with it, so adding it again
  /// lets it draw.
  bool remove(PassContributor plugin) {
    final removed = _plugins.remove(plugin);
    if (removed) {
      _owners.remove(plugin);
      _failed.remove(plugin);
      _reorder();
    }
    return removed;
  }

  /// Unregisters every contributor.
  void clear() {
    _plugins.clear();
    _owners.clear();
    _failed.clear();
    _ordered = const <PassContributor>[];
  }

  /// Everything active and not quarantined, in drawing order.
  ///
  /// [PassContributor.isActive] is asked here rather than by the caller so a
  /// contributor with nothing to say this frame costs no pass setup; one
  /// that throws there is quarantined like one that throws anywhere else.
  Iterable<PassContributor> get active sync* {
    for (final plugin in _ordered) {
      if (ask(plugin, 'isActive', () => plugin.isActive) ?? false) {
        yield plugin;
      }
    }
  }

  /// [PassContributor.readsSceneDepth] of [plugin], asked through [ask]:
  /// false once it threw.
  bool readsSceneDepth(PassContributor plugin) =>
      ask(plugin, 'readsSceneDepth', () => plugin.readsSceneDepth) ?? false;

  /// [PassContributor.isOverlay] of [plugin], asked through [ask]: false
  /// once it threw.
  bool isOverlay(PassContributor plugin) =>
      ask(plugin, 'isOverlay', () => plugin.isOverlay) ?? false;

  /// Why [plugin] is quarantined, or null while it is not.
  ContributorFailure? failureOf(PassContributor plugin) => _failed[plugin];

  /// Whether [plugin] threw and is passed over from now on.
  bool isQuarantined(PassContributor plugin) => _failed.containsKey(plugin);

  /// What [body] answers, the engine asking [plugin]'s [member]; null when
  /// [plugin] is quarantined, without asking it, or when it throws now,
  /// which quarantines it.
  ///
  /// Null is also an answer [body] may give, so a caller that must tell the
  /// two apart asks [isQuarantined] after.
  R? ask<R>(PassContributor plugin, String member, R Function() body) {
    if (_failed.containsKey(plugin)) return null;
    try {
      return body();
    } on Object catch (error, stack) {
      final (owner, pluginId) = _owners[plugin] ?? ('the application', null);
      final failure = ContributorFailure(
        contributor: plugin.contributorName,
        member: member,
        owner: owner,
        plugin: pluginId,
        error: error,
        stackTrace: stack,
      );
      _failed[plugin] = failure;
      _fresh.add(failure);
      onQuarantine?.call(failure);
      return null;
    }
  }

  /// The contributors quarantined since this was last asked, in the order
  /// they threw — what one frame reports.
  List<ContributorFailure> takeFailures() {
    if (_fresh.isEmpty) return const <ContributorFailure>[];
    final taken = List<ContributorFailure>.unmodifiable(_fresh);
    _fresh.clear();
    return taken;
  }

  void _reorder() {
    // Sorted by order alone, and stably, so two plugins claiming the same
    // number keep the order they were registered in — the only tie-break an
    // application can actually control. Recomputed on change rather than per
    // frame: the set moves once at startup and the frame runs sixty times a
    // second.
    //
    // Stability is arranged rather than assumed: `List.sort` promises none,
    // and past a few dozen entries it is a quicksort that reorders ties. The
    // registration index is the tie-break, so the promise holds at any size.
    final indices = <int>[for (var i = 0; i < _plugins.length; i++) i]
      ..sort((int a, int b) {
        final byOrder = _plugins[a].order.compareTo(_plugins[b].order);
        return byOrder != 0 ? byOrder : a.compareTo(b);
      });
    _ordered = <PassContributor>[for (final i in indices) _plugins[i]];
  }
}
