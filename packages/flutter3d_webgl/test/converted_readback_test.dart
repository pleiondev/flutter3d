/// Every colour format this context renders into reads back as what was
/// drawn, through `WebGlDevice.readback`'s converting path.
///
///     flutter test --platform chrome test/converted_readback_test.dart
///
/// A whole texture outside `readbackFormats` is converted, and a readback
/// the device accepts returns the texels or refuses. `readPixels` takes a
/// float colour buffer only as `RGBA`/`FLOAT`; asked for bytes it is an
/// `INVALID_OPERATION` that leaves the destination at zeros, and the future
/// completes with a black picture. So each format is cleared to a known
/// colour and read back here, rather than the float formats the converting
/// path happened to list.
@TestOn('browser')
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every renderable colour format reads back what was drawn', () async {
    final device = await WebGlDevice.open(
      width: 4,
      height: 4,
      sources: webGlEngineShaders,
    );
    addTearDown(device.dispose);
    final formats = <TextureFormat>[
      for (final format in TextureFormat.values)
        if (!format.isCompressed &&
            !format.isDepthOrStencil &&
            !format.isInteger &&
            !format.isSrgb &&
            !readbackFormats.contains(format) &&
            device.textureFormatSupport(format).renderable)
          format,
    ];
    // The formats `EXT_color_buffer_float` makes renderable, which this
    // backend opens only with: a filter that kept none would pass empty.
    expect(
      formats,
      containsAll(<TextureFormat>[
        TextureFormat.r16Float,
        TextureFormat.r16g16Float,
        TextureFormat.r32Float,
        TextureFormat.r32g32Float,
        TextureFormat.r11g11b10UFloat,
      ]),
    );
    final wrong = <String>[];
    for (final format in formats) {
      final target = device.createTexture(
        RenderTargetDescriptor(width: 4, height: 4, format: format),
      );
      device
          .beginRenderPass(
            RenderPassDescriptor(
              colors: <ColorTarget>[
                ColorTarget(
                  texture: target,
                  clearValue: const ClearColor(0.5, 0.25, 0.75, 1),
                ),
              ],
            ),
          )
          .submit();
      final bytes = (await device.readback(target)).buffer.asUint8List();
      // The channels the format stores, from its name; GL reads a missing
      // colour channel as zero and a missing alpha as one.
      final stored = RegExp('[rgba](?=[0-9])')
          .allMatches(format.name)
          .map((m) => m[0])
          .toSet();
      final expected = <int>[
        if (stored.contains('r')) 128 else 0,
        if (stored.contains('g')) 64 else 0,
        if (stored.contains('b')) 191 else 0,
        255,
      ];
      final centre = bytes.sublist((2 * 4 + 2) * 4, (2 * 4 + 2) * 4 + 4);
      final close = <bool>[
        for (var i = 0; i < 4; i++) (centre[i] - expected[i]).abs() <= 4,
      ].every((bool ok) => ok);
      if (!close) wrong.add('${format.name}: $centre, not $expected');
      device.releaseTexture(target);
    }
    expect(wrong, isEmpty, reason: 'read back as something else');
  });
}
