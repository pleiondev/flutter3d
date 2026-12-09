/// The WebGPU section of a `ShaderBundle`, read: WGSL sources and their
/// reflection, as the browser's WebGPU device and the native wgpu device
/// both take them — one model and one decoder, since 1.0.0-rc.3.
///
/// A JSON document, as UTF-8, shaped
/// `{"version"?: 1, "vertex": {name: stage}, "fragment": {name: stage}}` —
/// where a stage is the WGSL text beside the three things a shader module
/// cannot be asked about it.
///
/// **The reflection is here because WGSL has no equivalent of it.** Impeller
/// reads its block, sampler and attribute names out of `impellerc`'s
/// flatbuffer, and the WebGL2 backend asks the context. `GPUShaderModule`
/// answers none of that, and cannot be interrogated for the bindings it
/// declares, which a pipeline layout has to state up front. The contract is
/// why this is names and not indices: `PassEncoder.bindUniformBlock` takes a
/// block name, `bindTexture` a sampler name, and `InputAttribute.name` says
/// a name is what the backends agree about.
///
/// **One model for two devices.** wgpu-native implements webgpu.h, the C
/// face of the API the browser's WebGPU is the JavaScript face of, so the
/// native device compiles the same WGSL with the same reflection. The model
/// lived twice before, once per backend, with a bridge copying one into the
/// other field by field; a field added to one and not the others would have
/// been lost on the way. It lives here, beside [wgslSectionDocument] that
/// writes it, so writer and reader are one package and a new field goes in
/// once.
///
/// **No `package:web`, no `dart:ffi`, no `dart:ui`**: the packer on the VM,
/// a build hook, the browser and the native device all import it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import 'bundle_section_exception.dart';
import 'wgsl_section.dart' show sectionVersion, wgslSectionDocument;

/// The entry point every stage's WGSL is translated to.
const String webGpuEntryPoint = 'main';

/// One vertex input, by the name the engine binds it under.
///
/// [location] because that is all WGSL kept, and [format] because a WebGPU
/// vertex layout must state one per attribute.
final class WebGpuAttribute {
  /// An attribute the engine binds as [name], read at WGSL
  /// `@location(location)` in [format].
  const WebGpuAttribute({
    required this.name,
    required this.location,
    required this.format,
  });

  /// The input's name in the engine's GLSL, which `InputAttribute.name`
  /// matches.
  final String name;

  /// The WGSL `@location` the vertex stage reads the input at.
  final int location;

  /// The per-vertex format the WebGPU vertex layout declares for it.
  final VertexFormat format;
}

/// Where one member of a uniform block begins, and how many bytes it spans,
/// both std140 in the block's own bytes.
final class WebGpuBlockMember {
  /// A member [name] spanning [sizeInBytes] from [offsetInBytes].
  const WebGpuBlockMember({
    required this.name,
    required this.offsetInBytes,
    required this.sizeInBytes,
  });

  /// The member's name in the GLSL block, which a uniform write names.
  final String name;

  /// Bytes from the start of the block to the member, by std140.
  final int offsetInBytes;

  /// Bytes the member spans, by std140, padding of arrays included.
  final int sizeInBytes;
}

/// One uniform block, by the type name the engine binds it under.
///
/// The offsets are std140's, computed by the packer from the GLSL, which is
/// compiled with an explicit `std140` on every block; WGSL's uniform address
/// space lays a struct of vectors and matrices out the same way.
final class WebGpuBlock {
  /// A block [name] at `@group(group) @binding(binding)`; the whole binding
  /// unless [offsetInBinding] and [bindingSizeInBytes] place it in a pack
  /// of a material's own blocks.
  const WebGpuBlock({
    required this.name,
    required this.group,
    required this.binding,
    required this.sizeInBytes,
    required this.members,
    this.offsetInBinding = 0,
    int? bindingSizeInBytes,
  }) : bindingSizeInBytes = bindingSizeInBytes ?? sizeInBytes;

  /// The block's type name in the GLSL, which `bindUniformBlock` takes.
  final String name;

  /// The WGSL `@group` the block is declared in.
  final int group;

  /// The WGSL `@binding` within [group].
  final int binding;

  /// The whole block, rounded up the way std140 rounds a structure up.
  final int sizeInBytes;

  /// The block's members with their std140 offsets, in declaration order.
  final List<WebGpuBlockMember> members;

  /// Where the block starts in the buffer its [binding] reads: nought, but
  /// for a block of a material's own packed with the others beside it into
  /// one binding (`packMaterialBlocks`).
  final int offsetInBinding;

  /// The bytes its [binding] reads: [sizeInBytes], or the whole pack for a
  /// packed block.
  final int bindingSizeInBytes;

  /// Whether the block shares its binding with others of a material's own.
  bool get isPacked => bindingSizeInBytes != sizeInBytes;

  /// The member called [name], or null.
  WebGpuBlockMember? member(String name) {
    for (final m in members) {
      if (m.name == name) return m;
    }
    return null;
  }
}

/// Which shape of texture a sampler reads.
///
/// [gpuName] is WebGPU's own `GPUTextureViewDimension` spelling, which the
/// section carries and a bind group layout declares; [name] is the Dart
/// name a prepared sampler carries (`PreparedSampler.dimension`).
///
/// **An open set**: a later section version may name more (an external, a
/// storage or a multisampled binding), so a `switch` over it keeps a
/// default.
final class WebGpuTextureDimension {
  const WebGpuTextureDimension._(this.name, this.gpuName);

  /// A plain 2D texture, or one face or layer viewed alone.
  static const WebGpuTextureDimension twoDimensional = WebGpuTextureDimension._(
    'twoDimensional',
    '2d',
  );

  /// A whole cube map, sampled by direction.
  static const WebGpuTextureDimension cube = WebGpuTextureDimension._(
    'cube',
    'cube',
  );

  /// A 1D texture, sampled by one coordinate.
  static const WebGpuTextureDimension oneDimensional = WebGpuTextureDimension._(
    'oneDimensional',
    '1d',
  );

  /// A 2D array texture, sampled with a layer index.
  static const WebGpuTextureDimension twoDimensionalArray =
      WebGpuTextureDimension._('twoDimensionalArray', '2d-array');

  /// A volume texture, sampled by three coordinates.
  static const WebGpuTextureDimension threeDimensional =
      WebGpuTextureDimension._('threeDimensional', '3d');

  /// An array of cube maps, sampled by direction and layer index.
  static const WebGpuTextureDimension cubeArray = WebGpuTextureDimension._(
    'cubeArray',
    'cube-array',
  );

  /// Every dimension this version names, in the order they were added.
  static const List<WebGpuTextureDimension> values = <WebGpuTextureDimension>[
    twoDimensional,
    cube,
    oneDimensional,
    twoDimensionalArray,
    threeDimensional,
    cubeArray,
  ];

  /// The dimension whose Dart name is [name], or null.
  static WebGpuTextureDimension? byName(String name) {
    for (final dimension in values) {
      if (dimension.name == name) return dimension;
    }
    return null;
  }

  /// The dimension the section spells [gpuName], or null for one this
  /// version does not know.
  static WebGpuTextureDimension? byGpuName(String gpuName) {
    for (final dimension in values) {
      if (dimension.gpuName == gpuName) return dimension;
    }
    return null;
  }

  /// The stable Dart name, which a prepared sampler carries.
  final String name;

  /// The `GPUTextureViewDimension` string the section and the layout use.
  final String gpuName;

  @override
  String toString() => 'WebGpuTextureDimension.$name';
}

/// One texture-and-sampler pair, by the name the engine binds it under:
/// two WGSL bindings for one GLSL `sampler2D`.
final class WebGpuSampler {
  /// A pair bound as [name], a filtering one unless [comparison] is set.
  const WebGpuSampler({
    required this.name,
    required this.group,
    required this.textureBinding,
    required this.samplerBinding,
    required this.dimension,
    this.comparison = false,
  });

  /// The GLSL sampler's name, which `bindTexture` takes.
  final String name;

  /// The WGSL `@group` both halves are declared in.
  final int group;

  /// The `@binding` of the texture half within [group].
  final int textureBinding;

  /// The `@binding` of the sampler half within [group].
  final int samplerBinding;

  /// The texture view shape the layout declares for the texture half.
  final WebGpuTextureDimension dimension;

  /// A `texture_depth_*` and a `sampler_comparison` rather than a float
  /// texture and a filtering sampler — what `SamplerDescriptor.compare`
  /// binds to. Written into the section only when true, so a section with
  /// none reads and writes byte for byte as it did before the field existed.
  final bool comparison;
}

/// One storage binding of a render stage, by the name the engine binds it
/// under: a storage buffer, or a storage texture when [textureFormat] is
/// set — since 1.0.0-rc.4, what `PassEncoder.bindStorageBuffer` and
/// `PassEncoder.bindStorageTexture` reach on a device with
/// `DeviceFeature.renderStageStorage`.
///
/// **Written by hand, not by the packer.** The engine's GLSL stages declare
/// no storage, so a bundle the packer writes has none; a section written for
/// a device that reads storage in its render stages names each binding
/// here, as WGSL cannot be asked what it declares.
final class WebGpuStorage {
  /// A binding [name] at `@group(group) @binding(binding)`: a buffer the
  /// stage only reads unless [access] says otherwise, or a 2D storage
  /// texture of [textureFormat].
  const WebGpuStorage({
    required this.name,
    required this.group,
    required this.binding,
    this.access = StorageTextureAccess.readOnly,
    this.textureFormat,
  });

  /// The name `bindStorageBuffer` or `bindStorageTexture` takes.
  final String name;

  /// The WGSL `@group` it is declared in.
  final int group;

  /// The WGSL `@binding` within [group].
  final int binding;

  /// How the stage reaches it: `var<storage, read>` is
  /// [StorageTextureAccess.readOnly], `var<storage, read_write>`
  /// [StorageTextureAccess.readWrite]; a texture's own access. A buffer is
  /// never [StorageTextureAccess.writeOnly].
  final StorageTextureAccess access;

  /// The texel format of a `texture_storage_2d`; null for a buffer.
  final TextureFormat? textureFormat;

  /// Whether this is a storage texture rather than a buffer.
  bool get isTexture => textureFormat != null;
}

/// One shader stage: the WGSL, and what a pipeline needs to know about it.
final class WebGpuStage {
  /// A stage of [wgsl] with its reflection; [attributes] empty for a
  /// fragment stage.
  const WebGpuStage({
    required this.wgsl,
    this.attributes = const <WebGpuAttribute>[],
    this.blocks = const <WebGpuBlock>[],
    this.samplers = const <WebGpuSampler>[],
    this.storage = const <WebGpuStorage>[],
  });

  /// The stage's WGSL source, entry point [webGpuEntryPoint].
  final String wgsl;

  /// The vertex inputs in location order; empty for a fragment stage.
  final List<WebGpuAttribute> attributes;

  /// Every uniform block the WGSL declares, read or not.
  final List<WebGpuBlock> blocks;

  /// Every texture-and-sampler pair the WGSL declares, read or not.
  final List<WebGpuSampler> samplers;

  /// Every storage buffer and storage texture the WGSL declares — since
  /// 1.0.0-rc.4. Written into the section only when there is one, so a
  /// section without any reads and writes byte for byte as before.
  final List<WebGpuStorage> storage;

  /// What this stage declares, as the renderer asks a handle's `kept`: on
  /// these backends the pipeline's layout is built from these lists, so
  /// every block and sampler they name is bound at a draw whether or not
  /// the WGSL reads it.
  StageBindings get declared => StageBindings(
    blocks: <String>{for (final block in blocks) block.name},
    samplers: <String>{for (final sampler in samplers) sampler.name},
  );
}

/// What the section decodes to: the stages by name.
final class WebGpuSectionStages {
  /// The [vertex] and [fragment] stages, by stage name.
  const WebGpuSectionStages({
    this.vertex = const <String, WebGpuStage>{},
    this.fragment = const <String, WebGpuStage>{},
  });

  /// Each vertex stage, by stage name.
  final Map<String, WebGpuStage> vertex;

  /// Each fragment stage, by stage name.
  final Map<String, WebGpuStage> fragment;

  /// The names of both kinds.
  Iterable<String> get names => <String>[...vertex.keys, ...fragment.keys];

  /// The same maps, not equal ones: a stage table is decoded once per bundle
  /// and handed on by reference, and a map's `==` was identity all along.
  @override
  bool operator ==(Object other) =>
      other is WebGpuSectionStages &&
      identical(other.vertex, vertex) &&
      identical(other.fragment, fragment);

  @override
  int get hashCode => Object.hash(vertex, fragment);

  @override
  String toString() =>
      'WebGpuSectionStages(vertex: $vertex, fragment: $fragment)';
}

/// The section bytes for [vertex] and [fragment] stages, without a version:
/// the engine's own table, generated beside the reader it feeds. A bundle's
/// section is written by [wgslSectionDocument], which says its version.
ByteData encodeWebGpuSection({
  required Map<String, WebGpuStage> vertex,
  required Map<String, WebGpuStage> fragment,
}) {
  final text = jsonEncode(<String, Object>{
    'vertex': <String, Object>{
      for (final entry in vertex.entries) entry.key: _stageToJson(entry.value),
    },
    'fragment': <String, Object>{
      for (final entry in fragment.entries)
        entry.key: _stageToJson(entry.value),
    },
  });
  return Uint8List.fromList(utf8.encode(text)).buffer.asByteData();
}

/// The stages in [bytes].
///
/// Throws [BundleSectionFormatException] when the bytes are not the document
/// above, or name a version newer than [sectionVersion] (one with no
/// `"version"` is read as 1: the engine's own table is encoded without it,
/// and every bundle packed before the field existed says what 1 would have) — a device
/// turns that into a refusal naming the bundle, rather than a pipeline built
/// from half a reflection.
WebGpuSectionStages decodeWebGpuSection(ByteData bytes) {
  final document = decodeSectionJson(bytes);
  if (document is! Map<String, dynamic>) {
    throw const BundleSectionFormatException(
      'the section is not a JSON object',
    );
  }
  final version = document['version'] ?? 1;
  if (version is! int || version < 1 || version > sectionVersion) {
    throw BundleSectionFormatException(
      'the section says version $version and this reader reads up to '
      '$sectionVersion',
    );
  }

  Map<String, WebGpuStage> stages(String kind) {
    final entries = document[kind];
    if (entries is! Map<String, dynamic>) {
      throw BundleSectionFormatException('the section has no "$kind" object');
    }
    return <String, WebGpuStage>{
      for (final entry in entries.entries)
        entry.key: _stageFromJson('"${entry.key}" under "$kind"', entry.value),
    };
  }

  return WebGpuSectionStages(
    vertex: stages('vertex'),
    fragment: stages('fragment'),
  );
}

/// The stages of [bundle]'s `webgpu` section, or a [ShaderBundleException]
/// naming the bundle: no section, a version this reader does not know, or
/// a document it cannot read.
WebGpuSectionStages webGpuStagesOf(ShaderBundle bundle) {
  final section = bundle.section(ShaderBundle.webgpuSection);
  if (section == null) {
    throw ShaderBundleException(
      name: bundle.name,
      reason:
          'it has no "${ShaderBundle.webgpuSection}" section, so there is no '
          'WGSL to compile. Pack the bundle for the web backends too',
    );
  }
  try {
    return decodeWebGpuSection(section);
  } on BundleSectionFormatException catch (refused, stack) {
    Error.throwWithStackTrace(
      ShaderBundleException(
        name: bundle.name,
        reason:
            'its "${ShaderBundle.webgpuSection}" section could not be read: '
            '${refused.message}',
      ),
      stack,
    );
  }
}

Map<String, Object> _stageToJson(WebGpuStage stage) => <String, Object>{
  'wgsl': stage.wgsl,
  'attributes': <Object>[
    for (final attribute in stage.attributes)
      <String, Object>{
        'name': attribute.name,
        'location': attribute.location,
        'format': attribute.format.name,
      },
  ],
  'blocks': <Object>[
    for (final block in stage.blocks)
      <String, Object>{
        'name': block.name,
        'group': block.group,
        'binding': block.binding,
        'size': block.sizeInBytes,
        'members': <Object>[
          for (final member in block.members)
            <String, Object>{
              'name': member.name,
              'offset': member.offsetInBytes,
              'size': member.sizeInBytes,
            },
        ],
      },
  ],
  'samplers': <Object>[
    for (final sampler in stage.samplers)
      <String, Object>{
        'name': sampler.name,
        'group': sampler.group,
        'texture': sampler.textureBinding,
        'sampler': sampler.samplerBinding,
        'dimension': sampler.dimension.gpuName,
        if (sampler.comparison) 'comparison': true,
      },
  ],
  if (stage.storage.isNotEmpty)
    'storage': <Object>[
      for (final entry in stage.storage)
        <String, Object>{
          'name': entry.name,
          'group': entry.group,
          'binding': entry.binding,
          'access': entry.access.name,
          if (entry.textureFormat case final TextureFormat format)
            'format': format.name,
        },
    ],
};

WebGpuStage _stageFromJson(String where, Object? value) {
  final stage = _object('$where is not an object', value);
  return WebGpuStage(
    wgsl: _string('$where has no "wgsl"', stage['wgsl']),
    attributes: <WebGpuAttribute>[
      for (final entry in _list(
        '$where has no "attributes"',
        stage['attributes'],
      ))
        _attributeFromJson(where, entry),
    ],
    blocks: <WebGpuBlock>[
      for (final entry in _list('$where has no "blocks"', stage['blocks']))
        _blockFromJson(where, entry),
    ],
    samplers: <WebGpuSampler>[
      for (final entry in _list('$where has no "samplers"', stage['samplers']))
        _samplerFromJson(where, entry),
    ],
    storage: <WebGpuStorage>[
      if (stage['storage'] != null)
        for (final entry in _list(
          '$where has a malformed "storage"',
          stage['storage'],
        ))
          _storageFromJson(where, entry),
    ],
  );
}

WebGpuStorage _storageFromJson(String where, Object? value) {
  final json = _object('$where has a malformed storage binding', value);
  final access = _string(
    '$where has a storage binding with no access',
    json['access'],
  );
  final format = json['format'];
  return WebGpuStorage(
    name: _string('$where has a storage binding with no name', json['name']),
    group: _integer(
      '$where has a storage binding with no group',
      json['group'],
    ),
    binding: _integer(
      '$where has a storage binding with no binding',
      json['binding'],
    ),
    access: StorageTextureAccess.values.firstWhere(
      (candidate) => candidate.name == access,
      orElse: () => throw BundleSectionFormatException(
        '$where names the storage access "$access"',
      ),
    ),
    textureFormat: format == null
        ? null
        : TextureFormat.values.firstWhere(
            (candidate) => candidate.name == format,
            orElse: () => throw BundleSectionFormatException(
              '$where names the storage format "$format"',
            ),
          ),
  );
}

WebGpuAttribute _attributeFromJson(String where, Object? value) {
  final json = _object('$where has a malformed attribute', value);
  final format = _string(
    '$where has an attribute with no format',
    json['format'],
  );
  return WebGpuAttribute(
    name: _string('$where has an attribute with no name', json['name']),
    location: _integer(
      '$where has an attribute with no location',
      json['location'],
    ),
    format: VertexFormat.values.firstWhere(
      (candidate) => candidate.name == format,
      orElse: () => throw BundleSectionFormatException(
        '$where names the vertex format "$format"',
      ),
    ),
  );
}

WebGpuBlock _blockFromJson(String where, Object? value) {
  final json = _object('$where has a malformed block', value);
  return WebGpuBlock(
    name: _string('$where has a block with no name', json['name']),
    group: _integer('$where has a block with no group', json['group']),
    binding: _integer('$where has a block with no binding', json['binding']),
    sizeInBytes: _integer('$where has a block with no size', json['size']),
    members: <WebGpuBlockMember>[
      for (final member in _list(
        '$where has a block with no members',
        json['members'],
      ))
        _memberFromJson(where, member),
    ],
  );
}

WebGpuBlockMember _memberFromJson(String where, Object? value) {
  final json = _object('$where has a malformed block member', value);
  return WebGpuBlockMember(
    name: _string('$where has a member with no name', json['name']),
    offsetInBytes: _integer(
      '$where has a member with no offset',
      json['offset'],
    ),
    sizeInBytes: _integer('$where has a member with no size', json['size']),
  );
}

WebGpuSampler _samplerFromJson(String where, Object? value) {
  final json = _object('$where has a malformed sampler', value);
  final dimension = _string(
    '$where has a sampler with no dimension',
    json['dimension'],
  );
  return WebGpuSampler(
    name: _string('$where has a sampler with no name', json['name']),
    group: _integer('$where has a sampler with no group', json['group']),
    textureBinding: _integer(
      '$where has a sampler with no texture binding',
      json['texture'],
    ),
    samplerBinding: _integer(
      '$where has a sampler with no sampler binding',
      json['sampler'],
    ),
    dimension:
        WebGpuTextureDimension.byGpuName(dimension) ??
        (throw BundleSectionFormatException(
          '$where names the dimension "$dimension"',
        )),
    comparison: switch (json['comparison']) {
      null => false,
      final bool flag => flag,
      _ => throw BundleSectionFormatException(
        '$where has a sampler whose "comparison" is not a boolean',
      ),
    },
  );
}

Map<String, dynamic> _object(String message, Object? value) =>
    value is Map<String, dynamic>
    ? value
    : throw BundleSectionFormatException(message);

List<dynamic> _list(String message, Object? value) => value is List<dynamic>
    ? value
    : throw BundleSectionFormatException(message);

String _string(String message, Object? value) =>
    value is String ? value : throw BundleSectionFormatException(message);

int _integer(String message, Object? value) =>
    value is int ? value : throw BundleSectionFormatException(message);
