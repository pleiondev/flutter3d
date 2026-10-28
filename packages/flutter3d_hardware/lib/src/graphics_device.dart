/// The backend, as a value.
///
/// **Nothing in this package may import `flutter_gpu`** —
/// `tool/structure.dart`'s "the hardware layer names no graphics API" rule
/// enforces it, over every file in this package's `lib/`.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Flutter3dException, UnsupportedCapabilityException;
import 'package:meta/meta.dart';

import 'backend_id.dart';
import 'capabilities.dart';
import 'command_encoder.dart';
import 'compute.dart';
import 'device_exceptions.dart';
import 'device_extension.dart';
import 'format_info.dart';
import 'formats.dart';
import 'geometry_buffer.dart';
import 'gpu_timings.dart';
import 'pipeline_descriptor.dart';
import 'pipeline_refusal.dart';
import 'readback.dart';
import 'render_target_pool.dart';
import 'resources.dart';
import 'sampler.dart';
import 'shader.dart';
import 'sharing.dart';
import 'texture.dart';
import 'transfer.dart';
import 'vertex_layout_spec.dart';

/// Everything the engine needs a graphics backend for.
///
/// **A value, never a global.** flutter_gpu's own device is a singleton —
/// `gpu.gpuContext` — and reaching it from a top-level function was how the
/// renderer and its nodes made textures and command buffers. Nothing above the
/// backend does that any more: a device arrives through `Renderer.create` and
/// travels to the passes in `RenderFrame` and `ContributorFrame`. Two things
/// depend on that being true. A backend cannot be a separate package while the
/// core reaches into it, and a **fake** backend — the only way a node's drawing
/// is ever testable off a device — cannot displace a singleton.
///
/// It implements [TextureAllocator] rather than owning a second way to make a
/// texture, so `RenderTargetPool` takes the device directly and every texture
/// in the engine is created by one rule.
///
/// **Implementable outside this package, and stays so through 1.x.** It does
/// not grow within a major: a capability added later arrives beside it — a
/// second interface an implementation opts into, or a member with a default
/// on a base class — so an implementation written against 1.0 keeps
/// compiling.
///
/// ## Who owns a handle, and what `dispose` promises
///
/// Every handle a device makes — [TextureHandle], [GeometryBuffer],
/// [StorageBuffer], [PipelineHandle], [ComputePipelineHandle], [QuerySet],
/// [RenderBundle] — has **one owner**: the code that asked for it, until it
/// hands it on and says so. The owner ends it with the handle's `dispose`,
/// which gives it back to this device once (the device's `release…` member is
/// the same call from the other side). A container documents whether it owns
/// what it holds or borrows it.
///
/// - **Disposing twice is a mistake.** A debug build asserts on the second
///   call; a release build ignores it.
/// - **Using a disposed handle is a mistake.** A backend calls
///   `debugCheckLive` (from `package:flutter3d_hardware/backend.dart`) before
///   it binds, draws from, copies or reads a handle, so a debug build names
///   the call that used it; a release build does not check.
/// - **What release frees is the backend's.** WebGL2 deletes the object,
///   WebGPU destroys it, the software rasteriser drops its lists, and on
///   Impeller, whose `flutter_gpu` objects have no native dispose, memory
///   returns through the collector once nothing holds the object.
/// - **The device's own [dispose] ends every handle it made**, whoever owns
///   it; a handle used after that draws nothing on any backend.
/// - **A release may come while submitted work still reads the handle, and
///   the device defers the destruction.** Every `release…` member and every
///   handle's `dispose` may be called as soon as the caller has *submitted*
///   its last use, not only once the GPU has finished it: the engine drops a
///   sort's storage buffers while the frame that reads them may still be
///   queued. The device keeps the object alive until the work that reads it
///   is done (by [onFrameComplete] at the latest), then destroys it. That is
///   what the four backends here do: WebGL2's delete and WebGPU's destroy
///   both wait for queued work by their APIs' own rules, the software
///   rasteriser has finished every pass before `submit` returns, and
///   Impeller's objects go through the collector. **A backend over Vulkan or
///   Metal directly must queue the destruction itself**; destroying at once
///   is a use-after-free on the GPU.
///
/// A [ShaderHandle] is the exception, and its doc says why: a library hands
/// one stage to every caller that names it, so its `dispose` gives back a
/// reference rather than ending the stage. `FakeBackend.liveHandles` counts
/// what a test made and did not give back.
abstract base class GraphicsDevice with TextureAllocator {
  /// The colour format this device prefers.
  ///
  /// A property of the running context and not a constant: the answer differs
  /// by platform, which is the whole point of asking.
  TextureFormat get defaultColorFormat;

  /// The depth/stencil format this device prefers. Legitimately
  /// [TextureFormat.unknown] on a context that has none.
  TextureFormat get defaultDepthStencilFormat;

  /// Where row zero of a render target is.
  ///
  /// Asked because a shader sampling a texture the engine drew has to be told:
  /// see `toFramebufferOrigin`. The engine's own frames are presented and read
  /// back consistently by each backend, so this is not about the picture — it
  /// is about the maps the lighting pass looks into.
  FramebufferOrigin get framebufferOrigin;

  /// What this backend's clip space maps depth onto.
  ///
  /// Asked rather than assumed. The engine builds its projections for
  /// [DepthRange.zeroToOne] because that is what it was written against, and
  /// corrects at the boundary for a backend that says otherwise — which is
  /// cheaper and far easier to check than a second projection path.
  DepthRange get depthRange;

  /// The format to render high dynamic range colour into.
  ///
  /// The engine renders in linear HDR and tone maps at the end, so it needs a
  /// colour target with range above one. Which format that is belongs to the
  /// backend: `RGBA16F` is the obvious answer and is not free everywhere —
  /// WebGL2 accepts it as a texture format and refuses to render to it until
  /// `EXT_color_buffer_float` is asked for, which is a thing only a backend can
  /// know to do.
  ///
  /// Asked rather than assumed, because the failure when it is wrong is an
  /// incomplete framebuffer: every draw silently discarded, no error raised,
  /// and a frame of transparent black with every counter reporting success.
  TextureFormat get hdrColorFormat;

  /// Samples to use for multisampled targets, or 1 for none.
  ///
  /// One number rather than a boolean, because "does MSAA work" and "how much"
  /// are different questions and the engine had only been asking the first —
  /// then hardcoding four. A backend that supports multisampling at a different
  /// count, or that would rather not, has somewhere to say so.
  int get preferredSampleCount;

  /// Allocates a cube texture a pass can draw into, face by face and level by
  /// level, with nothing in it yet.
  ///
  /// The counterpart of [createCubeTextureFromPixels] for a cube the device
  /// fills itself. That one uploads a chain built on the host and refuses
  /// render-target usage, because until reflection probes nothing rendered
  /// into a face; this one is device-private, holds [mipLevels] levels counting
  /// the base, and is named as an attachment through `ColorTarget.face` and
  /// `ColorTarget.mipLevel`. Its contents start undefined, as
  /// [createTexture]'s do — a pass clears what it draws into.
  ///
  /// [format] is what a probe wants: the HDR colour format, so a reflected sun
  /// keeps its range. A depth attachment for a face is an ordinary 2D texture
  /// of the face's size from [createTexture], not part of the cube.
  ///
  /// Throws `UnsupportedCapabilityException` when the device cannot make cubes — ask
  /// `features.has(DeviceFeature.cubeTextures)` — and a chain longer than the
  /// device will allocate is trimmed to what it will, the same rule the upload
  /// path follows. Ask `features.has(DeviceFeature.renderToMipLevel)` before
  /// drawing into any level but the base. (It answered null before 1.0.)
  ///
  /// Not from the render target pool, and deliberately: `RenderTargetDescriptor` is
  /// the pool's key and carries no shape, so a cube in the pool would be lent
  /// out in a 2D target's place — see `TextureHandle.type`. Probes are few and
  /// long-lived, and the renderer holds them itself.
  TextureHandle createCubeRenderTarget({
    required int size,
    required TextureFormat format,
    int mipLevels = 1,
  });

  /// The compiled bundle this device was built with.
  ///
  /// On the device rather than on `RenderServices` because it is a property of
  /// the backend, not of the renderer: it is where a [ShaderHandle] comes from,
  /// and a handle from one device means nothing to another.
  ShaderLibrary get shaders;

  /// Builds a library from a bundle that arrived as bytes.
  ///
  /// **The one way a shader reaches a device without being an asset.** The
  /// engine's own bundle is compiled ahead of time and loaded by asset path,
  /// which is right for the engine and useless for two callers: an editor that
  /// rebuilds a bundle and wants to see the result without restarting, and an
  /// application that ships or fetches shaders the engine never heard of and
  /// wants them on every backend it runs on. Both hand bytes in here and get a
  /// [LoadedShaderLibrary] back — layered under the engine's with
  /// `LayeredShaderLibrary`, or handed to `Renderer.create` as `materials`.
  ///
  /// [bytes] are a `ShaderBundle`: a header naming the bundle, the SDK it was
  /// compiled on and the stages it holds, then one section per backend that
  /// needs compiled code. Each backend takes its own section — Impeller
  /// reparses `impellerc` output through `ShaderLibrary.fromBytes`, WebGL2
  /// compiles the GLSL ES text the browser is given — and the software
  /// rasteriser, which runs Dart and compiles nothing, answers the bundle's
  /// names with the stages it already has.
  ///
  /// **Refused by name, never answered with nothing.** Bytes that are not a
  /// bundle, a bundle with no section for this backend, a compiled section
  /// from an SDK other than the running one, and — on the backend that cannot
  /// compile — a stage it has no Dart for all throw `ShaderBundleException`
  /// carrying the bundle's name. A device that returned an empty library
  /// instead would produce a renderer failing at the first draw for want of a
  /// stage, which names the stage and not the file to rebuild. The SDK check
  /// is what a compiled section needs: the bundle format is tied to the
  /// Flutter version, and a stage compiled for another one does not fail to
  /// parse so much as draw something else.
  ///
  /// **A loaded library lives as long as the device.** There is no call to
  /// release one — a backend keeps what it compiled until `dispose`, and
  /// the handles it handed out are held by whatever resolved them, so a
  /// release would have to know who. An application whose shaders change
  /// over its run loads one bundle and `refresh`es it in place, which is what
  /// the identity promise is for; loading a fresh bundle per level keeps
  /// every level's stages for the device's lifetime.
  ///
  /// Asynchronous because flutter_gpu's own loader is; on every backend here
  /// the future completes in the same turn.
  Future<LoadedShaderLibrary> loadShaders(ByteData bytes);

  /// Links two stages into something that can be bound.
  ///
  /// Expensive — it compiles and links on the backend — so callers cache. The
  /// engine keys its cache on the *pair*, because a skinned mesh has a different
  /// vertex layout and the layout comes from the vertex stage alone.
  ///
  /// [layout] says where the vertex inputs come from, and **null means the
  /// backend works it out from the shader** — which is what every pipeline in
  /// this engine did before instancing and what all of them still do. Passing
  /// one is how a pipeline gets a second buffer stepping per instance, because
  /// no reflection can tell a backend which of two buffers that is.
  ///
  /// A caller that caches pipelines must key on the layout as well as on the
  /// pair. Two layouts over one stage pair are two different pipelines, and
  /// handing back the first for the second is a draw that reads instance data
  /// as vertices — which draws a picture rather than raising anything.
  ///
  /// **A pair the driver will not build is reported, not thrown** — see
  /// [pipelineRefusals]. The handle comes back anyway, and every draw with it
  /// is skipped until a rebuild succeeds. What still throws is a mistake in
  /// the call: the stages the wrong way round, a stage from another device.
  PipelineHandle createPipeline(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  });

  /// Uploads geometry that will outlive the frame.
  ///
  /// Every mesh in the engine comes through here, plus the two buffers the
  /// renderer keeps: the full-screen triangle and the identity index sequence
  /// the debug overlay draws through. Per-frame geometry does not — see
  /// `PassEncoder.bindVertexData`.
  ///
  /// [usage] is required and cannot be defaulted; see [GeometryUsage] for the
  /// backend that binds a buffer to its target permanently.
  GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage);

  /// Writes [bytes] into [target] starting [offsetInBytes] into it, in place.
  ///
  /// **Visible starting the next pass, never the one already encoded.** None
  /// of the four backends here promise anything about a draw already recorded
  /// against the old bytes — WebGL2's `bufferSubData`, WebGPU's
  /// `queue.writeBuffer` and flutter_gpu's `DeviceBuffer.overwrite` are all
  /// queued relative to *submission*, not to the moment this call returns, so
  /// a pass encoded and submitted before this call still draws what it was
  /// given. A caller that needs the new bytes in the frame being built has to
  /// call this before recording the draw, not after.
  ///
  /// [offsetInBytes] and `bytes.lengthInBytes` must together fit inside
  /// [target] — `offsetInBytes + bytes.lengthInBytes <= target.lengthInBytes`
  /// — checked here rather than left to a backend, because a backend that
  /// caught it would report three different exceptions for one mistake.
  ///
  /// [target] must be a buffer this device itself returned from
  /// [uploadGeometry], not a slice of unrelated bytes — the same requirement
  /// [releaseGeometry] already carries.
  void overwriteGeometry(
    GeometryBuffer target,
    int offsetInBytes,
    ByteData bytes,
  );

  /// Creates a texture already holding [pixels].
  ///
  /// One call rather than create-then-write, because that is what the engine
  /// means every time: a procedural texture and a decoded PNG are both "make me
  /// a texture out of these bytes", and a two-step version would leave a window
  /// in which a texture exists holding nothing. Whether the backend needs a
  /// staging copy, a particular storage mode or a flipped origin to get the
  /// bytes there is its own business.
  ///
  /// Throws a [DeviceResourceException] when [pixels] is not the size the
  /// device wants for a texture of that description (it answered null before
  /// 1.0). A loader that would rather lose one texture than the model catches
  /// it where it uploads, which is where a decoder that disagreed about the
  /// dimensions can still be named.
  ///
  /// [mipLevels] are the smaller copies, from half size downwards, and the
  /// texture is built with a chain exactly as long as the list. **They are
  /// supplied rather than generated**, and that is the same lesson as
  /// `linearRepeat`: WebGL2 has `glGenerateMipmap` and Impeller does not, so
  /// letting each backend make its own chain is two backends agreeing by
  /// accident and a third answering differently — at a scale nobody would
  /// attribute to the filter. `MipChain.build` makes them once, above the seam,
  /// and every backend uploads the same bytes.
  ///
  /// Ask `features.has(DeviceFeature.manualMipmaps)` first. A device that
  /// answers false is not merely slower with a chain; on OpenGL ES 2 without
  /// `GL_APPLE_texture_max_level` a hand-built chain samples as black.
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  });

  /// Overwrites [region] (the whole texture by default) of [target]'s base
  /// level with [rgba] — raw RGBA8 bytes, `region.width * region.height * 4`
  /// of them, row-major from the top the same way [readback] answers them.
  ///
  /// **[readbackFormats] again, and only the base level.** The same two
  /// linear eight-bit layouts [readback] insists on, for the same reason: a
  /// caller round-tripping a region — read it, edit it, write it back —
  /// needs the two ends to agree on what the bytes mean, and a third format
  /// each backend would decode differently is exactly the mismatch
  /// [readback] already refuses. Refuses (throws a [DeviceResourceException]
  /// built by [refuseResource], since 1.0.0-rc.1) any
  /// other [target].format, including every compressed one — a block
  /// covers a 4x4 texel footprint, and a region write that lands mid-block
  /// would ask a backend to rewrite a compressed block from decoded bytes
  /// it does not carry — and refuses [mipLevel] other than zero, because
  /// patching one level of a chain that carries more would leave the rest
  /// silently stale, with nothing anywhere saying the picture at another
  /// level is no longer the one this level was built from.
  ///
  /// Visible starting the next pass, the same promise [overwriteGeometry]
  /// makes and for the same reason: nothing here rewinds a pass already
  /// submitted against the old bytes.
  ///
  /// **Asynchronous because one backend's own write is.** Three of the four
  /// can patch a region of an existing texture directly; flutter_gpu's own
  /// `Texture` can only overwrite a *whole* mip level at once, so writing a
  /// region there means reading the level back first — [readback]'s own
  /// asynchronous half — patching it in memory, and writing the whole level
  /// back. On the other three the future completes in the same turn, the
  /// same shape [loadShaders] is asynchronous for.
  Future<void> overwriteTexture(
    TextureHandle target,
    ByteData rgba, {
    ScreenRect? region,
    int mipLevel = 0,
  });

  /// Uploads six square images as one cube texture.
  ///
  /// [faces] are in the order every graphics API in use agrees on:
  /// **+X, −X, +Y, −Y, +Z, −Z**. Documented once, here, because it is the piece
  /// of this that has no natural check: a table with two entries transposed
  /// produces a sky that is complete, seamless and wrong, and it looks like a
  /// sky somebody authored badly rather than like a bug. The conformance check
  /// `a cube map answers the face a direction points at` draws six known
  /// directions against six known colours for exactly this, through the
  /// cube-sky stage pair, and names the transposed pair when it fails.
  ///
  /// Every face is [size] by [size] — cube faces are square by definition, and
  /// a rectangular one is a mistake worth refusing rather than resizing.
  ///
  /// Throws `UnsupportedCapabilityException` when the device cannot make cubes, and a
  /// [DeviceResourceException] when there are not six faces or a face is not
  /// the size its description says — the same rule as
  /// [createTextureFromPixels], whose caller decides whether an asset that
  /// disagrees about its own dimensions costs a texture or the frame.
  ///
  /// [mipLevels] are the smaller copies, from half size downwards: one entry
  /// per level, each holding six faces in the same order as [faces]. Null or
  /// empty gives a cube with a base level only, which is what a sky wants.
  ///
  /// **Roughness is what these are for.** A sky is sampled at one level and
  /// needs none; a prefiltered radiance map is a cube whose levels *are* the
  /// roughness scale, each one the environment convolved a little further. That
  /// is the one use, and it is why this takes a chain the caller has already
  /// built rather than offering to generate one: the levels are not a box blur
  /// of each other, and a device that filled them by halving would produce
  /// something that looks nearly right and is wrong everywhere it matters.
  ///
  /// Built above the seam for the same reason [createTextureFromPixels]'s are —
  /// `flutter_gpu` has no `generateMipmap` — so both backends receive the same
  /// bytes and the two golden sets stay comparable.
  ///
  /// Ask `features.has(DeviceFeature.cubeTextures)` first.
  TextureHandle createCubeTextureFromPixels({
    required int size,
    required TextureFormat format,
    required List<ByteData> faces,
    List<List<ByteData>>? mipLevels,
  });

  /// Tells the backend a new frame is starting.
  ///
  /// The one member here that is about time rather than about resources, and it
  /// exists because every backend has *something* that has to rotate: on
  /// flutter_gpu it is the ring of per-frame uniform allocators, which cannot be
  /// reset in place because `submit` is asynchronous and the GPU may still be
  /// reading the frame before last. A backend with nothing to rotate implements
  /// this as nothing.
  ///
  /// **Never throws what the device said about an earlier frame**, since
  /// 1.0.0-rc.1. An API that answers late (WebGPU's error scopes and
  /// `uncapturederror`) reports a refusal it heard after the call on
  /// [errors], and one that cannot go on reports a [DeviceLoss] on [lost]; a
  /// throw here would land in whichever frame happened to start next, a long
  /// way from the call it was about, and fail that frame for nothing it did.
  void beginFrame();

  /// Runs [whenDone] once the GPU has finished with the frame being encoded now.
  ///
  /// **The one thing a caller cannot work out for itself.** A finished frame is
  /// handed to the window as a texture the backend still owns, and drawing into
  /// that texture again while the compositor is reading it is a frame drawn
  /// half-and-half. The only defence without this is to keep N of them and hope
  /// N is enough — and what N has to be depends on the display's rate, the
  /// build's speed and how far behind the GPU is, none of which the engine
  /// knows. With this it does not have to guess: a texture goes back into
  /// rotation when the work that read it is done.
  ///
  /// A backend whose submission is synchronous — the software rasteriser, and
  /// WebGL, where the canvas is composited by the browser — calls [whenDone]
  /// straight away, and is telling the truth when it does.
  void onFrameComplete(void Function() whenDone);

  /// Opens a pass and returns the encoder that records into it.
  ///
  /// The returned encoder must be submitted; see [CommandEncoder.submit].
  ///
  /// **A pass starts covering the whole of its attachment and nothing else.**
  /// Both the viewport and the scissor are the full attachment until the caller
  /// says otherwise, and neither carries over from the pass before it. This is
  /// stated because it was assumed: every pass this engine opens sets a viewport
  /// of its own before drawing, so a backend that inherited the last pass's
  /// rectangle — or its canvas's — went unnoticed until
  /// `flutter3d_conformance` asked. What it cost was a shadow-atlas tile
  /// clipping every draw of the pass that followed it, discarded silently and
  /// visible only as a frame that is right in one rectangle and untouched
  /// everywhere else.
  ///
  /// The two checks that hold it are `a pass covers the whole of its
  /// attachment` and `a pass does not inherit the previous pass's scissor`.
  CommandEncoder beginRenderPass(RenderPassDescriptor descriptor);

  /// The pixels of [region] — the whole texture by default — **as they stand
  /// at this point in the queue**: premultiplied RGBA8, row-major from the
  /// top-left, the region's own width times four per row.
  ///
  /// One layout, named, because the only thing anybody does with these is
  /// compare them against pixels that came from somewhere else — and two sides
  /// of a comparison that disagree about premultiplication differ on every
  /// translucent texel while looking identical on screen.
  ///
  /// **The one way to read a texture back, since 1.0.** `readPixels` was a
  /// second call for the same bytes that answered null where this throws; a
  /// finished picture (a golden run, a probe, a test) and last frame's answer
  /// while this frame goes on (an exposure meter, the id under the cursor)
  /// are both this. Two promises make the second work:
  ///
  ///  * **The copy is queued where it was asked for.** A pass submitted after
  ///    this call, drawing into the same texture, does not reach the bytes:
  ///    they are the texture as the passes before this call left it. The
  ///    conformance check `a readback returns the frame before` clears red,
  ///    asks, clears blue, and gets red.
  ///  * **Nothing here stalls the caller** for an eight-bit texture. The
  ///    hardware backends copy on the GPU and resolve the future when the
  ///    queue reports the copy done — flutter_gpu through `submit`'s
  ///    completion callback, WebGL2 through a pixel-pack buffer and a fence —
  ///    so the frame being encoded is not held up by a frame the GPU is still
  ///    on. The software rasteriser has nothing to wait for and answers at
  ///    once, which is the truth there.
  ///
  /// The future therefore usually completes a frame or two later.
  ///
  /// [region] is stated from the top left, in the texture's own pixels, like
  /// every rectangle in this interface, and must lie inside the texture. One
  /// pixel is a legitimate region and the cheapest one: the editor's pick reads
  /// exactly that.
  ///
  /// **A whole texture in another format is converted**, which is how a float
  /// target (the engine's HDR colour) is looked at: each backend draws or
  /// converts it into eight-bit RGBA on its own path, which may wait for the
  /// GPU. See [readbackConverts]. A *region* of one is refused, because a
  /// partial conversion is the place three backends would disagree.
  ///
  /// Throws an [ArgumentError] for what cannot be read at all — a
  /// `deviceTransient` texture, a multisampled one, a cube, a region outside
  /// the texture, a region of a texture outside `readbackFormats` — because
  /// the handle carries every one of those facts and the caller can ask before
  /// requesting. Throws a [DeviceResourceException] when the device has the
  /// texture and still cannot hand its pixels over: a format this backend has
  /// no conversion for.
  Future<ByteData> readback(TextureHandle texture, {ScreenRect? region});

  /// Releases one geometry buffer, rather than waiting for the whole device to
  /// go.
  ///
  /// The contract is `TextureAllocator.releaseTexture`'s, which this device is
  /// also required to implement — that one is declared beside `createTexture`
  /// because the pool that owns most of the engine's targets holds an
  /// allocator rather than a device.
  void releaseGeometry(GeometryBuffer geometry);

  /// Releases every persistent resource this device holds — the textures and
  /// geometry buffers handed out by [createTexture], [createTextureFromPixels],
  /// [createCubeTextureFromPixels], [createCubeRenderTarget] and
  /// [uploadGeometry].
  ///
  /// **What "release" means is a property of the backend, not a promise this
  /// method makes uniformly.** WebGL2 objects are explicitly deletable — a
  /// `WebGLTexture` or `WebGLBuffer` the driver is still holding onto is a real
  /// leak, not a GC artefact — so that backend actually calls `gl.deleteTexture`
  /// and friends here. flutter_gpu's `Texture` has no native dispose at all,
  /// so letting one go out of scope is the only release path that backend
  /// has, which makes its implementation of this method a deliberate no-op
  /// rather than an omission: there, memory returns through the collector.
  /// The software rasteriser holds nothing but Dart lists, which the garbage
  /// collector already reclaims, so its implementation is a no-op for a third,
  /// unrelated reason.
  ///
  /// Call when the device is being torn down. Nothing here promises safe
  /// reuse afterwards — a disposed device's handles are no longer valid on
  /// backends that actually freed them. **A second call does nothing**, on
  /// every backend: no throw, and no second loss on [lost], so a renderer
  /// and the owner that opened the device can both let go of it.
  void dispose();

  // ------------------------------------------------------------------------
  // The rest of this interface is the 0.8 cycle's, declared in 0.8.0 so that
  // no patch release has to add a member: each backend is its own package on
  // a caret range of this one, and a member added in 0.8.1 would break every
  // backend published before it. A capability that is not built yet answers
  // false or empty, and its creators throw `UnsupportedCapabilityException`
  // naming the [DeviceFeature] it lacks.
  // ------------------------------------------------------------------------

  /// Each frame's GPU timings, a frame or two after it was encoded — since
  /// 1.0.0-rc.2, when it replaced `onGpuTimings(listener)`, whose one slot a
  /// second caller took from the renderer. A broadcast stream: the renderer,
  /// a profiler and a test each listen without taking the others' timings,
  /// and a backend measures only while something listens.
  ///
  /// The engine does not listen on a device whose features lack
  /// `DeviceFeature.gpuTimestamps`; a backend without the feature may still
  /// answer a caller that listens, with what it can measure and its doc
  /// saying what that is (Impeller times each labelled pass from submission
  /// to completion, and puts it on the Dart timeline). Empty here, which
  /// reads as "nothing measured".
  Stream<GpuFrameTimings> get gpuTimings =>
      const Stream<GpuFrameTimings>.empty();

  /// A pipeline from a compute stage of this device's shader library.
  ComputePipelineHandle createComputePipeline(ShaderHandle shader) =>
      throw refuse(DeviceFeature.compute);

  /// Opens a compute pass; [label] names it to a debugger and to
  /// [gpuTimings]. [timestampWrites] (since 1.0) names where the pass
  /// writes its start and end GPU times — `DeviceFeature.timestampQuery`.
  ComputeEncoder beginComputePass({
    String? label,
    PassTimestampWrites? timestampWrites,
  }) => throw refuse(DeviceFeature.compute);

  /// The contents of [buffer], once every pass submitted before this call has
  /// finished writing it. [buffer] must be `hostReadable`.
  Future<ByteData> readBuffer(StorageBuffer buffer) =>
      Future<ByteData>.error(refuse(DeviceFeature.buffers));

  /// Releases one storage buffer, as [releaseGeometry] releases geometry.
  void releaseStorageBuffer(StorageBuffer buffer) {}

  /// The formats this device can present an extended-range frame in, empty
  /// when it can only present standard range.
  ///
  /// `R9`: empty on Impeller (whose Apple extended formats upstream
  /// removed), WebGL2 and the software rasteriser; WebGPU answers
  /// `rgba16float` on a display that reports a high dynamic range. A frame
  /// rendered with `OutputTransform.extendedSrgb` is drawn in the first of
  /// these.
  List<TextureFormat> get hdrOutputFormats => const <TextureFormat>[];

  // ------------------------------------------------------------------------
  // 1.0: capabilities as one answer, and the rest of a modern GPU.
  //
  // **[features] and [limits] replaced the `supportsX` getters** of 0.8,
  // which are gone since 1.0 — see "Capabilities and stability" in this
  // package's README.
  //
  // Everything a [DeviceFeature] gates throws `UnsupportedCapabilityException` on a
  // device without it. All of it is the 1.0 contract under strict semver: a
  // backend that gains a capability starts listing the feature, and nothing
  // here changes.
  // ------------------------------------------------------------------------

  /// What this device can do — every optional capability, as one set.
  ///
  /// The one place to ask; the `supportsX` getters it replaced are gone since
  /// 1.0. A feature this version of the contract does not name cannot be in
  /// it; a feature it names and this device lacks answers false, and every
  /// call that feature gates throws `UnsupportedCapabilityException`.
  ///
  /// **A mixin is a capability too, and the two agree.** Four capabilities
  /// are types a device opts into rather than members every device carries:
  /// [EncodedImageUpload], `PlatformTextures` (since 1.0.0-rc.1),
  /// `SynchronousBufferReadback` (from
  /// `package:flutter3d_hardware/testing.dart`, not the main library) and the
  /// `RenderBundleEncoder` an encoder mixes in. Each is asked with `is`, and
  /// where a [DeviceFeature] names the same thing
  /// ([DeviceFeature.synchronousReadback], [DeviceFeature.renderBundles]) a
  /// device lists the feature exactly when it is the type. A mixin is used
  /// where the capability is a member with no honest refusal for most
  /// devices; a feature is used where every device carries the member and
  /// the ones without it refuse.
  DeviceFeatures get features;

  /// How much of everything this device has. See [DeviceLimits].
  DeviceLimits get limits;

  /// What [format] can be used for here: sampled, filtered, rendered,
  /// blended, multisampled, resolved, used as depth, bound as storage.
  ///
  /// A format this device cannot allocate at all answers
  /// [TextureFormatSupport.none].
  TextureFormatSupport textureFormatSupport(TextureFormat format);

  /// Writes [data] into [region] (the whole level by default) of level
  /// [mipLevel] of [target], in [target]'s own format, rows [bytesPerRow]
  /// apart (tightly packed by default; a compressed format counts rows of
  /// blocks). Visible starting the next pass, as [overwriteGeometry].
  ///
  /// The general form of [overwriteTexture], which takes RGBA8 at the base
  /// level only. `DeviceFeature.textureWrites`.
  void writeTexture(
    TextureHandle target,
    ByteData data, {
    TextureRegion? region,
    int mipLevel = 0,
    int? bytesPerRow,
  }) => throw refuse(DeviceFeature.textureWrites);

  /// A buffer of [BufferDescriptor.lengthInBytes] bytes, for the usages it
  /// names, holding [contents] (zeros by default).
  ///
  /// The general form of [uploadGeometry]: one allocation a compute pass
  /// writes, an indirect draw reads its counts from, and a draw binds as
  /// vertices (`StorageBuffer.asVertices`) or indices
  /// (`StorageBuffer.asIndices`). `DeviceFeature.buffers`; a
  /// [BufferUsage.storage] buffer needs `compute` or `renderStageStorage`,
  /// and a [BufferUsage.indirect] one `indirectDraw` or `indirectDispatch`.
  /// Released through [releaseStorageBuffer].
  ///
  /// **The one way to make a storage buffer, since 1.0.** `createStorageBuffer`
  /// was a second call for a subset of this one: what it made is
  /// [BufferUsage.standardStorage] with the bytes as [contents], plus
  /// [BufferUsage.hostReadable] for `hostReadable: true` and
  /// [BufferUsage.index] for `bindableAsIndices: true` (`H11`: a compute pass
  /// writes a draw's order and the draw reads it, nothing crossing back).
  StorageBuffer createBuffer(
    BufferDescriptor descriptor, {
    ByteData? contents,
  }) => throw refuse(DeviceFeature.buffers);

  /// Writes [bytes] into [target] at [offsetInBytes], in place. Visible
  /// starting the next pass, as [overwriteGeometry]; an offset and length
  /// that do not fit throw an [ArgumentError] before anything is written.
  ///
  /// The call a simulation makes every step to feed a compute pass its
  /// inputs. Any buffer [createBuffer] made with
  /// [BufferUsage.copyDestination]. Gated by `compute` or `buffers`,
  /// whichever made the buffer possible.
  void writeBuffer(StorageBuffer target, int offsetInBytes, ByteData bytes) =>
      throw refuse(DeviceFeature.buffers);

  /// A set of [count] queries of [type] — `DeviceFeature.occlusionQuery`,
  /// `DeviceFeature.timestampQuery` or
  /// `DeviceFeature.pipelineStatisticsQuery`, the feature
  /// [QueryType.feature] names.
  ///
  /// **A [QueryType.pipelineStatistics] set reports exactly the counters
  /// [PipelineStatistic.values] names at 1.0, in that order, for every 1.x
  /// release**: the per-query stride an outside backend returns is part of
  /// the contract. A counter a later minor adds arrives as a new [QueryType]
  /// with its own stride, never as a sixth value here; this member cannot
  /// gain a parameter to select counters.
  QuerySet createQuerySet(QueryType type, int count) =>
      throw refuse(type.feature);

  /// The results of [count] queries of [querySet] from [first], once every
  /// pass submitted before this call has finished: sample counts for
  /// occlusion, nanoseconds for timestamps, and for pipeline statistics one
  /// value per [PipelineStatistic] per query, in its order. A query no pass
  /// wrote reads zero. By default refused by the feature of the set's own
  /// type.
  Future<List<int>> readQueryResults(
    QuerySet querySet, {
    int first = 0,
    int? count,
  }) => Future<List<int>>.error(refuse(querySet.type.feature));

  /// Releases one query set, as [releaseStorageBuffer] releases a buffer.
  void releaseQuerySet(QuerySet querySet) {}

  /// Opens a pass of copies between buffers and textures. Never refused —
  /// each copy is gated by its own feature. See [TransferEncoder]. By
  /// default a pass whose every copy refuses by its feature, and whose
  /// `submit` has nothing to send.
  TransferEncoder beginTransferPass({String? label}) => _RefusingTransfer();

  /// Maps [sizeInBytes] bytes (to the end by default) of [buffer] from
  /// [offsetInBytes] into host memory, once every pass submitted before this
  /// call is done with it — `DeviceFeature.mappedBuffers`.
  ///
  /// The staging-buffer path, both ways: [MapMode.read] on a
  /// [BufferUsage.hostReadable] buffer that a transfer pass copied results
  /// into, [MapMode.write] on a [BufferUsage.hostWritable] one the host
  /// fills and a transfer pass copies onward. See [MappedBuffer] for how long
  /// the bytes are valid. [readBuffer] is this, copied out and unmapped, for
  /// a whole buffer.
  Future<MappedBuffer> mapBuffer(
    StorageBuffer buffer,
    MapMode mode, {
    int offsetInBytes = 0,
    int? sizeInBytes,
  }) => Future<MappedBuffer>.error(refuse(DeviceFeature.mappedBuffers));

  /// Opens an encoder whose draws are kept as a [RenderBundle], to be
  /// replayed into any pass whose attachments match [descriptor] —
  /// `DeviceFeature.renderBundles`. See [RenderBundleEncoder] for what a
  /// bundle cannot record. An override calls
  /// [RenderBundleDescriptor.checkFeatures] once it has the feature.
  RenderBundleEncoder createRenderBundleEncoder(
    RenderBundleDescriptor descriptor,
  ) => throw refuse(DeviceFeature.renderBundles);

  // ------------------------------------------------------------------------
  // 1.0, wave 3: a base class with defaults. Every member below has a body,
  // so a backend written against 1.0.0 keeps compiling when one is added in
  // a minor. A feature-gated member's default refuses with
  // [UnsupportedCapabilityException]; anything that is only a courtesy to a debugger
  // does nothing.
  // ------------------------------------------------------------------------

  /// The name a refusal from this device gives as its backend. The runtime
  /// type by default; a backend overrides it with the name a person knows it
  /// by ("WebGPU", "Impeller").
  String get backendName => '$runtimeType';

  /// The backend's id: the one name a material compiler, a plugin manifest
  /// and `RuntimeShaders` know this backend by, compared exactly.
  ///
  /// [backendName] is for people ("WebGL2", "the software rasteriser"); this
  /// is for matching, so it is short, lower case and fixed for good once a
  /// backend ships: the constants of [BackendId] for the engine's own. A
  /// `MaterialCompiler` for this backend answers the same string as its
  /// `backend`. [backendName] in lower case by default, so a backend
  /// that names itself "Vulkan" is `vulkan` unless it says otherwise.
  ///
  /// **Override it with a constant.** The default follows [backendName], so
  /// a backend that renames itself for people would silently change the id
  /// every compiler and manifest matches; the engine's backends, `wgpu`, the
  /// null example and the backend template all say theirs outright.
  BackendId get backendId => BackendId(backendName.toLowerCase());

  /// Whether this device does its work on the CPU, as the software
  /// rasteriser does, rather than on a GPU — since 1.0.0-rc.1.
  ///
  /// What `ComputeExecutors.placeWorkload` asks before it places a workload
  /// that has code of its own on the host: such a workload runs that code
  /// rather than have this device interpret, one invocation at a time,
  /// kernels written for a GPU. False by default; the software rasteriser
  /// answers true.
  bool get isSoftware => false;

  /// The refusal for [feature] on this device, for a default body or a
  /// backend's own gate to throw: `throw refuse(DeviceFeature.compute)`.
  @protected
  UnsupportedCapabilityException refuse(
    DeviceFeature feature, {
    String? reason,
  }) => UnsupportedCapabilityException(
    feature,
    backend: backendName,
    reason: reason,
  );

  /// The refusal for a request this device has the feature for and still
  /// cannot honour, for a backend to throw from [operation]:
  /// `throw refuseResource('createTextureFromPixels', 'the pixels are …')`.
  @protected
  DeviceResourceException refuseResource(
    String operation,
    String reason, {
    Object? cause,
  }) => DeviceResourceException(
    operation: operation,
    backend: backendName,
    reason: reason,
    cause: cause,
  );

  /// [createPipeline] without holding up the caller: the future completes
  /// when the pipeline is linked.
  ///
  /// **Where a backend can compile off the thread, this is where it does.**
  /// WebGPU's `createRenderPipelineAsync` is the model. The default links in
  /// the calling turn and hands back a completed future, which is what a
  /// backend without asynchronous compilation (Impeller, WebGL2 without
  /// `KHR_parallel_shader_compile`, the software rasteriser) can honestly do.
  /// A refused link completes the future with the error instead of throwing.
  Future<PipelineHandle> createPipelineAsync(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) async => createPipeline(vertex, fragment, layout: layout);

  /// [createComputePipeline], asynchronously; see [createPipelineAsync]. For a
  /// caller warming a compute pass up behind a loading screen.
  Future<ComputePipelineHandle> createComputePipelineAsync(
    ShaderHandle shader,
  ) async => createComputePipeline(shader);

  /// The pipeline [descriptor] describes: **the entry point every pipeline
  /// input after 1.0 arrives through.**
  ///
  /// [createPipeline] cannot gain a parameter within a major (an override has
  /// to accept every parameter of what it overrides, so a new one would break
  /// every backend written before it), and a new pipeline input as a second
  /// member pair (synchronous and asynchronous) per input would leave 1.x with
  /// a family of them. A field on [PipelineDescriptor] breaks nobody, so
  /// specialisation constants, a cache blob or a hint of the pass state come
  /// as fields here, each with a default that means what a pipeline did
  /// before it.
  ///
  /// By default it links through [createPipeline] and gives the pipeline
  /// [PipelineDescriptor.label] through [setLabel], so a backend that
  /// overrides only [createPipeline] builds the same pipeline through either
  /// form. A backend overrides this one to read a field [createPipeline]
  /// has no room for, and calls [PipelineDescriptor.checkFeatures] first, as
  /// this does. The refusal rules are [createPipeline]'s: a pair the driver
  /// will not build is reported on [pipelineRefusals], not thrown; a field
  /// this device lacks the feature for is thrown.
  PipelineHandle createPipelineFrom(PipelineDescriptor descriptor) {
    descriptor.checkFeatures(features, backend: backendName);
    final pipeline = createPipeline(
      descriptor.vertex,
      descriptor.fragment,
      layout: descriptor.layout,
    );
    if (descriptor.label case final label?) setLabel(pipeline, label);
    return pipeline;
  }

  /// [createPipelineFrom] without holding up the caller, as
  /// [createPipelineAsync] is to [createPipeline]. By default it goes
  /// through [createPipelineAsync], so a backend that compiles off the
  /// thread there does so here too.
  Future<PipelineHandle> createPipelineFromAsync(
    PipelineDescriptor descriptor,
  ) async {
    descriptor.checkFeatures(features, backend: backendName);
    final pipeline = await createPipelineAsync(
      descriptor.vertex,
      descriptor.fragment,
      layout: descriptor.layout,
    );
    if (descriptor.label case final label?) setLabel(pipeline, label);
    return pipeline;
  }

  /// The compute pipeline [descriptor] describes, for [createPipelineFrom]'s
  /// reason. By default it builds through [createComputePipeline] (so a
  /// device without `DeviceFeature.compute` refuses it as compute) and
  /// gives it [ComputePipelineDescriptor.label].
  ComputePipelineHandle createComputePipelineFrom(
    ComputePipelineDescriptor descriptor,
  ) {
    descriptor.checkFeatures(features, backend: backendName);
    final pipeline = createComputePipeline(descriptor.shader);
    if (descriptor.label case final label?) setLabel(pipeline, label);
    return pipeline;
  }

  /// [createComputePipelineFrom], asynchronously, through
  /// [createComputePipelineAsync] by default.
  Future<ComputePipelineHandle> createComputePipelineFromAsync(
    ComputePipelineDescriptor descriptor,
  ) async {
    descriptor.checkFeatures(features, backend: backendName);
    final pipeline = await createComputePipelineAsync(descriptor.shader);
    if (descriptor.label case final label?) setLabel(pipeline, label);
    return pipeline;
  }

  /// Releases a pipeline [createPipeline] made. Does nothing by default: a
  /// backend whose pipelines are reclaimed with their last reference is
  /// right to.
  void releasePipeline(PipelineHandle pipeline) {}

  /// The pipelines this device could not build or link, and what to do with
  /// a draw that needs one.
  ///
  /// **The contract, for a backend from outside this repository as for the
  /// four here:** a pipeline the API refuses — at [createPipeline], or at
  /// the first draw where a lazy driver links it — is a
  /// [PipelineRefusals.report], never a throw from the draw. The draw that
  /// needed it is skipped. While the report answers true the backend drops
  /// what it built and builds again at the pipeline's next use; once
  /// [PipelineRefusals.isRefused], it skips every draw with the pipeline and
  /// builds nothing — whoever reported it, and whatever the backend linked
  /// before, so the record is asked at every bind or draw. The renderer drains
  /// the reports after each frame, so each refusal is told once and the rest
  /// of the frame draws.
  ///
  /// Before 1.0 a refused link threw from `PassEncoder.draw` and the renderer
  /// rethrew it: one pair of stages one driver would not link failed every
  /// frame of the application. Held by the conformance check
  /// `a pipeline the backend refuses skips its draws and is told once`.
  ///
  /// A record kept here by default. A backend that never reports leaves it
  /// empty, which reads as "every pipeline built" — what such a backend said
  /// before this existed — and a backend that wraps another (a recorder)
  /// answers with the inner device's.
  PipelineRefusals get pipelineRefusals => _pipelineRefusals;
  final PipelineRefusals _pipelineRefusals = PipelineRefusals();

  /// Releases a pipeline [createComputePipeline] made, as [releasePipeline].
  void releaseComputePipeline(ComputePipelineHandle pipeline) {}

  /// Releases a bundle [createRenderBundleEncoder] recorded.
  void releaseRenderBundle(RenderBundle bundle) {}

  /// Gives back what this device made to sample with [sampler], if it made
  /// anything.
  ///
  /// **A sampler is a value here, not a handle**: a [SamplerDescriptor] is
  /// handed to every bind, and has nothing of its own to dispose. A backend
  /// whose API wants an object for it makes one per distinct description
  /// and keeps it — WebGPU a `GPUSampler`, Impeller a `SamplerOptions` —
  /// and this drops that one, so a tool that swept through many anisotropy
  /// levels or level clamps does not keep every one for the device's life.
  /// The next bind of an equal description makes it again. A draw already
  /// encoded keeps what it was bound with.
  ///
  /// Does nothing by default, which is the whole of it on a backend that
  /// samples by value (WebGL2 sets the texture's parameters at each bind; the
  /// software rasteriser reads the description itself).
  void releaseSampler(SamplerDescriptor sampler) {}

  // ------------------------------------------------------------------------
  // 1.0: sharing with another device, or another API. Every member refuses
  // by default; `SharedTexture` and `SharedBuffer` fall back to a copy
  // through host memory where a device refuses, and that copy is what every
  // backend runs today. See `sharing.dart`.
  // ------------------------------------------------------------------------

  /// The [NativeHandleKind]s this device can both export and import. Empty
  /// on a device without `DeviceFeature.sharedTextures`, `sharedBuffers` or
  /// `sharedFences`, which is every backend in this repository today.
  Set<NativeHandleKind> get shareableKinds => const <NativeHandleKind>{};

  /// [texture]'s memory as a [NativeHandle] of [kind] (the first of
  /// [shareableKinds] by default), for another device or API to import —
  /// `DeviceFeature.sharedTextures`. The handle is valid while [texture]
  /// is.
  NativeHandle exportTexture(TextureHandle texture, {NativeHandleKind? kind}) =>
      throw refuse(DeviceFeature.sharedTextures);

  /// A texture shaped like [descriptor] over the memory [handle] names, which
  /// another device or API made and keeps — `DeviceFeature.sharedTextures`.
  /// Released like any texture; the memory stays its maker's.
  TextureHandle importTexture(
    NativeHandle handle,
    TextureDescriptor descriptor,
  ) => throw refuse(DeviceFeature.sharedTextures);

  /// [exportTexture] for a buffer — `DeviceFeature.sharedBuffers`.
  NativeHandle exportBuffer(StorageBuffer buffer, {NativeHandleKind? kind}) =>
      throw refuse(DeviceFeature.sharedBuffers);

  /// [importTexture] for a buffer — `DeviceFeature.sharedBuffers`.
  StorageBuffer importBuffer(
    NativeHandle handle,
    BufferDescriptor descriptor,
  ) => throw refuse(DeviceFeature.sharedBuffers);

  /// A timeline fence at value zero, which [signalFence] raises and
  /// [waitFence] waits for — `DeviceFeature.sharedFences`.
  GpuFence createFence() => throw refuse(DeviceFeature.sharedFences);

  /// Raises [fence] to [value] on this device's queue once the work
  /// submitted before this call is done. [value] only grows.
  void signalFence(GpuFence fence, int value) =>
      throw refuse(DeviceFeature.sharedFences);

  /// Holds the work this device submits after this call until [fence]
  /// reaches [value]. The CPU does not wait.
  void waitFence(GpuFence fence, int value) =>
      throw refuse(DeviceFeature.sharedFences);

  /// [fence] as a [NativeHandle] of [kind], for another device to import.
  NativeHandle exportFence(GpuFence fence, {NativeHandleKind? kind}) =>
      throw refuse(DeviceFeature.sharedFences);

  /// A fence over the one [handle] names, which another device made.
  GpuFence importFence(NativeHandle handle) =>
      throw refuse(DeviceFeature.sharedFences);

  /// Releases a fence [createFence] or [importFence] made.
  void releaseFence(GpuFence fence) {}

  /// Each time the device stops working: a WebGPU device lost, a WebGL
  /// context lost or restored. An external source, so a [Stream].
  ///
  /// **What a loss means for the caller.** Every handle this device made is
  /// spent; a frame drawn after it draws nothing. A [DeviceLoss] that
  /// [DeviceLoss.isRecoverable] (a WebGL context that the browser restores)
  /// is followed by another event with [DeviceLoss.restored] true, after
  /// which the application rebuilds its renderer on the same device; any
  /// other loss means opening a new device.
  ///
  /// **Every backend's, not WebGL's alone.** This is the one place a caller
  /// learns of a loss, whichever backend it opened, so each backend reports
  /// here whatever its API lets it see: WebGPU its `device.lost` and the
  /// errors it would otherwise only log, WebGL its context events, Impeller
  /// and the software rasteriser at least their own [dispose] as
  /// [DeviceLossReason.destroyed]. A caller listens once, on whatever it
  /// opened, and never asks which backend it was. A backend from outside
  /// this repository owes the same; the empty default is only what one
  /// inherits before it says anything, and it reads as "never lost".
  Stream<DeviceLoss> get lost => const Stream<DeviceLoss>.empty();

  /// Whether the device is lost now, and not restored — the state [lost]
  /// reports the changes of, so a caller that subscribed late can ask. Every
  /// backend that reports on [lost] answers here too.
  bool get isLost => false;

  /// What the device refused after the call that asked, and survived — since
  /// 1.0.0-rc.1.
  ///
  /// **For an API that answers late.** WebGPU hands a pipeline, a texture or
  /// a submit back at once and says whether it accepted it later, through an
  /// error scope or `uncapturederror`; a synchronous call has already
  /// returned by then. Each such verdict is a [DeviceError] here, at the
  /// earliest point after it arrives, carrying the typed refusal the call
  /// would have thrown ([DeviceError.exception]). A refusal the device does
  /// not survive is a [DeviceLoss] on [lost] instead, never both: the loss is
  /// the news, and the refusals before it its echo.
  ///
  /// Empty by default, which is the whole of it on a backend whose every
  /// refusal is thrown from the call (the software rasteriser, WebGL2,
  /// Impeller). [beginFrame] never throws one of these.
  Stream<DeviceError> get errors => const Stream<DeviceError>.empty();

  /// Names [resource] — a [TextureHandle], [GeometryBuffer], [StorageBuffer],
  /// [PipelineHandle], [QuerySet] or [RenderBundle] this device made — for a
  /// GPU debugger, a frame capture and the memory report.
  ///
  /// A backend whose API carries labels (WebGPU's `label`) passes it on; the
  /// default keeps it where [labelOf] reads it, and does nothing else.
  void setLabel(Object resource, String label) => _labels[resource] = label;

  /// The label [setLabel] gave [resource], or null when it has none.
  String? labelOf(Object resource) => _labels[resource];

  final Expando<String> _labels = Expando<String>('resource labels');

  // ------------------------------------------------------------------------
  // 1.0.0-rc.3: the frame's two ends, scopes for late errors, and readback
  // by level. Every member has a body, so a backend written against
  // 1.0.0-rc.2 keeps compiling and behaves as it did.
  // ------------------------------------------------------------------------

  /// [beginFrame], told which frame it is — since 1.0.0-rc.3.
  ///
  /// **The renderer calls this one**, once a frame, before anything is
  /// encoded. A backend that paces its own submissions (a driver that wants
  /// a frame id to match fences against, or the time the frame is meant to
  /// be shown) overrides it; one that does not leaves it, and the default
  /// calls [beginFrame], so a backend written before it rotates what it
  /// rotated before. [beginFrame] cannot gain a parameter within a major,
  /// which is why this is a second member and not a widening of it.
  ///
  /// The same promise as [beginFrame]: it never throws what the device said
  /// about an earlier frame.
  void beginFrameWith(DeviceFrameInfo frame) => beginFrame();

  /// Tells the backend the frame [beginFrame] opened is over — since
  /// 1.0.0-rc.3.
  ///
  /// **The renderer calls it after the last pass of a frame is submitted**,
  /// and also after a frame that threw, so every [beginFrame] is matched by
  /// one of these; a backend overrides it, and an application never calls
  /// it. A backend that batches submissions learns here that
  /// nothing more is coming this frame, rather than at the next
  /// [beginFrame] or from its presenter; one whose API answers late may
  /// hand over here what it heard during the frame. Does nothing by
  /// default, which is the whole of it on a backend with nothing to flush.
  ///
  /// Never throws: a refusal heard here goes on [errors], a loss on [lost].
  void endFrame() {}

  /// Opens a scope that catches the [DeviceError]s [filter] admits, until
  /// the matching [popErrorScope] — since 1.0.0-rc.3.
  ///
  /// **For a tool that has to know which call caused a refusal.** [errors]
  /// is the whole device's; a scope pushed before a call and popped after it
  /// answers for that call alone. Scopes nest, and an error goes to the
  /// innermost open scope whose filter admits it.
  ///
  /// **The API's own scopes where it has them.** WebGPU overrides this
  /// pair with `pushErrorScope` and `popErrorScope`, and an error a scope
  /// catches there does not reach [errors]. The default here catches what
  /// arrives on [errors] while the scope is open, and leaves it on [errors]
  /// as well: a backend that throws every refusal from its call (the
  /// software rasteriser, WebGL2, Impeller) has nothing late to catch, and
  /// its scopes answer empty. The default listens only to a broadcast
  /// [errors], which is what every backend in this repository answers.
  void pushErrorScope(DeviceErrorFilter filter) {
    _errorScopes.add(_ErrorScope(filter));
    final errors = this.errors;
    if (_errorListener == null && errors.isBroadcast) {
      _errorListener = errors.listen(_catchInScope);
    }
  }

  /// Closes the scope the last [pushErrorScope] opened, and answers the
  /// errors it caught, in the order they arrived — since 1.0.0-rc.3.
  ///
  /// The future completes once what the device said about the calls made
  /// inside the scope has arrived: after the API's own pop resolves where
  /// it has scopes, and after the events already queued on [errors] are
  /// delivered by default. Completes with a [StateError] when no scope is
  /// open, as WebGPU's pop rejects.
  Future<List<DeviceError>> popErrorScope() async {
    _ErrorScope? scope;
    for (final open in _errorScopes.reversed) {
      if (!open.popped) {
        scope = open;
        break;
      }
    }
    if (scope == null) {
      throw StateError('popErrorScope without an open pushErrorScope');
    }
    scope.popped = true;
    // An event added to [errors] before this call is delivered on a later
    // turn; the scope stays on the stack until it has been.
    await Future<void>.delayed(Duration.zero);
    _errorScopes.remove(scope);
    if (_errorScopes.isEmpty) {
      final listener = _errorListener;
      _errorListener = null;
      await listener?.cancel();
    }
    return List<DeviceError>.unmodifiable(scope.caught);
  }

  final List<_ErrorScope> _errorScopes = <_ErrorScope>[];
  StreamSubscription<DeviceError>? _errorListener;

  void _catchInScope(DeviceError error) {
    for (final scope in _errorScopes.reversed) {
      if (scope.filter.admits(error.kind)) {
        scope.caught.add(error);
        return;
      }
    }
  }

  /// The texels of a [width] × [height] box of one level and one layer of a
  /// texture, from [source]'s corner, **as they stand at this point in the
  /// queue**, in the texture's own format, rows tightly packed from the top
  /// — since 1.0.0-rc.3.
  ///
  /// **Where [readback] names one picture, this names any**: a mip level
  /// (`TextureCopyLocation.mipLevel`), a cube face or an array layer
  /// (`TextureCopyLocation.z`). It takes a [TextureCopyLocation] and an
  /// extent, the shape the copies already take, rather than a fourth way to
  /// name part of a texture.
  ///
  /// **Its own texels, not RGBA.** A `b8g8r8a8UNormInt` texture answers in
  /// that order, where [readback] swizzles to RGBA. The formats it reads are
  /// [readbackFormats] for every device; a float format needs
  /// `DeviceFeature.floatReadback` and a depth format
  /// `DeviceFeature.depthReadback`, refused by name where a device lacks
  /// them. Anything [readback] refuses with an [ArgumentError] (an sRGB
  /// twin, a transient or multisampled texture, a box outside the level) is
  /// refused the same way here.
  ///
  /// **By default:** the base level of a 2D texture goes through
  /// [readback]; any other level or layer is copied into a buffer
  /// (`DeviceFeature.bufferTextureCopy`, with [createBuffer] and
  /// [readBuffer]) and refused by that feature where the device lacks it.
  /// A backend overrides it to read a level directly.
  Future<ByteData> readbackLevel(
    TextureCopyLocation source, {
    required int width,
    required int height,
  }) async {
    source.checkFeatures(features, backend: backendName);
    final texture = source.texture;
    final format = texture.format;
    if (format.sampleKind == TextureSampleKind.depth) {
      throw refuse(DeviceFeature.depthReadback);
    }
    final float = floatReadbackFormats.contains(format);
    if (float && !features.has(DeviceFeature.floatReadback)) {
      throw refuse(DeviceFeature.floatReadback);
    }
    checkReadbackLevel(
      source,
      width: width,
      height: height,
      alsoReads: float ? floatReadbackFormats : const <TextureFormat>{},
    );
    if (!float &&
        source.mipLevel == 0 &&
        source.z == 0 &&
        texture.dimension == TextureDimension.d2) {
      final rgba = await readback(
        texture,
        region: ScreenRect(
          x: source.x,
          y: source.y,
          width: width,
          height: height,
        ),
      );
      return format == TextureFormat.b8g8r8a8UNormInt
          ? _swapRedAndBlue(rgba)
          : rgba;
    }
    if (!features.has(DeviceFeature.bufferTextureCopy) ||
        !features.has(DeviceFeature.buffers)) {
      throw refuse(
        DeviceFeature.bufferTextureCopy,
        reason:
            'a level or a layer past the first is read through a copy into '
            'a buffer',
      );
    }
    final row = width * format.bytesPerTexel;
    final paddedRow = (row + 255) ~/ 256 * 256;
    final staging = createBuffer(
      BufferDescriptor(
        lengthInBytes: paddedRow * height,
        usage: BufferUsage.copyDestination | BufferUsage.hostReadable,
        label: 'readbackLevel',
      ),
    );
    try {
      beginTransferPass(label: 'readbackLevel')
        ..copyTextureToBuffer(
          source,
          staging,
          BufferTextureLayout(bytesPerRow: paddedRow),
          width: width,
          height: height,
        )
        ..submit();
      final padded = await readBuffer(staging);
      if (paddedRow == row) return padded;
      final tight = Uint8List(row * height);
      final from = Uint8List.sublistView(padded);
      for (var y = 0; y < height; y++) {
        tight.setRange(y * row, (y + 1) * row, from, y * paddedRow);
      }
      return ByteData.sublistView(tight);
    } finally {
      releaseStorageBuffer(staging);
    }
  }

  /// What this device offers beyond the HAL, each a [DeviceExtension] —
  /// since 1.0.0-rc.3. Empty by default; a backend lists its own, and a
  /// wrapper (a mask, a recorder, a validator) its inner device's.
  Iterable<DeviceExtension> get extensions => const <DeviceExtension>[];

  /// The device whose frames a presenter shows when this one draws them:
  /// this device, by default — since 1.0.0-rc.3. A wrapper that passes its
  /// calls to another device (a mask, a recorder, a validator) answers that
  /// device's, so `DeviceRegistry.presenterFor` finds the backend's
  /// presenter for a wrapped device, and a caller asking which backend a
  /// frame really came from asks here rather than casting.
  GraphicsDevice get presented => this;

  /// The first of [extensions] that is a [T], or null where this device
  /// offers none — since 1.0.0-rc.3. Answers through a wrapper, where a
  /// cast to the backend's class would not.
  T? extension<T extends DeviceExtension>() {
    for (final extension in extensions) {
      if (extension is T) return extension;
    }
    return null;
  }
}

/// What the renderer tells a device about the frame it starts —
/// `GraphicsDevice.beginFrameWith`, since 1.0.0-rc.3.
///
/// **A class, so it can grow** a field with a default in a minor (a
/// refresh interval, say) without a new member on the device. Not
/// `FrameInfo`, which `flutter3d_app` publishes about a frame shown, and not
/// `FrameTiming`, which `dart:ui` exports.
@immutable
final class DeviceFrameInfo {
  /// The frame numbered [frameId], meant to be shown at [targetPresentTime]
  /// when the caller knows it.
  const DeviceFrameInfo({required this.frameId, this.targetPresentTime});

  /// The renderer's frame counter: increasing, and not always by one (a
  /// frame drawn without the device's frame, `Renderer.renderPost`, takes a
  /// number too).
  final int frameId;

  /// When the frame is meant to reach the display, on the clock the caller
  /// paces frames by (Flutter's frame timestamp); null when it does not
  /// say, which is what the renderer answers today.
  final Duration? targetPresentTime;

  @override
  bool operator ==(Object other) =>
      other is DeviceFrameInfo &&
      other.frameId == frameId &&
      other.targetPresentTime == targetPresentTime;

  @override
  int get hashCode => Object.hash(frameId, targetPresentTime);

  @override
  String toString() =>
      'DeviceFrameInfo($frameId'
      '${targetPresentTime == null ? '' : ', at $targetPresentTime'})';
}

/// [rgba] with its first and third byte of every four exchanged: RGBA as
/// BGRA. A new buffer; [rgba] is left alone.
ByteData _swapRedAndBlue(ByteData rgba) {
  final from = Uint8List.sublistView(rgba);
  final to = Uint8List.fromList(from);
  for (var i = 0; i + 3 < to.length; i += 4) {
    to[i] = from[i + 2];
    to[i + 2] = from[i];
  }
  return ByteData.sublistView(to);
}

/// One open `GraphicsDevice.pushErrorScope`, as the default keeps it.
final class _ErrorScope {
  _ErrorScope(this.filter);

  final DeviceErrorFilter filter;
  final List<DeviceError> caught = <DeviceError>[];

  /// Popped, and waiting for the events queued before the pop.
  bool popped = false;
}

/// Which [DeviceError]s a `GraphicsDevice.pushErrorScope` catches — WebGPU's
/// `GPUErrorFilter`, since 1.0.0-rc.3. An open set: a later minor may name
/// a filter for a kind it adds.
@immutable
final class DeviceErrorFilter {
  const DeviceErrorFilter._(this.name, this._kinds);

  /// The filter's stable name, WebGPU's spelling.
  final String name;

  final List<DeviceErrorKind> _kinds;

  /// Whether a scope with this filter catches an error of [kind].
  bool admits(DeviceErrorKind kind) => _kinds.contains(kind);

  /// Calls the API found invalid, and stages the compiler refused (WebGPU
  /// reports a module that does not compile as a validation error).
  static const DeviceErrorFilter validation = DeviceErrorFilter._(
    'validation',
    <DeviceErrorKind>[
      DeviceErrorKind.validation,
      DeviceErrorKind.shaderCompile,
    ],
  );

  /// Memory the API could not find.
  static const DeviceErrorFilter outOfMemory = DeviceErrorFilter._(
    'out-of-memory',
    <DeviceErrorKind>[DeviceErrorKind.outOfMemory],
  );

  /// The implementation's own failures.
  static const DeviceErrorFilter internal = DeviceErrorFilter._(
    'internal',
    <DeviceErrorKind>[DeviceErrorKind.internal],
  );

  /// Every filter this version names.
  static const List<DeviceErrorFilter> values = <DeviceErrorFilter>[
    validation,
    outOfMemory,
    internal,
  ];

  /// The filter called [name], or null for a name this version does not
  /// know.
  static DeviceErrorFilter? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'DeviceErrorFilter.$name';
}

/// Why a device stopped working — `GraphicsDevice.lost`.
@immutable
final class DeviceLoss {
  /// A loss for [reason], as the backend described it in [message].
  const DeviceLoss({
    required this.reason,
    this.message = '',
    this.isRecoverable = false,
    this.restored = false,
  });

  /// What happened.
  final DeviceLossReason reason;

  /// The backend's own words, for a log.
  final String message;

  /// Whether the same device can come back: a WebGL context the browser may
  /// restore. A WebGPU device lost is not; a new one has to be opened.
  final bool isRecoverable;

  /// True on the event that says a recoverable loss is over: the context is
  /// back, and every resource has to be made again.
  final bool restored;

  @override
  String toString() =>
      'DeviceLoss(${reason.name}${restored ? ', restored' : ''}'
      '${message.isEmpty ? '' : ': $message'})';
}

/// A refusal the device heard after the call that caused it, and survived —
/// `GraphicsDevice.errors`, since 1.0.0-rc.1.
@immutable
final class DeviceError {
  /// An error of [kind] about [operation], as the backend said it in
  /// [message], with the typed refusal it stands for in [exception].
  const DeviceError({
    required this.kind,
    required this.operation,
    required this.message,
    required this.exception,
    this.subject,
  });

  /// What the refusal concerns, where the backend knows: the handle it made
  /// for the call ([TextureHandle], [PipelineHandle], [StorageBuffer] and
  /// the rest), or the label `setLabel` gave it — since 1.0.0-rc.3. Null
  /// when the backend cannot say, which is what every error before
  /// 1.0.0-rc.3 carried. [operation] still names the call.
  final Object? subject;

  /// What sort of refusal: a call the API found invalid, memory it could
  /// not find, a stage it would not compile.
  final DeviceErrorKind kind;

  /// The call or the object the refusal was about, as the backend names it
  /// (`createRenderPipeline`, `the WGSL of "Lit"`).
  final String operation;

  /// The API's own words, for a log.
  final String message;

  /// The refusal as the call would have thrown it, had the API answered in
  /// time: a `ShaderCompileException` for a stage the compiler refused, a
  /// [DeviceResourceException] for anything else.
  final Flutter3dException exception;

  @override
  String toString() =>
      'DeviceError(${kind.name}, $operation${message.isEmpty ? '' : ': $message'})';
}

/// The kinds of [DeviceError]: WebGPU's three error types, and a stage the
/// compiler refused. An open set: a backend may report a kind a later minor
/// names.
@immutable
final class DeviceErrorKind {
  const DeviceErrorKind._(this.name);

  /// The kind's stable name, as reports and logs spell it.
  final String name;

  /// A call the API found invalid: WebGPU's `GPUValidationError`.
  static const DeviceErrorKind validation = DeviceErrorKind._('validation');

  /// Memory the API could not find: WebGPU's `GPUOutOfMemoryError`.
  static const DeviceErrorKind outOfMemory = DeviceErrorKind._('out-of-memory');

  /// The implementation failed for a reason of its own: WebGPU's
  /// `GPUInternalError`.
  static const DeviceErrorKind internal = DeviceErrorKind._('internal');

  /// A stage the compiler would not compile, reported after the module was
  /// made.
  static const DeviceErrorKind shaderCompile = DeviceErrorKind._(
    'shader-compile',
  );

  /// Every kind this version names.
  static const List<DeviceErrorKind> values = <DeviceErrorKind>[
    validation,
    outOfMemory,
    internal,
    shaderCompile,
  ];

  /// The kind called [name], or null for a name this version does not know.
  static DeviceErrorKind? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'DeviceErrorKind.$name';
}

/// The reasons a [DeviceLoss] can give. An open set: a backend may report a
/// reason a later minor names.
@immutable
final class DeviceLossReason {
  const DeviceLossReason._(this.name);

  /// The reason's stable name, as reports and logs spell it.
  final String name;

  /// The application destroyed the device itself.
  static const DeviceLossReason destroyed = DeviceLossReason._('destroyed');

  /// The platform took it away: a driver reset, a GPU removed, a WebGL
  /// context the browser reclaimed.
  static const DeviceLossReason unknown = DeviceLossReason._('unknown');

  /// Every reason this version names.
  static const List<DeviceLossReason> values = <DeviceLossReason>[
    destroyed,
    unknown,
  ];

  /// The reason called [name], or null for a name this version does not
  /// know, which is what a log written by a later version can carry.
  static DeviceLossReason? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'DeviceLossReason.$name';
}

/// [GraphicsDevice.beginTransferPass]'s default: every copy keeps the
/// refusal [TransferEncoder] gives it, so there is never anything to submit.
final class _RefusingTransfer extends TransferEncoder {
  @override
  void submit() {}
}
