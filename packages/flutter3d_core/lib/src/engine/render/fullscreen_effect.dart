/// A caller's own full-screen effect, as a node the graph already understands
/// — `gfx-28n`.
///
/// **The machinery was all there and writing one still meant reading the
/// engine.** `RenderServices.drawFullscreen` owns the triangle, the shared
/// vertex stage and the pipeline cache; `RendererSteps.addNode` places a node
/// at any anchor. What was missing between them is this: the four lines that
/// declare a read-modify-write of the right resource, take a transient of the
/// right shape, and hand the new version back under the old name. Every author
/// of an effect would write those four lines, three of them would write them
/// correctly, and the fourth would ship a pass that drew into a texture
/// nothing reads.
///
/// **It carries a [name] and an [enabled] from the first version**, which is
/// not decoration: a frame with a caller's effect in it reports that effect
/// by [name] in `FrameResult.passes` and in `skipped`, with the same
/// `PassSkip` reasons, beside the engine's own, and [enabled] is the switch
/// the step it is added with throws.
///
/// **An effect may read what it drew last frame** — `history: true`, since
/// 1.0.0-rc.3. A trail, an afterimage, a feedback blur or an accumulating
/// paint needs its own previous output, and the engine's history is the
/// temporal resolve's, which a caller cannot name.
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show MaterialParameters;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show RenderAnchor;

import '../../formats/material_language/material_ast.dart'
    show MaterialStageKind, materialParametersBlock;
import '../../formats/material_language/material_bundle.dart'
    show BundledMaterials;
import 'frame_graph.dart';
import 'frame_plan.dart';
import 'pass_contributor.dart';
import 'render_node.dart';
import 'shadow_map_input.dart';

/// One full-screen shader over the picture, as a graph node.
///
/// Added like any node, with `RendererSteps.addNode`, which places it at its
/// [defaultAnchor] unless told otherwise — so an effect built for the
/// finished image cannot be placed where the image does not exist yet simply
/// by leaving an argument off. Since 1.0 it is one of the nodes, not a way of
/// its own into the frame: it no longer registers anywhere by itself.
final class FullscreenEffect extends RenderNode {
  /// An effect over the scene's light, before tone mapping.
  ///
  /// Reads and writes `hdr_color`: the picture is linear and unbounded here,
  /// so anything physical belongs here — it will bloom and tone map
  /// with the rest of the world.
  FullscreenEffect.overlay({
    required this.name,
    required this.shader,
    this.enabled = true,
    this.textures = const <String, TextureHandle>{},
    this.uniforms = const <String, Map<String, Float32List>>{},
    this.sourceSlot = 'scene_texture',
    this.sampler = SamplerDescriptor.linearClamp,
    this.readsSurface = false,
    this.parameters,
    this.history = false,
    this.historySlot = defaultHistorySlot,
    this.readsNodeMask = false,
    this.readsShadowMap = false,
  }) : defaultAnchor = RenderAnchor.afterScene,
       _target = FrameResourceIds.hdrColor;

  /// An effect over the finished image, after tone mapping.
  ///
  /// Reads and writes `frame`: display-referred sRGB, which is what a grade, a
  /// letterbox or a watermark is honestly about. Anything meant to blow out
  /// belongs in [FullscreenEffect.overlay] instead — there is no range left
  /// here to blow out into.
  FullscreenEffect.present({
    required this.name,
    required this.shader,
    this.enabled = true,
    this.textures = const <String, TextureHandle>{},
    this.uniforms = const <String, Map<String, Float32List>>{},
    this.sourceSlot = 'scene_texture',
    this.sampler = SamplerDescriptor.linearClamp,
    this.readsSurface = false,
    this.parameters,
    this.history = false,
    this.historySlot = defaultHistorySlot,
    this.readsNodeMask = false,
    this.readsShadowMap = false,
  }) : defaultAnchor = RenderAnchor.beforePresent,
       _target = FrameResourceIds.frame;

  /// A full-screen stage written in the material language, from the
  /// bundle [materials] that carries it under [stage]: every block it
  /// declares bound at the source's defaults ([parameters], unless one is
  /// given), [readsSurface] set when the body reads `sceneDepth`, and each
  /// texture of its own bound from [textures] by the name its source binds
  /// it under. Over `frame` when [present], over `hdr_color` otherwise, as
  /// [FullscreenEffect.present] and [FullscreenEffect.overlay] are.
  ///
  /// **Nothing it declares is left unbound.** A full-screen stage made with
  /// the plain constructors bound only what the caller listed, so a
  /// `uniform float strength = 0.5;` or a `sceneDepth` read without
  /// `readsSurface` drew with a block or a sampler unbound: WebGPU threw at
  /// the next frame, Impeller crashed on the sampler, WebGL2 read zeros.
  ///
  /// Throws an [ArgumentError] when [stage] is not a full-screen stage of
  /// the bundle, or when a texture of its own has no handle in [textures],
  /// naming each.
  factory FullscreenEffect.material(
    BundledMaterials materials,
    String stage, {
    required String name,
    required ShaderHandle shader,
    bool present = false,
    bool enabled = true,
    Map<String, TextureHandle> textures = const <String, TextureHandle>{},
    MaterialParameters? parameters,
    SamplerDescriptor sampler = SamplerDescriptor.linearClamp,
    bool history = false,
    bool readsNodeMask = false,
    bool readsShadowMap = false,
  }) {
    final bindings = materials.stages[stage];
    if (bindings == null || bindings.kind != MaterialStageKind.fullscreen) {
      throw ArgumentError.value(
        stage,
        'stage',
        bindings == null
            ? 'bundle "${materials.bundle.name}" has no stage of that name'
            : 'is a ${bindings.kind} source, not a full-screen stage',
      );
    }
    final unnamed = <String>[
      for (final binding in bindings.textureBindings)
        if (binding != 'scene_texture' &&
            !(history && binding == defaultHistorySlot) &&
            !(readsNodeMask && binding == nodeMaskSlot) &&
            !(readsShadowMap && binding == shadowMapSlot) &&
            !textures.containsKey(binding))
          binding,
    ];
    if (unnamed.isNotEmpty) {
      throw ArgumentError.value(
        textures,
        'textures',
        '"$stage" samples ${unnamed.join(', ')}, which nothing binds: hand '
            'each a texture by that name',
      );
    }
    final values = parameters ?? materials.parameters(stage);
    return present
        ? FullscreenEffect.present(
            name: name,
            shader: shader,
            enabled: enabled,
            textures: textures,
            sampler: sampler,
            readsSurface: bindings.readsSurfaceBuffer,
            parameters: values,
            history: history,
            readsNodeMask: readsNodeMask,
            readsShadowMap: readsShadowMap,
          )
        : FullscreenEffect.overlay(
            name: name,
            shader: shader,
            enabled: enabled,
            textures: textures,
            sampler: sampler,
            readsSurface: bindings.readsSurfaceBuffer,
            parameters: values,
            history: history,
            readsNodeMask: readsNodeMask,
            readsShadowMap: readsShadowMap,
          );
  }

  /// What this pass is called, in `FrameResult.passes` and `skipped`.
  ///
  /// **Required, and required to be distinct.** A name colliding with one in
  /// `RenderSettings.passOrder` would make one report mean two passes, and a
  /// step that owns the name would switch off both.
  @override
  final String name;

  /// The fragment stage. Where it comes from differs per backend — see
  /// [RenderServices.drawFullscreen], which says all three answers.
  final ShaderHandle shader;

  /// Whether to run at all this frame.
  ///
  /// Read once per compile, like every other node's, and reported as
  /// `PassSkip.settings` when false — the same answer the engine's own effects
  /// give, because from the graph's side it is the same fact.
  ///
  /// Mutable, because a node outlives a frame: an effect is registered once
  /// and switched on and off for as long as the renderer lives.
  bool enabled;

  /// Extra samplers this stage reads, by slot name.
  ///
  /// The picture itself is bound to [sourceSlot] and is not in here — it is
  /// this frame's, and a caller holding a handle to it would be holding the
  /// texture from some earlier frame.
  Map<String, TextureHandle> textures;

  /// Uniform blocks, by block name then member name.
  ///
  /// Mutable for the reason [enabled] is: an effect that could not change its
  /// own numbers between frames would be a constant with a pass around it.
  Map<String, Map<String, Float32List>> uniforms;

  /// The `MaterialParams` of a stage written in the material language, or
  /// null: bound as that block on every draw, over whatever [uniforms] says
  /// of it, so a value set here (`parameters['strength']![0] = 0.8`) is the
  /// next frame's. [FullscreenEffect.material] seeds it at the source's
  /// defaults, so a declared block is never left unbound.
  final MaterialParameters? parameters;

  /// The sampler slot the picture is bound to.
  ///
  /// `scene_texture` because that is what every post stage in this engine
  /// calls it, and a caller writing their first effect should be able to copy
  /// one of ours. Nameable because a caller porting a shader from somewhere
  /// else should not have to rename a uniform to use it.
  final String sourceSlot;

  /// How the picture is sampled. Linear and clamped, as every full-screen read
  /// in this engine is; nearest is the one worth changing it to, for an effect
  /// that reads exact texels rather than a neighbourhood.
  final SamplerDescriptor sampler;

  /// Whether the stage reads the surface buffer — the scene's normals and
  /// its depth along the view axis — as `surface_texture`, nearest-sampled:
  /// what a full-screen stage written in the material language reads as
  /// `sceneDepth` (1.0). A read the pass cannot run without, so on a device
  /// with no surface buffer the frame skips it and says why, as it skips
  /// the engine's own passes that read it.
  final bool readsSurface;

  /// Whether the stage reads its own output from the frame before, bound
  /// as [historySlot] — since 1.0.0-rc.3. Off by default, and off costs
  /// nothing: no texture is kept.
  ///
  /// **Its own output, as it left this pass**, not the picture as later
  /// passes drew over it: an overlay drawn after the effect does not feed
  /// back into it. The node keeps a texture of the picture's shape for it
  /// and refreshes it with a copy after each draw; on a device without
  /// `DeviceFeature.textureCopy` it draws the stage a second time into a
  /// pair of its own instead, from the same inputs and so to the same
  /// pixels, which costs that draw.
  ///
  /// **The first frame has no history**, nor does the first after
  /// [resetHistory] or after the picture changes size or format: there
  /// the picture itself is bound as the history, so a blend of the two is
  /// the picture. One node keeps one history, so an effect placed on two
  /// renderers, or on one renderer drawing two pictures of different
  /// sizes, starts over at each change; a node for each is the answer.
  final bool history;

  /// The sampler slot the previous output is bound to while [history] is
  /// on: [defaultHistorySlot] unless given.
  final String historySlot;

  /// What [historySlot] is when nobody names it, and the name a stage in
  /// the material language samples its history under.
  static const String defaultHistorySlot = 'history_texture';

  // What [history] keeps: the last output, and on a device without copies
  // the texture the next one is drawn into.
  TextureHandle? _history;
  TextureHandle? _spare;
  GraphicsDevice? _historyDevice;

  /// How many frames the kept history spans: nought before the first draw
  /// and after [resetHistory], then one more each frame the effect runs.
  /// What a stage that averages its frames divides by, set as a uniform
  /// by its owner.
  int get historyFrames => _historyFrames;
  int _historyFrames = 0;

  /// Forgets the kept history, so the next frame starts from the picture
  /// alone — what a camera cut, a teleport or a new model in a viewer
  /// calls. The textures stay, for the next frame to draw into.
  void resetHistory() => _historyFrames = 0;

  /// Whether the stage reads the node mask — each node's
  /// `MeshNode.maskColor` where the scene shows it, transparent black
  /// elsewhere — as [nodeMaskSlot], nearest-sampled. Since 1.0.0-rc.3.
  ///
  /// What a configurator's glow round the part a shopper picked, or a
  /// scanner's tint over the enemies, reads to tell the marked pixels from
  /// the rest. **A read the pass runs without**: on a frame with nothing
  /// marked, or a device that cannot attach the surface buffer the mask is
  /// drawn against, a transparent texel is bound in its place.
  final bool readsNodeMask;

  /// The sampler slot the node mask is bound to while [readsNodeMask] is
  /// on.
  static const String nodeMaskSlot = 'node_mask_texture';

  /// Whether the stage reads the directional light's shadow map, bound as
  /// [shadowMapSlot] and nearest-sampled, with its cascades in the block
  /// [shadowMapBlock] — since 1.0.0-rc.3. Off by default.
  ///
  /// What a stage of an application's own needs to ask whether a point is
  /// in the sun: a scanner sweep that lights only what the sun reaches, a
  /// caustic laid on lit water, a stylised shadow tint. The block is the
  /// one `lib/shadow_map_input.glsl` in `flutter3d_shaders` declares, with
  /// `ShadowMapLit(world, viewDistance)` beside it; a stage that declares
  /// the block itself keeps its order: the inverse view-projection, the
  /// three cascade matrices, then `camera` (xyz the eye, w one while a map
  /// is bound), `forward`, `cascades` (the two splits and the count) and
  /// `bias` (each cascade's bias, and the storage mode in w).
  ///
  /// **A read the pass runs without**: on a frame that drew no map — no
  /// caster, shadows off, or a shadow pass that gave up — a texel at the
  /// far plane is bound, `camera.w` and the cascade count are nought, and
  /// every point reads as lit. A map from an earlier frame is never bound:
  /// its matrices were that frame's, and its pixels would land elsewhere.
  final bool readsShadowMap;

  /// The sampler slot the shadow map is bound to while [readsShadowMap] is
  /// on.
  static const String shadowMapSlot = 'shadow_map_texture';

  /// The uniform block the cascades are bound as while [readsShadowMap] is
  /// on.
  static const String shadowMapBlock = 'ShadowMapInfo';

  final ShadowMapInputBlock _shadowInput = ShadowMapInputBlock();

  // A texel at the far plane, for a frame that drew no map.
  TextureHandle? _blankShadow;
  GraphicsDevice? _blankShadowDevice;

  // A transparent texel, for a frame whose node mask was not drawn.
  TextureHandle? _blankMask;
  GraphicsDevice? _blankMaskDevice;

  /// Where this belongs in the frame — see the two constructors.
  @override
  final RenderAnchor defaultAnchor;

  final ResourceId _target;

  @override
  bool get isActive => enabled;

  /// Once a frame: a full-screen stage draws the whole picture, every view
  /// of it at once.
  @override
  ViewRuns get viewRuns => ViewRuns.once;

  @override
  List<ResourceId> get reads => <ResourceId>[
    _target,
    if (readsSurface) FrameResourceIds.surfaceBuffer,
  ];

  @override
  List<ResourceId> get optionalReads => <ResourceId>[
    if (readsNodeMask) FrameResourceIds.nodeMask,
    if (readsShadowMap) FrameResourceIds.shadowMap,
  ];

  @override
  List<ResourceId> get writes => <ResourceId>[_target];

  @override
  void execute(RenderFrame frame) {
    final source = frame.resources.texture(_target);
    // A texture of the source's own shape: a pass cannot sample and write one,
    // which is the rule every effect in this engine meets the same way. It is
    // transient, so it goes back to the pool a safe number of frames later
    // rather than when this node stops looking at it.
    final target = frame.resources.transient(
      RenderTargetDescriptor(
        width: source.width,
        height: source.height,
        format: source.format,
      ),
    );

    final copies =
        history && frame.device.features.has(DeviceFeature.textureCopy);
    final previous = history ? _historyFor(frame.device, source) : null;
    final shadow = readsShadowMap ? _shadowFor(frame) : null;
    final ownUniforms = switch (parameters) {
      null => uniforms,
      final own => <String, Map<String, Float32List>>{
        ...uniforms,
        materialParametersBlock: own.uniforms,
      },
    };
    FullscreenDraw drawInto(TextureHandle into) => FullscreenDraw(
      target: into,
      fragment: shader,
      textures: <String, TextureHandle>{
        sourceSlot: source,
        if (readsSurface)
          'surface_texture': frame.resources.texture(
            FrameResourceIds.surfaceBuffer,
          ),
        if (readsNodeMask)
          nodeMaskSlot:
              frame.resources.tryTexture(FrameResourceIds.nodeMask) ??
              _blankMaskFor(frame.device),
        shadowMapSlot: ?shadow,
        ...textures,
        historySlot: ?previous,
      },
      uniforms: shadow == null
          ? ownUniforms
          : <String, Map<String, Float32List>>{
              shadowMapBlock: _shadowInput.members,
              ...ownUniforms,
            },
      sampler: sampler,
      samplers: <String, SamplerDescriptor>{
        // A mask is read texel for texel: a filtered edge would be a
        // colour no node was given.
        if (readsNodeMask) nodeMaskSlot: SamplerDescriptor.nearestClamp,
        // A depth is compared, never blended: a filtered texel at a
        // caster's edge is a depth nothing stood at.
        if (readsShadowMap) shadowMapSlot: SamplerDescriptor.nearestClamp,
      },
    );

    frame.services.drawFullscreen(drawInto(target));

    if (history) {
      if (copies) {
        frame.device.beginTransferPass(label: '$name history')
          ..copyTextureToTexture(
            TextureCopyLocation(target),
            TextureCopyLocation(_history!),
            width: target.width,
            height: target.height,
          )
          ..submit();
      } else {
        // No copies: the same draw again into the spare, which then takes
        // the history's place. The texture just sampled as the history
        // becomes the next frame's spare, never drawn while it is read.
        final spare = _spare ??= frame.device.createTexture(
          RenderTargetDescriptor.of(_history!),
        );
        frame.services.drawFullscreen(drawInto(spare));
        _spare = _history;
        _history = spare;
      }
      _historyFrames++;
    }

    // The new version, under the old name. Without this the pass would have
    // drawn into a texture nothing reads — a frame that costs its time and
    // shows nothing, which is the failure that looks exactly like an effect
    // whose shader is wrong.
    frame.resources.provide(_target, target);
  }

  /// What the stage reads as its history this frame: the kept output, or
  /// [source] when there is none yet. Makes the kept texture at [source]'s
  /// shape first, giving back the old pair when the shape or the device
  /// changed — and a change is a fresh start.
  TextureHandle _historyFor(GraphicsDevice device, TextureHandle source) {
    final kept = _history;
    if (kept == null ||
        !identical(device, _historyDevice) ||
        kept.width != source.width ||
        kept.height != source.height ||
        kept.format != source.format) {
      _releaseHistory();
      _historyDevice = device;
      _history = device.createTexture(
        RenderTargetDescriptor(
          width: source.width,
          height: source.height,
          format: source.format,
        ),
      );
      _historyFrames = 0;
    }
    return _historyFrames > 0 ? _history! : source;
  }

  /// What the stage reads as the shadow map this frame, with [_shadowInput]
  /// filled for it: the map this frame drew, or a texel at the far plane
  /// and a block that says there is none.
  TextureHandle _shadowFor(RenderFrame frame) {
    final services = frame.services;
    final source = services is ShadowMapInputSource
        ? services as ShadowMapInputSource
        : null;
    source?.writeShadowMapInput(frame, _shadowInput);
    final drawn = SceneShadows.from(frame).directional;
    if (drawn != null && source != null) {
      _shadowInput.camera[3] = 1.0;
      return drawn;
    }
    _shadowInput.camera[3] = 0.0;
    _shadowInput.cascades[2] = 0.0;
    final kept = _blankShadow;
    if (kept != null && identical(frame.device, _blankShadowDevice)) {
      return kept;
    }
    _blankShadowDevice = frame.device;
    // One in every channel: the far plane the ordinary way round, which a
    // stage told the count is nought never compares against anyway.
    return _blankShadow = frame.device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData(4)..setUint32(0, 0xffffffff),
    );
  }

  TextureHandle _blankMaskFor(GraphicsDevice device) {
    final kept = _blankMask;
    if (kept != null && identical(device, _blankMaskDevice)) return kept;
    _blankMaskDevice = device;
    return _blankMask = device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData(4),
    );
  }

  void _releaseHistory() {
    final device = _historyDevice;
    if (device != null) {
      for (final texture in <TextureHandle?>[_history, _spare]) {
        if (texture != null) device.releaseTexture(texture);
      }
    }
    _history = null;
    _spare = null;
    _historyDevice = null;
  }

  /// The kept history went with the device: dropped, not given back, and
  /// made again by the next frame, which starts from the picture alone.
  @override
  void restored(RestoredContext context) {
    _history = null;
    _spare = null;
    _historyDevice = null;
    _historyFrames = 0;
    _blankMask = null;
    _blankMaskDevice = null;
    _blankShadow = null;
    _blankShadowDevice = null;
  }
}
