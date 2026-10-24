/// The frame's two ends, error scopes and readback by level — 1.0.0-rc.3.
///
/// Written with uploads and readbacks alone, no pass and no stage, so a
/// device that computes and draws nothing (the wgpu sidecar) is held to them
/// as every other backend is. A device without what a check reads declines
/// by the feature it lacks.
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import '../flutter3d_conformance.dart';

const TextureDescriptor _square = TextureDescriptor(
  width: 4,
  height: 4,
  format: TextureFormat.r8g8b8a8UNormInt,
);

ByteData _filled(int texels, List<int> rgba) => ByteData.sublistView(
  Uint8List.fromList(<int>[for (var i = 0; i < texels; i++) ...rgba]),
);

void _requireTexels(ByteData got, List<int> rgba, String what) {
  for (var i = 0; i < got.lengthInBytes; i++) {
    require(
      got.getUint8(i) == rgba[i % 4],
      '$what: byte $i is ${got.getUint8(i)} where ${rgba[i % 4]} was '
      'written',
    );
  }
}

/// Three frames, each begun with its number and ended, each writing a
/// texture: the last frame's bytes read back, and neither end throws or
/// disturbs what the frame did.
Future<void> checkFrameEnds(GraphicsDevice device) async {
  final texture = device.createTexture(_square);
  for (var frame = 1; frame <= 3; frame++) {
    device.beginFrameWith(DeviceFrameInfo(frameId: frame));
    await device.overwriteTexture(
      texture,
      _filled(16, <int>[frame * 40, 7, 9, 255]),
    );
    device.endFrame();
  }
  _requireTexels(await device.readback(texture), <int>[
    120,
    7,
    9,
    255,
  ], 'the third frame\'s texture');
  texture.dispose();
}

/// Scopes nest and answer in order: calls the device accepts leave each
/// scope empty, a pop answers once per push, and a pop with none open is a
/// [StateError].
Future<void> checkErrorScopesAnswer(GraphicsDevice device) async {
  device
    ..pushErrorScope(DeviceErrorFilter.outOfMemory)
    ..pushErrorScope(DeviceErrorFilter.validation);
  final texture = device.createTexture(_square);
  await device.overwriteTexture(texture, _filled(16, <int>[1, 2, 3, 4]));
  await device.readback(texture);
  texture.dispose();
  final inner = await device.popErrorScope();
  require(
    inner.isEmpty,
    'a validation scope around calls the device accepted caught $inner',
  );
  final outer = await device.popErrorScope();
  require(
    outer.isEmpty,
    'an out-of-memory scope around calls the device accepted caught $outer',
  );
  try {
    await device.popErrorScope();
  } on StateError {
    return;
  }
  require(false, 'a pop with no scope open answered instead of refusing');
}

/// A texture with the two levels [describe] makes, each written its own
/// colour, read back through `readbackLevel` at [place]; declines where the
/// device cannot make, write or read it.
Future<void> _checkLevelReadsAlone(
  GraphicsDevice device, {
  required TextureDescriptor descriptor,
  required TextureCopyLocation Function(TextureHandle, int) place,
  required String what,
}) async {
  if (!device.features.has(DeviceFeature.textureWrites)) {
    decline(device, 'has no textureWrites, so cannot fill $what');
  }
  final TextureHandle texture;
  try {
    texture = device.createTexture(descriptor);
  } on UnsupportedCapabilityException catch (refused) {
    decline(device, 'makes no texture with $what: ${refused.message}');
  } on DeviceResourceException catch (refused) {
    decline(device, 'makes no texture with $what: ${refused.reason}');
  }
  try {
    const colours = <List<int>>[
      <int>[200, 10, 20, 255],
      <int>[30, 220, 40, 255],
    ];
    for (var i = 0; i < 2; i++) {
      final at = place(texture, i);
      final width = descriptor.width >> at.mipLevel;
      final height = descriptor.height >> at.mipLevel;
      device.writeTexture(
        texture,
        _filled(width * height, colours[i]),
        region: descriptor.dimension == TextureDimension.d2
            ? null
            : TextureRegion(width: width, height: height, z: at.z),
        mipLevel: at.mipLevel,
      );
    }
    for (var i = 1; i >= 0; i--) {
      final at = place(texture, i);
      final ByteData got;
      try {
        got = await device.readbackLevel(
          at,
          width: descriptor.width >> at.mipLevel,
          height: descriptor.height >> at.mipLevel,
        );
      } on UnsupportedCapabilityException catch (refused) {
        decline(device, 'reads no $what back: ${refused.message}');
      }
      require(
        got.lengthInBytes ==
            (descriptor.width >> at.mipLevel) *
                (descriptor.height >> at.mipLevel) *
                4,
        'readbackLevel of $what $i answered ${got.lengthInBytes} bytes',
      );
      _requireTexels(got, colours[i], '$what $i');
    }
  } finally {
    texture.dispose();
  }
}

/// Level one of a two-level texture reads back as level one, and level
/// zero as level zero: `readbackLevel` names a level, which `readback`
/// cannot.
Future<void> checkMipLevelReadsAlone(GraphicsDevice device) =>
    _checkLevelReadsAlone(
      device,
      descriptor: const TextureDescriptor(
        width: 8,
        height: 8,
        format: TextureFormat.r8g8b8a8UNormInt,
        mipLevelCount: 2,
      ),
      place: (TextureHandle t, int i) => TextureCopyLocation(t, mipLevel: i),
      what: 'two mip levels',
    );

/// Layer one of a two-layer array reads back as layer one.
Future<void> checkArrayLayerReadsAlone(GraphicsDevice device) {
  if (!device.features.has(DeviceFeature.textureArrays)) {
    decline(device, 'has no textureArrays');
  }
  return _checkLevelReadsAlone(
    device,
    descriptor: const TextureDescriptor(
      width: 4,
      height: 4,
      format: TextureFormat.r8g8b8a8UNormInt,
      dimension: TextureDimension.d2Array,
      depthOrArrayLayers: 2,
    ),
    place: (TextureHandle t, int i) => TextureCopyLocation(t, z: i),
    what: 'two array layers',
  );
}

/// A float target read through `readbackLevel` is refused by
/// `DeviceFeature.floatReadback` on a device without it, never answered
/// converted, which is `readback`'s answer.
Future<void> checkFloatLevelRefusedByFeature(GraphicsDevice device) async {
  if (device.features.has(DeviceFeature.floatReadback)) {
    decline(device, 'has floatReadback, so a float level is read');
  }
  final format = device.hdrColorFormat;
  if (!floatReadbackFormats.contains(format)) {
    decline(device, 'renders HDR into ${format.name}, which is not float');
  }
  final TextureHandle texture;
  try {
    texture = device.createTexture(
      RenderTargetDescriptor(width: 4, height: 4, format: format),
    );
  } on UnsupportedCapabilityException catch (refused) {
    decline(device, 'makes no ${format.name} target: ${refused.message}');
  } on DeviceResourceException catch (refused) {
    decline(device, 'makes no ${format.name} target: ${refused.reason}');
  }
  try {
    await device.readbackLevel(
      TextureCopyLocation(texture),
      width: 4,
      height: 4,
    );
  } on UnsupportedCapabilityException catch (refused) {
    require(
      refused.feature == DeviceFeature.floatReadback,
      'a float level was refused as ${refused.feature}, not floatReadback',
    );
    return;
  } finally {
    texture.dispose();
  }
  require(false, 'a float level was read without floatReadback');
}

/// The checks above, by name.
List<ConformanceCheck> get frameChecks => <ConformanceCheck>[
  ConformanceCheck(
    name: 'a frame begun with its number ends and keeps what it wrote',
    run: checkFrameEnds,
  ),
  ConformanceCheck(
    name: 'error scopes nest, answer once each, and refuse an extra pop',
    run: checkErrorScopesAnswer,
  ),
  ConformanceCheck(
    name: 'a mip level reads back on its own',
    run: checkMipLevelReadsAlone,
  ),
  ConformanceCheck(
    name: 'an array layer reads back on its own',
    run: checkArrayLayerReadsAlone,
  ),
  ConformanceCheck(
    name: 'a float level is refused by floatReadback',
    run: checkFloatLevelRefusedByFeature,
  ),
];
