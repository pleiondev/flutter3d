/// The drawing stages the wgpu device compiles: WGSL beside the reflection a
/// shader module cannot be asked for — since 1.0.0-rc.3.
///
/// **The document a bundle's `webgpu` section already is.** The engine's
/// stages reach the browser as WGSL with their attributes, blocks and
/// samplers named (`flutter3d_shaders`' `wgslSectionDocument` writes it,
/// `flutter3d_webgpu` reads it), and wgpu-native compiles the same WGSL:
/// webgpu.h is the API the browser's WebGPU is the JavaScript face of. So
/// the native device reads the same section, field for field, and a bundle
/// built for the web draws natively unchanged. This reader is the native
/// half of that one document; `test/wgsl_stages_test.dart` writes a section
/// with `wgslSectionDocument` and reads it back here, so the two cannot
/// drift apart in spelling.
///
/// **Plain Dart, no `dart:ffi`**, so the reader is checked on any machine.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Flutter3dFormatException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// The entry point every stage's WGSL is translated to.
const String wgslEntryPoint = 'main';

/// The newest shape of the section this reader knows: the version
/// `flutter3d_shaders` writes.
const int wgslSectionVersion = 1;

/// One vertex input: the engine's name for it, the WGSL location it is read
/// at, and the format a vertex layout declares for it.
final class WgslAttribute {
  /// An input bound as [name] at [location], of [format].
  const WgslAttribute({
    required this.name,
    required this.location,
    required this.format,
  });

  /// The engine's name for the input, which `InputAttribute.name` matches.
  final String name;

  /// The WGSL `@location`.
  final int location;

  /// The per-vertex format.
  final VertexFormat format;
}

/// Where one member of a uniform block lies, std140.
final class WgslBlockMember {
  /// A member [name] spanning [sizeInBytes] from [offsetInBytes].
  const WgslBlockMember({
    required this.name,
    required this.offsetInBytes,
    required this.sizeInBytes,
  });

  /// The member's name, which a uniform write names.
  final String name;

  /// Bytes from the block's start.
  final int offsetInBytes;

  /// Bytes it spans.
  final int sizeInBytes;
}

/// One uniform block, by the name the engine binds it under.
final class WgslBlock {
  /// A block [name] at `@group(group) @binding(binding)`, the whole binding
  /// unless [offsetInBinding] and [bindingSizeInBytes] place it in a pack of
  /// a material's own blocks (since 1.0.0-rc.3).
  const WgslBlock({
    required this.name,
    required this.group,
    required this.binding,
    required this.sizeInBytes,
    required this.members,
    this.offsetInBinding = 0,
    int? bindingSizeInBytes,
  }) : bindingSizeInBytes = bindingSizeInBytes ?? sizeInBytes;

  /// The block's name, which `bindUniformBlock` takes.
  final String name;

  /// The WGSL `@group`.
  final int group;

  /// The WGSL `@binding` within [group].
  final int binding;

  /// The whole block, std140.
  final int sizeInBytes;

  /// The members, in declaration order.
  final List<WgslBlockMember> members;

  /// Where the block starts in its binding: zero unless it shares the
  /// binding with a material's other blocks.
  final int offsetInBinding;

  /// The whole binding the block is read from: [sizeInBytes] unless it
  /// shares the binding with a material's other blocks.
  final int bindingSizeInBytes;

  /// Whether the block shares its binding with others.
  bool get isPacked => bindingSizeInBytes != sizeInBytes;

  /// The member called [name], or null.
  WgslBlockMember? member(String name) {
    for (final m in members) {
      if (m.name == name) return m;
    }
    return null;
  }
}

/// Which shape of texture a sampler reads, by WebGPU's
/// `GPUTextureViewDimension` spelling, which is what the section carries.
///
/// An open set: a later section version may name more (an external, a
/// storage or a multisampled binding), so a switch over it keeps a default.
final class WgslTextureDimension {
  const WgslTextureDimension._(this.wireName);

  /// A 2D texture, or one face or layer viewed alone.
  static const WgslTextureDimension d2 = WgslTextureDimension._('2d');

  /// A whole cube map.
  static const WgslTextureDimension cube = WgslTextureDimension._('cube');

  /// A 1D texture.
  static const WgslTextureDimension d1 = WgslTextureDimension._('1d');

  /// A 2D array.
  static const WgslTextureDimension d2Array = WgslTextureDimension._(
    '2d-array',
  );

  /// A volume.
  static const WgslTextureDimension d3 = WgslTextureDimension._('3d');

  /// An array of cubes.
  static const WgslTextureDimension cubeArray = WgslTextureDimension._(
    'cube-array',
  );

  /// Every dimension this version names, in declaration order. A later
  /// version appends.
  static const List<WgslTextureDimension> values = <WgslTextureDimension>[
    d2,
    cube,
    d1,
    d2Array,
    d3,
    cubeArray,
  ];

  /// The dimension the section spells [name], or null for one this version
  /// does not know.
  static WgslTextureDimension? byWireName(String name) {
    for (final dimension in values) {
      if (dimension.wireName == name) return dimension;
    }
    return null;
  }

  /// The section's spelling.
  final String wireName;

  @override
  String toString() => 'WgslTextureDimension($wireName)';
}

/// One texture-and-sampler pair: two WGSL bindings under one GLSL name.
final class WgslSampler {
  /// A pair bound as [name]; a filtering one unless [comparison].
  const WgslSampler({
    required this.name,
    required this.group,
    required this.textureBinding,
    required this.samplerBinding,
    required this.dimension,
    this.comparison = false,
  });

  /// The GLSL sampler's name, which `bindTexture` takes.
  final String name;

  /// The `@group` both halves are in.
  final int group;

  /// The texture half's `@binding`.
  final int textureBinding;

  /// The sampler half's `@binding`.
  final int samplerBinding;

  /// The view shape the texture half declares.
  final WgslTextureDimension dimension;

  /// A depth texture and a comparison sampler.
  final bool comparison;
}

/// One stage: its WGSL and its reflection.
final class WgslStage {
  /// A stage of [wgsl]; [attributes] empty for a fragment stage.
  const WgslStage({
    required this.wgsl,
    this.attributes = const <WgslAttribute>[],
    this.blocks = const <WgslBlock>[],
    this.samplers = const <WgslSampler>[],
  });

  /// The WGSL, entry point [wgslEntryPoint].
  final String wgsl;

  /// The vertex inputs, in location order.
  final List<WgslAttribute> attributes;

  /// Every uniform block the WGSL declares.
  final List<WgslBlock> blocks;

  /// Every texture-and-sampler pair the WGSL declares.
  final List<WgslSampler> samplers;

  /// What this stage declares, as the renderer asks a handle's `kept`.
  StageBindings get declared => StageBindings(
    blocks: <String>{for (final block in blocks) block.name},
    samplers: <String>{for (final sampler in samplers) sampler.name},
  );
}

/// The stages a section holds, by stage name.
final class WgslStages {
  /// [vertex] and [fragment] stages by name.
  const WgslStages({
    this.vertex = const <String, WgslStage>{},
    this.fragment = const <String, WgslStage>{},
  });

  /// Each vertex stage.
  final Map<String, WgslStage> vertex;

  /// Each fragment stage.
  final Map<String, WgslStage> fragment;

  /// The names of both kinds.
  Iterable<String> get names => <String>[...vertex.keys, ...fragment.keys];
}

/// A section that is not the document; the message names the field.
final class WgslStagesException extends Flutter3dFormatException {
  /// A refusal [message] explains.
  const WgslStagesException(this.message);

  @override
  final String message;

  @override
  String toString() => 'WgslStagesException: $message';
}

/// The stages of [bundle]'s `webgpu` section, or a [ShaderBundleException]
/// naming the bundle: no section, a version this reader does not know, or
/// a document it cannot read.
WgslStages wgslStagesOf(ShaderBundle bundle) {
  final section = bundle.section(ShaderBundle.webgpuSection);
  if (section == null) {
    throw ShaderBundleException(
      name: bundle.name,
      reason:
          'it has no "${ShaderBundle.webgpuSection}" section, so there is no '
          'WGSL for the wgpu device to compile. Pack the bundle for the web '
          'backends too',
    );
  }
  try {
    return decodeWgslStages(section);
  } on WgslStagesException catch (refused, stack) {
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

/// The stages in the section [bytes]: UTF-8 JSON shaped
/// `{"version"?: 1, "vertex": {name: stage}, "fragment": {name: stage}}`.
WgslStages decodeWgslStages(ByteData bytes) {
  final Object? document;
  try {
    document = jsonDecode(
      utf8.decode(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      ),
    );
  } on FormatException catch (e, stack) {
    Error.throwWithStackTrace(
      WgslStagesException('the section is not JSON: ${e.message}'),
      stack,
    );
  }
  if (document is! Map<String, dynamic>) {
    throw const WgslStagesException('the section is not a JSON object');
  }
  final Map<String, dynamic> root = document;
  final version = root['version'] ?? 1;
  if (version is! int || version < 1 || version > wgslSectionVersion) {
    throw WgslStagesException(
      'the section says version $version and this reader reads up to '
      '$wgslSectionVersion',
    );
  }
  Map<String, WgslStage> stages(String kind) {
    final entries = root[kind];
    if (entries is! Map<String, dynamic>) {
      throw WgslStagesException('the section has no "$kind" object');
    }
    return <String, WgslStage>{
      for (final MapEntry(:key, :value) in entries.entries)
        key: _stage('"$key" under "$kind"', value),
    };
  }

  return WgslStages(vertex: stages('vertex'), fragment: stages('fragment'));
}

WgslStage _stage(String where, Object? value) {
  final json = _object('$where is not an object', value);
  return WgslStage(
    wgsl: _string('$where has no "wgsl"', json['wgsl']),
    attributes: <WgslAttribute>[
      for (final a in _list('$where has no "attributes"', json['attributes']))
        _attribute(where, a),
    ],
    blocks: <WgslBlock>[
      for (final b in _list('$where has no "blocks"', json['blocks']))
        _block(where, b),
    ],
    samplers: <WgslSampler>[
      for (final s in _list('$where has no "samplers"', json['samplers']))
        _sampler(where, s),
    ],
  );
}

WgslAttribute _attribute(String where, Object? value) {
  final json = _object('$where has a malformed attribute', value);
  final format = _string(
    '$where has an attribute with no format',
    json['format'],
  );
  return WgslAttribute(
    name: _string('$where has an attribute with no name', json['name']),
    location: _int(
      '$where has an attribute with no location',
      json['location'],
    ),
    format: VertexFormat.values.firstWhere(
      (candidate) => candidate.name == format,
      orElse: () =>
          throw WgslStagesException('$where names the vertex format "$format"'),
    ),
  );
}

WgslBlock _block(String where, Object? value) {
  final json = _object('$where has a malformed block', value);
  return WgslBlock(
    name: _string('$where has a block with no name', json['name']),
    group: _int('$where has a block with no group', json['group']),
    binding: _int('$where has a block with no binding', json['binding']),
    sizeInBytes: _int('$where has a block with no size', json['size']),
    members: <WgslBlockMember>[
      for (final m in _list(
        '$where has a block with no members',
        json['members'],
      ))
        _member(where, m),
    ],
  );
}

WgslBlockMember _member(String where, Object? value) {
  final json = _object('$where has a malformed member', value);
  return WgslBlockMember(
    name: _string('$where has a member with no name', json['name']),
    offsetInBytes: _int('$where has a member with no offset', json['offset']),
    sizeInBytes: _int('$where has a member with no size', json['size']),
  );
}

WgslSampler _sampler(String where, Object? value) {
  final json = _object('$where has a malformed sampler', value);
  final dimension = _string(
    '$where has a sampler with no dimension',
    json['dimension'],
  );
  return WgslSampler(
    name: _string('$where has a sampler with no name', json['name']),
    group: _int('$where has a sampler with no group', json['group']),
    textureBinding: _int(
      '$where has a sampler with no texture binding',
      json['texture'],
    ),
    samplerBinding: _int(
      '$where has a sampler with no sampler binding',
      json['sampler'],
    ),
    dimension:
        WgslTextureDimension.byWireName(dimension) ??
        (throw WgslStagesException('$where names the dimension "$dimension"')),
    comparison: switch (json['comparison']) {
      null => false,
      final bool flag => flag,
      _ => throw WgslStagesException(
        '$where has a sampler whose "comparison" is not a boolean',
      ),
    },
  );
}

Map<String, dynamic> _object(String message, Object? value) =>
    value is Map<String, dynamic> ? value : throw WgslStagesException(message);

List<dynamic> _list(String message, Object? value) =>
    value is List<dynamic> ? value : throw WgslStagesException(message);

String _string(String message, Object? value) =>
    value is String ? value : throw WgslStagesException(message);

int _int(String message, Object? value) =>
    value is int ? value : throw WgslStagesException(message);
