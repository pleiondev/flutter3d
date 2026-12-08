// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A fog volume marched through `VolumetricFog`: thick and tinted where it
/// stands, clear beside it, and nothing at all with none placed — `F15`,
/// 1.0.0-rc.3.
///
/// The stage's other inputs are left at what a frame with no air, no sun
/// and no lights hands it, so what comes out is the volume's alone: its
/// in-scatter in rgb and what it lets through in alpha.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/backend.dart' show uniformBlocks;

import '../flutter3d_conformance.dart';

/// Every block `VolumetricFog` declares, zeroed, as the renderer would bind
/// them, with [volumes] fog volumes in `VolumeFogInfo`: the left half of
/// the screen, one to three units along the view, red, σ two a unit.
Map<String, Map<String, Float32List>> _blocks(int volumes) {
  final blocks = <String, Map<String, Float32List>>{
    for (final MapEntry(key: block, value: members)
        in uniformBlocks['VolumetricFog']!.entries)
      block: <String, Float32List>{
        for (final MapEntry(key: name, value: layout) in members.entries)
          name: Float32List(layout.byteLength ~/ 4),
      },
  };
  final info = blocks['VolumeFogInfo']!;
  // Screen to world as the identity: a ray through (x, y) runs along +z
  // from (x, y, 0), and the eye is at the origin looking down +z.
  info['inverse_view_projection']!.setAll(0, _identity);
  // Four units of air in sixteen steps.
  info['camera']!.setAll(0, <double>[0, 0, 0, 4]);
  info['forward']!.setAll(0, <double>[0, 0, 1, 16]);
  info['sun']!.setAll(0, <double>[0, 1, 0, 0]);
  // No light but the ambient, unalbedoed, which the volume tints.
  info['sun_light']!.setAll(0, <double>[0, 0, 0, volumes.toDouble()]);
  info['ambient_light']!.setAll(0, <double>[4, 4, 4, 0]);
  // Local x = 2x + 1 (the left half), y = y / 2 (all of it), z = z − 2
  // (one to three units out).
  info['volume_rows']!.setAll(0, <double>[
    2, 0, 0, 1, //
    0, 0.5, 0, 0,
    0, 0, 1, -2,
  ]);
  info['volume_medium']!.setAll(0, <double>[1, 0, 0, 2]);
  return blocks;
}

/// The identity, column by column, as a block's matrix is laid out.
const List<double> _identity = <double>[
  1, 0, 0, 0, //
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
];

/// A fog volume over the left half of a frame, drawn through
/// `VolumetricFog` and read back: the left lets little through and glows
/// red, the right is clear air; with the count at nought both are.
Future<void> checkFogVolumeMarches(GraphicsDevice device) async {
  final vertex = device.shaders['FullscreenVertex'];
  final fragment = device.shaders['VolumetricFog'];
  require(
    vertex != null && fragment != null,
    'the full-screen and VolumetricFog stages are missing from the bundle',
  );

  const width = 8;
  const height = 2;
  // Every texture the stage samples, black: no surface (the march runs its
  // whole distance), no shadow, no lights, no noise.
  final black = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData(4),
  );
  final white = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData.sublistView(Uint8List.fromList(<int>[255, 255, 255, 255])),
  );
  final target = device.createTexture(
    const RenderTargetDescriptor(
      width: width,
      height: height,
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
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
    PipelineDescriptor(vertex: vertex!, fragment: fragment!),
  );

  Future<Uint8List> draw(int volumes) async {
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
    for (final name in <String>[
      'surface_texture',
      'shadow_texture',
      'light_list_texture',
      'blue_noise_texture',
    ]) {
      pass.bindTexture(
        fragment,
        name,
        black,
        sampler: SamplerDescriptor.nearestClamp,
      );
    }
    for (final name in <String>[
      'point_shadow_texture',
      'point_shadow_static_texture',
    ]) {
      pass.bindTexture(
        fragment,
        name,
        white,
        sampler: SamplerDescriptor.nearestClamp,
      );
    }
    for (final MapEntry(key: block, value: members) in _blocks(
      volumes,
    ).entries) {
      pass.bindUniformBlock(fragment, block, members);
    }
    pass
      ..bindVertexData(ByteData.sublistView(triangle), 3)
      ..bindIndexData(ByteData.sublistView(indices), IndexType.int16, 3)
      ..draw();
    pass.submit();
    return (await device.readback(target)).buffer.asUint8List();
  }

  try {
    final fogged = await draw(1);
    final clear = await draw(0);
    // The red the ambient scatters off the volume: its four units' worth
    // over 4π, times what the volume catches of it.
    final glow = (4.0 / (4.0 * math.pi) * (1.0 - math.exp(-4.0)) * 255.0)
        .round();
    for (var row = 0; row < height; row++) {
      for (var x = 0; x < width; x++) {
        final at = (row * width + x) * 4;
        final left = x < width ~/ 2;
        final got = fogged.sublist(at, at + 4);
        require(
          left
              ? got[3] < 40 && (got[0] - glow).abs() <= 24 && got[1] < 8
              : got[3] > 250 && got[0] < 8,
          'column $x of the march came back $got: '
          '${left ? 'inside the volume it should let little through '
                    '(alpha under 40) and glow red near $glow' : 'beside the volume the air is clear (alpha 255, no red)'}; '
          'the volume rows, the medium or the count in sun_light.w are not '
          'read as VolumeFogInfo lays them out',
        );
        final none = clear.sublist(at, at + 4);
        require(
          none[3] > 250 && none[0] < 8,
          'column $x came back $none with no volume placed, where the march '
          'of empty air lets everything through',
        );
      }
    }
  } finally {
    black.dispose();
    white.dispose();
    target.dispose();
  }
}
