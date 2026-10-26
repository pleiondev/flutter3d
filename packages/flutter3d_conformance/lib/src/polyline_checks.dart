/// The patterned polyline stage, `PolylinePatterned`, drawn behind
/// `PolylineVertex`.
///
/// A patterned route is the one place a stage cuts a line by the distance the
/// vertex stage passes it, measured in the world rather than on the screen,
/// and the one fragment stage that shares the vertex stage's `MaterialParams`
/// block. Both are things a backend can get wrong without a crash: a
/// varying that arrives at another location reads the side of the band as
/// the distance and draws it solid, and a block packed against the other
/// stage's layout reads the viewport as the pattern.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

import '../flutter3d_conformance.dart';

const int _width = 16;
const int _height = 4;

/// A band across the frame through `PolylineVertex`/`PolylinePatterned`, two
/// units long and cut into quarters, draws its segments where the distance
/// says and leaves the clear colour in the gaps; run on by a quarter, the
/// two change places.
///
/// The line runs from the left edge to the right through the middle of a
/// 16 × 4 target, with the identity for every matrix, so its distance is
/// two at the right edge and each pixel column is an eighth of it: two
/// columns a segment, two a gap. The stage's `FragInfo` is left unset, so a
/// segment is black or white by how a backend fills a block it was handed no
/// members of, and the clear is red: a segment is any pixel that is not the
/// clear.
///
/// Mutations watched go red:
///
///  * `PolylinePatternedShader` in `cpu_shaders_polyline.dart` comparing
///    against the gap rather than the segment — columns 0 and 1 come out red;
///  * the same reading the flow without the time in `pattern.w` — the run-on
///    pattern is the still one.
Future<void> checkPolylinePatternedCutsGaps(GraphicsDevice device) async {
  final vertex = device.shaders['PolylineVertex'];
  final fragment = device.shaders['PolylinePatterned'];
  require(
    vertex != null && fragment != null,
    'the PolylineVertex or PolylinePatterned stages are missing, so a '
    'patterned line cannot be asked about at all',
  );

  final white = ByteData(4)
    ..setUint8(0, 255)
    ..setUint8(1, 255)
    ..setUint8(2, 255)
    ..setUint8(3, 255);
  final albedo = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: white,
  );

  Future<List<bool>> drawn({required double time}) async {
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: _width,
        height: _height,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    final identity = Float32List.fromList(Matrix4.identity().storage);
    final params = <String, Float32List>{
      'viewport': Float32List.fromList(<double>[
        _width.toDouble(),
        _height.toDouble(),
        0,
        0,
      ]),
      // A quarter segment, a quarter gap, running a quarter a second.
      'pattern': Float32List.fromList(<double>[0.25, 0.25, 0.25, time]),
    };
    final pass = device.beginRenderPass(
      RenderPassDescriptor(
        colors: <ColorTarget>[
          ColorTarget(
            texture: target,
            loadAction: LoadAction.clear,
            clearValue: const ClearColor(1, 0, 0, 1),
          ),
        ],
      ),
    );
    pass
      ..setPrimitiveType(PrimitiveType.triangle)
      ..setCullMode(CullMode.none)
      ..setBlend(null)
      ..bindPipeline(
        device.createPipelineFrom(
          PipelineDescriptor(vertex: vertex!, fragment: fragment!),
        ),
      )
      ..bindUniformBlock(vertex, 'FrameInfo', <String, Float32List>{
        'mvp': identity,
        'model': identity,
        'normal_matrix': identity,
      })
      ..bindUniformBlock(vertex, 'MaterialParams', params)
      ..bindUniformBlock(fragment, 'MaterialParams', params)
      ..bindUniformBlock(fragment, 'FragInfo', <String, Float32List>{})
      ..bindUniformBlock(fragment, 'FogInfo', <String, Float32List>{})
      ..bindTexture(fragment, 'base_color_texture', albedo)
      ..bindVertexData(ByteData.sublistView(_band), 4)
      ..bindIndexData(
        ByteData.sublistView(Uint16List.fromList(<int>[0, 1, 2, 1, 3, 2])),
        IndexType.int16,
        6,
      )
      ..draw();
    pass.submit();
    final bytes = (await device.readback(target)).buffer.asUint8List();
    final row = (_height ~/ 2) * _width;
    // Drawn is anything but the clear's red.
    bool drawn(int at) => bytes[at] < 128 || bytes[at + 1] >= 128;
    return <bool>[for (var x = 0; x < _width; x++) drawn((row + x) * 4)];
  }

  String pattern(List<bool> segments) =>
      segments.map((drawn) => drawn ? '-' : ' ').join();
  const still = '--  --  --  --  ';
  const runOn = '  --  --  --  --';

  final atRest = pattern(await drawn(time: 0));
  require(
    atRest == still,
    'a patterned line a quarter on and a quarter off drew "$atRest" across its '
    'sixteen columns where "$still" was expected (a segment is "-"). The stage '
    'cuts by the distance PolylineVertex passes in the texcoord\'s x; a line '
    'drawn solid has lost it, and one cut elsewhere reads its block at '
    'another layout than the vertex stage\'s.',
  );
  final flowed = pattern(await drawn(time: 1));
  require(
    flowed == runOn,
    'a second on at a quarter a second, the segments drew "$flowed" where '
    '"$runOn" was expected: the pattern runs by the time in pattern.w.',
  );
}

/// The band, two points a side: x from -1 to 1 through the middle of clip
/// space, the distance along it in the texcoord's x, the neighbour before in
/// the normal, the one after in the tangent's xyz and the signed half width
/// in pixels in its w — `buildPolyline`'s layout.
final Float32List _band = Float32List.fromList(<double>[
  // position     before (normal) texcoord  after, half width  colour
  -1, 0, 0.5, /**/ -1, 0, 0.5, /**/ 0, 0, /**/ 1, 0, 0.5, -4, /**/ 1, 1, 1, 1,
  -1, 0, 0.5, /**/ -1, 0, 0.5, /**/ 0, 1, /**/ 1, 0, 0.5, 4, /* */ 1, 1, 1, 1,
  1, 0, 0.5, /* */ -1, 0, 0.5, /**/ 2, 0, /**/ 1, 0, 0.5, -4, /**/ 1, 1, 1, 1,
  1, 0, 0.5, /* */ -1, 0, 0.5, /**/ 2, 1, /**/ 1, 0, 0.5, 4, /* */ 1, 1, 1, 1,
]);
