/// A video frame's luma and chroma planes drawn through `VideoPlanes`:
/// known colours by BT.601 in the video range, NV12 and NV21 — 1.0.0-rc.3.
///
/// The planes are written in their own formats, a one-channel texture and a
/// two-channel one at half width, so a device without `textureWrites`, or
/// one that samples neither format, declines.
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import '../flutter3d_conformance.dart';

/// Four columns, one colour each, every row alike so where a backend puts
/// row zero does not matter: video black, video white, BT.601's red, and
/// mid luma under the red's chroma.
const List<int> _luma = <int>[16, 235, 81, 128];

/// One chroma pair under each two columns: neutral, then the red's.
const List<(int, int)> _chroma = <(int, int)>[(128, 128), (90, 240)];

/// The RGB the host's equation gives column [x], in bytes.
List<int> _expected(int x) {
  const kr = 0.299;
  const kb = 0.114;
  const kg = 1.0 - kr - kb;
  final y = (_luma[x] - 16) * 255.0 / 219.0;
  final (u, v) = _chroma[x >> 1];
  final cu = (u - 128) * 255.0 / 224.0;
  final cv = (v - 128) * 255.0 / 224.0;
  int byte(double c) => c.round().clamp(0, 255);
  return <int>[
    byte(y + 2.0 * (1.0 - kr) * cv),
    byte(y - 2.0 * kb * (1.0 - kb) / kg * cu - 2.0 * kr * (1.0 - kr) / kg * cv),
    byte(y + 2.0 * (1.0 - kb) * cu),
  ];
}

/// `VideoPlanesInfo` for BT.601 in the video range, NV21's order when
/// [vFirst].
Map<String, Float32List> _rows({required bool vFirst}) {
  const kr = 0.299;
  const kb = 0.114;
  const kg = 1.0 - kr - kb;
  const yScale = 255.0 / 219.0;
  const cScale = 255.0 / 224.0;
  const centre = 128.0 / 255.0;
  const base = -yScale * 16.0 / 255.0;
  const rv = 2.0 * (1.0 - kr) * cScale;
  const bu = 2.0 * (1.0 - kb) * cScale;
  const gu = 2.0 * kb * (1.0 - kb) / kg * cScale;
  const gv = 2.0 * kr * (1.0 - kr) / kg * cScale;
  return <String, Float32List>{
    'red': Float32List.fromList(<double>[yScale, 0, rv, base - rv * centre]),
    'green': Float32List.fromList(<double>[
      yScale,
      -gu,
      -gv,
      base + (gu + gv) * centre,
    ]),
    'blue': Float32List.fromList(<double>[yScale, bu, 0, base - bu * centre]),
    'params': Float32List.fromList(<double>[vFirst ? 1 : 0, 0, 0, 0]),
  };
}

/// The four columns drawn through `VideoPlanes` from planes in NV12's
/// order and in NV21's, each read back as the host's equation gives it.
Future<void> checkVideoPlanesConvert(GraphicsDevice device) async {
  if (!device.features.has(DeviceFeature.textureWrites)) {
    decline(device, 'has no textureWrites, so cannot fill a plane');
  }
  for (final format in <TextureFormat>[
    TextureFormat.r8UNormInt,
    TextureFormat.r8g8UNormInt,
  ]) {
    if (!device.textureFormatSupport(format).sampled) {
      decline(device, 'samples no $format plane');
    }
  }
  final vertex = device.shaders['FullscreenVertex'];
  final fragment = device.shaders['VideoPlanes'];
  require(
    vertex != null && fragment != null,
    'the full-screen and VideoPlanes stages are missing from the bundle',
  );

  const width = 4;
  const height = 2;
  const usage = TextureUsage.sampled;
  final TextureHandle luma;
  final TextureHandle chroma;
  try {
    luma = device.createTexture(
      TextureDescriptor(
        width: width,
        height: height,
        format: TextureFormat.r8UNormInt,
        usage: usage | TextureUsage.copyDestination,
      ),
    );
    chroma = device.createTexture(
      TextureDescriptor(
        width: width ~/ 2,
        height: height ~/ 2,
        format: TextureFormat.r8g8UNormInt,
        usage: usage | TextureUsage.copyDestination,
      ),
    );
  } on UnsupportedCapabilityException catch (refused) {
    decline(device, 'makes no plane texture: ${refused.message}');
  }
  final target = device.createTexture(
    const RenderTargetDescriptor(
      width: width,
      height: height,
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
  );
  device.writeTexture(
    luma,
    ByteData.sublistView(
      Uint8List.fromList(<int>[
        for (var row = 0; row < height; row++) ..._luma,
      ]),
    ),
  );

  // The full-screen triangle, its uv laid the way the renderer lays it for
  // where this backend puts row zero.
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

  try {
    for (final vFirst in <bool>[false, true]) {
      device.writeTexture(
        chroma,
        ByteData.sublistView(
          Uint8List.fromList(<int>[
            for (final (u, v) in _chroma)
              ...(vFirst ? <int>[v, u] : <int>[u, v]),
          ]),
        ),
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
        ..bindPipeline(pipeline)
        ..bindTexture(
          fragment,
          'luma_texture',
          luma,
          sampler: SamplerDescriptor.nearestClamp,
        )
        ..bindTexture(
          fragment,
          'chroma_texture',
          chroma,
          sampler: SamplerDescriptor.nearestClamp,
        )
        ..bindUniformBlock(fragment, 'VideoPlanesInfo', _rows(vFirst: vFirst))
        ..bindVertexData(ByteData.sublistView(triangle), 3)
        ..bindIndexData(ByteData.sublistView(indices), IndexType.int16, 3)
        ..draw();
      pass.submit();

      final bytes = (await device.readback(target)).buffer.asUint8List();
      for (var row = 0; row < height; row++) {
        for (var x = 0; x < width; x++) {
          final at = (row * width + x) * 4;
          final got = bytes.sublist(at, at + 3);
          final want = _expected(x);
          for (var c = 0; c < 3; c++) {
            require(
              (got[c] - want[c]).abs() <= 3,
              'column $x of a frame in ${vFirst ? 'NV21' : 'NV12'} order came '
              'back $got where BT.601 in the video range gives $want: the '
              'planes are read by the wrong channel, the wrong texel, or the '
              'rows of VideoPlanesInfo are not applied as written',
            );
          }
        }
      }
    }
  } finally {
    luma.dispose();
    chroma.dispose();
    target.dispose();
  }
}
