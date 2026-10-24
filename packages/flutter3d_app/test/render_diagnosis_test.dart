/// What the four diagnoses of `ext.flutter3d.render.*` answer — `A5`,
/// `A9`, `B3`: the first pass that wrote a NaN, the first-draw stalls by
/// material, what a stage takes, and the nodes that fight in depth. Asked
/// of captures and scenes built by hand, as `render_inspection_test.dart`
/// asks the rest.
///
///     flutter test test/render_diagnosis_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

CapturedPass _pass(String name, String resource, List<double> floats) =>
    CapturedPass(
      name: name,
      active: true,
      reads: const <String>[],
      optionalReads: const <String>[],
      writes: <String>[resource],
      keeps: const <String>[],
      images: <CapturedImage>[
        CapturedImage(
          resource: resource,
          width: 1,
          height: 2,
          format: TextureFormat.r16g16b16a16Float,
          floats: Float32List.fromList(floats),
        ),
      ],
    );

void main() {
  test('traceValues names the first pass to write a NaN', () {
    // Mutation: answer from the last pass rather than the first finding,
    // and the bloom, which only carried the NaN, is blamed.
    final capture = FrameCapture(
      width: 1,
      height: 2,
      passes: <CapturedPass>[
        _pass('scene', 'f3d.hdr_color', <double>[0, 0, 0, 1, 0, 0, 0, 1]),
        _pass('reflections', 'f3d.hdr_color', <double>[
          0, 0, 0, 1, //
          0, double.nan, 0, 1,
        ]),
        _pass('bloom', 'f3d.bloom', <double>[
          double.nan, 0, 0, 1, //
          0, 0, 0, 1,
        ]),
      ],
    );
    final answer = renderTraceValues(capture);
    expect(answer['clean'], isFalse);
    expect(answer.containsKey('frame'), isFalse);
    final first = answer['first']! as Map<String, Object?>;
    expect(first['pass'], 'reflections');
    expect(first['fault'], 'nan');
    expect((first['x'], first['y'], first['channel']), (0, 1, 1));
    expect(answer['findings'], hasLength(2));
  });

  test('stalls name the material and the node', () {
    final answer = renderStalls(const <PipelineStall>[
      PipelineStall(
        material: 'Pbr',
        geometry: PipelineGeometry.plain,
        micros: 12000,
        frame: 2,
        materialName: 'Car paint',
        node: 'Body',
      ),
    ]);
    final stall =
        (answer['stalls']! as List<Object?>).single! as Map<String, Object?>;
    expect(stall['materialName'], 'Car paint');
    expect(stall['node'], 'Body');
  });

  test('reflect answers a stage by name and a node by its material', () {
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    final scene = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(name: 'Glass'),
          name: 'Bottle',
        ),
      );

    final stage = renderReflect(renderer, scene, const <String, String>{
      'stage': 'Pbr',
    });
    expect((stage['reflection']! as Map<String, Object?>)['stage'], 'Pbr');

    final node = renderReflect(renderer, scene, const <String, String>{
      'node': 'Bottle',
    });
    final pair = node['reflection']! as Map<String, Object?>;
    expect(pair['material'], 'Glass');
    expect((pair['vertex']! as Map<String, Object?>)['stage'], 'MeshVertex');

    expect(
      isRefusal(
        renderReflect(renderer, scene, const <String, String>{
          'node': 'Nowhere',
        }),
      ),
      isTrue,
    );
    expect(
      isRefusal(renderReflect(renderer, scene, const <String, String>{})),
      isTrue,
    );
  });

  test('depthConflicts names the two coplanar quads', () {
    final device = FakeBackend();
    final plane = DeviceMesh.upload(device, const PlaneShape().build());
    final camera = CameraNode(name: 'Main')..setPosition(0.0, 2.0, 4.0);
    final scene = Scene()
      ..add(MeshNode(plane, RenderMaterial(), name: 'Table'))
      ..add(MeshNode(plane, RenderMaterial(), name: 'Cloth'))
      ..add(camera);

    final answer = renderDepthConflicts(scene, const <String, String>{});
    expect(answer['camera'], 'Main');
    final conflict =
        (answer['conflicts']! as List<Object?>).single! as Map<String, Object?>;
    expect((conflict['a'], conflict['b']), ('Table', 'Cloth'));

    expect(
      isRefusal(
        renderDepthConflicts(scene, const <String, String>{'camera': 'Other'}),
      ),
      isTrue,
    );
    expect(
      isRefusal(
        renderDepthConflicts(scene, const <String, String>{
          'precision': 'eight-bit',
        }),
      ),
      isTrue,
    );
  });
}
