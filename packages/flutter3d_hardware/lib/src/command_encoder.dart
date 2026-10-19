/// Recording a render pass, in the engine's own vocabulary.
///
/// **Nothing here may import a graphics API** — `tool/structure.dart` holds it.
/// See
/// `graphics/formats.dart` for why the directory exists.
///
/// ## What this is, and what it deliberately is not
///
/// Every pass this engine draws has the same shape: describe a target, open it,
/// set some rasteriser state, bind a pipeline and some buffers and textures,
/// draw, submit. That shape is what [CommandEncoder] models. It was derived by
/// reading all eight pass sites in the renderer plus the two in the extension
/// API, and **every member above the 1.0 line has at least one caller**;
/// what flutter_gpu offered that no pass in this engine used was left out
/// rather than passed through. An interface member with no user is a guess
/// about a second backend, and this file was written when there was no
/// second backend to check a guess against. The members below the line came
/// with 1.0, from what WebGPU and WebGL2 can do between them.
///
/// Instancing was on that list until mesh particles needed it, which is the
/// rule working rather than failing. It arrived when something asked, and it
/// arrived in this engine's shape — an argument on [PassEncoder.draw] and a
/// slot on the vertex binds — rather than as flutter_gpu's split into
/// `draw(vertexCount)` and `drawIndexed(indexCount)`, which would have added a
/// member no pass here had wanted. There are four drawing backends now, so
/// the guess can be checked, and it is: by a conformance test rather than a
/// golden, because they reach instancing different ways.
///
/// The stencil was on it too, and left it the same way: the x-ray stage marks
/// where an enemy is visible and paints a silhouette where it is not, and
/// that is a stencil test or nothing. It arrived whole — flutter_gpu's
/// configuration, reference and per-face split, under [PassEncoder.setStencil]
/// and [PassEncoder.setStencilReference] — because the two consumers behind
/// it, a selection outline and a portal, each want a different corner of the
/// same eight operations, and a member per corner would be three interfaces
/// for one piece of hardware.
///
/// ## Where flutter_gpu's model and the engine's intent differ
///
/// Four places, and they are the places a WebGL2 or Vulkan backend will strain.
/// They are recorded here rather than in a report because they are properties
/// of *this file*.
///
///  1. **A command buffer and its pass are fused.** flutter_gpu has both, and
///     Metal allows one open encoder per buffer with no way to end one — so
///     every site in this engine creates a buffer, opens exactly one pass and
///     submits. Ordering between passes is by *submission*, which is the fact
///     the frame graph leans on. A backend that wants many passes in one buffer,
///     or an explicit `end()` distinct from `submit()`, sees the two collapsed
///     into [CommandEncoder.submit] and has to split them again on its side.
///
///  2. **Rasteriser state is per draw, not per pipeline.** Cull mode, winding,
///     depth compare, depth write, polygon mode and blend are *pass* state on
///     Impeller, which is why they are methods here. On Vulkan they belong to
///     the pipeline object, so a Vulkan backend must accumulate these calls and
///     look a pipeline up at [PassEncoder.draw] rather than at
///     [PassEncoder.bindPipeline]. This is the sharpest divergence in the file
///     and the one that cannot be papered over: it is an Impeller shape
///     showing through, and the engine genuinely does change cull mode between
///     draws inside a pass.
///
///  3. **A uniform block is named members, not bytes.** The caller says which
///     block and which members; where the bytes live until the GPU has read
///     them, and how they are packed, is the backend's business. flutter_gpu
///     answers with a per-frame bump allocator (`HostBuffer`) and std140
///     offsets from shader reflection. That allocator used to be a parameter on
///     the extension API — `ContributorFrame.host` — which made a lifetime
///     rule of one backend into a term of the engine's vocabulary.
///
///  4. **Blend is one call.** flutter_gpu has `setColorBlendEnable` and
///     `setColorBlendEquation`; no site in this engine ever enables blending
///     without setting an equation, or sets one without enabling. So there is
///     one method and `null` means off.
///
///     The blend *constant* is the second, and it is the one place the rule at
///     the top of this file is bent rather than followed. [BlendFactor] has
///     four values that read a constant, mirrored from flutter_gpu the way the
///     rest of that enum is; flutter_gpu itself has no setter for it, so for as
///     long as there was no [PassEncoder.setBlendColor] those four were a state
///     a caller could ask for and no backend could honour — the software one
///     threw and the other two evaluated the term as zero, which is a picture
///     rather than an error. The member exists to make the enum's own promise
///     keepable, its only caller is the conformance check that holds it, and a
///     backend without the constant leaves `DeviceFeature.blendConstant` out
///     of its features and refuses.
///
/// [ScreenRect], [BlendState] and the descriptor types a pass is opened with
/// are `render_pass_descriptor.dart`, re-exported from here — this file is the
/// two verbs, [PassEncoder] and [CommandEncoder], and everything above is
/// about them.
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;

import 'capabilities.dart';
import 'compute.dart';
import 'encoder_defaults.dart';
import 'formats.dart';
import 'geometry_buffer.dart';
import 'render_pass_descriptor.dart';
import 'resources.dart';
import 'sampler.dart';
import 'shader.dart';
import 'texture.dart';
import 'vertex_layout_spec.dart';

export 'render_pass_descriptor.dart';

/// A pass that is open, into which draws are recorded.
///
/// This is what a `PassContributor` is handed: it draws into a pass it does not
/// own, so it can record but must not end. Ending belongs to whoever opened it,
/// which is why [CommandEncoder] is a separate type — the overlay stage was
/// once handed a pass whose command buffer had already been submitted, and the
/// split is that trap made unreachable by the type.
///
/// **Implementable outside this package, and stays so through 1.x.** It does
/// not grow within a major: a capability added later arrives beside it — a
/// second interface an implementation opts into, or a member with a default
/// on a base class — so an implementation written against 1.0 keeps
/// compiling.
abstract base mixin class PassEncoder {
  /// Where the rasteriser maps clip space, and onto which depths.
  ///
  /// **A [PassViewport] since 1.0.0-rc.1**: a rectangle in doubles and a depth
  /// range, where it was a [ScreenRect] of whole pixels with the depth range
  /// fixed at `[0, 1]`. A rectangle that is not whole pixels needs
  /// `DeviceFeature.fractionalViewport`; a backend calls
  /// [PassViewport.checkFeatures] on the way in and refuses one by name rather
  /// than round it. `PassViewport.ofRect` is the viewport over a [ScreenRect]'s
  /// pixels.
  void setViewport(PassViewport viewport);

  /// Where fragments survive. Bounds a draw, and — unlike a clear — is honoured
  /// by one. Whole pixels on every API, so a [ScreenRect].
  void setScissor(ScreenRect rect);

  /// How the following draws assemble their vertices.
  ///
  /// **Strips and points are capabilities, since 1.0.0-rc.1**:
  /// [PrimitiveType.triangleStrip] and [PrimitiveType.lineStrip] need
  /// `DeviceFeature.primitiveStrips`, [PrimitiveType.point] needs
  /// `DeviceFeature.pointPrimitives`, and triangle and line lists need
  /// nothing. A backend calls `PrimitiveTypeFeatures.checkFeatures` here, so
  /// a topology it lacks is refused by name from this call, before a draw.
  /// Every backend in this repository that draws lists both.
  ///
  /// **Primitive restart is always on for strips**, on every backend that
  /// lists `primitiveStrips`: an all-ones index (`IndexTypeFeatures.restartIndex`)
  /// in an indexed strip ends it, and the next index starts a new one —
  /// WebGPU's rule, and WebGL2's fixed-index restart. A list has no restart.
  ///
  /// What the contract also promises is that a backend never assembles one
  /// primitive as another, because three points drawn as a triangle is a
  /// picture nobody asked for and no error anywhere.
  ///
  /// Held by the conformance check
  /// `every primitive type is assembled as itself or refused`, which draws all
  /// five and compares how much each one painted, and draws a strip through a
  /// restart.
  void setPrimitiveType(PrimitiveType type);

  /// Filled or drawn as edges. Ask `features.has(DeviceFeature.wireframe)`
  /// before naming [PolygonMode.line]: a backend that cannot draw it throws
  /// `UnsupportedCapabilityException` rather than filling.
  void setPolygonMode(PolygonMode mode);

  /// Sets which faces the following draws discard, by the facing
  /// [setWindingOrder] decides.
  void setCullMode(CullMode mode);

  /// Sets which winding in clip space counts as front-facing for the following
  /// draws. A pass starts with [WindingOrder.counterClockwise].
  void setWindingOrder(WindingOrder order);

  /// Sets whether fragments that pass the depth test write their depth.
  /// Meaningful only against a depth attachment that is not read-only.
  void setDepthWrite({required bool enabled});

  /// Sets how a fragment's depth is compared with the stored one;
  /// [CompareFunction.always] passes every fragment.
  void setDepthCompare(CompareFunction compare);

  /// The stencil test for the draws that follow.
  ///
  /// [front] applies to front-facing triangles and, when [back] is null, to
  /// back-facing ones as well — which is what every caller in this engine
  /// wants, and why the second is optional rather than required. A pass
  /// starts with [StencilState.disabled] on both faces, whatever the previous
  /// pass left, and a caller that turned the test on says
  /// `setStencil(StencilState.disabled)` when it is done: on a backend whose
  /// setters are global context state, the next draw inherits this one's.
  ///
  /// Meaningful only against a depth attachment whose format
  /// `TextureFormatStencil.hasStencil` says carries one. Ask
  /// `features.has(DeviceFeature.stencil)` before configuring it at all.
  void setStencil(StencilState front, {StencilState? back});

  /// The value the stencil test compares against and
  /// [StencilOperation.setToReferenceValue] stores. Eight bits; zero until
  /// set.
  ///
  /// A wider value keeps its low eight bits and loses the rest, on every
  /// backend, through [StencilState.narrowReference] — see it for why the
  /// three would otherwise each answer differently.
  void setStencilReference(int value);

  /// Blending for one colour attachment; null switches it off.
  ///
  /// [attachment] is an index into `RenderPassDescriptor.colors`.
  ///
  /// **Honoured only where `features.has(DeviceFeature.independentBlend)`
  /// is true**, and that is a term of this contract rather than a bug in the
  /// backends that answer false. Impeller passes the index to flutter_gpu's
  /// `colorAttachmentIndex`, WebGPU keeps an equation per target in the
  /// pipeline, the software rasteriser keeps one for each of its first two
  /// attachments, and WebGL2 needs `OES_draw_buffers_indexed`, which is
  /// optional there. A backend without it sets attachment zero whatever index
  /// is named — so a caller that sets one state on attachment zero and a
  /// different one on attachment one gets its second call applied to the
  /// first, with no error and a plausible picture. Ask before relying on it.
  ///
  /// **What a call for attachment zero does to the others differs, as it
  /// always has**: WebGL2's plain blend functions set every draw buffer at
  /// once, and the other three set attachment zero alone. A caller that wants
  /// two attachments blended differently sets attachment zero first and every
  /// other one after it, which is the same pass on all four. Weighted blended
  /// transparency (`R8`) is that caller; the MRT probe is the other, switching
  /// attachment one off where attachment zero already is.
  void setBlend(BlendState? state, {int attachment = 0});

  /// Whether the next draws turn alpha into multisample coverage — `P7`.
  ///
  /// A masked surface drawn this way keeps its alpha rather than cutting at a
  /// threshold, and the hardware covers that share of each pixel's samples:
  /// the edge of a leaf or a fence is antialiased by the same resolve that
  /// smooths a triangle's. Off by default and after every pass begins. Ask
  /// `features.has(DeviceFeature.alphaToCoverage)` first: a device answering
  /// false ignores this, and it does nothing in a pass of one sample
  /// anywhere. Ignoring it is therefore the default.
  void setAlphaToCoverage({required bool enabled}) {}

  /// The constant the four constant-reading [BlendFactor]s multiply by.
  ///
  /// [BlendFactor.blendColor] and [BlendFactor.oneMinusBlendColor] read one
  /// channel of [color] per channel, [BlendFactor.blendAlpha] and
  /// [BlendFactor.oneMinusBlendAlpha] read its alpha for every channel — GL's
  /// `CONSTANT_COLOR`/`CONSTANT_ALPHA` split, which is what Metal and Vulkan
  /// spell the same way. **Two features since 1.0.0-rc.1**:
  /// `DeviceFeature.blendConstant` is this setter and the colour pair, which
  /// WebGPU has; `DeviceFeature.blendConstantAlpha` is the alpha pair, which
  /// it has not.
  ///
  /// **A pass starts with it at transparent black**, whatever the pass before
  /// it set, and that is the same promise [setStencilReference] makes for the
  /// same reason: on a backend whose setters are global context state the next
  /// pass would otherwise inherit this one's, and the term is a multiplier, so
  /// inheriting it moves a picture rather than breaking one. Zero is the value
  /// that makes an unset constant contribute nothing.
  ///
  /// **Ask `features.has(DeviceFeature.blendConstant)` first.** A backend
  /// without it throws `UnsupportedCapabilityException` from here *and* from
  /// [setBlend] when the state names one of the four factors, rather than
  /// drawing the term as zero — flutter_gpu exposes no blend-constant setter,
  /// so the Impeller backend is that backend today. One with the colour pair
  /// and not the alpha pair (WebGPU) refuses a state naming the alpha pair
  /// from [setBlend], through `BlendState.checkFeatures`. The refusal is the
  /// default.
  ///
  /// Held by the conformance check
  /// `a blend constant reaches the blend, or is refused`, which draws with the
  /// constant on a backend that has one and demands the two refusals from a
  /// backend that has not.
  void setBlendColor(LinearColor color) =>
      refuseByDefault(this, DeviceFeature.blendConstant);

  /// Binds the pair of stages the following draws run.
  ///
  /// **Bindings do not survive this call, on any backend.** Every buffer,
  /// uniform block and texture binding is forgotten, as [clearBindings]
  /// forgets them, even when the same pipeline is bound again. The flutter_gpu
  /// backend must: its pass replays every binding it has ever been handed at
  /// each draw, keyed by the shader that bound it, and a stale block from the
  /// previous pipeline's shader can land on a slot the new pipeline reads.
  /// Until 0.8.0 the rule said "free to drop", and the software rasteriser
  /// kept everything, so a draw that forgot a block read the previous draw's
  /// there and drew a plausible picture while Metal failed. Every site in this
  /// engine therefore binds what a draw needs *after* binding its pipeline,
  /// never before.
  ///
  /// **A slot the stage declares and the draw leaves unbound is the caller's
  /// mistake, and never another draw's resource.** A backend that can see it
  /// (WebGL2 and WebGPU reflect every stage) names it in its debug errors; one
  /// that cannot must at least not serve it something bound for a different
  /// slot or a different draw.
  void bindPipeline(PipelineHandle pipeline);

  /// Binds geometry the device already holds — a mesh, or the one triangle
  /// every full-screen pass draws.
  ///
  /// [slot] is which of the pipeline's [VertexLayoutDescriptor.buffers] this fills.
  /// Zero is the only slot anything used before instancing, and slots must be
  /// filled densely — see the note on [VertexLayoutDescriptor].
  void bindVertexBuffer(GeometryBuffer buffer, int vertexCount, {int slot = 0});

  /// Binds vertices built this frame.
  ///
  /// The bytes are consumed by the time this returns; where they live until the
  /// GPU has read them is the backend's problem, which is the whole reason this
  /// takes bytes rather than a buffer the caller had to allocate.
  ///
  /// This is where per-instance data goes: it is built every frame from a
  /// simulation, which is exactly what this method is for.
  void bindVertexData(ByteData bytes, int vertexCount, {int slot = 0});

  /// Binds indices the device already holds. [IndexType.int32] needs
  /// `DeviceFeature.indexUint32` since 1.0.0-rc.1; a backend calls
  /// `IndexTypeFeatures.checkFeatures` here and in [bindIndexData].
  void bindIndexBuffer(GeometryBuffer buffer, IndexType type, int indexCount);

  /// Binds indices built this frame. See [bindVertexData] and
  /// [bindIndexBuffer].
  void bindIndexData(ByteData bytes, IndexType type, int indexCount);

  /// Fills the uniform block [blockName] of [shader] from [members] and binds
  /// it. False when the shader has no such block.
  ///
  /// **A block the compiler dropped is false; a block missing a member the
  /// caller named throws.** The two look alike and are not: a compiler drops a
  /// whole block nothing reads, which is ordinary and which the caller is
  /// entitled to shrug at, but a block that exists *without* one of the members
  /// written into it means the two ends disagree about its shape. Zeros are a
  /// plausible value for most of what goes through here — a shadow strength of
  /// zero is a scene with no shadows and no error — so silence there is
  /// indistinguishable from working.
  ///
  /// That distinction is load-bearing in the other direction too: binding a
  /// block a compiled shader does not have takes the process down with no Dart
  /// stack, which is why the block case is a return value rather than a throw.
  ///
  /// **This doc comment used to say the opposite**, on the grounds that "the
  /// unlit model legitimately has no `light_direction`". It has one: `FragInfo`
  /// is declared once, in `lib/surface.glsl`, and every shader that reads any
  /// of it includes the whole block. The web backend threw all along and drew
  /// every golden, which is what settled it — the same bundle was a named
  /// exception in a browser and a quietly wrong picture on a phone.
  ///
  /// A backend with no reflection of its shaders cannot tell the two apart and
  /// is not asked to: the software rasteriser hands the block to a Dart shader
  /// that looks up what it needs by name, so a member nobody reads costs a map
  /// entry. What is forbidden is a backend that *can* see the disagreement and
  /// says nothing.
  ///
  /// **So the return value is `true` unconditionally on such a backend**, and a
  /// caller branching on it must know that. There is nothing for the software
  /// rasteriser to answer `false` about — a Dart stage declares no blocks, so
  /// "the compiler dropped this one" is not a state it has — and returning
  /// `false` for a block it had merely never been handed would be inventing an
  /// answer. The value is therefore a report from the backends that reflect and
  /// a constant from the one that does not, which is the honest shape and not a
  /// forgotten branch. The conformance check
  /// `a block missing a member the caller named is refused` uses exactly this
  /// to tell the two kinds of backend apart before holding either to the member
  /// rule.
  ///
  /// Every uniform in this engine is a float vector, a matrix or an array of
  /// either, which is why [Float32List] is the only value type. Integer and
  /// boolean uniforms are encoded as floats in the shaders on purpose.
  bool bindUniformBlock(
    ShaderHandle shader,
    String blockName,
    Map<String, Float32List> members,
  );

  /// Binds [texture] to the sampler called [slot] in [shader]. False when that
  /// stage declares no such sampler.
  ///
  /// **False, never a throw and never a silent success, on every backend.**
  /// Until 0.8.0 this returned nothing and each backend answered a slot the
  /// stage does not have in its own way: Impeller threw "Failed to bind
  /// texture", WebGL and WebGPU did nothing, and the software rasteriser bound
  /// it anyway. So a renderer that handed `PolylineVertex` a morph texture it
  /// never declared drew every golden on three backends and failed on Metal
  /// at the first frame, for three releases. [bindUniformBlock] has always
  /// answered the same question with a bool, and now both do. A backend with
  /// no reflection of its stages answers true, for the reason
  /// [bindUniformBlock] gives.
  ///
  /// **Asked of the stage, not of the program.** A sampler the fragment stage
  /// declares is false through the vertex stage's handle, on every backend
  /// that can tell the two apart.
  ///
  /// A shader that declares a sampler must still have something bound to it,
  /// so "no texture" is a neutral texture rather than an absent binding.
  ///
  /// A null [sampler] means [SamplerDescriptor.linearRepeat], not the
  /// `SamplerDescriptor` constructor's own defaults.
  ///
  /// Stated because it was not. Both hardware backends had chosen
  /// `linearRepeat` independently, so they agreed and nobody wrote the rule
  /// down; the third backend read this interface, took the constructor
  /// defaults — nearest and clamp — and every textured picture it drew had
  /// hard seams where the others had soft ones. Two percent of every textured
  /// golden, and it looked like a filtering bug in the new backend rather than
  /// a question the contract had never answered.
  bool bindTexture(
    ShaderHandle shader,
    String slot,
    TextureHandle texture, {
    SamplerDescriptor? sampler,
  });

  /// Forgets every binding, leaving rasteriser state alone: uniform blocks,
  /// textures, every vertex slot and the index buffer with its count.
  ///
  /// Needed because bindings outlive a draw: the mesh loop leaves an index
  /// buffer and a pipeline bound, and the next thing in the pass may have a
  /// different vertex layout or no indices at all. Every backend forgets all
  /// of it; the software rasteriser used to keep the geometry, so a draw after
  /// this call re-drew the last mesh there and drew nothing everywhere else.
  void clearBindings();

  /// Draws what is bound: indexed when an index buffer is bound, and the
  /// vertices in order otherwise. [drawNonIndexed] is the 1.0 call for the
  /// second, with a first vertex and a first instance.
  ///
  /// [instanceCount] draws the bound geometry that many times, with the vertex
  /// stage seeing an instance index and reading any attribute whose
  /// [BufferLayout.stepMode] is [VertexStepMode.instance] from a per-instance
  /// buffer. One means an ordinary draw and is the only value anything asked
  /// for before mesh particles.
  ///
  /// **The one count that belongs to the draw rather than to a binding.** Every
  /// other count here travels with the thing it counts — vertices with the
  /// vertex buffer, indices with the index buffer — because that is where it is
  /// known. An instance count is not a property of any buffer: the same mesh and
  /// the same instance buffer can be drawn a hundred times or ten.
  ///
  /// Zero draws nothing, which matters because the number usually comes from a
  /// live population: a particle system with nothing alive should not be a
  /// special case at every call site.
  ///
  /// [firstIndex] and [indexCount] draw a window of the bound indices rather
  /// than all of them — `P7`. Null [indexCount] reads to the end of the
  /// binding, so leaving both out is the whole buffer, as it always was.
  ///
  /// **On the draw, not on the binding, for the reason [instanceCount] is.**
  /// One buffer holding a model's every part is bound once and drawn a part at
  /// a time, each part with its own material; a window on the binding would
  /// mean binding the same buffer again for every part to say something only
  /// the draw knows. WebGPU and Metal take a first index on the draw for the
  /// same reason, and WebGL2 takes a byte offset there.
  ///
  /// **A window past the end of the binding is refused with a [RangeError],
  /// on every backend, before anything reaches the driver** — see
  /// [indexWindow], which all four call. Left to the drivers it would be four
  /// different answers: WebGL2 reports `INVALID_OPERATION` and draws nothing,
  /// WebGPU invalidates the whole pass, Metal leaves it undefined, and the
  /// software rasteriser would read past its bytes and throw from somewhere
  /// that names none of them. Held by the conformance check
  /// `a window of the index buffer draws that window`.
  ///
  /// **A draw whose pipeline would not build is skipped, never thrown** —
  /// every backend, and one from outside this repository owes the same. A
  /// driver that links lazily refuses here, at the first draw; the backend
  /// reports it to `GraphicsDevice.pipelineRefusals` and returns, and the
  /// draws that follow with a pipeline left refused do nothing. A throw here
  /// fails the frame, and a frame that fails for a driver's reason fails
  /// again at the next one.
  void draw({int instanceCount = 1, int firstIndex = 0, int? indexCount});

  // ------------------------------------------------------------------------
  // Since 1.0. Each member below is gated by a `DeviceFeature` and throws
  // `UnsupportedCapabilityException` on a device without it, before anything reaches
  // the driver — so a caller can ask `features` once, and a backend that
  // cannot do something says so in the same words as every other.
  //
  // These complete the contract against what WebGPU and WebGL2 can do
  // between them, rather than following a pass of this engine that asked,
  // which is the rule at the top of this file. The 1.0 rule is the other
  // one: a backend that gains a capability changes, and this list does not.
  //
  // **Every one has a default body**, and it is that refusal, so an encoder
  // from outside this repository written against 1.0.0 keeps compiling when
  // a minor adds a member here, and states exactly what its device's features
  // do: that it lacks the capability. A backend that has it overrides.
  // ------------------------------------------------------------------------

  /// An indexed draw with every argument a native draw takes — `P7`'s window,
  /// plus a base vertex added to each index and a first instance.
  ///
  /// [draw] is this with a zero base vertex and first instance, and stays the
  /// call for that. A non-zero [IndexedDraw.baseVertex] or
  /// [IndexedDraw.firstInstance] needs `DeviceFeature.baseVertexBaseInstance`
  /// (WebGL2 has it only through an extension); with both zero this works on
  /// every device. The window is held to the binding as [draw]'s is.
  ///
  /// By default that is what it does: [draw] for both bases zero, the refusal
  /// otherwise.
  void drawIndexed(IndexedDraw draw) {
    if (draw.usesBaseVertexOrInstance) {
      refuseByDefault(this, DeviceFeature.baseVertexBaseInstance);
    }
    this.draw(
      instanceCount: draw.instanceCount,
      firstIndex: draw.firstIndex,
      indexCount: draw.indexCount,
    );
  }

  /// Several indexed draws of the same bindings in one call —
  /// `DeviceFeature.multiDraw`. Each entry follows [drawIndexed]'s rules.
  ///
  /// The call a batch of submeshes sharing one pipeline wants: WebGL2 turns
  /// it into one `WEBGL_multi_draw` call, and a backend without a native
  /// form may loop, which costs calls and not correctness.
  void multiDraw(List<IndexedDraw> draws) =>
      refuseByDefault(this, DeviceFeature.multiDraw);

  /// [drawCount] indirect indexed draws read from [arguments], twenty bytes
  /// each from [offsetInBytes] — `DeviceFeature.multiDrawIndirect`. When
  /// [countBuffer] is given, the number actually drawn is the 32-bit value it
  /// holds at [countOffsetInBytes], at most [drawCount]: a culling compute
  /// pass decides how many survive and nothing reads the number back.
  void multiDrawIndirect(
    StorageBuffer arguments,
    int drawCount, {
    int offsetInBytes = 0,
    StorageBuffer? countBuffer,
    int countOffsetInBytes = 0,
  }) => refuseByDefault(this, DeviceFeature.multiDrawIndirect);

  /// Replays [bundles] into this pass — `DeviceFeature.renderBundles`.
  ///
  /// Each bundle was recorded against attachments of the formats and sample
  /// count this pass has (see [RenderBundleDescriptor]); one that does not
  /// match throws an [ArgumentError]. **State does not leak either way**: the
  /// pipeline, bindings and per-draw state are what each bundle set for
  /// itself, and after the call this pass's bindings are forgotten as
  /// [clearBindings] forgets them, as WebGPU specifies.
  void executeBundles(List<RenderBundle> bundles) =>
      refuseByDefault(this, DeviceFeature.renderBundles);

  /// Starts counting into query [queryIndex] of [querySet], a
  /// [QueryType.pipelineStatistics] set — `DeviceFeature.pipelineStatisticsQuery`.
  /// The five counters are those [PipelineStatistic] lists, in its order.
  void beginPipelineStatisticsQuery(QuerySet querySet, int queryIndex) =>
      refuseByDefault(this, DeviceFeature.pipelineStatisticsQuery);

  /// Stops the query [beginPipelineStatisticsQuery] opened.
  void endPipelineStatisticsQuery() =>
      refuseByDefault(this, DeviceFeature.pipelineStatisticsQuery);

  /// Offsets the depth the next draws write — `DeviceFeature.depthBias`.
  /// [DepthBias.none] at the start of every pass.
  ///
  /// The biased depth is the one tested and written. Whether a fragment
  /// stage reading its own depth sees the bias is not promised: the native
  /// APIs disagree, and a stage that needs it adds the offset itself.
  void setDepthBias(DepthBias bias) =>
      refuseByDefault(this, DeviceFeature.depthBias);

  /// Which channels of colour attachment [attachment] the next draws may
  /// change — `DeviceFeature.colorWriteMask`. [ColorWriteMask.all] at the
  /// start of every pass. The index follows [setBlend]'s rule: honoured only
  /// where `DeviceFeature.independentBlend` is.
  void setColorWriteMask(ColorWriteMask mask, {int attachment = 0}) =>
      refuseByDefault(this, DeviceFeature.colorWriteMask);

  /// Whether the next draws clamp depth to the range instead of clipping
  /// against the near and far planes — `DeviceFeature.depthClamp`. Off at the
  /// start of every pass. What a shadow caster behind the light's near plane
  /// wants.
  void setDepthClamp({required bool enabled}) =>
      refuseByDefault(this, DeviceFeature.depthClamp);

  /// Binds [buffer] (a range of it, as `ComputeEncoder.bindStorageBuffer`
  /// does) to the storage binding [name] of a render stage —
  /// `DeviceFeature.renderStageStorage`. False when the stage declares no
  /// such binding.
  ///
  /// `StageBindings` carries no storage declarations yet (a later minor may
  /// add them as a binding kind). A backend that reflects its stages answers
  /// from that reflection; one that does not answers true,
  /// for the reason [bindUniformBlock] gives, or from what its own stages
  /// say they read.
  bool bindStorageBuffer(
    ShaderHandle shader,
    String name,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) => refuseByDefault(this, DeviceFeature.renderStageStorage);

  /// Binds level [mipLevel] of [texture] as the storage texture [name] of a
  /// render stage — `DeviceFeature.renderStageStorage`, with
  /// `ComputeEncoder.bindStorageTexture`'s format and access rules.
  bool bindStorageTexture(
    ShaderHandle shader,
    String name,
    TextureHandle texture, {
    int mipLevel = 0,
    StorageTextureAccess access = StorageTextureAccess.writeOnly,
  }) => refuseByDefault(this, DeviceFeature.renderStageStorage);

  /// Fills the uniform block [blockName] of [shader] from laid-out [bytes] —
  /// `DeviceFeature.uniformBytes`. See `ComputeEncoder.bindUniformBytes`.
  bool bindUniformBytes(
    ShaderHandle shader,
    String blockName,
    ByteData bytes,
  ) => refuseByDefault(this, DeviceFeature.uniformBytes);

  /// Binds [sizeInBytes] bytes of [buffer] from [offsetInBytes] as the
  /// uniform block [blockName] of [shader] — `DeviceFeature.uniformBuffers`,
  /// since 1.0.0-rc.1. A null [sizeInBytes] means the rest of the buffer, as
  /// [bindStorageBuffer]'s does. False when the stage declares no such
  /// block, as [bindUniformBlock] answers.
  ///
  /// The buffer must have been made with `BufferUsage.uniform`; the bytes
  /// are laid out as the block's `UniformMemberLayout` says, as
  /// [bindUniformBytes]'s are. [offsetInBytes] is a multiple of
  /// `DeviceLimits.minUniformBufferOffsetAlignment`. The range covers at
  /// least the block's declared size, rounded up by the backend where its
  /// API needs it (a 256-byte constant buffer view, WebGPU's
  /// `minBindingSize`), and is at most
  /// `DeviceLimits.maxUniformBufferBindingSize`. The bytes are read when the
  /// draw executes, not when this returns: a `GraphicsDevice.writeBuffer`
  /// before the pass is submitted is what the draw sees.
  bool bindUniformBuffer(
    ShaderHandle shader,
    String blockName,
    StorageBuffer buffer, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) => refuseByDefault(this, DeviceFeature.uniformBuffers);

  /// An indexed draw whose counts [arguments] holds at [offsetInBytes] — see
  /// `drawIndexedIndirectArguments` for the twenty bytes — against the bound
  /// index buffer. The buffer must have been made with
  /// [BufferUsage.indirect]. `DeviceFeature.indirectDraw`; a non-zero first
  /// instance needs `DeviceFeature.indirectFirstInstance` as well.
  ///
  /// **That second rule cannot be checked at the call.** The arguments live
  /// on the GPU, written by a pass the CPU never reads back, so no backend
  /// can refuse them here. On a device without `indirectFirstInstance` a
  /// draw whose arguments name a non-zero first instance is undefined —
  /// WebGPU skips it without a word. Ask before writing one.
  void drawIndirect(StorageBuffer arguments, {int offsetInBytes = 0}) =>
      refuseByDefault(this, DeviceFeature.indirectDraw);

  /// Draws [vertexCount] vertices from [firstVertex] in order, with no index
  /// buffer, [instanceCount] times from [firstInstance] —
  /// `DeviceFeature.nonIndexedDraw`. The bound index buffer, if any, is
  /// ignored rather than forgotten.
  ///
  /// A non-zero [firstVertex] or [firstInstance] needs
  /// `DeviceFeature.baseVertexBaseInstance` as well, as [drawIndexed]'s base
  /// vertex and first instance do: the same backends lack both.
  void drawNonIndexed({
    required int vertexCount,
    int firstVertex = 0,
    int instanceCount = 1,
    int firstInstance = 0,
  }) => refuseByDefault(this, DeviceFeature.nonIndexedDraw);

  /// Starts counting the samples the next draws pass into query
  /// [queryIndex] of `RenderPassDescriptor.occlusionQuerySet` —
  /// `DeviceFeature.occlusionQuery`. One query open at a time.
  void beginOcclusionQuery(int queryIndex) =>
      refuseByDefault(this, DeviceFeature.occlusionQuery);

  /// Stops the query [beginOcclusionQuery] opened.
  void endOcclusionQuery() =>
      refuseByDefault(this, DeviceFeature.occlusionQuery);

  // ------------------------------------------------------------------------
  // 1.0: debug groups. Bodies that do nothing, so an encoder written before
  // them keeps compiling, and a backend whose API has no markers is right to
  // leave them alone.
  // ------------------------------------------------------------------------

  /// Opens a named group around the commands recorded until the matching
  /// [popDebugGroup], for a GPU debugger or a frame capture to show as one
  /// node. Groups nest. Does nothing on a backend without markers.
  void pushDebugGroup(String label) {}

  /// Closes the group the last [pushDebugGroup] opened.
  void popDebugGroup() {}

  /// Marks one point in the command stream with [label].
  void insertDebugMarker(String label) {}
}

/// Records draws once, to be replayed into many passes —
/// `GraphicsDevice.createRenderBundleEncoder`.
///
/// A [PassEncoder] whose recording is kept rather than submitted: everything
/// a pass can record except the members that belong to a pass rather than to
/// its draws. [setViewport], [setScissor], [setBlendColor],
/// [setStencilReference], the queries and [executeBundles] throw a
/// [StateError] here — WebGPU's bundle has none of them, and a backend that
/// replays by re-recording would otherwise apply them to the wrong pass.
///
/// A `bind…` call inside a bundle answers from the stage's declarations at
/// recording time — false for a slot the stage does not declare, exactly as
/// in a pass — because nothing is bound until the bundle is replayed. A
/// backend may implement a bundle natively (WebGPU) or by recording the calls
/// and replaying them into the pass (WebGL2, the software rasteriser).
///
/// [multiDrawIndirect] with a count buffer may be refused here with a
/// [StateError] as well: WebGPU's bundles have no indirect count.
///
/// **Implementable outside this package, and stays so through 1.x.** It does
/// not grow within a major: a capability added later arrives beside it — a
/// second interface an implementation opts into, or a member with a default
/// on a base class — so an implementation written against 1.0 keeps
/// compiling.
base mixin RenderBundleEncoder on PassEncoder {
  /// Ends recording. The encoder may not be used afterwards.
  RenderBundle finish({String? label});
}

/// The window of [bound] indices a draw reads, from [firstIndex] for
/// [indexCount] of them, or to the end when [indexCount] is null.
///
/// **For a backend's [PassEncoder.draw]**, so that all four refuse the same
/// windows in the same words rather than each reaching its driver's own
/// answer. Throws a [RangeError] naming the three numbers when the window
/// does not lie inside the binding.
IndexWindow indexWindow(int bound, {int firstIndex = 0, int? indexCount}) {
  final count = indexCount ?? bound - firstIndex;
  if (firstIndex < 0 || count < 0 || firstIndex + count > bound) {
    throw RangeError(
      'a draw of $count indices from index $firstIndex reads past the '
      '$bound the index binding holds. Draw a window inside it, or bind the '
      'buffer whose indices the window means.',
    );
  }
  return IndexWindow(first: firstIndex, count: count);
}

/// The run of bound indices one draw reads, as [indexWindow] answers it.
final class IndexWindow {
  /// [count] indices from index [first].
  const IndexWindow({required this.first, required this.count});

  /// The first index the draw reads, counted in indices from the start of
  /// the binding.
  final int first;

  /// How many indices the draw reads from [first].
  final int count;

  @override
  bool operator ==(Object other) =>
      other is IndexWindow && other.first == first && other.count == count;

  @override
  int get hashCode => Object.hash(first, count);

  @override
  String toString() => 'IndexWindow(first: $first, count: $count)';
}

/// A pass somebody opened, and must therefore close.
///
/// Held by whatever created it — a `RenderNode`, or the renderer's own passes.
/// A `PassContributor` gets the [PassEncoder] half instead and cannot submit.
///
/// **Implementable outside this package, and stays so through 1.x.** It does
/// not grow within a major: a capability added later arrives beside it — a
/// second interface an implementation opts into, or a member with a default
/// on a base class — so an implementation written against 1.0 keeps
/// compiling.
base mixin CommandEncoder on PassEncoder {
  /// Ends the pass and hands it to the queue.
  ///
  /// Passes execute in submission order, and that — not the order passes were
  /// built in — is the ordering the frame graph derives and this engine relies
  /// on. Nothing may be recorded afterwards.
  void submit();
}
