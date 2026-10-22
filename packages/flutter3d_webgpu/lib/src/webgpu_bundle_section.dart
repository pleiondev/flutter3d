/// The WebGPU section of a `ShaderBundle`: WGSL sources and their reflection.
///
/// A JSON document, as UTF-8, shaped
/// `{"vertex": {name: stage}, "fragment": {name: stage}}` — where a stage is
/// the WGSL text beside the three things the browser cannot be asked about it.
///
/// **The reflection is here because WGSL has no equivalent of it.** Impeller
/// reads its block, sampler and attribute names out of `impellerc`'s
/// flatbuffer, and the WebGL2 backend asks the context: `getActiveUniformBlock`,
/// `getAttribLocation` and the rest are part of GL. `GPUShaderModule` answers
/// none of that. It cannot even be interrogated for the bindings it declares,
/// which a pipeline layout has to state up front — so a WebGPU pipeline built
/// from nothing but WGSL is a pipeline the engine has no way to bind anything
/// to.
///
/// The contract is the reason this is names and not indices.
/// `PassEncoder.bindUniformBlock` takes a block name, `bindTexture` takes a
/// sampler name and `InputAttribute.name` says outright that a name is what the
/// two hardware backends agree about. This section is what lets a third one
/// answer to the same names.
///
/// **No `package:web` here and no `dart:js_interop`, on purpose.** It is the
/// most valuable line copied from `webgl_bundle_section.dart`: the packer runs
/// on the Dart VM, where a browser binding does not load, and it has to write
/// exactly what the device reads. One file both import is how the two stay the
/// same document, and a codec that could only be compiled in a browser would
/// mean the writer and the reader were two hand-kept transcriptions of a format
/// nobody had written down.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/translate.dart'
    show BundleSectionFormatException, decodeSectionJson;

/// One vertex input, by the name the engine binds it under.
///
/// [location] because that is all WGSL kept, and [format] because a WebGPU
/// vertex layout must state one per attribute — GL derived it from the shader
/// and the buffer between them, and WebGPU asks the caller.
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

/// Where one member of a uniform block begins, and how many bytes it spans.
///
/// Both in the block's own bytes, and both std140 — see [WebGpuBlock].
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
/// The offsets are std140's, computed by the packer from the GLSL rather than
/// read back out of the WGSL. That is not a shortcut: the GLSL is compiled with
/// an explicit `std140` on every block, so the packing is stated rather than
/// negotiated, and WGSL's uniform address space lays a struct of vectors and
/// matrices out the same way. `tool/generate_shaders.dart` checks the
/// arithmetic against glslang's own `Offset` decorations on every block it
/// writes, which is the only place the two could ever disagree.
final class WebGpuBlock {
  /// A block [name] at `@group(group) @binding(binding)`; an unpacked block
  /// when [offsetInBinding] and [bindingSizeInBytes] are left out.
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
}

/// Which shape of texture a sampler reads.
///
/// The spelling is WebGPU's own `GPUTextureViewDimension`, because that is
/// where the value ends up: a bind group layout entry has to declare it, and a
/// layout that says `2d` over a cube view is an error at pipeline creation
/// rather than a picture that is merely wrong.
///
/// The last four arrived with 1.0's texture shapes. A section written before
/// them names only `2d` and `cube` and decodes unchanged; one that names a
/// `2d-array` sampler is one this backend can now bind an array texture to.
enum WebGpuTextureDimension {
  /// A plain 2D texture, or one face or layer viewed alone.
  twoDimensional('2d'),

  /// A whole cube map, sampled by direction.
  cube('cube'),

  /// A 1D texture, sampled by one coordinate.
  oneDimensional('1d'),

  /// A 2D array texture, sampled with a layer index.
  twoDimensionalArray('2d-array'),

  /// A volume texture, sampled by three coordinates.
  threeDimensional('3d'),

  /// An array of cube maps, sampled by direction and layer index.
  cubeArray('cube-array');

  const WebGpuTextureDimension(this.gpuName);

  /// The `GPUTextureViewDimension` string the section and the layout use.
  final String gpuName;
}

/// One texture-and-sampler pair, by the name the engine binds it under.
///
/// **Two bindings for one name**, which is the whole shape of the problem this
/// package's GLSL is edited to solve. GLSL's `sampler2D` is one object; WGSL,
/// like Vulkan and Metal, keeps the image and the filtering state apart. So the
/// engine's `bindTexture('base_color_texture', …)` becomes two bind group
/// entries, and this record is what says which two.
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
  /// texture and a filtering sampler — what `SamplerDescriptor.compare` binds
  /// to. A different layout entry on both halves, so a comparison sampler in
  /// an ordinary slot is a bind group the browser refuses; the encoder
  /// refuses the mismatch first, by name.
  ///
  /// Written into the section only when true, so a section with none reads
  /// and writes byte for byte as it did before the field existed.
  final bool comparison;
}

/// One shader stage: the WGSL, and what a pipeline needs to know about it.
///
/// [attributes] is empty for a fragment stage, which has no vertex inputs. It
/// is a list rather than a map because a vertex layout is built in location
/// order and the order is the reflection's to state.
final class WebGpuStage {
  /// A stage of [wgsl] with its reflection.
  const WebGpuStage({
    required this.wgsl,
    required this.attributes,
    required this.blocks,
    required this.samplers,
  });

  /// The stage's WGSL source, entry point `webgpuEntryPoint`, as the
  /// translator wrote it.
  final String wgsl;

  /// The vertex inputs in location order; empty for a fragment stage.
  final List<WebGpuAttribute> attributes;

  /// Every uniform block the WGSL declares, read or not.
  final List<WebGpuBlock> blocks;

  /// Every texture-and-sampler pair the WGSL declares, read or not.
  final List<WebGpuSampler> samplers;

  /// What this stage declares, as the renderer asks a handle's `kept` —
  /// `P8`.
  ///
  /// **Its own lists, because on this backend they are the binding.** The
  /// pipeline's layout is built from them, so every block and sampler they
  /// name has to be bound at a draw whether or not the WGSL reads it. The
  /// engine's library has the same answer from its generated table; a loaded
  /// one had none, and the renderer fell back to the lighting model's flags —
  /// which say what a model reads, not what its WGSL declares. A lit material
  /// from the material language declares the metal-rough map through
  /// `material_maps.glsl` and reads nothing of it, so the map went unbound
  /// and the draw was refused.
  StageBindings get declared => StageBindings(
    blocks: <String>{for (final block in blocks) block.name},
    samplers: <String>{for (final sampler in samplers) sampler.name},
  );
}

/// What the section decodes to.
final class WebGpuSectionStages {
  /// The [vertex] and [fragment] stages, by stage name.
  const WebGpuSectionStages({required this.vertex, required this.fragment});

  /// Each vertex stage, by stage name.
  final Map<String, WebGpuStage> vertex;

  /// Each fragment stage, by stage name.
  final Map<String, WebGpuStage> fragment;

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

/// The section bytes for [vertex] and [fragment] stages.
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
/// above — the device turns that into a refusal naming the bundle, rather
/// than a pipeline built from half a reflection.
WebGpuSectionStages decodeWebGpuSection(ByteData bytes) {
  final document = decodeSectionJson(bytes);
  if (document is! Map<String, dynamic>) {
    throw const BundleSectionFormatException(
      'the section is not a JSON object',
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
};

WebGpuStage _stageFromJson(String where, Object? value) {
  final stage = _object(where, value);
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
    dimension: WebGpuTextureDimension.values.firstWhere(
      (candidate) => candidate.gpuName == dimension,
      orElse: () => throw BundleSectionFormatException(
        '$where names the dimension "$dimension"',
      ),
    ),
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
