/// A bundle loaded from bytes and reloaded in place, on this backend, by
/// pixel.
///
///     flutter test --platform chrome test/loaded_shaders_test.dart
///
/// **The hot-reload contract, drawn.** A look the engine never shipped is
/// compiled from a bundle's `webgl` section, a wall is drawn with it, the
/// bundle is reloaded with the look changed, the renderer drops its pipelines,
/// and the wall is drawn again in the new colour — through the same
/// `ShaderHandle`. Then the two ways a reload can go wrong: a stage that no
/// longer compiles, and a bundle that dropped a stage in use, both of which
/// leave the picture as it was.
@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show DeviceCacheLine, DeviceCaches;
import 'package:flutter3d_shaders/compile.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 32;
const int _height = 32;

/// A flat colour, in GLSL ES 3.00 as the section carries it. Both outputs
/// declared, the way the engine's own stages do, so the pipeline matches the
/// scene pass whether or not it has a surface buffer attached.
String _flat(String rgb, {bool compiles = true}) =>
    '''
#version 300 es
precision highp float;
in vec3 v_normal;
layout(location = 0) out vec4 frag_color;
layout(location = 1) out vec4 frag_surface;
void main() {
  frag_color = vec4($rgb, 1.0);
  frag_surface = vec4(0.0, 0.0, 1.0, gl_FragCoord.z);
${compiles ? '' : '  this is not GLSL;'}
}
''';

ByteData _bundle(
  Map<String, String> fragment, {
  String name = 'effects',
  Map<String, String> vertex = const <String, String>{},
}) => ShaderBundle(
  name: name,
  sdk: '',
  stages: <ShaderBundleStage>[
    for (final n in vertex.keys) ShaderBundleStage(n, fragment: false),
    for (final n in fragment.keys) ShaderBundleStage(n, fragment: true),
  ],
  sections: <String, ByteData>{
    ShaderBundle.webglSection: encodeWebGlSection(
      vertex: vertex,
      fragment: fragment,
    ),
  },
).encode();

const LightingModel _flatModel = LightingModel(
  'Flat',
  'Flat',
  usesFragInfo: false,
  usesAlbedoTexture: false,
  usesMaterialMaps: false,
  usesMetallicRoughnessMap: false,
  usesMaterialParameters: false,
);

Future<List<int>> _center(
  WebGlDevice device,
  Renderer renderer,
  Scene scene,
  CameraNode camera,
) async {
  final result = renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[
      CameraView(
        camera: camera,
        clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
      ),
    ],
    settings: const RenderSettings(tonemap: false),
  );
  final pixels = (await device.readback(result.frame)).buffer.asUint8List();
  final at = ((_height ~/ 2) * _width + _width ~/ 2) * 4;
  return <int>[pixels[at], pixels[at + 1], pixels[at + 2]];
}

void main() {
  late WebGlDevice device;

  setUp(() async {
    final made = await WebGlDevice.open(
      width: _width,
      height: _height,
      sources: webGlEngineShaders,
    );
    device = made;
  });

  tearDown(() => device.dispose());

  test('a wall drawn through a loaded look changes colour on reload', () async {
    final loaded = await device.loadShaders(
      _bundle(<String, String>{'Flat': _flat('1.0, 0.0, 1.0')}),
    );
    final handle = loaded['Flat'];
    expect(handle, isNotNull);

    final scene = Scene();
    scene.add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(40.0, 40.0, 1.0)).build(),
        ),
        RenderMaterial(name: 'wall', lighting: _flatModel),
      )..setPosition(0.0, 0.0, -8.0),
    );
    final camera = CameraNode(
      projection: const PerspectiveProjection(
        fieldOfView: 1.0,
        near: 0.1,
        far: 60.0,
      ),
    );
    camera.lookAt(Vector3(0.0, 0.0, -1.0));
    scene.add(camera);

    final renderer = Renderer.create(device: device, materials: loaded);
    final magenta = await _center(device, renderer, scene, camera);
    expect(magenta[0], greaterThan(200));
    expect(magenta[1], lessThan(60));
    expect(magenta[2], greaterThan(200));

    // The reload. Same handle, new code, and the renderer told to link
    // again. Mutation: leave out `renderer.relinkShaders()` — the cached
    // program still holds the magenta stage and the second read fails.
    loaded.refresh(
      _bundle(<String, String>{'Flat': _flat('0.0, 1.0, 0.0')}, name: 'v2'),
    );
    expect(identical(loaded['Flat'], handle), isTrue);
    expect(loaded.name, 'v2');
    // A frame between the refresh and the relink is the old picture, not a
    // missing one: the program the renderer still holds was retired, not
    // deleted. Mutation: delete it in `forgetPrograms` and this frame binds
    // a deleted program — INVALID_VALUE, no draw, the clear colour.
    expect(
      await _center(device, renderer, scene, camera),
      magenta,
      reason: 'a pipeline linked before the refresh draws the code it had',
    );
    renderer.relinkShaders();
    final green = await _center(device, renderer, scene, camera);
    expect(green[1], greaterThan(200));
    expect(green[0], lessThan(60));
    expect(green[2], lessThan(60));

    // A reload that does not compile is refused by name and changes nothing;
    // the next frame is still green.
    expect(
      () => loaded.refresh(
        _bundle(<String, String>{
          'Flat': _flat('1.0, 0.0, 0.0', compiles: false),
        }, name: 'broken'),
      ),
      throwsA(
        isA<ShaderBundleException>()
            .having((r) => r.name, 'name', 'broken')
            .having((r) => r.reason, 'reason', contains('could not compile')),
      ),
    );
    expect(loaded.name, 'v2');
    renderer.relinkShaders();
    expect(
      await _center(device, renderer, scene, camera),
      green,
      reason: 'a refused reload leaves the picture as it was',
    );

    // And one that dropped the stage in use.
    expect(
      () => loaded.refresh(
        _bundle(<String, String>{'Other': _flat('1.0, 0.0, 0.0')}),
      ),
      throwsA(
        isA<ShaderBundleException>().having(
          (r) => r.reason,
          'reason',
          contains('"Flat"'),
        ),
      ),
    );
    renderer.dispose();
  });

  test('a stage that does not compile is a ShaderCompileException', () async {
    // Under the root since 1.0, where it was a StateError that `on
    // Flutter3dException` let through: a caller reporting what the engine
    // refused catches one type on every backend, and reads which stage from
    // the field rather than out of the sentence.
    //
    // Mutation: throw the old `StateError` from `compileWebGlShader`, and
    // this fails on the type.
    final loaded = await device.loadShaders(
      _bundle(<String, String>{'Broken': _flat('1.0', compiles: false)}),
    );
    expect(
      () => loaded['Broken'],
      throwsA(
        isA<ShaderCompileException>()
            .having((e) => e.shader, 'shader', 'Broken')
            .having((e) => e.backend, 'backend', 'WebGL2')
            .having((e) => e.log, 'log', isNotEmpty)
            // Mutation: drop `diagnostics:` from the throw — a tool would
            // have the sentence and no line to point at.
            .having((e) => e.target, 'target', 'webgl')
            .having((e) => e.stage, 'stage', isNotNull)
            .having((e) => e.diagnostics, 'diagnostics', isNotEmpty),
      ),
    );
  });

  test('a pair that does not link is refused, carrying the linker\'s '
      'ShaderCompileException', () async {
    // The fragment stage reads a varying the vertex stage never writes, which
    // compiles on its own and fails only when the two are joined.
    //
    // A refusal and not a throw since 1.0: thrown, it failed every frame of a
    // renderer that drew the pair. Reported, the draws with it are skipped
    // and the rest of the frame draws.
    //
    // Mutation: let `createPipeline` rethrow, and this fails at the call;
    // throw the old `StateError` from the linker, and it fails on the cause's
    // type.
    final loaded = await device.loadShaders(
      _bundle(
        <String, String>{
          'Reads': '''
#version 300 es
precision highp float;
in vec3 v_never_written;
layout(location = 0) out vec4 frag_color;
void main() {
  frag_color = vec4(v_never_written, 1.0);
}
''',
        },
        vertex: <String, String>{
          'Writes': '''
#version 300 es
void main() {
  gl_Position = vec4(0.0, 0.0, 0.0, 1.0);
}
''',
        },
      ),
    );
    final pipeline = device.createPipeline(loaded['Writes']!, loaded['Reads']!);
    final refusal = device.pipelineRefusals.drain().single;
    expect(refusal.pipeline, 'Writes+Reads');
    expect(refusal.reason, PipelineRefusalReason.link);
    expect(
      refusal.cause,
      isA<ShaderCompileException>()
          .having((e) => e.shader, 'shader', 'Writes with Reads')
          .having((e) => e.backend, 'backend', 'WebGL2'),
    );
    // Bound, it is linked again and refused again, and a draw draws nothing
    // rather than throwing or drawing with the previous program. The
    // vertices bound for that draw are skipped with it: there is no program
    // to describe them against. Mutation: drop the `_pipelineRefused` return
    // from `bindVertexBuffer`. It throws "bind a pipeline before binding
    // vertices", which is the renderer's frame failing after all.
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: 4,
        height: 4,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    device.beginRenderPass(
        RenderPassDescriptor(
          colors: <ColorTarget>[ColorTarget(texture: target)],
        ),
      )
      ..bindPipeline(pipeline)
      ..bindVertexBuffer(
        device.uploadGeometry(ByteData(36), GeometryUsage.vertices),
        3,
      )
      ..bindVertexData(ByteData(36), 3)
      ..draw()
      ..submit();
    expect(device.pipelineRefusals.failuresOf(pipeline), 2);
    expect(device.pipelineRefusals.drain(), isEmpty);
  });

  test('the engine\'s own sources load as a bundle and link', () async {
    final bytes = ShaderBundle(
      name: 'engine',
      sdk: '',
      stages: <ShaderBundleStage>[
        for (final n in webGlEngineShaders.vertex.keys)
          ShaderBundleStage(n, fragment: false),
        for (final n in webGlEngineShaders.fragment.keys)
          ShaderBundleStage(n, fragment: true),
      ],
      sections: <String, ByteData>{
        ShaderBundle.webglSection: encodeWebGlSection(
          vertex: webGlEngineShaders.vertex,
          fragment: webGlEngineShaders.fragment,
        ),
      },
    ).encode();
    final loaded = await device.loadShaders(bytes);
    final vertex = loaded['MeshVertex'];
    final fragment = loaded['Pbr'];
    expect(vertex, isNotNull);
    expect(fragment, isNotNull);
    expect(
      identical(vertex, device.shaders['MeshVertex']),
      isFalse,
      reason: 'a loaded library compiles its own stage',
    );
    // Two libraries, one name, two handles: the program cache keys on the
    // handle and not the word, so both pairs link, and link separately.
    // All four stages are compiled before the count is taken, so it moves
    // by programs alone. Mutation: key `_programs` on names again and the
    // engine's `MeshVertex+Pbr` is handed back for the loaded pair — one
    // program, not two.
    final engineVertex = device.shaders['MeshVertex']!;
    final enginePbr = device.shaders['Pbr']!;
    final before = device.debugTrackedResourceCount;
    expect(() => device.createPipeline(vertex!, fragment!), returnsNormally);
    device.createPipeline(engineVertex, enginePbr);
    expect(
      device.debugTrackedResourceCount - before,
      2,
      reason: 'two pairs of distinct handles are two linked programs',
    );
  });

  test('a bundle with no webgl section is refused by name', () async {
    await expectLater(
      device.loadShaders(
        const ShaderBundle(
          name: 'impeller-only',
          sdk: '3.13.0',
          stages: <ShaderBundleStage>[],
        ).encode(),
      ),
      throwsA(
        isA<ShaderBundleException>()
            .having((r) => r.name, 'name', 'impeller-only')
            .having((r) => r.reason, 'reason', contains('webgl')),
      ),
    );
  });

  test('what a loaded library compiled is deleted with the device', () async {
    final loaded = await device.loadShaders(
      _bundle(<String, String>{'Flat': _flat('1.0, 0.0, 1.0')}),
    );
    final before = device.debugTrackedResourceCount;
    expect(loaded['Flat'], isNotNull);
    device.createPipeline(device.shaders['MeshVertex']!, loaded['Flat']!);
    expect(device.debugTrackedResourceCount, greaterThan(before));
    // The linked program is a cache the memory report reads. Mutation:
    // leave `DeviceCaches` out of `extensions`, and there is no line.
    final programs = device.extension<DeviceCaches>()!.lines.singleWhere(
      (DeviceCacheLine line) => line.label == 'linked programs',
    );
    expect(programs.count, greaterThanOrEqualTo(1));
    device.dispose();
    expect(device.debugTrackedResourceCount, 0);
    // A fresh one for `tearDown` to tear down, so the next test's device is
    // not this disposed one.
    device = await WebGlDevice.open(
      width: _width,
      height: _height,
      sources: webGlEngineShaders,
    );
  });
}
