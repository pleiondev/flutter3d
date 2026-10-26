import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
// The generated uniform tables are shared by the engine and its backends,
// released together, and are nobody else's API since 1.0.
// ignore: implementation_imports
import 'package:flutter3d_shaders/internal.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../scene/mesh_node.dart';
import '../scene/scene.dart';
import 'depth_turn.dart' show TurnedBundleEncoder;
import 'draw_journal.dart';
import 'frame_graph.dart';
import 'frame_plan.dart';
import 'frame_resources.dart';
import 'material.dart' show RenderMaterial;
import 'render_node.dart';
import 'render_view.dart';
import 'renderer.dart';

// Re-exported so an existing import of this file keeps seeing
// `PassContributor` and `ContributorRegistry`: they moved to their own file
// because the registry is independently testable list arithmetic with no
// claim on anything declared below, not because a user of either type should
// now import two files instead of one.
export 'contributor_registry.dart';

/// Counters and bound state shared across everything encoded into one pass.
///
/// Public because plugins write into it: a plugin that draws without counting
/// its draw calls makes the frame statistics lie, and a plugin that leaves the
/// pipeline tracker describing a pipeline it replaced makes the next node
/// skip a bind it needed.
final class FramePassState {
  /// The lighting model of the mesh pipeline bound now, or null when the
  /// bound pipeline is not one of the lit ones and the next draw must bind.
  LightingModel? boundPipeline;

  /// Whether the bound mesh pipeline is the skinned variant; null when
  /// nothing known is bound.
  bool? boundSkinned;

  /// Whether the bound mesh pipeline is the instanced variant; null when
  /// nothing known is bound.
  bool? boundInstanced;

  /// Whether the bound mesh pipeline is the lightmapped variant; null when
  /// nothing known is bound.
  bool? boundLightmapped;

  /// Whether the bound mesh pipeline is its lighting model's opaque variant —
  /// `A1.2`, the stage with no reachable `discard`. Part of what is bound, as
  /// the three above are.
  bool? boundOpaque;

  /// Whether the bound mesh pipeline is its lighting model's debug twin, the
  /// stage with the debug views compiled in; null when nothing known is
  /// bound.
  bool? boundDebug;

  /// The depth test the pass is currently set to.
  ///
  /// Tracked rather than set per mesh so that a scene where no material
  /// overrides it emits no `setDepthCompare` at all — which is not an
  /// optimisation but the property the golden sets depend on: unset means
  /// *emit nothing*, and a redundant call has flipped behaviour on two of the
  /// three backends before now (see `PassState`'s own history).
  ///
  /// Seeded with what the scene pass establishes for itself, and reseeded
  /// wherever that state is re-established.
  CompareFunction depthCompare = CompareFunction.less;

  /// Whether the pass now encoding may turn alpha into coverage — `P7`: it
  /// multisamples and the device can. Set by the scene pass for its own
  /// draws and cleared before its contributors.
  bool coverageAvailable = false;

  /// What `setAlphaToCoverage` was last told, tracked as [depthCompare] is so
  /// a scene without the setting emits no call at all. Every pass starts off.
  bool alphaToCoverage = false;

  /// Whether a material asked for alpha to coverage this frame and was drawn
  /// with its hard cutoff instead — `FrameResult.alphaToCoverageDeclined`.
  bool coverageDeclined = false;

  /// Draw calls issued into the pass so far, a count. A plugin that draws
  /// adds its own.
  int drawCalls = 0;

  /// How many times a mesh pipeline was bound, a count.
  int pipelineSwitches = 0;

  /// Draws of skinned meshes this frame, a count.
  int skinnedDraws = 0;

  /// Triangles actually drawn this frame — `view-17`'s own row: a batch's
  /// mesh counts once per instance, an ordinary node once. Not a proxy for
  /// [drawCalls]: one instanced draw call can carry any number of these.
  int triangles = 0;

  /// Instances drawn through `InstancedMeshNode` this frame, summed across
  /// every batch — `view-17`'s own row, alongside [triangles]. Zero when
  /// nothing in the frame batches; an ordinary [MeshNode] draw is one node,
  /// not one instance of itself, so it does not add to this count.
  int instances = 0;

  /// Where each draw is written down, for the one frame somebody asked to
  /// see them — `P12`. Null otherwise; see [DrawJournal] for why a draw site
  /// writes `journal?.add(...)` and nothing more.
  DrawJournal? journal;

  /// Call after encoding anything that binds its own pipeline.
  ///
  /// The tracker describes the mesh pipelines only, so a pass that replaced
  /// whatever it thought was bound has to say so or the next mesh will trust
  /// a stale answer.
  void invalidatePipeline() {
    boundPipeline = null;
    boundSkinned = null;
    boundInstanced = null;
    boundLightmapped = null;
    boundOpaque = null;
    boundDebug = null;
  }
}

/// The shadow textures one scene draw samples, as the frame answered for them.
///
/// It exists to close a hole in the declaration model. The shadow samplers are
/// bound deep inside the renderer's mesh encoder, and **two** graph nodes reach
/// that code: the scene, which declares it reads the maps, and anything drawing
/// ordinary geometry somewhere unordinary through [RenderServices.encodeScene]
/// — the first-person view model is the one that ships. So there was no single
/// node whose declaration could be asked at the binding, and the encoder took
/// the atlas out of a renderer field instead. A node sampled a resource it
/// never declared, and every extension calling `encodeScene` inherited that.
///
/// Now the *caller* answers, out of the resources of the frame it was handed,
/// and what it can answer is bounded by what it declared a read of. Which
/// shadows a draw gets is therefore a decision at the call site, where it can be
/// read, rather than a field lookup two thousand lines away.
final class SceneShadows {
  /// Shadow textures to sample; each null one samples as unoccluded.
  const SceneShadows({
    this.directional,
    this.directionalMoments,
    this.point,
    this.pointStatic,
    this.casterIndex = -1,
  });

  /// Nothing to sample: every surface is lit as if unoccluded.
  static const SceneShadows none = SceneShadows();

  /// What [frame]'s node declared, and only that.
  ///
  /// Built here rather than at each call site, because every caller was writing
  /// the same three lines and the failure when one forgot was a weapon lit as
  /// though the room were not. Only the names the node declared are asked for:
  /// a node that never claimed the atlas gets nothing to sample rather than an
  /// error, and a node that claimed it gets whatever the frame has.
  ///
  /// [casterIndex] is the frame's, not the node's — it says which light the
  /// directional map belongs to, and a node either has that map or does not.
  static SceneShadows from(RenderFrame frame, {int casterIndex = -1}) {
    final resources = frame.resources;
    TextureHandle? declared(ResourceId id) =>
        resources.declares(id) ? resources.tryTexture(id) : null;

    // The directional map only if *this frame* drew it, and the asymmetry with
    // the two atlases is the point of asking. The matrix it is sampled through
    // is one field rewritten every frame, so pixels from an earlier frame would
    // be projected through this frame's matrix and land somewhere else
    // entirely. The atlas has no such problem because its face matrices are
    // kept in step with its tiles, which is exactly what lets it be kept and
    // this not be.
    final drawnDirectional =
        resources.declares(FrameResourceIds.shadowMap) &&
        resources.originOf(FrameResourceIds.shadowMap) == ResourceOrigin.drawn;

    return SceneShadows(
      directional: drawnDirectional
          ? resources.tryTexture(FrameResourceIds.shadowMap)
          : null,
      // Made from that map in this frame or not at all, so the same gate.
      directionalMoments: drawnDirectional
          ? declared(FrameResourceIds.shadowMoments)
          : null,
      point: declared(FrameResourceIds.cubeShadow),
      pointStatic: declared(FrameResourceIds.cubeShadowStatic),
      casterIndex: casterIndex,
    );
  }

  /// The directional light's map, or null when this frame drew none.
  ///
  /// Null is not "shadows are off" — it is the honest answer for a frame whose
  /// shadow pass gave up, and binding a texture regardless would offer the last
  /// frame that had one.
  final TextureHandle? directional;

  /// [directional] as blurred exponential moments, when the frame filters it
  /// with `ShadowFilter.evsm` — `S2`. Null otherwise, and the draw then reads
  /// [directional] with the fixed kernel: a node that did not declare the
  /// moments, or a device that refused to make them, falls back rather than
  /// going unshadowed.
  final TextureHandle? directionalMoments;

  /// Which light in the packed buffer [directional] was drawn for; -1 for none.
  final int casterIndex;

  /// The point-light atlases: what moves, and what was baked once.
  ///
  /// Unlike [directional] these are maintained across frames — see
  /// `FrameGraphNode.keeps` — so a texture here may hold pixels an earlier
  /// frame drew, deliberately, and is exactly as valid to sample for it.
  final TextureHandle? point;

  /// The atlas of the static point-shadow bake, or null when none is bound.
  /// Maintained across frames, as [point] is.
  final TextureHandle? pointStatic;
}

/// One full-screen pass, described rather than assembled.
///
/// The plumbing a post-processing pass needs is not interesting and there is a
/// lot of it: a triangle covering the target, an index buffer for it, a pass
/// state with depth and culling off, a pipeline built from the shared
/// full-screen vertex stage and cached so it is not rebuilt every frame, a
/// clamped sampler, a viewport. All of it was private to `Renderer`, and a node
/// is handed a [GraphicsDevice] rather than a `Renderer` — deliberately, so a
/// plugin cannot reach past what it was offered. The effect was that the one
/// shape every post effect has could not be expressed outside the file that
/// already had three of them.
///
/// A description rather than a builder, because everything here is a fact about
/// one draw and none of it is a decision made in stages.
final class FullscreenDraw {
  /// A draw of [fragment] over the whole of [target], with the given
  /// [textures] and [uniforms] bound, linear-clamp sampling by default.
  const FullscreenDraw({
    required this.target,
    required this.fragment,
    this.textures = const <String, TextureHandle>{},
    this.uniforms = const <String, Map<String, Float32List>>{},
    this.sampler = SamplerDescriptor.linearClamp,
    this.samplers = const <String, SamplerDescriptor>{},
    this.loadAction = LoadAction.dontCare,
  });

  /// What is drawn into. Its size is the viewport — a half-resolution effect
  /// needs to say nothing else.
  final TextureHandle target;

  /// The fragment stage. The vertex stage is the engine's own, which is what
  /// makes the triangle somebody else's problem.
  final ShaderHandle fragment;

  /// Slot name to texture, bound with [samplerFor].
  final Map<String, TextureHandle> textures;

  /// Slots that want something other than [sampler], by name.
  ///
  /// **Because one draw can read two kinds of texture.** The reflection pass
  /// samples the scene, which is colour and wants filtering, and the surface
  /// buffer, which is an octahedral normal and a depth and must not be
  /// filtered at all — and a single sampler for the draw could serve one of
  /// them or the other. It served the wrong one for as long as the pass has
  /// existed; see [sampler].
  final Map<String, SamplerDescriptor> samplers;

  /// How [slot] is sampled: its own entry in [samplers], or [sampler].
  SamplerDescriptor samplerFor(String slot) => samplers[slot] ?? sampler;

  /// Uniform block name, to member name, to the data for that member.
  ///
  /// Nested because a block is the unit a backend binds and a member is the
  /// unit it reflects an offset for. A single flat map would have to guess
  /// which of the two a key was.
  final Map<String, Map<String, Float32List>> uniforms;

  /// Clamped and linear by default: a post pass reading outside its source
  /// would otherwise wrap the far edge onto the near one.
  ///
  /// **An effect reading a buffer of *data* rather than colour wants
  /// [SamplerDescriptor.nearestClamp], and two of them were not asking for it.**
  /// The surface buffer holds an octahedral normal in `rg` and the depth
  /// along the view axis in metres in `a`; the average of two octahedral normals is not the encoding of any
  /// normal, which is the sentence `ssao.frag` opens with to explain why
  /// reading that buffer switches multisampling off — and the pass that says
  /// it was itself sampling the buffer bilinearly. Per-slot overrides live in
  /// [samplers].
  final SamplerDescriptor sampler;

  /// Discarding by default, because nothing under a full-screen pass survives
  /// it and loading what was there costs bandwidth for pixels about to be
  /// overwritten. An effect that blends with what it lands on wants
  /// [LoadAction.load].
  final LoadAction loadAction;
}

/// What the renderer lends a contributor or a node.
///
/// One method, and that is the whole of it now. It used to carry two more —
/// the shader bundle and a uniform-block writer — and both were really
/// questions for the *backend*: a bundle is where a `ShaderHandle` comes from,
/// and how a uniform block reaches the GPU is a lifetime rule of one API. They
/// live on [GraphicsDevice] and `CommandEncoder` respectively, so what is left
/// here is the one thing only the renderer can answer.
///
/// An interface rather than the [Renderer] class so a plugin cannot reach past
/// what it was offered, and so a test can drive one without a GPU context.
///
/// **Mixed in, not implemented**, outside this library: a `base` type, so a
/// member added in a 1.x release arrives with a body and nothing that mixes
/// it in has to change.
abstract base mixin class RenderServices {
  /// Draws every visible mesh of [scene] into an open pass, as the renderer
  /// draws the world.
  ///
  /// For a plugin whose content is ordinary geometry in an unordinary place —
  /// a first person weapon, a portal's far side — so it inherits materials,
  /// skinning and lighting instead of growing a second copy of them.
  ///
  /// The shadows a draw samples come from [SceneShadows.from] over [frame]:
  /// only what the calling node declared a read of, so a node that never
  /// claimed the atlas gets nothing to sample rather than a renderer field.
  ///
  /// Takes the [RenderFrame] rather than the settings, the pass state and the
  /// shadows separately. Those three came off the frame at every call site, and
  /// the shadows had to be assembled there too — three lines a caller could get
  /// wrong quietly. Getting them wrong looked like a weapon lit as though the
  /// room were not, and there was no way for this method to tell.
  ///
  /// **Everything here is in scene space** — see [SceneEncodeRequest] and
  /// "Space" in `docs/CONTRACTS.md`.
  void encodeScene(SceneEncodeRequest request);

  /// Draws one full-screen pass, described by [draw].
  ///
  /// The second thing only the renderer can answer, and for the same reason as
  /// the first: it owns the triangle, the shared vertex stage and the pipeline
  /// cache. A node could open its own pass — it is handed a device — and would
  /// then be rebuilding a pipeline every frame and re-deriving a covering
  /// triangle from nothing.
  ///
  /// The engine's own bloom, reflections and occlusion passes go through this.
  /// That is not tidiness: an extension point that its author's own three
  /// callers do not use is an extension point nobody has checked, and the first
  /// plugin to try it finds out what it cannot express.
  ///
  /// **Where the fragment stage comes from is the same on every backend**:
  /// one entrance, so an effect that works in a test works on the device.
  /// Write the stage as a `.f3dmat` source with a `fullscreen` stage. Each
  /// backend's `MaterialCompiler`, found in the `MaterialCompilerRegistry`,
  /// turns it into that backend's section of a shader bundle: in the build,
  /// for every backend the project ships (Impeller's only way, since
  /// `impellerc` does not ship with a game), or while the game runs through
  /// `RuntimeShaders` on the software rasteriser, WebGL2 and WebGPU. Load
  /// the bundle with `GraphicsDevice.loadShaders` and hand the library to
  /// `RendererSteps.addMaterials`; the stage the renderer's library then
  /// answers for the material's name is [FullscreenDraw.fragment]. A
  /// backend's own shader map is not an entrance for a stage of an
  /// application's own.
  void drawFullscreen(FullscreenDraw draw);

  /// Says that a bounded resource of the caller's turned something away in
  /// the frame being drawn — since 1.0.0-rc.3. The renderer lists it in
  /// that frame's `FrameResult.overflows`, beside its own caps.
  ///
  /// For a contributor's pool, a node's fixed slots, a program's ring: any
  /// cap past which something is left out without an error. Report once a
  /// frame, from [ContributorFrame.services] or `RenderFrame.services`,
  /// with what was dropped since the previous frame; a report of nothing
  /// dropped is not listed. Nothing by default, for services outside a
  /// renderer, which have no frame to list it in.
  void reportOverflow(ResourceOverflow overflow) {}
}

/// Everything something drawing **into someone else's pass** is given.
///
/// It carries a pass, and that is the whole distinction: a contributor draws
/// into a pass it did not make, so it must be handed one. A node owns its pass
/// and therefore creates one, which is why it takes a `RenderFrame` instead. The
/// two were one type until the scene pass was extracted and the difference
/// stopped being expressible.
final class ContributorFrame extends FrameContext {
  /// A frame for a contributor to draw into [encoder]; the renderer's to
  /// make.
  ContributorFrame({
    required this.encoder,
    required super.device,
    required super.services,
    required super.settings,
    required super.width,
    required super.height,
    super.view,
    this.viewProjection,
    super.frameIndex,
    super.timeSeconds,
    super.origin,
    super.views,
    super.viewIndex,
    this.temporal = false,
    this.lights,
    this.sceneDepth,
    this.reversedDepth = false,
  });

  /// The pass being built. Drawing into it is the point.
  ///
  /// A [PassEncoder] and not a `CommandEncoder`, so it cannot be submitted:
  /// this pass belongs to whoever opened it, and a contributor that ended it
  /// would take every draw after its own with it. That distinction used to be a
  /// comment.
  final PassEncoder encoder;

  /// The view-projection this pass draws with: jittered while a temporal
  /// resolve runs, and reversed under `RenderSettings.reversedDepth` —
  /// what a contributor multiplies its positions by to land on the same
  /// pixels as the engine's own draws. Null outside a renderer.
  ///
  /// It takes **scene-space** positions, float32 offsets from
  /// [FrameContext.origin] (`Scene.origin`), as every vertex the engine draws
  /// is; a contributor holding a `WorldPosition` subtracts the origin in
  /// doubles first (`Scene.toScene`).
  final vm.Matrix4? viewProjection;

  /// Whether a temporal resolve integrates this frame — the setting, on a
  /// device that can run it. What a contributor asks before it trades a
  /// sorted blend for noise the resolve will average away (`N5`).
  final bool temporal;

  /// The frame's lights, for a contributor whose draw is lit — `N6`. Null
  /// outside the scene pass, where there are none to give.
  final ContributorLights? lights;

  /// The opaque scene's depth, for a contributor that fades where it meets
  /// the world — or null, which is the answer everywhere but two places.
  ///
  /// The surface buffer: in `a`, the depth along the view axis in metres of
  /// whatever the opaque half drew there, and zero where it drew nothing. The
  /// same size as the pass, so a fragment reads its own texel at
  /// `gl_FragCoord` over that size, rows counted as `FragCoordFromTop` counts
  /// them. Read it with [SamplerDescriptor.nearestClamp]: its other channels are
  /// an encoded normal, which a filter averages into nonsense.
  ///
  /// Given only to a contributor whose [PassContributor.readsSceneDepth] is
  /// true, where the buffer is not an attachment: in the pass the renderer
  /// opens for it after the transparent half, or, under weighted blended
  /// transparency (`R8`), in the pass after the resolve — there whenever the
  /// scene pass attached the buffer, split or not. Null in the scene pass,
  /// outside a renderer, on a device with a single colour attachment, and on
  /// a frame whose `'transparent'` pass was switched off unless `R8` hands it
  /// over after the resolve — and a contributor handed null draws as it would
  /// without asking.
  final TextureHandle? sceneDepth;

  /// Whether this pass keeps its depth the other way round — near at one,
  /// far at nought — as `RenderSettings.reversedDepth` draws it.
  ///
  /// **Nothing to do for a contributor that draws through
  /// [viewProjection]**: the matrix is already reversed, and the pass turns
  /// every depth test it is given — `less` stays "nearer wins" — so a
  /// contributor written for the ordinary convention draws the same picture.
  /// What has to ask is a stage that writes a depth of its own rather than
  /// projecting one: the far plane is nought here, not one.
  ///
  /// **And a render bundle**, which keeps the depth tests it was recorded
  /// with past the pass's turning: record one meant for this pass through
  /// [createRenderBundleEncoder], and again when this changes.
  final bool reversedDepth;

  /// An encoder whose draws are kept as a [RenderBundle] for [encoder]'s
  /// pass — `GraphicsDevice.createRenderBundleEncoder`, with its depth tests
  /// turned as they are recorded while [reversedDepth] is true.
  ///
  /// A bundle is replayed as it was recorded, so the turning [encoder] does
  /// to every depth test it is given cannot reach the tests inside one: a
  /// bundle recorded with `less` straight from the device and replayed into
  /// a reversed pass draws only what lies behind everything. Recorded through
  /// this, `less` stays "nearer wins" in either convention. A bundle made
  /// here belongs to this convention; when [reversedDepth] changes, record it
  /// again.
  RenderBundleEncoder createRenderBundleEncoder(
    RenderBundleDescriptor descriptor,
  ) {
    final inner = device.createRenderBundleEncoder(descriptor);
    return reversedDepth ? TurnedBundleEncoder(inner) : inner;
  }
}

/// How a reactive sprite's coverage is worked out — `R4`, and the shapes
/// `post/reactive_sprite.frag` knows, in its order.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class ReactiveShape {
  const ReactiveShape._(this.name);

  /// `particle.frag`'s procedural disc: a squared smoothstep from the middle.
  static const ReactiveShape disc = ReactiveShape._('disc');

  /// `splat.frag`'s Gaussian, with the quad's coordinates in standard
  /// deviations.
  static const ReactiveShape gaussian = ReactiveShape._('gaussian');

  /// The sprite texture's own alpha.
  static const ReactiveShape sprite = ReactiveShape._('sprite');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<ReactiveShape> values = <ReactiveShape>[
    disc,
    gaussian,
    sprite,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static ReactiveShape? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  /// The position in [values]: stable within a major, appended only.
  int get index => values.indexOf(this);

  @override
  String toString() => 'ReactiveShape.$name';
}

/// Everything a contributor is handed to mark its pixels reactive — `R4`.
///
/// **A pass of its own, after the scene.** The mark lives in the velocity
/// target's blue, and the velocity is drawn after the scene from the surface
/// buffer the scene wrote, so a contributor draws its particles a second time
/// here rather than into the scene pass. [PassContributor.encodeReactive] is
/// that second draw: the same geometry, through its own vertex stage, with a
/// fragment stage that writes how much of the pixel it covers instead of a
/// colour.
///
/// The target has no depth attachment; the fragment stages test against the
/// surface buffer instead, as the velocity passes do, which is why a draw
/// here binds through [bindSprite] rather than naming the buffer itself.
final class ReactiveFrame {
  ReactiveFrame._({
    required this.encoder,
    required this.device,
    required this.view,
    required this.viewProjection,
    required TextureHandle surface,
    required TextureHandle white,
    required ReactiveInfoBlock info,
  }) : // Private for the reason `Renderer`'s fallbacks are: a contributor
       // binds these through [bindSprite] and has no business holding them.
       // ignore: prefer_initializing_formals
       _surface = surface,
       // ignore: prefer_initializing_formals
       _white = white,
       // ignore: prefer_initializing_formals
       _info = info;

  /// The pass, open on the velocity target with the view's viewport set.
  final PassEncoder encoder;

  /// The device the pass runs on, for what the contributor creates or
  /// uploads.
  final GraphicsDevice device;

  /// The view the velocity belongs to.
  final CameraView view;

  /// The matrix the scene pass drew [view] with — jittered while the resolve
  /// runs — so a mark lands on the pixels the draw covered there.
  final vm.Matrix4 viewProjection;

  final TextureHandle _surface;
  final TextureHandle _white;
  final ReactiveInfoBlock _info;

  /// What a reactive draw sets: added in, so the zeros in red, green and
  /// alpha leave the velocity alone and overlapping sprites sum (the resolve
  /// clamps the sum to one); no depth, since the target has none; no
  /// culling, as a billboard has no back.
  static const PassState state = PassState(
    primitiveType: PrimitiveType.triangle,
    polygonMode: PolygonMode.fill,
    cullMode: CullMode.none,
    blend: BlendState.additive,
    depthWrite: false,
    depthCompare: CompareFunction.always,
  );

  /// The fragment stage for what `particle.vert` draws, or null when the
  /// bundle predates it — in which case a contributor draws nothing here, as
  /// it would with any other missing stage.
  ShaderHandle? get spriteStage => device.shaders['ReactiveSprite'];

  /// Binds [fragment] — [spriteStage] — for sprites of [shape], with
  /// [texture] as the sprite when the shape reads one.
  ///
  /// The stage declares a sprite whatever the shape, so a draw without one
  /// is bound a white texel rather than leaving the slot empty.
  void bindSprite(
    ShaderHandle fragment,
    ReactiveShape shape, {
    TextureHandle? texture,
  }) {
    _info.params[1] = shape.index.toDouble();
    encoder
      ..bindBlock(fragment, _info)
      ..bindTexture(
        fragment,
        'surface_texture',
        _surface,
        sampler: SamplerDescriptor.nearestClamp,
      )
      ..bindTexture(
        fragment,
        'sprite_texture',
        texture ?? _white,
        sampler: SamplerDescriptor.trilinearRepeat,
      );
  }
}

/// The scene's lights, bound to a contributor's own stage — `N6`.
///
/// A contributor that wants its draw lit needs what a mesh of the same bounds
/// would be given: the eight lights that reach it, the list's tail past those,
/// and, in a clustered view, the cells. All of that is chosen and packed inside
/// the renderer, and a second copy of the choosing would eventually choose
/// differently — a puff of smoke lit by one set of torches beside a wall lit by
/// another. So the renderer answers, as it answers `encodeScene`.
///
/// The stage declares `lib/contributor_lights.glsl`: the
/// `ContributorLightInfo` block with the eight slots, and the light list's
/// `LightListInfo` block and `light_list_texture` sampler. [bind] writes all
/// three, and binds a stand-in for the texture when the frame has no list,
/// because a declared sampler nobody binds is a native crash on Metal.
///
/// **Mixed in, not implemented**, outside this library: a `base` type, so a
/// member added in a 1.x release arrives with a body and nothing that mixes
/// it in has to change.
abstract base mixin class ContributorLights {
  /// Binds the lights reaching the sphere [LightBindRequest] describes to
  /// its stage.
  void bind(LightBindRequest request);
}

/// What [ContributorLights.bind] is handed: where to bind, and the sphere
/// the lights must reach.
///
/// **One object, so a minor can hand the renderer more** — a light mask, a
/// cap on the count — without breaking a contributor written against 1.0.
/// **Mutable**, so a contributor that binds every frame keeps one and sets
/// it, and a frame allocates nothing for it; the renderer reads it during
/// the call and does not keep it.
final class LightBindRequest {
  /// A request to bind the lights near the sphere at [center] with [radius]
  /// into [stage] on [encoder].
  LightBindRequest({
    required this.encoder,
    required this.stage,
    required this.center,
    required this.radius,
  });

  /// The open pass the draw is encoded into.
  PassEncoder encoder;

  /// The stage that declares `lib/contributor_lights.glsl`.
  ShaderHandle stage;

  /// The sphere's center, in scene space.
  vm.Vector3 center;

  /// The sphere's radius, in meters.
  double radius;
}

/// What [RenderServices.encodeScene] is handed: the scene, the pass it is
/// drawn into, and the camera it is drawn through.
///
/// **One object, so a minor can hand the renderer more** — a layer mask, a
/// clip plane — without breaking a node or a test double written against
/// 1.0.
///
/// **Everything here is in scene space**: [viewProjection] takes a point
/// relative to `Scene.origin` to the clip space of [encoder]'s pass, and
/// [cameraPosition] is the eye in that space (what the camera node's
/// `sceneMatrix` says), not a world position.
final class SceneEncodeRequest {
  /// A request to encode [scene] into [encoder] for [frame], seen through
  /// [viewProjection] from [cameraPosition].
  const SceneEncodeRequest({
    required this.frame,
    required this.encoder,
    required this.scene,
    required this.viewProjection,
    required this.cameraPosition,
    this.casterIndex = -1,
    this.layerMask,
    this.meshes,
    this.cullMode,
    this.overrideMaterial,
  });

  /// The frame being drawn. The shadows a draw samples come from
  /// [SceneShadows.from] over it: only what the calling node declared a
  /// read of.
  final RenderFrame frame;

  /// The open pass.
  final PassEncoder encoder;

  /// What is drawn: every visible mesh of it.
  final Scene scene;

  /// The one thing genuinely the caller's: the view model draws the same
  /// scene through a different camera, which is what makes it a separate
  /// pass. Build it with `toDepthRange`, or it is right on one backend and
  /// wrong on the other — and, drawing into a [ContributorFrame]'s pass
  /// rather than one of its own, with `toReversedDepth` first wherever
  /// [ContributorFrame.reversedDepth] says that pass runs reversed.
  final vm.Matrix4 viewProjection;

  /// The eye, in scene space.
  final vm.Vector3 cameraPosition;

  /// Which light the frame's directional shadow map belongs to, as
  /// [SceneShadows.from] takes it; -1 for none.
  final int casterIndex;

  /// Which layers are drawn: a mesh whose `SceneNode.layerMask` shares no
  /// bit with this is left out, as a view's `CameraView.layerMask` leaves it
  /// out of the frame. Null, the default, draws every layer — since
  /// 1.0.0-rc.3.
  final int? layerMask;

  /// The meshes drawn instead of every mesh of [scene], in this order, or
  /// null for all of them — since 1.0.0-rc.3.
  ///
  /// Each is still drawn only while it is visible in its hierarchy and
  /// passes [layerMask], and is lit by [scene]'s lights, as every mesh here
  /// is: a back-face pass of one model (a gem's inside, a hull's interior)
  /// names that model's meshes rather than building a scene of its own.
  final List<MeshNode>? meshes;

  /// The culling every draw uses instead of its material's, or null, the
  /// default, for the material's own: back faces culled unless
  /// `RenderMaterial.doubleSided` or the settings' `backfaceCulling` say
  /// otherwise — since 1.0.0-rc.3. [CullMode.frontFace] draws the far side
  /// of a closed mesh.
  final CullMode? cullMode;

  /// The material every mesh is drawn with instead of its own, or null, the
  /// default — since 1.0.0-rc.3.
  ///
  /// **A material rather than a bare stage**, because a stage alone has no
  /// numbers to bind: the override's lighting model is the fragment stage,
  /// its fields are what that stage reads and its alpha mode decides the
  /// blend, while each mesh keeps its own geometry, skin, instances and
  /// transform. It is how the engine's own silhouette and planar reflection
  /// passes draw a scene in one look.
  final RenderMaterial? overrideMaterial;
}

/// A [ReactiveFrame], for the renderer that draws the reactive mask. Not
/// exported by `flutter3d_core.dart`: the block it binds through is the
/// engine's own.
ReactiveFrame newReactiveFrame({
  required PassEncoder encoder,
  required GraphicsDevice device,
  required CameraView view,
  required vm.Matrix4 viewProjection,
  required TextureHandle surface,
  required TextureHandle white,
  required ReactiveInfoBlock info,
}) => ReactiveFrame._(
  encoder: encoder,
  device: device,
  view: view,
  viewProjection: viewProjection,
  surface: surface,
  white: white,
  info: info,
);
