/// What a compiled stage takes can be asked in one place — `A9`: a stage by
/// name, and the pair a material draws through.
///
///     dart test test/engine/shader_reflection_test.dart
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/backend.dart' show wrapShader;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

void main() {
  test('a stage says its blocks, their layouts and its samplers', () {
    final stage = wrapShader(
      backend: Object(),
      name: 'Glow',
      kept: const StageBindings(
        blocks: <String>{'GlowInfo', 'FrameInfo'},
        samplers: <String>{'glow_texture'},
      ),
      layouts: const <String, Map<String, UniformMemberLayout>>{
        'GlowInfo': <String, UniformMemberLayout>{
          'tint': UniformMemberLayout(
            offset: 16,
            byteLength: 16,
            type: 'Vector4',
          ),
        },
      },
    );
    final reflected = ShaderReflection.of(stage);
    expect(reflected.stage, 'Glow');
    expect(reflected.isComplete, isTrue);
    expect(reflected.blocks, <String>['FrameInfo', 'GlowInfo']);
    expect(reflected.readsSampler('glow_texture'), isTrue);
    expect(reflected.readsBlock('LightInfo'), isFalse);
    expect(reflected.member('GlowInfo', 'tint')!.offset, 16);
    final json = reflected.toJson();
    expect(
      ((json['layouts']! as Map<String, Object?>)['GlowInfo']!
          as Map<String, Object?>)['tint'],
      <String, Object?>{
        'offset': 16,
        'byteLength': 16,
        'elements': 1,
        'type': 'Vector4',
      },
    );
  });

  test('a stage whose library cannot say is unknown, not empty', () {
    final reflected = ShaderReflection.of(
      wrapShader(backend: Object(), name: 'Own'),
    );
    expect(reflected.isComplete, isFalse);
    expect(reflected.blocks, isNull);
    expect(reflected.readsBlock('FrameInfo'), isNull);
    expect(reflected.toJson().containsKey('blocks'), isFalse);
  });

  test('the renderer reflects a stage by name and a material by its pair', () {
    // Mutation: answer `reflectMaterial` from the model's shader name alone
    // and the vertex stage is wrong.
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);

    final pbr = renderer.reflectShader('Pbr')!;
    expect(pbr.stage, 'Pbr');

    final material = renderer.reflectMaterial(
      RenderMaterial(name: 'Bottle glass'),
    );
    expect(material.material, 'Bottle glass');
    expect(material.lighting, LightingModel.pbr.shaderName);
    expect(material.vertex.stage, 'MeshVertex');
    expect(material.fragment.stage, 'Pbr');

    final skinned = renderer.reflectMaterial(RenderMaterial(), skinned: true);
    expect(skinned.vertex.stage, 'MeshSkinnedVertex');
    expect(material.toJson()['material'], 'Bottle glass');
  });
}
