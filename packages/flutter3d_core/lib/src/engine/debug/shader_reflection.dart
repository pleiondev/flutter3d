/// What a compiled stage takes, asked by a tool — `A9`.
///
/// **The handle already knew; nobody could ask it in one place.** Every
/// backend fills `ShaderHandle.kept` (the blocks and samplers the compiled
/// stage has a slot for) and `ShaderHandle.layouts` (where each member of a
/// block sits) from the bundle's own tables, because binding what a stage
/// does not have is a native crash on Metal. A material inspector, an MCP
/// tool or a test that wants to know which parameters a stage reads had to
/// reach for both fields and know which of them a backend leaves null. This
/// is the one answer: `Renderer.reflectShader` for a stage by name,
/// `Renderer.reflectMaterial` for the pair a material draws through.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// What one compiled stage takes: its uniform blocks with their members'
/// layouts, and its samplers.
///
/// **Null is "the library cannot say", not "none".** A stage from an
/// application's own bundle comes with no table of what the compiler kept,
/// and its [blocks] and [samplers] are null; a stage that keeps nothing has
/// them empty. [isComplete] tells the two apart.
final class ShaderReflection {
  const ShaderReflection._({
    required this.stage,
    required this.blocks,
    required this.samplers,
    required this.layouts,
  });

  /// What [handle] says about itself.
  factory ShaderReflection.of(ShaderHandle handle) {
    final kept = handle.kept;
    final layouts = handle.layouts;
    return ShaderReflection._(
      stage: handle.name,
      blocks: kept == null ? null : _sorted(kept.blocks),
      samplers: kept == null ? null : _sorted(kept.samplers),
      layouts: layouts == null
          ? null
          : Map<String, Map<String, UniformMemberLayout>>.unmodifiable(
              <String, Map<String, UniformMemberLayout>>{
                for (final MapEntry(:key, :value) in layouts.entries)
                  key: Map<String, UniformMemberLayout>.unmodifiable(value),
              },
            ),
    );
  }

  /// The stage's entry point, as the bundle spells it.
  final String stage;

  /// The uniform blocks the compiled stage has a slot for, by name, or null
  /// when its library cannot say.
  final List<String>? blocks;

  /// The samplers the compiled stage has a slot for, by name, or null when
  /// its library cannot say.
  final List<String>? samplers;

  /// Where each member of each block sits, by block and then by member, or
  /// null when its library cannot say.
  final Map<String, Map<String, UniformMemberLayout>>? layouts;

  /// Whether the library said what the stage keeps: false for a stage of an
  /// application's own bundle, whose binds the renderer then checks against
  /// what its `LightingModel` declares.
  bool get isComplete => blocks != null && samplers != null;

  /// Whether the stage reads [block]: true or false where the library says,
  /// null where it cannot.
  bool? readsBlock(String block) => blocks?.contains(block);

  /// Whether the stage samples [sampler], as [readsBlock].
  bool? readsSampler(String sampler) => samplers?.contains(sampler);

  /// The layout of [member] of [block], or null when the stage has no such
  /// member or its library gave no layouts.
  UniformMemberLayout? member(String block, String member) =>
      layouts?[block]?[member];

  /// What a tool shows: the stage, and each list or table that is known.
  Map<String, Object?> toJson() => <String, Object?>{
    'stage': stage,
    'complete': isComplete,
    'blocks': ?blocks,
    'samplers': ?samplers,
    if (layouts case final known?)
      'layouts': <String, Object?>{
        for (final MapEntry(key: block, value: members) in known.entries)
          block: <String, Object?>{
            for (final MapEntry(key: name, value: layout) in members.entries)
              name: <String, Object?>{
                'offset': layout.offset,
                'byteLength': layout.byteLength,
                'elements': layout.elements,
                'type': layout.type,
              },
          },
      },
  };

  @override
  String toString() =>
      'ShaderReflection($stage, '
      '${isComplete ? '${blocks!.length} blocks, ${samplers!.length} samplers' : 'unknown'})';
}

/// The two stages one material draws through, as the renderer would link
/// them for one kind of geometry — `A9`.
final class MaterialReflection {
  /// The [vertex] and [fragment] stages of [lighting], drawn for [material].
  const MaterialReflection({
    required this.material,
    required this.lighting,
    required this.vertex,
    required this.fragment,
  });

  /// The material's own name, or null when it has none.
  final String? material;

  /// The lighting model's shader name.
  final String lighting;

  /// The vertex stage.
  final ShaderReflection vertex;

  /// The fragment stage.
  final ShaderReflection fragment;

  /// What a tool shows.
  Map<String, Object?> toJson() => <String, Object?>{
    'material': ?material,
    'lighting': lighting,
    'vertex': vertex.toJson(),
    'fragment': fragment.toJson(),
  };

  @override
  String toString() =>
      'MaterialReflection(${material ?? lighting}: ${vertex.stage}+'
      '${fragment.stage})';
}

List<String> _sorted(Set<String> names) =>
    List<String>.unmodifiable(names.toList()..sort());
