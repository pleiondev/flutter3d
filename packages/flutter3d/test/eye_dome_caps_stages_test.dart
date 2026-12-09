/// Section caps, eye-dome lighting per pixel and a cloud's point stage,
/// held to what the compiled stages keep.
///
///     flutter test test/eye_dome_caps_stages_test.dart
///
/// On `FakeBackend` with the committed `stageBindings`, read off the
/// compiled Metal, so a draw that binds a block or a sampler a stage has no
/// slot for, or leaves one unbound, fails here on the VM — the Impeller
/// crash the GPU would give, said as a test.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_shaders/backend.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FakeBackend device;
  late Renderer renderer;
  late Scene scene;
  late CameraNode camera;
  late MeshNode box;

  setUp(() {
    device = FakeBackend(stageBindings: stageBindings);
    final texel = device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData(4),
    );
    renderer = Renderer.create(
      device: device,
      fallbackAlbedo: texel,
      fallbackNormal: texel,
    );
    box = MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.0)).build()),
      RenderMaterial(name: 'box'),
      name: 'box',
    );
    camera = CameraNode(name: 'eye')..setPosition(0.0, 0.0, 5.0);
    scene = Scene(name: 'stages')
      ..add(box)
      ..add(camera)
      ..add(
        LightNode(name: 'sun')
          ..setPosition(2.0, 4.0, 3.0)
          ..lookAt(Vector3.zero()),
      );
  });

  FrameResult frame(RenderSettings settings) {
    device.passes.clear();
    final result = renderer.render(
      width: 64,
      height: 48,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: settings,
    );
    device.finishOldestFrame();
    return result;
  }

  Iterable<Recorded> commands() => <Recorded>[
    for (final pass in device.passes) ...pass.commands,
  ];

  /// The stages a block named [block] was bound to in the last frame.
  Set<String> boundTo(String block) => <String>{
    for (final command in commands())
      if (command case RecordedUniformBlock(:final shader, block: final b)
          when b == block)
        shader.name,
  };

  final cut = ClippingSettings(
    planes: <ClipPlane>[
      ClipPlane(
        normal: Vector3(0.0, 0.0, -1.0),
        point: const WorldPosition(0.0, 0.0, 0.0),
      ),
    ],
  );

  test('the caps draw the box again through the unlit stage that cuts, '
      'back faces only', () {
    // Mutation: drop the caps' draw — no front-face cull and no `Unlit`
    // bind; draw them through the opaque variant — `UnlitOpaque` is bound
    // and the cut never reaches it.
    frame(RenderSettings(clipping: cut));
    expect(boundTo('FragInfo'), isNot(contains('Unlit')));
    expect(
      commands().whereType<RecordedCullMode>().map((c) => c.mode),
      isNot(contains(CullMode.frontFace)),
    );

    frame(RenderSettings(clipping: cut.copyWith(caps: const SectionCaps())));
    expect(boundTo('FragInfo'), contains('Unlit'));
    expect(boundTo('FragInfo'), isNot(contains('UnlitOpaque')));
    expect(
      commands().whereType<RecordedCullMode>().map((c) => c.mode),
      contains(CullMode.frontFace),
    );
    final capPlanes = <double>[
      for (final command in commands())
        if (command
            case RecordedUniformBlock(
              :final shader,
              block: 'FragInfo',
              :final members,
            )
            when shader.name == 'Unlit')
          members['clip_params']![0],
    ];
    expect(capPlanes, everyElement(1.0));
    expect(device.bindingViolations, isEmpty);
  });

  test('eye-dome lighting binds what its stage keeps', () {
    // Mutation: bind the block under another name, or the surface buffer
    // under another slot — a binding violation.
    final result = frame(
      const RenderSettings(eyeDome: EyeDomeLighting(strength: 0.5)),
    );
    expect(result.passes.map((FramePass p) => p.name), contains('eye dome'));
    expect(boundTo('EyeDomeInfo'), <String>{'EyeDome'});
    expect(
      <String>{
        for (final command in commands())
          if (command case RecordedTexture(:final slot, :final shader)
              when shader?.name == 'EyeDome')
            slot,
      },
      <String>{'scene_texture', 'surface_texture'},
    );
    expect(device.bindingViolations, isEmpty);
  });

  test('a cloud draws through the point stage, fogged as a splat is', () {
    // Mutation: draw the points through `Splat` — the surface buffer never
    // hears of them, and `Point` is never bound.
    final cloud = PointCloudNode(
      PointCloud(positions: Float32List.fromList(<double>[0.0, 0.0, 1.0])),
      pointSize: 4.0,
    );
    scene.add(cloud);
    renderer.renderSteps.addContributor(PointCloudContributor(cloud));
    frame(const RenderSettings());
    expect(boundTo('FogInfo'), contains('Point'));
    expect(boundTo('FogInfo'), isNot(contains('Splat')));
    expect(device.bindingViolations, isEmpty);
  });
}
