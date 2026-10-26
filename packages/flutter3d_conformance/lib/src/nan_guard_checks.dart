/// One NaN or infinite pixel in the HDR frame stays where it is: the bloom's
/// first step and the depth of field's gather leave it out rather than
/// spread it — since 1.0.0-rc.3.
///
/// **Why it is a conformance check and not a golden.** The guard is a
/// comparison in the stage (`c != c`, `abs(c) > 3e38`), and a driver that
/// folds a comparison with itself away under fast arithmetic would take it
/// out without a word; only drawing it on each backend says the backend kept
/// it. Both checks draw a grey source with one NaN and one infinite texel
/// into an eight-bit target and require the grey everywhere. A NaN written
/// to an eight-bit target comes back as nought on one backend and as full
/// on another (the software rasteriser clamps it to one), and the grey is
/// neither, so the pixels the bad texel reached fail either way without the
/// guard; an infinity averaged with anything is a NaN or an infinity.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/backend.dart' show uniformBlocks;

import '../flutter3d_conformance.dart';

const int _size = 8;

/// An [_size]-square rgba32f picture of grey 0.5, opaque, with a NaN at
/// [nan] and a positive infinity at [inf], each as (x, y).
ByteData _greyWithBadTexels({
  required (int, int) nan,
  required (int, int) inf,
}) {
  final pixels = Float32List(_size * _size * 4);
  for (var i = 0; i < _size * _size; i++) {
    pixels
      ..[i * 4] = 0.5
      ..[i * 4 + 1] = 0.5
      ..[i * 4 + 2] = 0.5
      ..[i * 4 + 3] = 1.0;
  }
  void put((int, int) at, double value) {
    final (x, y) = at;
    final i = (y * _size + x) * 4;
    pixels
      ..[i] = value
      ..[i + 1] = value
      ..[i + 2] = value;
  }

  put(nan, double.nan);
  put(inf, double.infinity);
  return ByteData.sublistView(pixels);
}

/// Every block [stage] declares, zeroed, with [set] laid over them.
Map<String, Map<String, Float32List>> _blocks(
  String stage,
  Map<String, Map<String, List<double>>> set,
) => <String, Map<String, Float32List>>{
  for (final MapEntry(key: block, value: members)
      in uniformBlocks[stage]!.entries)
    block: <String, Float32List>{
      for (final MapEntry(key: name, value: layout) in members.entries)
        name: Float32List(layout.byteLength ~/ 4)
          ..setAll(0, set[block]?[name] ?? const <double>[]),
    },
};

/// The pieces both checks share: the float source, the black stand-in for
/// what they do not read, and a full-screen draw of [fragment] into an
/// eight-bit target [width] by [height], read back.
final class _Draw {
  _Draw(this.device, ByteData source)
    : source = device.createTextureFromPixels(
        width: _size,
        height: _size,
        format: TextureFormat.r32g32b32a32Float,
        pixels: source,
      ),
      black = device.createTextureFromPixels(
        width: 1,
        height: 1,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: ByteData(4),
      );

  final GraphicsDevice device;
  final TextureHandle source;
  final TextureHandle black;

  Future<Uint8List> run(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    required int width,
    required int height,
    required Map<String, TextureHandle> textures,
    required Map<String, Map<String, Float32List>> blocks,
  }) async {
    final target = device.createTexture(
      RenderTargetDescriptor(
        width: width,
        height: height,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    try {
      final flip = device.framebufferOrigin == FramebufferOrigin.bottomLeft;
      final top = flip ? 2.0 : -1.0;
      final bottom = flip ? 0.0 : 1.0;
      final triangle = Float32List.fromList(<double>[
        -1, -1, 0, bottom, //
        3, -1, 2, bottom, //
        -1, 3, 0, top, //
      ]);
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
        ..bindPipeline(
          device.createPipelineFrom(
            PipelineDescriptor(vertex: vertex, fragment: fragment),
          ),
        );
      for (final MapEntry(key: name, value: texture) in textures.entries) {
        pass.bindTexture(
          fragment,
          name,
          texture,
          sampler: SamplerDescriptor.nearestClamp,
        );
      }
      for (final MapEntry(key: block, value: members) in blocks.entries) {
        pass.bindUniformBlock(fragment, block, members);
      }
      pass
        ..bindVertexData(ByteData.sublistView(triangle), 3)
        ..bindIndexData(
          ByteData.sublistView(Uint16List.fromList(<int>[0, 1, 2])),
          IndexType.int16,
          3,
        )
        ..draw()
        ..submit();
      return (await device.readback(target)).buffer.asUint8List();
    } finally {
      target.dispose();
    }
  }

  void dispose() {
    source.dispose();
    black.dispose();
  }
}

/// The stages [names], or a failure naming the ones the bundle lacks; and a
/// decline on a device that cannot sample the float source.
List<ShaderHandle> _stages(GraphicsDevice device, List<String> names) {
  if (!device.textureFormatSupport(TextureFormat.r32g32b32a32Float).sampled) {
    decline(device, 'samples no rgba32f texture, so cannot hold a NaN texel');
  }
  final stages = <ShaderHandle>[
    for (final name in names) ?device.shaders[name],
  ];
  require(
    stages.length == names.length,
    'the ${names.join(' and ')} stages are missing from the bundle',
  );
  return stages;
}

/// [read]'s pixels whose red is not within [tolerance] of [want], as
/// `(x, y) = red`, at most eight of them.
List<String> _off(
  Uint8List read,
  int width,
  int Function(int x, int y) want, {
  int tolerance = 6,
}) => <String>[
  for (var i = 0; i < read.length ~/ 4; i++)
    if ((read[i * 4] - want(i % width, i ~/ width)).abs() > tolerance)
      '(${i % width}, ${i ~/ width}) = ${read[i * 4]} not ${want(i % width, i ~/ width)}',
].take(8).toList();

/// `BloomThreshold`, the bloom chain's first step, over grey with a NaN and
/// an infinity: every pixel of the half-size result is the grey's, and the
/// two whose quads held a bad texel are the quad's other three, weighted.
Future<void> checkBloomLeavesNonFiniteOut(GraphicsDevice device) async {
  final [vertex, fragment] = _stages(device, <String>[
    'FullscreenVertex',
    'BloomThreshold',
  ]);
  // Texel (2, 2) lands in the quad of half-size pixel (1, 1), and (2, 5) in
  // that of (1, 2): each step down reads the four texel centres around its
  // own, so nearest sampling picks each one unambiguously. The two pixels
  // are each other's mirror across the middle row, so a backend whose
  // readback or sampling runs bottom up expects the same pixels.
  final draw = _Draw(device, _greyWithBadTexels(nan: (2, 2), inf: (2, 5)));
  try {
    for (final firefly in <bool>[false, true]) {
      final read = await draw.run(
        vertex,
        fragment,
        width: _size ~/ 2,
        height: _size ~/ 2,
        textures: <String, TextureHandle>{'source_texture': draw.source},
        blocks: _blocks('BloomThreshold', <String, Map<String, List<double>>>{
          'BloomInfo': <String, List<double>>{
            // The source's texel, and a threshold of nought: all of the grey
            // passes.
            'params': <double>[1.0 / _size, 1.0 / _size, 0.0, 1e-4],
            'tint': <double>[if (firefly) 1.0 else 0.0, 0.0, 0.0, 0.0],
          },
        }),
      );
      // A quad of grey 0.5 passes as 0.5. With one texel left out as black,
      // Karis's weights (1 / (1 + luma)) make three greys of weight two
      // thirds against a black of weight one a third of a unit, and the
      // plain average of firefly suppression three eighths.
      final bad = firefly ? (0.375 * 255).round() : (255 / 3).round();
      final off = _off(
        read,
        _size ~/ 2,
        (x, y) => x == 1 && (y == 1 || y == 2) ? bad : 128,
      );
      require(
        off.isEmpty,
        'BloomThreshold${firefly ? ' with firefly suppression' : ''} spread '
        'a NaN or an infinity: ${off.join(', ')}. The stage reads each tap '
        'through Finite(), a comparison of the colour with itself and with '
        '3e38; a compiler that folds `c != c` to false under fast arithmetic '
        'takes the guard out',
      );
    }
  } finally {
    draw.dispose();
  }
}

/// `DepthOfField`'s gather over grey with a NaN and an infinity, every
/// pixel blurred two texels: every pixel comes back grey, the two bad ones
/// among them, which take their neighbours' colour.
Future<void> checkDepthOfFieldLeavesNonFiniteOut(GraphicsDevice device) async {
  final [vertex, fragment] = _stages(device, <String>[
    'FullscreenVertex',
    'DepthOfField',
  ]);
  final draw = _Draw(device, _greyWithBadTexels(nan: (4, 4), inf: (1, 6)));
  try {
    final read = await draw.run(
      vertex,
      fragment,
      width: _size,
      height: _size,
      textures: <String, TextureHandle>{
        'scene_texture': draw.source,
        // Depth nought everywhere, drawn nothing: the circle is the lens's
        // largest, clamped to two texels by `params.z`.
        'surface_texture': draw.black,
        'coc_tile_texture': draw.black,
      },
      blocks: _blocks('DepthOfField', <String, Map<String, List<double>>>{
        'DofInfo': <String, List<double>>{
          // Focused at two metres through a 50 mm lens at f/1.4, sixteen taps.
          'lens': <double>[2.0, 0.05, 1.4, 16.0],
          // A texel, two texels of circle at most, and enough texels a metre
          // of sensor that the circle always reaches its most.
          'params': <double>[1.0 / _size, 1.0 / _size, 2.0, 1e6],
        },
      }),
    );
    final off = _off(read, _size, (_, _) => 128);
    require(
      off.isEmpty,
      'DepthOfField spread a NaN or an infinity across its gather: '
      '${off.join(', ')}. A non-finite tap is left out of the average and a '
      'non-finite centre weighs nothing; a compiler that folds `c != c` to '
      'false under fast arithmetic takes the guard out',
    );
  } finally {
    draw.dispose();
  }
}
