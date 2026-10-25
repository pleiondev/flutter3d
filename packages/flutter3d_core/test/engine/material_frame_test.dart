/// The renderer fills what a stage of the material language's version 5
/// reads of the frame: the time, from the frame's `MaterialTime` or the
/// renderer's own clock, the rows `fragCoord` is counted by, and the camera
/// a `vertex` block faces what it draws to.
///
///     dart test test/engine/material_frame_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show MaterialParameters;
import 'package:flutter3d_hardware/backend.dart' show wrapShader;
import 'package:flutter3d_hardware/flutter3d_hardware.dart' show ShaderHandle;
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const String _card = '''
f3dmat 5
material acme_glyph_Card {
  uniform vec3 tint = vec3(1.0);
  vertex {
    let corner = position.x * cameraRight + position.z * cameraUp;
    let far = length(cameraPosition - origin) / max(viewport.y, 1.0);
    out world = origin + corner * (1.0 + far * 0.0);
  }
  fragment {
    let pulse = 0.5 + 0.5 * sin(time * 6.0 + frame * 0.0 + deltaTime * 0.0);
    let rows = fract(fragCoord.y * 0.25);
    return vec4(tint * pulse * rows, alpha);
  }
}
''';

/// What the renderer bound as [block] to the stage named [stage] (a
/// fragment stage's variant, for a fragment stage) in the last
/// frame [device] recorded.
Map<String, List<double>>? _bound(
  FakeBackend device,
  String stage, {
  String block = 'MaterialParams',
}) {
  for (final pass in device.passes) {
    for (final bound in pass.commands.whereType<RecordedUniformBlock>()) {
      // The fragment stage is drawn as one of its variants, `…Opaque`.
      final name = bound.shader.name;
      final ours = stage.endsWith('Vertex')
          ? name == stage
          : name.startsWith(stage) && !name.contains('Vertex');
      if (ours && bound.block == block) {
        return bound.members;
      }
    }
  }
  return null;
}

void main() {
  final program = parseMaterial(_card);
  final model = describeMaterial(
    program,
  ).lightingModel(label: 'Card', shaderName: 'acme_glyph_Card');

  late FakeBackend device;
  late Renderer renderer;
  late CameraNode camera;
  late Scene scene;

  setUp(() {
    device = FakeBackend();
    renderer = Renderer.create(device: device);
    camera = CameraNode()..setPosition(0.0, 3.0, 4.0);
    camera.lookAt(Vector3.zero());
    scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(device, const PlaneShape().build()),
          RenderMaterial(
            lighting: model,
            parameters: MaterialParameters(schema: program.schema),
          ),
        ),
      )
      ..add(camera);
  });

  void draw([RenderSettings settings = const RenderSettings()]) {
    device.passes.clear();
    renderer.render(
      width: 16,
      height: 8,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: settings,
    );
  }

  test('the stage declares the members it reads the frame through', () {
    // Mutation: resolve `time` as an input the GLSL reads from nowhere, and
    // no backend binds it.
    expect(
      program.parameters
          .where((p) => p.name.startsWith('f3d_'))
          .map((p) => '${p.name}:${p.type}'),
      unorderedEquals(<String>[
        'f3d_frame:vec4',
        'f3d_camera_position:vec3',
        'f3d_camera_right:vec3',
        'f3d_camera_up:vec3',
        'f3d_viewport:vec2',
      ]),
    );
  });

  test("the time is the frame's MaterialTime, on both stages", () {
    // Mutation: read the renderer's clock whatever the settings say, and a
    // replay draws its materials at the time it is replayed.
    draw(
      const RenderSettings().withExtension(
        MaterialTime.slot,
        const MaterialTime(seconds: 3.25, deltaSeconds: 0.5, frame: 7),
      ),
    );
    final fragment = _bound(device, 'acme_glyph_Card')!;
    expect(fragment['f3d_frame']!.take(3), <double>[3.25, 0.5, 7]);
    // The rows `fragCoord` turns over by: nought where row zero is the top.
    expect(fragment['f3d_frame']![3], anyOf(0.0, 8.0));
    expect(fragment['tint'], <double>[1, 1, 1]);
    final vertex = _bound(device, 'acme_glyph_CardVertex')!;
    expect(vertex['f3d_frame']!.take(3), <double>[3.25, 0.5, 7]);
  });

  test("without one, the renderer's own clock moves on", () {
    draw();
    final first = List<double>.of(
      _bound(device, 'acme_glyph_Card')!['f3d_frame']!,
    );
    draw();
    final second = _bound(device, 'acme_glyph_Card')!['f3d_frame']!;
    // Mutation: leave the member at the material's nought, and `time` never
    // moves for a view that keeps no time of its own.
    expect(second[2], first[2] + 1);
    expect(second[0], greaterThanOrEqualTo(first[0]));
    expect(second[1], closeTo(second[0] - first[0], 1e-6));
  });

  test("the vertex stage faces this view's camera", () {
    draw();
    final vertex = _bound(device, 'acme_glyph_CardVertex')!;
    final right = Vector3.array(vertex['f3d_camera_right']!);
    final up = Vector3.array(vertex['f3d_camera_up']!);
    final forward = camera.readForward();
    // Mutation: hand over the camera's columns unnormalised, or its rows,
    // and a card is sheared or turned away.
    expect(vertex['f3d_camera_position'], <double>[0, 3, 4]);
    expect(right.length, closeTo(1, 1e-6));
    expect(up.length, closeTo(1, 1e-6));
    expect(right.dot(forward), closeTo(0, 1e-6));
    expect(up.dot(forward), closeTo(0, 1e-6));
    expect(right.x, closeTo(1, 1e-6));
    expect(up.y, greaterThan(0.5));
    expect(vertex['f3d_viewport'], <double>[16, 8]);
  });

  test('a full-screen stage is handed the time through its block', () {
    final shader = wrapShader(backend: Object(), name: 'acme_fx_Pulse');
    renderer.renderSteps.addNode(
      FullscreenEffect.overlay(
        name: 'pulse',
        shader: shader,
        uniforms: <String, Map<String, Float32List>>{
          materialParametersBlock: <String, Float32List>{
            materialFrameMember: Float32List(4),
          },
        },
      ),
    );
    draw(
      const RenderSettings().withExtension(
        MaterialTime.slot,
        const MaterialTime(seconds: 9.5, frame: 2),
      ),
    );
    bool ours(ShaderHandle? s) => s?.name == 'acme_fx_Pulse';
    final bound = <List<double>>[
      for (final pass in device.passes)
        for (final block in pass.commands.whereType<RecordedUniformBlock>())
          if (ours(block.shader) && block.block == materialParametersBlock)
            block.members[materialFrameMember]!,
    ];
    // Mutation: bind the effect's block as it holds it, and a stage of the
    // language's reads nought for `time` in every full-screen pass.
    expect(bound, isNotEmpty);
    expect(bound.first.take(3), <double>[9.5, 0, 2]);
  });

  test("a global is the frame's value, its default where the frame sets "
      'none', () {
    const source = '''
f3dmat 5
material acme_grass_Grass {
  globals {
    float wind = 0.25;
    vec2 gust = vec2(1.0, 0.0);
  }
  fragment { return vec4(albedo * wind * gust.x, alpha); }
}
''';
    final grass = parseMaterial(source);
    scene.add(
      MeshNode(
        DeviceMesh.upload(device, const PlaneShape().build()),
        RenderMaterial(
          lighting: describeMaterial(grass).lightingModel(
            label: 'Grass',
            shaderName: 'acme_grass_Grass',
          ),
          parameters: MaterialParameters(schema: grass.schema),
        ),
      ),
    );
    draw();
    // Mutation: bind the frame's globals whatever they hold, and a material
    // in a world that sets no wind reads nought rather than its default.
    expect(_bound(device, 'acme_grass_Grass')!['f3d_global_wind'], <double>[
      0.25,
    ]);
    draw(
      const RenderSettings().withExtension(
        MaterialGlobals.slot,
        const MaterialGlobals(<String, List<double>>{
          'wind': <double>[0.75],
          // Of another width than the global: not bound.
          'gust': <double>[2.0, 0.0, 0.0],
        }),
      ),
    );
    final bound = _bound(device, 'acme_grass_Grass')!;
    expect(bound['f3d_global_wind'], <double>[0.75]);
    expect(bound['f3d_global_gust'], <double>[1, 0]);
  });

  test('the globals travel in a level as numbers under their names', () {
    const globals = MaterialGlobals(<String, List<double>>{
      'wind': <double>[0.5],
      'season': <double>[1, 0.9, 0.8],
    });
    final json = MaterialGlobals.slot.encode(globals);
    expect(json, <String, Object?>{
      'wind': <double>[0.5],
      'season': <double>[1, 0.9, 0.8],
    });
    expect(MaterialGlobals.slot.decode(json), globals);
    expect(
      () => MaterialGlobals.slot.decode(<String, Object?>{'wind': 'strong'}),
      throwsFormatException,
    );
    expect(globals.withValue('wind', <double>[1]).values['wind'], <double>[1]);
  });
}
