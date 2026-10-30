/// The post stages rc.3 brought back, each drawn alone through the HAL and
/// read back — 1.0.0-rc.3: the occlusion's depth chain keeps the nearest
/// drawn depth, the fog lies over the sky and nothing else, and SMAA's
/// diagonal search gives a stair edge its share.
///
/// Each stage is handed only what it reads, in eight-bit textures a device
/// reads back, so the numbers that come out are the stage's arithmetic and
/// nothing a renderer chose.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import '../flutter3d_conformance.dart';

/// Draws [fragment] over [target] with the shared full-screen vertex stage,
/// [textures] bound nearest and [blocks] bound as given, and reads it back.
Future<Uint8List> _drawFullscreen(
  GraphicsDevice device, {
  required String fragment,
  required TextureHandle target,
  required Map<String, TextureHandle> textures,
  required Map<String, Map<String, Float32List>> blocks,
}) async {
  final vertex = device.shaders['FullscreenVertex'];
  final stage = device.shaders[fragment];
  require(
    vertex != null && stage != null,
    'the full-screen and $fragment stages are missing from the bundle',
  );
  final flip = device.framebufferOrigin == FramebufferOrigin.bottomLeft;
  final top = flip ? 2.0 : -1.0;
  final bottom = flip ? 0.0 : 1.0;
  final triangle = Float32List.fromList(<double>[
    -1, -1, 0, bottom, //
    3, -1, 2, bottom, //
    -1, 3, 0, top, //
  ]);
  final indices = Uint16List.fromList(<int>[0, 1, 2]);
  final pipeline = device.createPipelineFrom(
    PipelineDescriptor(vertex: vertex!, fragment: stage!),
  );
  final pass = device.beginRenderPass(
    RenderPassDescriptor(
      colors: <ColorTarget>[
        ColorTarget(
          texture: target,
          loadAction: LoadAction.clear,
          clearValue: ClearColor.transparentBlack,
        ),
      ],
    ),
  );
  pass
    ..setPrimitiveType(PrimitiveType.triangle)
    ..setCullMode(CullMode.none)
    ..bindPipeline(pipeline);
  for (final MapEntry(key: name, value: texture) in textures.entries) {
    pass.bindTexture(
      stage,
      name,
      texture,
      sampler: SamplerDescriptor.nearestClamp,
    );
  }
  for (final MapEntry(key: block, value: members) in blocks.entries) {
    pass.bindUniformBlock(stage, block, members);
  }
  pass
    ..bindVertexData(ByteData.sublistView(triangle), 3)
    ..bindIndexData(ByteData.sublistView(indices), IndexType.int16, 3)
    ..draw();
  pass.submit();
  return (await device.readback(target)).buffer.asUint8List();
}

TextureHandle _pixels(
  GraphicsDevice device,
  int width,
  int height,
  List<int> rgba,
) => device.createTextureFromPixels(
  width: width,
  height: height,
  format: TextureFormat.r8g8b8a8UNormInt,
  pixels: ByteData.sublistView(Uint8List.fromList(rgba)),
);

TextureHandle _target(GraphicsDevice device, int width, int height) =>
    device.createTexture(
      RenderTargetDescriptor(
        width: width,
        height: height,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );

/// The identity, column by column, as a block's matrix is laid out.
final Float32List _identity = Float32List.fromList(<double>[
  1, 0, 0, 0, //
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);

/// `AoDepthMip` over a four by two level: each texel of the two by one it
/// draws is the nearest drawn depth of the two by two under it, a nought
/// (nothing drawn) left out — 64 of {0, 128, 64, 0}, 192 of {192, 255, 0,
/// 0} — and every channel carries it.
Future<void> checkAoDepthMipKeepsNearest(GraphicsDevice device) async {
  int depth(int x, int y) => const <List<int>>[
    <int>[0, 128, 192, 255],
    <int>[64, 0, 0, 0],
  ][y][x];
  final source = _pixels(device, 4, 2, <int>[
    for (var y = 0; y < 2; y++)
      for (var x = 0; x < 4; x++) ...<int>[0, 0, 0, depth(x, y)],
  ]);
  final target = _target(device, 2, 1);
  try {
    final got = await _drawFullscreen(
      device,
      fragment: 'AoDepthMip',
      target: target,
      textures: <String, TextureHandle>{'source_texture': source},
      blocks: <String, Map<String, Float32List>>{
        'AoDepthInfo': <String, Float32List>{
          'params': Float32List.fromList(<double>[0.25, 0.5, 0, 0]),
        },
      },
    );
    for (final (x, want) in <(int, int)>[(0, 64), (1, 192)]) {
      final texel = got.sublist(x * 4, x * 4 + 4);
      require(
        texel.every((channel) => (channel - want).abs() <= 1),
        'texel $x of the depth chain came back $texel, where the nearest '
        'drawn depth under it is $want in every channel: the stage takes '
        'the mean, counts a nought as a depth, or reads the wrong texels',
      );
    }
  } finally {
    source.dispose();
    target.dispose();
  }
}

/// `FogSky` over a red picture whose left texel is sky and right texel a
/// surface, looking level: the whole blend at the horizon takes the sky to
/// the fog's blue and leaves the surface red.
Future<void> checkFogSkyTakesOnlyTheSky(GraphicsDevice device) async {
  final scene = _pixels(device, 2, 1, <int>[255, 0, 0, 255, 255, 0, 0, 255]);
  final surface = _pixels(device, 2, 1, <int>[0, 0, 0, 0, 0, 0, 0, 255]);
  final target = _target(device, 2, 1);
  try {
    final got = await _drawFullscreen(
      device,
      fragment: 'FogSky',
      target: target,
      textures: <String, TextureHandle>{
        'scene_texture': scene,
        'surface_texture': surface,
      },
      blocks: <String, Map<String, Float32List>>{
        // Screen to world as the identity: every ray runs along +z, level.
        'FogSkyInfo': <String, Float32List>{
          'inverse_view_projection': _identity,
          'fog': Float32List.fromList(<double>[0, 0, 1, 1]),
        },
      },
    );
    final sky = got.sublist(0, 4);
    final ground = got.sublist(4, 8);
    require(
      sky[0] < 4 && sky[2] > 251,
      'the sky texel came back $sky, where a level ray under the whole '
      'blend takes the fog\'s blue',
    );
    require(
      ground[0] > 251 && ground[2] < 4,
      'the surface texel came back $ground, where the fog over the sky '
      'leaves every drawn surface as the scene had it',
    );
  } finally {
    scene.dispose();
    surface.dispose();
    target.dispose();
  }
}

/// `SmaaWeights` over a falling stair of five one-pixel steps, with no area
/// table to look anything up in: with the diagonal search on, a left edge
/// and a top edge in the middle of the stair take an eighth each side; with
/// it off, the table's nought.
Future<void> checkSmaaDiagonalTakesTheStair(GraphicsDevice device) async {
  const size = 8;
  // Steps one to five, each a left edge at (i, i) and a top edge at
  // (i, i + 1), ending clear of the border so neither end has a double
  // step: the line runs through the steps' midpoints.
  bool left(int x, int y) => x == y && x >= 1 && x <= 5;
  bool top(int x, int y) => y == x + 1 && x >= 1 && x <= 5;
  final edges = _pixels(device, size, size, <int>[
    for (var y = 0; y < size; y++)
      for (var x = 0; x < size; x++) ...<int>[
        left(x, y) ? 255 : 0,
        top(x, y) ? 255 : 0,
        0,
        255,
      ],
  ]);
  final area = _pixels(device, 1, 1, <int>[0, 0, 0, 0]);
  final target = _target(device, size, size);
  Future<Uint8List> draw(double diagonal) => _drawFullscreen(
    device,
    fragment: 'SmaaWeights',
    target: target,
    textures: <String, TextureHandle>{
      'edges_texture': edges,
      'area_texture': area,
    },
    blocks: <String, Map<String, Float32List>>{
      'SmaaInfo': <String, Float32List>{
        'params': Float32List.fromList(<double>[1 / size, 1 / size, 0.1, 2]),
        'search': Float32List.fromList(<double>[32, diagonal, 0, 0]),
      },
    },
  );
  try {
    final searched = await draw(8);
    final orthogonal = await draw(0);
    final share = (0.125 * 255).round();
    final leftAt = (3 * size + 3) * 4;
    final topAt = (4 * size + 3) * 4;
    final leftShares = searched.sublist(leftAt + 2, leftAt + 4);
    final topShares = searched.sublist(topAt, topAt + 2);
    require(
      leftShares.every((s) => (s - share).abs() <= 2) &&
          topShares.every((s) => (s - share).abs() <= 2),
      'a stair edge came back with shares $leftShares (left) and '
      '$topShares (top), where a run of one-pixel steps with no double step '
      'at either end gives an eighth, $share, each side',
    );
    require(
      orthogonal[leftAt + 2] < 2 && orthogonal[topAt] < 2,
      'with the diagonal search off the stair took '
      '${orthogonal.sublist(leftAt, leftAt + 4)}, where the empty area '
      'table gives nought: search.y is read when it is nought',
    );
  } finally {
    edges.dispose();
    area.dispose();
    target.dispose();
  }
}
