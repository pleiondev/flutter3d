/// A universal-block KTX2 lands on RGBA8, on purpose, on a device that
/// samples no block format, as Impeller on Vulkan answers on Flutter 3.47.
///
///     dart test test/engine/universal_target_test.dart
///
/// **The 3.47 case.** Impeller's Vulkan context on Flutter 3.47 never asks
/// the driver for the compression features, so flutter_gpu answers no for
/// ETC2, ASTC and BC on every Android phone (flutter/flutter#189303, fixed in
/// 3.50), and `GpuRenderBackend.textureFormatSupport` answers none for each
/// block format rather than trying an allocation. A file of universal
/// blocks is then transcoded to RGBA8, four bytes a texel, which is the
/// memory a phone pays for it there. On 3.50 the same code picks ASTC or
/// ETC2 with no change: this holds the choice to the device's answer, and
/// to nothing else.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show TextureFormat, TextureFormatCompression;
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

/// A device that samples every uncompressed format and no block format.
FakeBackend _noBlocks() => FakeBackend(
  unsupportedFormats: <TextureFormat>{
    for (final format in TextureFormat.values)
      if (format.isCompressed) format,
  },
);

void main() {
  test('no block format sampled: RGBA8, with alpha and without', () {
    // Mutation: prefer a block format whatever the device answers, and a
    // 3.47 Vulkan phone is handed ASTC blocks it cannot sample.
    final device = _noBlocks();
    expect(
      chooseUniversalTarget(device, hasAlpha: false),
      UniversalTarget.rgba8,
    );
    expect(
      chooseUniversalTarget(device, hasAlpha: true),
      UniversalTarget.rgba8,
    );
  });

  test('a block format the device samples is taken before RGBA8', () {
    // The 3.50 half: the same choice, on a device that answers yes for
    // ASTC and ETC2 but not BC, lands on ASTC.
    final device = FakeBackend(
      unsupportedFormats: <TextureFormat>{
        for (final format in TextureFormat.values)
          if (format.isCompressed && format.name.startsWith('bc')) format,
      },
    );
    expect(
      chooseUniversalTarget(device, hasAlpha: false),
      UniversalTarget.astc4x4,
    );
  });
}
