/// The resource vocabulary of the 1.0 contract: texture shapes and usages,
/// general buffers and how they are mapped, query sets, indexed draws, render
/// bundles, and the small value types the pass state takes.
///
/// **Added to make the contract whole, not because a pass of this engine
/// asked.** The rule at the top of `command_encoder.dart` — every member has
/// a caller — built the pre-1.0 interface; the 1.0 one is held to a different
/// rule: everything WebGPU or WebGL2 can do is expressible, so a backend that
/// gains a capability changes and the API does not. Each piece is gated by a
/// `DeviceFeature`, and a backend without it refuses by name. Value types are
/// descriptors with optional fields, so a later minor release can add a field
/// without breaking a caller.
library;

import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'capabilities.dart';
import 'formats.dart';
import 'graphics_device.dart';

/// The shape of a texture, as a view of it is bound.
///
/// WebGPU's view dimensions. Separate from [TextureType], which mirrors
/// flutter_gpu value for value and grows only when flutter_gpu does.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class TextureDimension {
  const TextureDimension._(this.name);

  /// One row of texels.
  ///
  /// Gated by `DeviceFeature.texture1D` (with `textureWrites`): WebGPU has
  /// it and WebGL2 does not, and [TextureDescriptor.checkFeatures] refuses
  /// the descriptor by that feature on a backend without it.
  static const TextureDimension d1 = TextureDimension._('d1');

  /// A plain 2D image — what every texture before 0.9 was, cubes aside.
  static const TextureDimension d2 = TextureDimension._('d2');

  /// Several 2D images of one size, addressed by layer.
  static const TextureDimension d2Array = TextureDimension._('d2Array');

  /// A volume of texels.
  static const TextureDimension d3 = TextureDimension._('d3');

  /// Six square faces sampled by direction.
  static const TextureDimension cube = TextureDimension._('cube');

  /// Several cubes, addressed by cube index.
  static const TextureDimension cubeArray = TextureDimension._('cubeArray');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<TextureDimension> values = <TextureDimension>[
    d1,
    d2,
    d2Array,
    d3,
    cube,
    cubeArray,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static TextureDimension? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'TextureDimension.$name';
}

/// What a texture may be used for, fixed when it is made.
///
/// Flags combined with `|`. A final class rather than an enum, because a set
/// of usages is a value and an enum value is one usage.
@immutable
final class TextureUsage {
  const TextureUsage._(this.bits);

  /// The usages as a bit set: [sampled] is 1, [renderTarget] 2, [storage] 4,
  /// [copySource] 8 and [copyDestination] 16.
  final int bits;

  /// Bound to a stage and sampled.
  static const TextureUsage sampled = TextureUsage._(1);

  /// A colour or depth attachment of a pass.
  static const TextureUsage renderTarget = TextureUsage._(2);

  /// Bound as a storage texture —
  /// `DeviceFeature.storageTextures`.
  static const TextureUsage storage = TextureUsage._(4);

  /// The source of a copy, or of a readback.
  static const TextureUsage copySource = TextureUsage._(8);

  /// The destination of a copy or a write.
  static const TextureUsage copyDestination = TextureUsage._(16);

  /// Sampled, drawn into and copied either way: what a texture made by
  /// `createTexture` has always been.
  static const TextureUsage standard = TextureUsage._(1 | 2 | 8 | 16);

  /// Returns the union of this set and [other].
  TextureUsage operator |(TextureUsage other) =>
      TextureUsage._(bits | other.bits);

  /// Whether every usage in [other] is in this one.
  bool contains(TextureUsage other) => bits & other.bits == other.bits;

  @override
  bool operator ==(Object other) => other is TextureUsage && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;

  @override
  String toString() =>
      'TextureUsage(${<String>[if (contains(sampled)) 'sampled', if (contains(renderTarget)) 'renderTarget', if (contains(storage)) 'storage', if (contains(copySource)) 'copySource', if (contains(copyDestination)) 'copyDestination'].join(' | ')})';
}

/// Everything a texture is made from — `TextureAllocator.createTexture`.
///
/// The general form of the four creators the contract had before 0.9, which
/// each made one shape: a 2D target, a 2D upload, a cube upload and a cube
/// target. [dimension] picks the shape; [depthOrArrayLayers] is the layer
/// count of an array (six per cube of a cube array, and six for a cube) or
/// the depth of a 3D texture.
///
/// **Extended by `RenderTargetDescriptor`**, the 2D target the render target
/// pool keys on, which is why this is a `base` class: `createTexture` takes
/// either, and a pool's target is one shape of this.
@immutable
base class TextureDescriptor {
  /// Creates a description of a [width] by [height] texture of [format].
  ///
  /// Asserts that [width], [height], [depthOrArrayLayers], [mipLevelCount] and
  /// [sampleCount] are each at least one.
  const TextureDescriptor({
    required this.width,
    required this.height,
    required this.format,
    this.dimension = TextureDimension.d2,
    this.depthOrArrayLayers = 1,
    this.mipLevelCount = 1,
    this.sampleCount = 1,
    this.usage = TextureUsage.standard,
    this.storageMode = StorageMode.devicePrivate,
    this.label,
  }) : assert(width > 0 && height > 0, 'a texture has at least one texel'),
       assert(depthOrArrayLayers > 0, 'a texture has at least one layer'),
       assert(mipLevelCount > 0, 'a texture has at least its base level'),
       assert(sampleCount > 0, 'a texture has at least one sample');

  /// Width of the base level in texels, at least one.
  final int width;

  /// Height of the base level in texels, at least one; one for a 1D texture.
  final int height;

  /// The layout of each texel.
  final TextureFormat format;

  /// The texture's shape; 2D by default. Any other needs its feature; see
  /// [checkFeatures].
  final TextureDimension dimension;

  /// Layers of an array or cube (a multiple of six for cubes), or depth of a
  /// 3D texture. One otherwise.
  final int depthOrArrayLayers;

  /// Levels counting the base.
  final int mipLevelCount;

  /// Above one makes a multisampled texture, which is 2D with one level.
  final int sampleCount;

  /// What the texture may be used for; [TextureUsage.standard] by default.
  final TextureUsage usage;

  /// Where the allocation lives; device-private by default.
  /// [StorageMode.deviceTransient] makes a texture no later pass or readback
  /// can read.
  final StorageMode storageMode;

  /// What a GPU debugger calls it.
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is TextureDescriptor &&
      other.runtimeType == runtimeType &&
      other.width == width &&
      other.height == height &&
      other.format == format &&
      other.dimension == dimension &&
      other.depthOrArrayLayers == depthOrArrayLayers &&
      other.mipLevelCount == mipLevelCount &&
      other.sampleCount == sampleCount &&
      other.usage == usage &&
      other.storageMode == storageMode &&
      other.label == label;

  @override
  int get hashCode => Object.hash(
    width,
    height,
    format,
    dimension,
    depthOrArrayLayers,
    mipLevelCount,
    sampleCount,
    usage,
    storageMode,
    label,
  );

  /// Throws [UnsupportedCapabilityException] when this texture needs a
  /// feature [features] lacks: a shape other than 2D (`texture1D`,
  /// `textureArrays`, `texture3D`, `cubeTextures`, `cubeArrayTextures`), a
  /// storage usage
  /// (`storageTextures`) or more than one sample (`offscreenMultisample`).
  ///
  /// What the descriptor's own fields need, and only that: whether the
  /// device creates general textures at all (`textureWrites`) and which
  /// formats it takes are the device's to answer. **For a backend's
  /// `createTexture`**, so that a field a minor adds with its feature is
  /// refused by a backend written before it rather than ignored. [backend]
  /// names the backend as a person would.
  void checkFeatures(DeviceFeatures features, {required String backend}) {
    final shape = switch (dimension) {
      TextureDimension.d1 => DeviceFeature.texture1D,
      TextureDimension.d2Array => DeviceFeature.textureArrays,
      TextureDimension.d3 => DeviceFeature.texture3D,
      TextureDimension.cube => DeviceFeature.cubeTextures,
      TextureDimension.cubeArray => DeviceFeature.cubeArrayTextures,
      _ => null,
    };
    if (shape != null) {
      features.require(
        shape,
        backend: backend,
        reason: 'the texture is a ${dimension.name} texture',
      );
    }
    if (usage.contains(TextureUsage.storage)) {
      features.require(
        DeviceFeature.storageTextures,
        backend: backend,
        reason: 'the texture is made for storage',
      );
    }
    if (sampleCount > 1) {
      features.require(
        DeviceFeature.offscreenMultisample,
        backend: backend,
        reason: 'the texture has $sampleCount samples',
      );
    }
  }

  @override
  String toString() =>
      'TextureDescriptor(${width}x${height}x$depthOrArrayLayers '
      '${dimension.name}, ${format.name}, $mipLevelCount levels, '
      'x$sampleCount, $usage)';
}

/// A box of texels in one mip level: a rectangle of [width] by [height] from
/// ([x], [y]) at the top left, across [depthOrArrayLayers] layers (or 3D
/// slices) from [z].
@immutable
final class TextureRegion {
  /// Creates a region of [width] by [height] texels from ([x], [y]), across
  /// [depthOrArrayLayers] layers from [z].
  const TextureRegion({
    this.x = 0,
    this.y = 0,
    this.z = 0,
    required this.width,
    required this.height,
    this.depthOrArrayLayers = 1,
  });

  /// Left edge in texels from the level's left.
  final int x;

  /// Top edge in texels from the level's top row.
  final int y;

  /// The first layer, cube face (layer index × 6 + face in a cube array) or
  /// 3D slice.
  final int z;

  /// Width in texels.
  final int width;

  /// Height in texels.
  final int height;

  /// How many layers, cube faces or 3D slices from [z], a count; one by
  /// default.
  final int depthOrArrayLayers;

  @override
  bool operator ==(Object other) =>
      other is TextureRegion &&
      other.x == x &&
      other.y == y &&
      other.z == z &&
      other.width == width &&
      other.height == height &&
      other.depthOrArrayLayers == depthOrArrayLayers;

  @override
  int get hashCode => Object.hash(x, y, z, width, height, depthOrArrayLayers);

  @override
  String toString() =>
      'TextureRegion($x, $y, $z, ${width}x${height}x$depthOrArrayLayers)';
}

/// How texel rows sit in a buffer on either side of a buffer–texture copy.
@immutable
final class BufferTextureLayout {
  /// Creates a layout of rows [bytesPerRow] bytes apart from [offsetInBytes].
  const BufferTextureLayout({
    this.offsetInBytes = 0,
    required this.bytesPerRow,
    this.rowsPerImage,
  });

  /// Where the first texel row starts in the buffer, in bytes; zero by default.
  final int offsetInBytes;

  /// Bytes from one row to the next. WebGPU requires a multiple of 256 for a
  /// copy encoded on the GPU; a backend that needs that says so by refusing.
  final int bytesPerRow;

  /// Rows from one layer to the next; null means the copy's height.
  final int? rowsPerImage;
}

/// What a general buffer may be used for, fixed when it is made.
///
/// **A promise the caller makes, which a backend may hold it to.** Every
/// backend checks the usages a call needs where its API would otherwise fail
/// late — mapping needs [hostReadable] or [hostWritable], an indirect draw
/// [indirect] — and refuses with an [ArgumentError]. A backend whose API does
/// not care (WebGL2 copies any buffer) need not check the copy usages; a
/// caller that relies on that is relying on one backend.
@immutable
final class BufferUsage {
  const BufferUsage._(this.bits);

  /// The usages as a bit set, from [vertex] at 1 to [hostWritable] at 256.
  final int bits;

  /// Holds vertices, bound by `PassEncoder.bindVertexBuffer`.
  static const BufferUsage vertex = BufferUsage._(1);

  /// Holds indices. A backend may refuse [index] combined with [vertex] or
  /// [uniform] with a `DeviceResourceException` from `createBuffer`: WebGL2
  /// binds a buffer to the element array target for its life and cannot
  /// bind it anywhere else (nor copy pixels into or out of it). A caller
  /// that catches it makes two buffers; the conformance check "an index
  /// buffer that is also other data is made or refused" holds every backend
  /// to one answer or the other.
  static const BufferUsage index = BufferUsage._(2);

  /// Bound as a stage's uniform block by `PassEncoder.bindUniformBuffer` —
  /// `DeviceFeature.uniformBuffers`, since 1.0.0-rc.1.
  static const BufferUsage uniform = BufferUsage._(4);

  /// Needs `DeviceFeature.compute` or `DeviceFeature.renderStageStorage`.
  static const BufferUsage storage = BufferUsage._(8);

  /// Holds the arguments of an indirect draw or dispatch.
  static const BufferUsage indirect = BufferUsage._(16);

  /// The source of a buffer-to-buffer or buffer-to-texture copy.
  static const BufferUsage copySource = BufferUsage._(32);

  /// The destination of a copy or of `GraphicsDevice.writeBuffer`.
  static const BufferUsage copyDestination = BufferUsage._(64);

  /// `GraphicsDevice.readBuffer` may read it back — what
  /// `StorageBuffer.hostReadable` records.
  ///
  /// WebGPU's `MAP_READ`: also what lets `GraphicsDevice.mapBuffer` map it
  /// with [MapMode.read], and `readBufferSync` read it where the device can.
  static const BufferUsage hostReadable = BufferUsage._(128);

  /// `GraphicsDevice.mapBuffer` may map it with [MapMode.write] — a staging
  /// buffer the host fills and a transfer pass copies onward. WebGPU's
  /// `MAP_WRITE`.
  static const BufferUsage hostWritable = BufferUsage._(256);

  /// Storage, copied either way: what a compute pass reads and writes, and
  /// what `createStorageBuffer` made before 1.0 folded it into
  /// `GraphicsDevice.createBuffer`.
  static const BufferUsage standardStorage = BufferUsage._(8 | 32 | 64);

  /// Returns the union of this set and [other].
  BufferUsage operator |(BufferUsage other) => BufferUsage._(bits | other.bits);

  /// Whether every usage in [other] is in this one.
  bool contains(BufferUsage other) => bits & other.bits == other.bits;

  @override
  bool operator ==(Object other) => other is BufferUsage && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;

  @override
  String toString() =>
      'BufferUsage(${<String>[if (contains(vertex)) 'vertex', if (contains(index)) 'index', if (contains(uniform)) 'uniform', if (contains(storage)) 'storage', if (contains(indirect)) 'indirect', if (contains(copySource)) 'copySource', if (contains(copyDestination)) 'copyDestination', if (contains(hostReadable)) 'hostReadable', if (contains(hostWritable)) 'hostWritable'].join(' | ')})';
}

/// A general buffer — `GraphicsDevice.createBuffer`.
@immutable
final class BufferDescriptor {
  /// Creates a description of a buffer [lengthInBytes] long for [usage].
  ///
  /// Asserts that [lengthInBytes] is not negative.
  const BufferDescriptor({
    required this.lengthInBytes,
    required this.usage,
    this.label,
  }) : assert(lengthInBytes >= 0, 'a buffer is not negatively long');

  /// The buffer's size in bytes, nought or more.
  final int lengthInBytes;

  /// What the buffer may be used for. A backend refuses a call the usage does
  /// not cover; see [BufferUsage].
  final BufferUsage usage;

  /// What a GPU debugger calls the buffer; null for none.
  final String? label;

  /// Throws [UnsupportedCapabilityException] when this buffer needs a
  /// feature [features] lacks: a storage usage (`compute` or
  /// `renderStageStorage`, either one), an indirect usage (`indirectDraw` or
  /// `indirectDispatch`, either one) or general buffers at all (`buffers`),
  /// in that order.
  ///
  /// Where either of two features takes a usage, the refusal names the one
  /// the buffer was shaped for: the copy usages of
  /// [BufferUsage.standardStorage] are a compute pass's buffer, a bare
  /// storage usage a render stage's. **For a backend's `createBuffer`**, so
  /// that a usage a minor adds with its feature is refused by a backend
  /// written before it rather than ignored. [backend] names the backend as
  /// a person would.
  void checkFeatures(DeviceFeatures features, {required String backend}) {
    // The usages first: a storage or indirect buffer is refused by what it
    // was made for, which says more than `buffers` would.
    if (usage.contains(BufferUsage.storage) &&
        !features.has(DeviceFeature.compute) &&
        !features.has(DeviceFeature.renderStageStorage)) {
      features.require(
        usage.contains(BufferUsage.standardStorage)
            ? DeviceFeature.compute
            : DeviceFeature.renderStageStorage,
        backend: backend,
        reason: 'a storage buffer needs compute or render-stage storage',
      );
    }
    if (usage.contains(BufferUsage.indirect) &&
        !features.has(DeviceFeature.indirectDraw) &&
        !features.has(DeviceFeature.indirectDispatch)) {
      features.require(
        DeviceFeature.indirectDraw,
        backend: backend,
        reason: 'an indirect buffer needs indirect draws or dispatches',
      );
    }
    features.require(DeviceFeature.buffers, backend: backend);
  }
}

/// What a query set counts.
final class QueryType {
  const QueryType._(this.index, this.name, this.feature);

  /// The capability a set of these queries needs.
  final DeviceFeature feature;

  /// Samples that passed the depth and stencil tests between
  /// `PassEncoder.beginOcclusionQuery` and `endOcclusionQuery`. Zero means
  /// nothing was visible; any other number is only "something was".
  static const QueryType occlusion = QueryType._(
    0,
    'occlusion',
    DeviceFeature.occlusionQuery,
  );

  /// GPU time in nanoseconds, written at the start and end of a pass.
  static const QueryType timestamp = QueryType._(
    1,
    'timestamp',
    DeviceFeature.timestampQuery,
  );

  /// The five counters [PipelineStatistic] names, between
  /// `beginPipelineStatisticsQuery` and its end. A query occupies five
  /// consecutive results. `DeviceFeature.pipelineStatisticsQuery`.
  static const QueryType pipelineStatistics = QueryType._(
    2,
    'pipelineStatistics',
    DeviceFeature.pipelineStatisticsQuery,
  );

  /// Every value this version names, in the order of [index].
  static const List<QueryType> values = <QueryType>[
    occlusion,
    timestamp,
    pipelineStatistics,
  ];

  /// The value whose [name] is [wireName], or null when this version names
  /// none (absent) — how a file that names a value is read.
  static QueryType? byName(String wireName) {
    for (final value in values) {
      if (value.name == wireName) return value;
    }
    return null;
  }

  /// The position in [values]: stable within a major, appended only.
  final int index;

  /// The stable name, and the wire name: what a file, a report or a
  /// snapshot writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'QueryType.$name';
}

/// The counters a [QueryType.pipelineStatistics] query reports, in the
/// order its five results come back.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class PipelineStatistic {
  const PipelineStatistic._(this.name);

  /// How many times the vertex stage ran, a count.
  static const PipelineStatistic vertexShaderInvocations = PipelineStatistic._(
    'vertexShaderInvocations',
  );

  /// How many primitives reached clipping, a count.
  static const PipelineStatistic clipperInvocations = PipelineStatistic._(
    'clipperInvocations',
  );

  /// How many primitives clipping passed on to rasterisation, a count.
  static const PipelineStatistic clipperPrimitivesOut = PipelineStatistic._(
    'clipperPrimitivesOut',
  );

  /// How many times the fragment stage ran, a count.
  static const PipelineStatistic fragmentShaderInvocations =
      PipelineStatistic._('fragmentShaderInvocations');

  /// How many compute invocations ran, a count.
  static const PipelineStatistic computeShaderInvocations = PipelineStatistic._(
    'computeShaderInvocations',
  );

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<PipelineStatistic> values = <PipelineStatistic>[
    vertexShaderInvocations,
    clipperInvocations,
    clipperPrimitivesOut,
    fragmentShaderInvocations,
    computeShaderInvocations,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static PipelineStatistic? byName(String name) {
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
  String toString() => 'PipelineStatistic.$name';
}

/// How a buffer is mapped into host memory — `GraphicsDevice.mapBuffer`.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class MapMode {
  const MapMode._(this.name);

  /// The host reads what the GPU wrote. Needs [BufferUsage.hostReadable].
  static const MapMode read = MapMode._('read');

  /// The host writes what the GPU will read. Needs
  /// [BufferUsage.hostWritable].
  ///
  /// **The mapped bytes start undefined.** A backend that maps the buffer
  /// itself hands back what it holds; one that stages the write (WebGPU,
  /// whose map-write buffers can only be copy sources) hands back zeros and
  /// writes the range on unmap. A caller writes every byte of the range it
  /// means, and reads nothing it did not write.
  static const MapMode write = MapMode._('write');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<MapMode> values = <MapMode>[read, write];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static MapMode? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'MapMode.$name';
}

/// A range of a buffer mapped into host memory.
///
/// **Valid until [unmap], and only until then.** [bytes] is the mapping
/// itself where the backend can hand one out (WebGPU's mapped range) and a
/// copy where it cannot; either way, reading or writing it after [unmap] is
/// undefined, and a write is only seen by the GPU after [unmap]. A buffer
/// stays unusable by any pass while mapped, on every backend, so a caller
/// that forgets to unmap finds out at the next submit rather than never.
///
/// **Implementable outside this package, and stays so through 1.x.** It does
/// not grow within a major: a capability added later arrives beside it — a
/// second interface an implementation opts into, or a member with a default
/// on a base class — so an implementation written against 1.0 keeps
/// compiling.
abstract base class MappedBuffer {
  /// The mapped range.
  ByteData get bytes;

  /// Hands the range back. For [MapMode.write], this is when the bytes
  /// reach the buffer.
  void unmap();
}

/// One indexed draw with every argument: a window of the bound indices,
/// a base vertex added to each, and an instance range.
///
/// What `PassEncoder.drawIndexed` and `PassEncoder.multiDraw` take, and the
/// shape `drawIndexedIndirectArguments` encodes. A value with optional fields
/// so a later field is not a breaking change.
@immutable
final class IndexedDraw {
  /// Creates a draw of [indexCount] indices from [firstIndex], each offset by
  /// [baseVertex], for [instanceCount] instances from [firstInstance].
  const IndexedDraw({
    this.indexCount,
    this.firstIndex = 0,
    this.baseVertex = 0,
    this.instanceCount = 1,
    this.firstInstance = 0,
  });

  /// Null reads to the end of the binding.
  final int? indexCount;

  /// The first index read, counted in indices from the start of the binding;
  /// zero by default.
  final int firstIndex;

  /// Added to every index before the vertex is fetched; may be negative. A
  /// non-zero value needs `DeviceFeature.baseVertexBaseInstance`.
  final int baseVertex;

  /// How many instances the draw makes, a count; one by default.
  final int instanceCount;

  /// The instance index of the first instance, which per-instance vertex data
  /// starts from. A non-zero value needs
  /// `DeviceFeature.baseVertexBaseInstance`.
  final int firstInstance;

  /// Whether this needs `DeviceFeature.baseVertexBaseInstance`.
  bool get usesBaseVertexOrInstance => baseVertex != 0 || firstInstance != 0;

  /// Throws `UnsupportedCapabilityException` when a field needs a feature
  /// [features] lacks. Nothing does at 1.0.0, so it throws nothing yet.
  ///
  /// **The hook a later field's feature is asked through** (since
  /// 1.0.0-rc.2), as `PipelineDescriptor.checkFeatures` is: every backend in
  /// the repository calls it in `drawIndexed` and `multiDraw`, for each
  /// draw, a structure rule holds them to it, and an outside backend owes
  /// the same call, so a field a minor adds with its feature is refused by a
  /// backend written before it rather than ignored. [backend] names the
  /// backend as a person would.
  ///
  /// The base vertex and first instance stay asked by the encoder, as they
  /// were before this hook, in each backend's own words.
  void checkFeatures(DeviceFeatures features, {required String backend}) {}

  @override
  bool operator ==(Object other) =>
      other is IndexedDraw &&
      other.indexCount == indexCount &&
      other.firstIndex == firstIndex &&
      other.baseVertex == baseVertex &&
      other.instanceCount == instanceCount &&
      other.firstInstance == firstInstance;

  @override
  int get hashCode => Object.hash(
    indexCount,
    firstIndex,
    baseVertex,
    instanceCount,
    firstInstance,
  );

  @override
  String toString() =>
      'IndexedDraw(${indexCount ?? 'all'} from $firstIndex, base $baseVertex, '
      '$instanceCount from $firstInstance)';
}

/// The attachments a render bundle will be replayed against —
/// `GraphicsDevice.createRenderBundleEncoder`.
@immutable
final class RenderBundleDescriptor {
  /// Creates a description of the attachments a bundle replays against.
  const RenderBundleDescriptor({
    required this.colorFormats,
    this.depthStencilFormat,
    this.sampleCount = 1,
    this.label,
  });

  /// One per colour attachment, in order.
  final List<TextureFormat> colorFormats;

  /// Null for a pass with no depth attachment.
  final TextureFormat? depthStencilFormat;

  /// Samples per texel of the attachments, one for none multisampled.
  final int sampleCount;

  /// What a GPU debugger calls the bundle; null for none.
  final String? label;

  /// Throws [UnsupportedCapabilityException] when a field needs a feature
  /// [features] lacks. Nothing does at 1.0.0; a view mask, when it comes,
  /// will need `DeviceFeature.multiview`.
  ///
  /// **For a backend's `createRenderBundleEncoder`**, since 1.0.0-rc.2, for
  /// `PipelineDescriptor.checkFeatures`'s reason: a backend written before a
  /// field existed refuses a bundle it would record without it.
  void checkFeatures(DeviceFeatures features, {required String backend}) {}
}

/// Draws recorded once and replayed into passes — `PassEncoder.executeBundles`.
final class RenderBundle {
  RenderBundle._(
    this._release, {
    required this.backend,
    required this.descriptor,
    this.label,
  });

  final void Function(RenderBundle)? _release;

  /// Gives this back to the device that made it, once: what `dispose` means
  /// on every handle. **A second call is a mistake**: an assertion in a debug
  /// build, nothing in a release one. A handle a backend made without naming
  /// its device (a test's fake, a view) has nothing to give back, and is not
  /// checked.
  void dispose() {
    assert(
      !_disposed || _release == null,
      '$this was disposed twice. A handle has one owner, and only the owner '
      'disposes it.',
    );
    if (_disposed) return;
    _disposed = true;
    _release?.call(this);
  }

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;
  bool _disposed = false;

  /// The backend's own object, as `TextureHandle.backend`.
  final Object backend;

  /// What it was recorded against; a pass replaying it must match.
  final RenderBundleDescriptor descriptor;

  /// What a GPU debugger calls the bundle; null for none.
  final String? label;

  @override
  String toString() => 'RenderBundle(${label ?? 'unnamed'})';
}

/// A set of queries a backend owns — `GraphicsDevice.createQuerySet`.
final class QuerySet {
  QuerySet._(
    this._release, {
    required this.backend,
    required this.type,
    required this.count,
  });

  final void Function(QuerySet)? _release;

  /// Gives this back to the device that made it, once: what `dispose` means
  /// on every handle. **A second call is a mistake**: an assertion in a debug
  /// build, nothing in a release one. A handle a backend made without naming
  /// its device (a test's fake, a view) has nothing to give back, and is not
  /// checked.
  void dispose() {
    assert(
      !_disposed || _release == null,
      '$this was disposed twice. A handle has one owner, and only the owner '
      'disposes it.',
    );
    if (_disposed) return;
    _disposed = true;
    _release?.call(this);
  }

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;
  bool _disposed = false;

  /// The backend's own object, as `TextureHandle.backend`.
  final Object backend;

  /// What every query in the set counts.
  final QueryType type;

  /// How many queries the set holds, a count; results are indexed from zero. A
  /// [QueryType.pipelineStatistics] query fills five consecutive results.
  final int count;

  @override
  String toString() => 'QuerySet(${type.name} x$count)';
}

/// Where a pass writes its start and end timestamps.
@immutable
final class PassTimestampWrites {
  /// Creates the writes of a pass into [querySet] at the two indices.
  const PassTimestampWrites({
    required this.querySet,
    this.beginningOfPassIndex,
    this.endOfPassIndex,
  });

  /// A [QueryType.timestamp] set.
  final QuerySet querySet;

  /// Index in [querySet] the start time is written to; null writes none.
  final int? beginningOfPassIndex;

  /// Index in [querySet] the end time is written to; null writes none.
  final int? endOfPassIndex;
}

/// How a compute or render stage may touch a storage texture.
///
/// **Closed for good**: read, write, or both: every non-empty set of the two
/// ways to touch a texel. No member can be added without changing what the type
/// means, so it stays an enum and a `switch` over it may name every case.
enum StorageTextureAccess {
  /// The stage stores texels and cannot load them.
  writeOnly,

  /// The stage loads texels and cannot store them.
  readOnly,

  /// Needs `DeviceFeature.readWriteStorageTextures`.
  readWrite,
}

/// Which channels of a colour attachment a draw may change.
@immutable
final class ColorWriteMask {
  const ColorWriteMask._(this.bits);

  /// The channels as a bit set: red 1, green 2, blue 4, alpha 8.
  final int bits;

  /// No channel: the draw changes nothing in the attachment, though depth and
  /// stencil still update.
  static const ColorWriteMask none = ColorWriteMask._(0);

  /// The red channel only.
  static const ColorWriteMask red = ColorWriteMask._(1);

  /// The green channel only.
  static const ColorWriteMask green = ColorWriteMask._(2);

  /// The blue channel only.
  static const ColorWriteMask blue = ColorWriteMask._(4);

  /// The alpha channel only.
  static const ColorWriteMask alpha = ColorWriteMask._(8);

  /// Every channel: what every pass starts with.
  static const ColorWriteMask all = ColorWriteMask._(15);

  /// Returns the union of this mask and [other].
  ColorWriteMask operator |(ColorWriteMask other) =>
      ColorWriteMask._(bits | other.bits);

  /// Whether the red channel may change.
  bool get writesRed => bits & 1 != 0;

  /// Whether the green channel may change.
  bool get writesGreen => bits & 2 != 0;

  /// Whether the blue channel may change.
  bool get writesBlue => bits & 4 != 0;

  /// Whether the alpha channel may change.
  bool get writesAlpha => bits & 8 != 0;

  @override
  bool operator ==(Object other) =>
      other is ColorWriteMask && other.bits == bits;

  @override
  int get hashCode => bits.hashCode;

  @override
  String toString() =>
      'ColorWriteMask(${writesRed ? 'r' : ''}'
      '${writesGreen ? 'g' : ''}${writesBlue ? 'b' : ''}'
      '${writesAlpha ? 'a' : ''})';
}

/// A depth offset applied to the draws that follow — what keeps a shadow
/// caster from shadowing itself.
///
/// Depth written is `depth + constant·r + slopeScale·maxSlope`, clamped to
/// [clamp] when it is not zero; `r` is the smallest step the depth format
/// resolves. WebGPU's `depthBias`, `depthBiasSlopeScale`, `depthBiasClamp`.
@immutable
final class DepthBias {
  /// Creates a bias of [constant] steps plus [slopeScale] times the slope,
  /// clamped at [clamp]; all zero by default.
  const DepthBias({this.constant = 0, this.slopeScale = 0, this.clamp = 0});

  /// None: what every pass starts with.
  static const DepthBias none = DepthBias();

  /// A constant offset counted in the smallest depth step the format resolves,
  /// a count; may be negative.
  final int constant;

  /// A unitless multiplier on the depth's largest slope across the
  /// primitive.
  final double slopeScale;

  /// The largest offset, in depth from 0 to 1 (unitless), or zero for none.
  /// A non-zero clamp needs `DeviceFeature.depthBiasClamp`: WebGL2's
  /// `polygonOffset` has no clamp, and a backend that cannot honour one
  /// refuses it by that feature rather than drawing unclamped.
  final double clamp;

  /// Throws [UnsupportedCapabilityException] when this bias needs a feature
  /// [features] lacks: `depthBias` for any bias, and `depthBiasClamp` for a
  /// non-zero [clamp].
  ///
  /// **For a backend's `PassEncoder.setDepthBias`**, so that a field a minor
  /// adds with its feature is refused by a backend written before it rather
  /// than ignored. [backend] names the backend as a person would.
  void checkFeatures(DeviceFeatures features, {required String backend}) {
    features.require(DeviceFeature.depthBias, backend: backend);
    if (clamp != 0) {
      features.require(
        DeviceFeature.depthBiasClamp,
        backend: backend,
        reason: 'the bias is clamped at $clamp',
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is DepthBias &&
      other.constant == constant &&
      other.slopeScale == slopeScale &&
      other.clamp == clamp;

  @override
  int get hashCode => Object.hash(constant, slopeScale, clamp);

  @override
  String toString() => 'DepthBias($constant, slope $slopeScale, clamp $clamp)';
}

/// The bytes an indexed indirect draw reads: five little-endian 32-bit
/// words — index count, instance count, first index, base vertex, first
/// instance. Twenty bytes; WebGPU's and every native API's layout.
ByteData drawIndexedIndirectArguments({
  required int indexCount,
  int instanceCount = 1,
  int firstIndex = 0,
  int baseVertex = 0,
  int firstInstance = 0,
}) => ByteData(20)
  ..setUint32(0, indexCount, Endian.little)
  ..setUint32(4, instanceCount, Endian.little)
  ..setUint32(8, firstIndex, Endian.little)
  ..setInt32(12, baseVertex, Endian.little)
  ..setUint32(16, firstInstance, Endian.little);

/// The bytes an indirect dispatch reads: three little-endian 32-bit words,
/// the workgroup grid. Twelve bytes.
ByteData dispatchIndirectArguments(int x, [int y = 1, int z = 1]) =>
    ByteData(12)
      ..setUint32(0, x, Endian.little)
      ..setUint32(4, y, Endian.little)
      ..setUint32(8, z, Endian.little);

/// A [RenderBundle] over a backend's own recorded [backend] bundle, for a
/// backend's `RenderBundleEncoder.finish`, from
/// `package:flutter3d_hardware/backend.dart`. [owner]'s `releaseRenderBundle`
/// is what the handle's `dispose` calls.
RenderBundle wrapRenderBundle({
  required Object backend,
  required RenderBundleDescriptor descriptor,
  String? label,
  GraphicsDevice? owner,
}) => RenderBundle._(
  owner?.releaseRenderBundle,
  backend: backend,
  descriptor: descriptor,
  label: label,
);

/// A [QuerySet] over a backend's own [backend] query set, for a backend.
/// [owner]'s `releaseQuerySet` is what the handle's `dispose` calls.
QuerySet wrapQuerySet({
  required Object backend,
  required QueryType type,
  required int count,
  GraphicsDevice? owner,
}) => QuerySet._(
  owner?.releaseQuerySet,
  backend: backend,
  type: type,
  count: count,
);
