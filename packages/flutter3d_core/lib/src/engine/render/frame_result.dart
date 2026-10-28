/// What a rendered frame *was*, as opposed to how it was asked for.
///
/// **Not a setting, and it lived in `render_settings.dart` anyway.** Everything
/// else in that file is a knob turned before a frame; this is the texture and
/// the counters that come back after one. It referenced nothing there and
/// nothing there referenced it, which is what made the misfiling invisible.
/// The one thing it reads from there now is the default exposure, so that the
/// number lives in one place rather than in a literal here that would drift
/// from the setting's the day somebody changed it.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'contributor_registry.dart' show ContributorFailure;
import 'frame_graph.dart' show NodeFailure, PassSkip, ResourceId, SkippedPass;
import 'frame_pacing.dart' show PipelineStall;
import 'physical_camera.dart' show PhysicalCamera;
import 'render_settings.dart' show RenderSettings;

/// A bounded resource that turned something away in a frame: how much it
/// holds, and how much did not fit — since 1.0.0-rc.3.
///
/// **Every cap in the engine says what it dropped, in one place.** The light
/// list, the cube shadow rows, the fog volumes a frame marches, a particle
/// pool, a shockwave's rings: each holds a fixed number, and past it
/// something goes unshaded, unshadowed or undrawn without an error, because
/// an error would be worse than the missing lamp. A frame lists each of them
/// that overflowed in [FrameResult.overflows], so a profile, an overlay or a
/// test reads one list rather than learning a counter per feature, and a
/// plugin's own pool reports into the same list through
/// `RenderServices.reportOverflow`.
final class ResourceOverflow {
  /// [resource], which holds [capacity], turned [dropped] away this frame.
  const ResourceOverflow({
    required this.resource,
    required this.capacity,
    required this.dropped,
  });

  /// What overflowed, named as the engine names it — [lights],
  /// [pointShadowRows], [fogVolumes] — or, for a plugin's own, by its
  /// namespace (`flutter3d_particles.particles`,
  /// `flutter3d_post.shockwave.rings`).
  final String resource;

  /// How many the resource holds.
  final int capacity;

  /// How many it turned away: lights left unlit, volumes left undrawn,
  /// particles never spawned since the frame before. Above nought, or the
  /// resource is not listed.
  final int dropped;

  /// The lights a draw can be lit by — eight packed slots and the light
  /// list's `LightBuffer.maxExtraLights` — where [FrameResult.lightsDropped]
  /// is the same count.
  static const String lights = 'lights';

  /// The cube shadow atlas's rows, where [FrameResult.shadowsDenied] is the
  /// same count.
  static const String pointShadowRows = 'point shadow rows';

  /// The fog volumes a frame marches, `FogVolumeNode.maxDrawn`.
  static const String fogVolumes = 'fog volumes';

  @override
  bool operator ==(Object other) =>
      other is ResourceOverflow &&
      other.resource == resource &&
      other.capacity == capacity &&
      other.dropped == dropped;

  @override
  int get hashCode => Object.hash(resource, capacity, dropped);

  @override
  String toString() => 'ResourceOverflow($resource: $dropped past $capacity)';
}

/// What one node of the frame graph cost — `gfx-01n`'s own row.
///
/// **A frame total says a frame got slower and not where.** Four passes draw
/// in an ordinary frame — the shadows, the scene, the sky, the composite —
/// and "the frame is up twelve draw calls" is the same sentence whether the
/// shadow map gained a cascade or somebody added an overlay. Per pass, it is
/// one sentence and it names the pass.
///
/// A class rather than a record, so a field the telemetry learns to keep
/// later is an addition and not a break for whoever reads it. Kept while
/// `RenderSettings.telemetry` records nodes; [micros] and [gpuMicros] are
/// read only while it records times.
final class FramePass {
  /// The timing and counts of the node [name], as the renderer filled them.
  const FramePass({
    required this.name,
    required this.active,
    required this.micros,
    required this.gpuMicros,
    required this.drawCalls,
    required this.triangles,
    required this.pipelineSwitches,
  });

  /// The graph node's own name.
  final String name;

  /// What `RenderNode.isActive` said at the node this timing came from. See
  /// [FrameResult.passes] for why absence, not `false`, is how a pass that
  /// did not run is reported.
  final bool active;

  /// Wall-clock time inside this node's own `execute`; nought while the
  /// telemetry is not timing.
  final int micros;

  /// What the GPU spent in the passes this node opened, or null where the
  /// device does not measure it — `H2` — or the telemetry is not timing.
  /// See `DeviceFeature.gpuTimestamps`.
  final int? gpuMicros;

  /// Draws this node encoded. Zero for a node that only moves textures
  /// about — the composite's own full-screen triangle is a draw and counts.
  final int drawCalls;

  /// Triangles those draws covered.
  final int triangles;

  /// How often the pipeline changed between those draws.
  final int pipelineSwitches;

  @override
  String toString() =>
      'FramePass($name, ${micros}us'
      '${gpuMicros == null ? '' : ', gpu ${gpuMicros}us'}, '
      '$drawCalls draws, $triangles triangles)';
}

/// What one resource of the frame graph stood on this frame: the texture a
/// version of it held last, and how many versions the frame made of it.
///
/// One per resource a node read, wrote or provided, kept while
/// `RenderSettings.telemetry` records nodes, in `FrameResult.resources`.
/// Typed, so a profiler or a capture tool reads the id and the size rather
/// than parsing a label.
final class FrameResourceUse {
  /// The use of the resource [id] over the frame, as the renderer filled it.
  const FrameResourceUse({
    required this.id,
    required this.versions,
    required this.width,
    required this.height,
    required this.format,
    required this.bytes,
  });

  /// The resource, as the graph's nodes declare it.
  final ResourceId id;

  /// How many versions of it the frame bound: one for a target drawn once,
  /// more for one a chain of passes reads and writes back.
  final int versions;

  /// The size and format of the texture its last version stood on.
  final int width;

  /// Height in pixels of the texture its last version stood on.
  final int height;

  /// Format of the texture its last version stood on.
  final TextureFormat format;

  /// What that texture holds, by `FrameResources`' own account of a
  /// texture: its base level and its chain, the floor every backend sits on.
  final int bytes;

  @override
  String toString() =>
      'FrameResourceUse(${id.name}, $versions version(s), ${width}x$height '
      '${format.name}, $bytes B)';
}

/// What smoothed the edges of a frame, as opposed to what was asked for —
/// `gfx-20n`.
///
/// **Two mechanisms that a caller thinks of as one setting, and one of them
/// turns itself off.** Multisampling belongs to the scene pass's attachments;
/// the post-process pass is a node in the graph. They are asked for
/// separately and they interact: attachments in one target must agree on
/// sample count, so the moment anything consumes the surface buffer the scene
/// pass stops multisampling — switch occlusion on and the edges get worse,
/// with nothing anywhere saying why.
///
/// That is the readback this type exists for. [msaaDeclined] names the reason
/// rather than leaving a caller to compare a sample count against a setting
/// and guess.
final class EffectiveAntiAliasing {
  /// What the frame's anti-aliasing turned out to be, as the renderer
  /// filled it.
  const EffectiveAntiAliasing({
    required this.msaaSamples,
    required this.fxaa,
    required this.msaaDeclined,
    this.temporal = false,
  });

  /// Samples the scene pass actually drew with. One means none.
  final int msaaSamples;

  /// Whether the scene was jittered and resolved across frames — `R1`. On,
  /// this is the reason [msaaSamples] is one.
  final bool temporal;

  /// Whether the post-process pass ran.
  ///
  /// Derivable from `FrameResult.passes`, and stated here anyway: a caller
  /// asking "what smoothed my edges" should get one answer rather than a
  /// number and a list to search.
  final bool fxaa;

  /// Why multisampling was not used, or null when it was — or when nobody
  /// asked for it.
  ///
  /// A sentence rather than a code, because there are exactly two reasons and
  /// both are things a caller can act on: the device has no multisampled
  /// offscreen target, or something in this frame reads the surface buffer.
  final String? msaaDeclined;

  /// Whether the frame got no anti-aliasing at all.
  bool get isNone => msaaSamples <= 1 && !fxaa && !temporal;

  @override
  String toString() =>
      'EffectiveAntiAliasing(msaa $msaaSamples, fxaa $fxaa'
      '${temporal ? ", temporal" : ""}'
      '${msaaDeclined == null ? "" : ", msaa declined: $msaaDeclined"})';
}

/// One rendered frame.
final class FrameResult {
  /// The result of frame [frame], as the renderer filled it.
  const FrameResult({
    required this.frame,
    required this.cpuMicros,
    required this.submitMicros,
    required this.drawCalls,
    required this.triangles,
    required this.instances,
    required this.culled,
    required this.pipelineSwitches,
    required this.debugLines,
    required this.lights,
    required this.lightsDropped,
    required this.pipelines,
    required this.shadowCasters,
    required this.skinnedDraws,
    this.shadowsDenied = 0,
    this.batchedDraws = 0,
    this.multiviewViews = 0,
    this.multiviewDeclined,
    this.wireframeDeclined = false,
    this.alphaToCoverageDeclined = false,
    this.targetBytes = 0,
    this.exposure = RenderSettings.defaultExposure,
    this.passes = const <FramePass>[],
    this.resources = const <FrameResourceUse>[],
    this.skipped = const <SkippedPass>[],
    this.antiAliasing = const EffectiveAntiAliasing(
      msaaSamples: 1,
      fxaa: false,
      msaaDeclined: null,
    ),
    this.pipelineStalls = const <PipelineStall>[],
    this.pipelineRefusals = const <PipelineRefusedException>[],
    this.nodeFailures = const <NodeFailure>[],
    this.held = false,
    this.overflows = const <ResourceOverflow>[],
    this.contributorFailures = const <ContributorFailure>[],
  });

  /// The contributors that threw since the frame before, in the order they
  /// threw, each with whose it was and what the engine was asking —
  /// quarantined from then on, and drawn by no frame after — since
  /// 1.0.0-rc.3.
  ///
  /// **Told once, on the frame that met it**, as [nodeFailures] are: what a
  /// debug build reports, and what a test asserts on. Empty on every frame
  /// nothing threw in.
  final List<ContributorFailure> contributorFailures;

  /// Every bounded resource that turned something away this frame, each
  /// once — since 1.0.0-rc.3. Empty on a frame where everything fitted,
  /// which is nearly every frame.
  ///
  /// The engine's own caps ([ResourceOverflow.lights],
  /// [ResourceOverflow.pointShadowRows], [ResourceOverflow.fogVolumes])
  /// and what contributors, nodes and render programs reported through
  /// `RenderServices.reportOverflow` while the frame drew. A resource
  /// reported more than once in a frame — once for each view — is listed
  /// once, with the most it dropped in any one report.
  final List<ResourceOverflow> overflows;

  /// The entry of [overflows] for [resource], or null when it fitted.
  ResourceOverflow? overflowOf(String resource) {
    for (final entry in overflows) {
      if (entry.resource == resource) return entry;
    }
    return null;
  }

  /// The nodes a plugin or the application placed that threw in this
  /// frame, each with whose it was — quarantined from the next frame on,
  /// where [skipped] lists each as `PassSkip.failed`.
  ///
  /// **Told once, on the frame that met it**, as [pipelineRefusals] are:
  /// what a debug build reports (`SceneSurface`, under `Flutter3dView`,
  /// hands each to `FlutterError.reportError`), and what a test asserts on.
  /// Empty on
  /// every frame nothing threw in.
  final List<NodeFailure> nodeFailures;

  /// Pipelines the device would not build that this frame met for the first
  /// time, one entry per pipeline — taken from
  /// `GraphicsDevice.pipelineRefusals`.
  ///
  /// **Told once, on the frame that met it.** The draws that needed one were
  /// skipped and the rest of the frame drew; the backend builds it again at
  /// its next use, at most `PipelineRefusals.maxBuilds` times, and skips its
  /// draws for good after that, without telling this list again. Empty on
  /// every frame of a device whose driver builds everything, and on every
  /// frame of a backend that does not report.
  final List<PipelineRefusedException> pipelineRefusals;

  /// Pipelines this frame built that took longer than
  /// `FramePacing.stallThreshold`, each with the material and geometry that
  /// asked for it — `A1.7`. Empty on almost every frame, and on every frame
  /// drawn inside `Renderer.warmUp`, which is where builds are meant to be.
  final List<PipelineStall> pipelineStalls;

  /// Whether this is the previous frame handed back again because the GPU
  /// was `FramePacing.framesInFlight` frames behind — `A1.4`.
  ///
  /// A held result is the last drawn one with this set: the same [frame] to
  /// present, the same counters. Nothing was drawn and no time was spent on
  /// the GPU's behalf; `Renderer.heldFrames` counts these.
  final bool held;

  /// [exposure] as an exposure value at ISO 100, in `PhysicalCamera`'s
  /// units — what a camera's dial would read for the exposure this frame
  /// used, whether a camera, a multiplier or the auto exposure meter set it.
  double get ev100 => PhysicalCamera.ev100ForExposure(exposure);

  /// This result again, marked [held]: what `Renderer.render` answers while
  /// the GPU is behind.
  FrameResult toHeld() => FrameResult(
    frame: frame,
    cpuMicros: cpuMicros,
    submitMicros: submitMicros,
    drawCalls: drawCalls,
    triangles: triangles,
    instances: instances,
    culled: culled,
    pipelineSwitches: pipelineSwitches,
    debugLines: debugLines,
    lights: lights,
    lightsDropped: lightsDropped,
    pipelines: pipelines,
    shadowCasters: shadowCasters,
    skinnedDraws: skinnedDraws,
    shadowsDenied: shadowsDenied,
    batchedDraws: batchedDraws,
    multiviewViews: multiviewViews,
    multiviewDeclined: multiviewDeclined,
    wireframeDeclined: wireframeDeclined,
    alphaToCoverageDeclined: alphaToCoverageDeclined,
    targetBytes: targetBytes,
    exposure: exposure,
    passes: passes,
    resources: resources,
    skipped: skipped,
    antiAliasing: antiAliasing,
    pipelineStalls: pipelineStalls,
    pipelineRefusals: pipelineRefusals,
    held: true,
    overflows: overflows,
  );

  /// How many individual draws the automatic batcher replaced — `gfx-67n`.
  ///
  /// Zero unless `RenderSettings.batchIdenticalDraws` asked for it. A hundred
  /// identical meshes drawn in one call look exactly like a hundred drawn in a
  /// hundred, so the saving needs a number: this is `100` for that frame, and
  /// `drawCalls` is the figure it came off.
  final int batchedDraws;

  /// How many views the scene pass drew in one pass, through
  /// `DeviceFeature.multiview` — since 1.0.0-rc.3. Nought for a frame that
  /// drew its views a viewport at a time, which is every frame unless
  /// `RenderSettings.multiview` asks and the frame and the device allow.
  final int multiviewViews;

  /// Why a frame that asked for `RenderSettings.multiview` drew its views a
  /// viewport at a time, in a sentence; null when it did not ask, or drew
  /// them in one pass — since 1.0.0-rc.3.
  final String? multiviewDeclined;

  /// What actually smoothed the edges — `gfx-20n`.
  ///
  /// Beside [skipped] rather than folded into it, because multisampling is
  /// not a pass: it is a property of the scene pass's attachments, and a
  /// frame that quietly stopped multisampling has no node to report.
  final EffectiveAntiAliasing antiAliasing;

  /// Every registered pass that did not run this frame, and why — `gfx-39n`.
  ///
  /// [passes] says what ran and what each cost. This says what did not, which
  /// is the harder question and the one that actually gets asked: a frame
  /// missing its occlusion looks exactly like a frame whose occlusion did
  /// nothing, and [culled] only counts them.
  ///
  /// It joins [shadowsDenied], [wireframeDeclined] and [exposure] rather than
  /// starting a new convention — this class already answers "you asked for
  /// something and here is what you actually got" three times, and those three
  /// each needed their own field because there was no general form. This is
  /// the general form.
  ///
  /// Two kinds of entry are not passes. A step switched off through
  /// `RenderSettings.without` is named here under its own name with
  /// [PassSkip.switchedOff], whether or not it has a pass — the tone curve
  /// does not. And a request the frame declined is named under one of
  /// [declinedNames] with [PassSkip.declined]; the fields that report the
  /// same facts stay beside it.
  final List<SkippedPass> skipped;

  /// The names [skipped] reports a declined request under, each with
  /// [PassSkip.declined] — none of them a pass:
  ///
  ///  * `wireframe` — [wireframeDeclined];
  ///  * `alpha to coverage` — [alphaToCoverageDeclined];
  ///  * `multisampling` — [EffectiveAntiAliasing.msaaDeclined] was set;
  ///  * `point shadow rows` — [shadowsDenied] above nought.
  static const List<String> declinedNames = <String>[
    'wireframe',
    'alpha to coverage',
    'multisampling',
    'point shadow rows',
  ];

  /// The [PassSkip.declined] entries for the four requests a frame can
  /// decline, in [declinedNames]' order — what the renderer appends to
  /// [skipped].
  static List<SkippedPass> declinedSkips({
    required bool wireframe,
    required bool alphaToCoverage,
    required bool multisampling,
    required int shadowsDenied,
  }) => <SkippedPass>[
    if (wireframe)
      SkippedPass(name: declinedNames[0], reason: PassSkip.declined),
    if (alphaToCoverage)
      SkippedPass(name: declinedNames[1], reason: PassSkip.declined),
    if (multisampling)
      SkippedPass(name: declinedNames[2], reason: PassSkip.declined),
    if (shadowsDenied > 0)
      SkippedPass(name: declinedNames[3], reason: PassSkip.declined),
  ];

  /// Why [name] did not run this frame, or null if it ran or was never
  /// registered.
  ///
  /// The two nulls are deliberately one: a caller holding a name from
  /// [passes] is asking about a pass that ran, and a caller holding a name
  /// from nowhere has a question this frame cannot answer. Telling those
  /// apart is `FrameGraphException`'s job, at compile, where a name nothing
  /// carries is refused outright.
  PassSkip? skipReasonOf(String name) {
    for (final entry in skipped) {
      if (entry.name == name) return entry.reason;
    }
    return null;
  }

  /// The exposure the composite used: the setting's, or — with auto exposure
  /// on — what the meter had adapted to by this frame.
  ///
  /// Reported because it is the one number in the frame that the settings do
  /// not decide, and a HUD, a test or a person asking "why is this frame so
  /// bright" has nowhere else to read it.
  final double exposure;

  /// The texture the frame was drawn into.
  ///
  /// A handle and not a `ui.Image`, which is the whole of the change: an image
  /// is what *one* backend can produce for free, and asking every backend for
  /// one costs a GPU->CPU->GPU round trip on any that cannot. Show it with
  /// `presentFrame` from `flutter3d_app`, read it with
  /// `GraphicsDevice.readPixels`, and let the backend decide which of those
  /// is cheap.
  ///
  /// It is the renderer's own target and is reused every frame, so it is valid
  /// until the next [Renderer.render] and not beyond.
  final TextureHandle frame;

  /// Wall-clock time spent inside [Renderer.render], submit included.
  ///
  /// This is what the renderer costs the UI thread. It is not the GPU cost: the
  /// frame is still executing when this number is taken.
  final int cpuMicros;

  /// Wall-clock time inside `CommandBuffer.submit`. Not a GPU timestamp —
  /// no backend here exposes one — but enough to notice a regression.
  final int submitMicros;

  /// Draw calls the frame issued, across every pass, a count.
  final int drawCalls;

  /// Triangles actually drawn this frame — `view-17`'s own row. A batch's
  /// mesh counts once per instance; a plain [MeshNode] once. Not derived
  /// from [drawCalls]: a single instanced draw call can carry any number of
  /// these, which is the whole reason instancing is cheaper than [drawCalls]
  /// alone would suggest.
  final int triangles;

  /// Instances drawn through an [InstancedMeshNode], summed across every
  /// batch in the frame — `view-17`'s own row, alongside [triangles]. Zero
  /// when nothing in the frame batches. An ordinary [MeshNode] is one draw,
  /// not one instance of itself, so it does not add to this count — the same
  /// reason [pipelineSwitches] counts a pipeline change and not every draw
  /// that kept the same one.
  final int instances;

  /// Meshes rejected by frustum culling, so the win is visible.
  final int culled;

  /// How often the pipeline changed. With sorting working this should be close
  /// to the number of distinct lighting models in view.
  final int pipelineSwitches;

  /// Line segments submitted by the debug overlay, zero when it is off.
  final int debugLines;

  /// Lights actually shaded this frame.
  final int lights;

  /// Lights the scene holds beyond the eight one packing can carry.
  ///
  /// It used to mean lights going unlit, and it no longer does: above zero, the
  /// renderer stops handing every draw the same eight and picks eight per
  /// object instead, so the ninth lamp lights what stands beside it. What the
  /// number reports now is that the frame is in that regime — worth watching,
  /// because the selection is a per-draw cost that a scene inside eight lights
  /// never pays, and worth knowing before reading a profile.
  final int lightsDropped;

  /// Whether `RenderSettings.wireframe` was asked for and could not be given.
  ///
  /// **The backends refuse a polygon mode they have no line primitives for,
  /// loudly and by design — and the engine was swallowing the refusal.** A
  /// caller that set `wireframe: true` on the WebGL or software backend got a
  /// solid model, no exception and no word anywhere, which is the one place
  /// this repository's own rule about backends refusing rather than
  /// substituting was undone a layer up. Reported here for the same reason
  /// [lightsDropped] is: a setting that did nothing should say so.
  final bool wireframeDeclined;

  /// Whether a material asked for `RenderMaterial.alphaToCoverage` and was drawn
  /// with its hard cutoff instead — `P7`: the device has none (Impeller, the
  /// software rasteriser), or the scene pass gave its multisampling up.
  final bool alphaToCoverageDeclined;

  /// What the targets this frame drew into or read from hold, in bytes —
  /// `P6`. Each texture once, its base level, every slice and sample: the
  /// scene's colour and depth, the surface buffer, the glow's chain, the
  /// shadow atlas, every scratch target a pass took from the pool. What a
  /// frame costs in memory before a driver's padding, and what grows when a
  /// render scale or an effect is turned up — `textureBytes` says how one is
  /// counted.
  final int targetBytes;

  /// Pipelines the renderer has built so far.
  ///
  /// Reported per frame because it is the number that has to stay put: light
  /// count, light type and material values are all uniforms, and any of them
  /// pushing this up would mean a permutation had crept in where a uniform
  /// belonged. With no runtime shader compilation, that is not a slow path —
  /// it is a wrong one.
  final int pipelines;

  /// Meshes drawn into the shadow map, zero when the pass did not run.
  final int shadowCasters;

  /// Point and spot lights that asked for a cube shadow and got no atlas row.
  ///
  /// The atlas has `shadowedLights` rows, and a light past them shades
  /// unshadowed — which one, decided by relevance and hysteresis rather than
  /// by scene order, so the count can change as the player walks. Reported for the same reason [lightsDropped] is: a
  /// `castsShadow` that did nothing should say so, rather than leave the
  /// author reading a missing shadow as a bug in the shadows.
  final int shadowsDenied;

  /// Draws that went through the skinned vertex stage.
  final int skinnedDraws;

  /// One entry per node `CompiledFrameGraph.order` actually kept this frame,
  /// in that same order — `pro-eng-05`'s own row.
  ///
  /// **Absence is the signal, not `active: false`.** `_compileFrameGraph`
  /// drops every node whose own `RenderNode.isActive` answers false before
  /// `order` is even built — bloom, with bloom off, is never asked and never
  /// appears here at all, rather than appearing with `active: false`. So
  /// `active` reads `isActive` at the same node this frame's own timing
  /// came from, and is therefore always true for anything in this list
  /// today; it is reported as its own field rather than assumed, because the
  /// two questions — "did the graph keep this node" and "what did the node
  /// itself say about its own readiness" — happen to agree now and are not
  /// the same question.
  final List<FramePass> passes;

  /// One entry per resource the frame's nodes read, wrote or provided, in the
  /// order the frame first bound each — empty unless
  /// `RenderSettings.telemetry` records nodes.
  final List<FrameResourceUse> resources;
}

/// What [Renderer.renderPost] handed back.
///
/// `pro-eng-03`'s own row: a standalone bloom-and-composite pass over a
/// colour buffer the caller supplies rather than one a scene node in the
/// same graph produced. Deliberately its own type rather than a narrower
/// [FrameResult] — a scene's own draw counts, light counts and shadow
/// counts do not exist for a call with no scene at all, and filling them
/// with zeros would read as "nothing was shaded" rather than "there was
/// never anything to shade".
final class PostFrameResult {
  /// The result of post-processing frame [frame], as the renderer filled it.
  const PostFrameResult({
    required this.frame,
    required this.cpuMicros,
    this.hdr,
  });

  /// The tone-mapped, sRGB-encoded output — the same picture the composite
  /// node inside [Renderer.render] would have written, for the same
  /// [hdr]/settings pair.
  final TextureHandle frame;

  /// The bloomed HDR buffer [renderPost] composited from, kept only when
  /// `keepHdr: true` was asked for. Null otherwise: a pooled texture
  /// nothing outside this call has a reason to hold a reference to.
  final TextureHandle? hdr;

  /// Wall-clock time spent inside [Renderer.renderPost].
  final int cpuMicros;
}
