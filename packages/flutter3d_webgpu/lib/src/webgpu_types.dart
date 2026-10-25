/// The value types a [TextureHandle] and a [GeometryBuffer] carry on this
/// backend, and the bind group layouts a stage pair needs.
///
/// Split out of `webgpu_device.dart` for the reason `webgl_types.dart` is: none
/// of these has state of its own to hide. They are the shapes plugged into a
/// handle's `backend` field by the device and read back out by the encoder, and
/// a file holding only those is a file a reader can finish.
///
/// **What a [ShaderHandle] and a [PipelineHandle] carry is not here**, and the
/// absence is the seam this package's two halves closed at. A compiled stage
/// and the pipeline over a pair of them are [WebGpuShader] and [WebGpuPipeline]
/// in `webgpu_shaders.dart` — a file that imports no browser binding, so name
/// resolution, the vertex layout arithmetic, the merge of two stages'
/// reflection and every refusal are asserted on the VM in a second rather than
/// only in a browser with a GPU. What is left here is the half that genuinely
/// needs `dart:js_interop`: textures and their views, buffers, and the
/// `GPUBindGroupLayout`s built from a pipeline's group shapes.
library;

import 'dart:js_interop';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'webgpu_bundle_section.dart';
import 'webgpu_interop.dart';
import 'webgpu_shaders.dart';

/// A texture this device owns, and the views it has been asked for.
///
/// **The views are cached on the texture rather than made at each use**, and
/// that is not a micro-optimisation: `createView` allocates an object the
/// browser tracks, a pass opens with one per attachment and a draw binds one
/// per sampler, so a frame that made them fresh would hand the collector a few
/// thousand short-lived interop objects. They are also compared by identity in
/// the bind group cache, and a fresh view every draw would make that cache
/// answer no every time.
final class WebGpuTexture {
  /// A record of [texture], not transient unless said; views are made on
  /// first ask.
  WebGpuTexture({
    required this.texture,
    required this.dimension,
    required this.sampleable,
    this.transient = false,
  });

  /// The browser's texture object, destroyed by the device that made it.
  final GPUTexture texture;

  /// Whether this was allocated with `TRANSIENT_ATTACHMENT` — `H7`.
  ///
  /// A pass that attaches one has to clear it and discard it, which the
  /// encoder reads from here rather than from the storage mode: a
  /// `deviceTransient` target on a browser without the flag is an ordinary
  /// attachment and keeps the operations it always had.
  final bool transient;

  /// How a shader reads this: as a flat image or as six faces by direction.
  final WebGpuTextureDimension dimension;

  /// Whether this may be bound to a sampler at all.
  ///
  /// False for a `deviceTransient` target, which is the closest this API has to
  /// Impeller's tile memory: WebGPU has no transient storage mode, so the
  /// honest translation is an attachment allocated without `TEXTURE_BINDING`.
  /// Carried rather than derived so a bind of one is a Dart assertion rather
  /// than a browser message about a usage flag.
  final bool sampleable;

  GPUTextureView? _sampledView;
  final Map<_ViewKey, GPUTextureView> _attachmentViews =
      <_ViewKey, GPUTextureView>{};
  final Map<int, GPUTextureView> _storageViews = <int, GPUTextureView>{};

  /// Whether this is a volume, whose slices a pass names by `depthSlice` on
  /// a `"3d"` view rather than by an array layer.
  bool get isVolume => dimension == WebGpuTextureDimension.threeDimensional;

  /// The view a sampler reads: the whole texture, in its own dimension.
  GPUTextureView get sampledView => _sampledView ??= texture.createView(
    GPUTextureViewDescriptor(dimension: dimension.gpuName, aspect: 'all'),
  );

  /// The view a pass attaches: one [face] of one [level], always as a flat
  /// image.
  ///
  /// **A cube face and a mip level are the same mechanism here**, which is the
  /// one place this API is simpler than the two the other hardware backends sit
  /// on: `baseArrayLayer` picks the face, `baseMipLevel` picks the level, and
  /// the result is an ordinary 2D attachment either way.
  ///
  /// [layer] — since 1.0 — is the third coordinate of the same mechanism: the
  /// layer of an array, or the cube of a cube array, whose six faces then sit
  /// at `layer * 6 + face`. A volume answers its whole level as a `"3d"`
  /// view, and the pass names the slice; see [isVolume].
  GPUTextureView attachmentView({int face = 0, int level = 0, int layer = 0}) {
    final base = switch (dimension) {
      WebGpuTextureDimension.threeDimensional => -1,
      WebGpuTextureDimension.cubeArray => layer * 6 + face,
      WebGpuTextureDimension.twoDimensionalArray => layer,
      WebGpuTextureDimension.oneDimensional ||
      WebGpuTextureDimension.twoDimensional ||
      WebGpuTextureDimension.cube => face,
    };
    return _attachmentViews.putIfAbsent(
      _ViewKey(base, level),
      () => base < 0
          ? texture.createView(
              GPUTextureViewDescriptor(
                dimension: '3d',
                aspect: 'all',
                baseMipLevel: level,
                mipLevelCount: 1,
              ),
            )
          : texture.createView(
              GPUTextureViewDescriptor(
                dimension: '2d',
                aspect: 'all',
                baseMipLevel: level,
                mipLevelCount: 1,
                baseArrayLayer: base,
                arrayLayerCount: 1,
              ),
            ),
    );
  }

  /// The view a storage binding writes: one [level], in this texture's own
  /// shape — a storage binding names a single level and every layer of it.
  GPUTextureView storageView(int level) => _storageViews.putIfAbsent(
    level,
    () => texture.createView(
      GPUTextureViewDescriptor(
        dimension: dimension.gpuName,
        aspect: 'all',
        baseMipLevel: level,
        mipLevelCount: 1,
      ),
    ),
  );

  /// Every view this texture has made, for the device's bind group cache to
  /// forget when the texture goes.
  Iterable<GPUTextureView> get madeViews => <GPUTextureView>[
    ?_sampledView,
    ..._storageViews.values,
  ];
}

/// A query set this device owns, as `QuerySet.backend` carries it.
final class WebGpuQueries {
  /// A wrapper of [set].
  const WebGpuQueries(this.set);

  /// The browser's query set.
  final GPUQuerySet set;
}

/// A recorded bundle, as `RenderBundle.backend` carries it.
final class WebGpuBundle {
  /// A wrapper of [bundle].
  const WebGpuBundle(this.bundle);

  /// The browser's bundle, replayed with `executeBundles`.
  final GPURenderBundle bundle;
}

/// A buffer this device owns.
///
/// Wrapped rather than handed over bare so that a `GeometryBuffer` from another
/// device — or from a test's fake — is a cast that fails here rather than a
/// draw the browser refuses three calls later.
final class WebGpuGeometry {
  /// A wrapper of [buffer].
  const WebGpuGeometry(this.buffer);

  /// The browser's buffer holding the geometry bytes.
  final GPUBuffer buffer;
}

/// Which stages a binding is visible to, as this API's flag word.
///
/// The one line that turns `webgpu_shaders.dart`'s two booleans into
/// `GPUShaderStage` bits, which is the whole of what that file gave up by
/// refusing to import a browser binding.
///
/// **Named, exported and tested rather than inlined into the descriptor**,
/// because of what dropping a stage here costs. A layout that claims a binding
/// is vertex-only when the fragment stage samples it is not a wrong picture and
/// not an exception: `createRenderPipeline` accepts the descriptor, hands back
/// an object marked invalid, and every pass that sets that object draws
/// nothing. The readback is then black or empty, with no line anywhere naming a
/// visibility — one word lost here reads exactly like a texture that failed to
/// upload. `webgpu_types_test.dart` asks this function the question directly,
/// and asks it again of a whole stage pair's group shapes, so the answer cannot
/// go back to being a constant while the tests stay green.
int gpuShaderStageOf(WebGpuVisibility visibility) =>
    (visibility.vertex ? GpuShaderStage.vertex : 0) |
    (visibility.fragment ? GpuShaderStage.fragment : 0);

/// The two layout entries one texture-and-sampler pair becomes, visible to
/// [visibility]: a float texture and a filtering sampler, or — for a
/// `WebGpuSampler.comparison` slot — a depth texture and a comparison
/// sampler. Shared by the render layouts and the compute ones.
List<GPUBindGroupLayoutEntry> gpuSamplerLayoutEntries(
  WebGpuSampler sampler,
  int visibility,
) => <GPUBindGroupLayoutEntry>[
  GPUBindGroupLayoutEntry.texture(
    binding: sampler.textureBinding,
    visibility: visibility,
    texture: GPUTextureBindingLayout(
      sampleType: sampler.comparison ? 'depth' : 'float',
      viewDimension: sampler.dimension.gpuName,
      multisampled: false,
    ),
  ),
  GPUBindGroupLayoutEntry.sampler(
    binding: sampler.samplerBinding,
    visibility: visibility,
    sampler: GPUSamplerBindingLayout(
      type: sampler.comparison ? 'comparison' : 'filtering',
    ),
  ),
];

/// The bind group layouts one stage pair needs, and the pipeline layout over
/// them.
///
/// **Stated rather than inferred, and the other answer has a cost attached.**
/// `createRenderPipeline` accepts the string `"auto"` and works a layout out
/// from the WGSL, which is what a spike does; the bind groups such a pipeline
/// hands out belong to that pipeline alone, so two pipelines built that way
/// cannot share a group even when their bindings are identical. For a renderer
/// with one camera block and forty materials that is forty copies of the
/// camera. Built here from the bundle's reflection, one layout serves every
/// pipeline of the pair, and a pass keys its bind groups on the resources
/// rather than on which pipeline asked for them.
///
/// Made once per stage pair and cached by the device — see
/// `WebGpuDevice.bindingsFor`.
final class WebGpuBindingLayouts {
  WebGpuBindingLayouts._(
    this.pipelineLayout,
    this.groups,
    this.shapes,
    this._staticBindings,
  );

  /// The layouts for [pipeline], built against [gpu], with the blocks
  /// [staticBindings] names (by group, as `webgpuStaticBindings` gives
  /// them) bound without a dynamic offset.
  factory WebGpuBindingLayouts.of(
    GPUDevice gpu,
    WebGpuPipeline pipeline, {
    List<Set<int>> staticBindings = const <Set<int>>[],
  }) {
    final shapes = pipeline.groups;
    Set<int> staticIn(int group) =>
        group < staticBindings.length ? staticBindings[group] : const <int>{};
    final groups = <GPUBindGroupLayout>[
      for (var group = 0; group < shapes.length; group++)
        gpu.createBindGroupLayout(
          GPUBindGroupLayoutDescriptor(
            label: '${pipeline.name} group $group',
            entries: _entriesOf(shapes[group], staticIn(group)).toJS,
          ),
        ),
    ];
    return WebGpuBindingLayouts._(
      gpu.createPipelineLayout(
        GPUPipelineLayoutDescriptor(
          label: pipeline.name,
          bindGroupLayouts: groups.toJS,
        ),
      ),
      groups,
      shapes,
      <Set<int>>[for (var g = 0; g < shapes.length; g++) staticIn(g)],
    );
  }

  static List<GPUBindGroupLayoutEntry> _entriesOf(
    WebGpuGroupShape shape,
    Set<int> staticBindings,
  ) {
    final entries = <GPUBindGroupLayoutEntry>[
      for (final bound in shape.blocks)
        GPUBindGroupLayoutEntry.buffer(
          binding: bound.block.binding,
          visibility: gpuShaderStageOf(bound.visibility),
          buffer: GPUBufferBindingLayout(
            type: 'uniform',
            // **The one member that keeps the bind group cache worth having.**
            // With a dynamic offset, one bind group covers every draw's copy of
            // a block and the offset rides on `setBindGroup`; without it, every
            // draw's block is a different buffer range and so a different
            // group, and a frame of forty materials builds forty copies of the
            // camera. Only a pair over the device's dynamic limit gives some
            // up — see `webgpuStaticBindings`.
            hasDynamicOffset: !staticBindings.contains(bound.block.binding),
            minBindingSize: bound.block.bindingSizeInBytes,
          ),
        ),
    ];
    for (final bound in shape.samplers) {
      entries.addAll(
        gpuSamplerLayoutEntries(
          bound.sampler,
          gpuShaderStageOf(bound.visibility),
        ),
      );
    }
    return entries;
  }

  /// The pipeline layout over [groups], which every pipeline of the pair is
  /// built with.
  final GPUPipelineLayout pipelineLayout;

  /// Index *n* is `@group(n)`.
  final List<GPUBindGroupLayout> groups;

  /// What each of [groups] holds, for assembling a bind group and ordering its
  /// dynamic offsets.
  final List<WebGpuGroupShape> shapes;

  final List<Set<int>> _staticBindings;

  /// Whether the block at [binding] of [group] takes its offset on
  /// `setBindGroup` rather than in the bind group itself.
  bool isDynamic(int group, int binding) =>
      !_staticBindings[group].contains(binding);

  /// Whether [group] holds a block bound without a dynamic offset, whose
  /// bind group is then one draw's alone.
  bool holdsStatic(int group) => _staticBindings[group].isNotEmpty;
}

/// An attachment view's place in its texture: the base array layer (−1 for
/// a volume's whole level) and the mip level.
final class _ViewKey {
  const _ViewKey(this.layer, this.level);

  final int layer;
  final int level;

  @override
  bool operator ==(Object other) =>
      other is _ViewKey && other.layer == layer && other.level == level;

  @override
  int get hashCode => Object.hash(layer, level);
}

/// A binding's place in a pipeline: its WGSL `@group` and `@binding`, the
/// key the encoders keep what they bound by.
final class WebGpuBindingSlot {
  /// The binding at [group], [binding].
  const WebGpuBindingSlot(this.group, this.binding);

  /// The WGSL `@group`.
  final int group;

  /// The WGSL `@binding` within [group].
  final int binding;

  @override
  bool operator ==(Object other) =>
      other is WebGpuBindingSlot &&
      other.group == group &&
      other.binding == binding;

  @override
  int get hashCode => Object.hash(group, binding);
}
