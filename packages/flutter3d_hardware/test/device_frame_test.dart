/// The frame's two ends, scopes for late errors and readback by level, as a
/// device inherits them and as the wrappers forward them — 1.0.0-rc.3.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/backend.dart' show wrapStorageBuffer;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_hardware/trace.dart';
import 'package:test/test.dart';

/// Overrides only [beginFrame], counting it.
final class _CountingDevice extends GraphicsDevice {
  int begun = 0;

  @override
  void beginFrame() => begun++;

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} has no default body');
}

DeviceError _error(DeviceErrorKind kind, String operation) => DeviceError(
  kind: kind,
  operation: operation,
  message: 'refused',
  exception: DeviceResourceException(
    operation: operation,
    backend: 'test',
    reason: 'refused',
  ),
);

Matcher _refuses(DeviceFeature feature) => throwsA(
  isA<UnsupportedCapabilityException>().having(
    (UnsupportedCapabilityException e) => e.feature,
    'feature',
    feature,
  ),
);

/// A fake that makes textures of any level count and array layers, and with
/// [copies] copies a texture into a buffer and reads the buffer back.
FakeBackend _fake({bool copies = false}) => FakeBackend(
  compute: copies,
  extraFeatures: <DeviceFeature>[
    DeviceFeature.textureWrites,
    DeviceFeature.textureArrays,
    if (copies) DeviceFeature.bufferTextureCopy,
  ],
);

void main() {
  group('the frame', () {
    test('beginFrameWith calls beginFrame by default', () {
      // Mutation: give the default an empty body, and a backend written
      // against rc.2 stops rotating its per-frame state under a renderer
      // that calls the new member.
      final device = _CountingDevice()
        ..beginFrameWith(const DeviceFrameInfo(frameId: 7));
      expect(device.begun, 1);
    });

    test('endFrame does nothing by default', () {
      final device = _CountingDevice()..endFrame();
      expect(device.begun, 0);
    });

    test('readBuffer refuses by buffers, not compute, by default', () {
      // Mutation: refuse by `DeviceFeature.compute`, as before rc.2, and a
      // backend with storage buffers and no compute, WebGL2 reading a
      // buffer back, is told it lacks compute.
      final buffer = wrapStorageBuffer(backend: Object(), lengthInBytes: 16);
      expect(
        _CountingDevice().readBuffer(buffer),
        _refuses(DeviceFeature.buffers),
      );
    });

    test('a frame info is a value', () {
      const at = Duration(milliseconds: 16);
      expect(
        const DeviceFrameInfo(frameId: 3, targetPresentTime: at),
        const DeviceFrameInfo(frameId: 3, targetPresentTime: at),
      );
      expect(
        const DeviceFrameInfo(frameId: 3),
        isNot(const DeviceFrameInfo(frameId: 4)),
      );
    });

    test('the mask and the recorder hand both ends to the device', () {
      // Mutation: drop either override, and the wrapper answers the base
      // class's default — the info lost, the end never told.
      final fake = FakeBackend();
      MaskedDevice(fake, disabledFeatures: const <DeviceFeature>{})
        ..beginFrameWith(const DeviceFrameInfo(frameId: 1))
        ..endFrame();
      final recorder = RecordingDevice(fake)
        ..beginFrameWith(const DeviceFrameInfo(frameId: 2))
        ..endFrame();
      expect(fake.frameInfos.map((DeviceFrameInfo f) => f.frameId), <int>[
        1,
        2,
      ]);
      expect(fake.frames, 2);
      expect(fake.endedFrames, 2);
      expect(recorder.events.whereType<TraceBeginFrame>(), hasLength(1));
      expect(recorder.unrecorded, isEmpty);
    });
  });

  group('errors', () {
    test('an error names its subject when the backend knows it', () {
      expect(_error(DeviceErrorKind.validation, 'draw').subject, isNull);
      final texture = Object();
      final error = DeviceError(
        kind: DeviceErrorKind.validation,
        operation: 'createTexture',
        message: 'too big',
        exception: DeviceResourceException(
          operation: 'createTexture',
          backend: 'test',
          reason: 'too big',
        ),
        subject: texture,
      );
      expect(error.subject, same(texture));
    });

    test('a filter admits its own kinds', () {
      expect(
        DeviceErrorFilter.validation.admits(DeviceErrorKind.validation),
        isTrue,
      );
      expect(
        DeviceErrorFilter.validation.admits(DeviceErrorKind.shaderCompile),
        isTrue,
      );
      expect(
        DeviceErrorFilter.validation.admits(DeviceErrorKind.outOfMemory),
        isFalse,
      );
      expect(
        DeviceErrorFilter.outOfMemory.admits(DeviceErrorKind.outOfMemory),
        isTrue,
      );
      expect(DeviceErrorFilter.internal.admits(DeviceErrorKind.internal), true);
      for (final filter in DeviceErrorFilter.values) {
        expect(DeviceErrorFilter.byName(filter.name), same(filter));
      }
      expect(DeviceErrorFilter.byName('later'), isNull);
    });

    test('a scope catches what arrives on errors while it is open', () async {
      // Mutation: offer each error to the outermost scope, and the inner
      // scope a tool pushed around one call answers nothing.
      final fake = FakeBackend()
        ..pushErrorScope(DeviceErrorFilter.outOfMemory)
        ..pushErrorScope(DeviceErrorFilter.validation)
        ..reportError(_error(DeviceErrorKind.validation, 'createPipeline'))
        ..reportError(_error(DeviceErrorKind.outOfMemory, 'createTexture'));
      final inner = await fake.popErrorScope();
      fake.reportError(_error(DeviceErrorKind.outOfMemory, 'createBuffer'));
      final outer = await fake.popErrorScope();
      expect(inner.map((DeviceError e) => e.operation), <String>[
        'createPipeline',
      ]);
      expect(outer.map((DeviceError e) => e.operation), <String>[
        'createTexture',
        'createBuffer',
      ]);
    });

    test('an error before the scope or after it is not caught', () async {
      final fake = FakeBackend()
        ..reportError(_error(DeviceErrorKind.validation, 'before'));
      await Future<void>.delayed(Duration.zero);
      fake.pushErrorScope(DeviceErrorFilter.validation);
      final caught = await fake.popErrorScope();
      fake.reportError(_error(DeviceErrorKind.validation, 'after'));
      expect(caught, isEmpty);
    });

    test('the default leaves a caught error on errors', () async {
      final fake = FakeBackend();
      final heard = <DeviceError>[];
      final listening = fake.errors.listen(heard.add);
      fake
        ..pushErrorScope(DeviceErrorFilter.validation)
        ..reportError(_error(DeviceErrorKind.validation, 'draw'));
      expect(await fake.popErrorScope(), hasLength(1));
      expect(heard, hasLength(1));
      await listening.cancel();
    });

    test('a pop with no scope open is a StateError', () async {
      await expectLater(FakeBackend().popErrorScope(), throwsStateError);
    });

    test('the mask and the recorder use the device\'s scopes', () async {
      // Mutation: drop the forward, and the wrapper keeps a scope of its own
      // that a WebGPU device below it never hears of.
      final fake = FakeBackend();
      final masked = MaskedDevice(
        fake,
        disabledFeatures: const <DeviceFeature>{},
      )..pushErrorScope(DeviceErrorFilter.validation);
      final recorder = RecordingDevice(fake)
        ..pushErrorScope(DeviceErrorFilter.validation);
      fake.reportError(_error(DeviceErrorKind.validation, 'draw'));
      expect(await recorder.popErrorScope(), hasLength(1));
      expect(await masked.popErrorScope(), isEmpty);
      await expectLater(fake.popErrorScope(), throwsStateError);
    });
  });

  group('readback by level', () {
    TextureHandle texture(
      GraphicsDevice device, {
      TextureFormat format = TextureFormat.r8g8b8a8UNormInt,
      int mipLevelCount = 1,
      int layers = 1,
    }) => device.createTexture(
      TextureDescriptor(
        width: 8,
        height: 4,
        format: format,
        mipLevelCount: mipLevelCount,
        depthOrArrayLayers: layers,
        dimension: layers > 1 ? TextureDimension.d2Array : TextureDimension.d2,
      ),
    );

    test('the base level goes through readback', () async {
      final fake = _fake();
      final source = texture(fake);
      final bytes = await fake.readbackLevel(
        TextureCopyLocation(source, x: 2, y: 1),
        width: 3,
        height: 2,
      );
      expect(bytes.lengthInBytes, 3 * 2 * 4);
      expect(fake.readbacks.single.region.x, 2);
      expect(fake.readbacks.single.region.y, 1);
      expect(fake.readbacks.single.region.width, 3);
    });

    test('a BGRA texture answers in its own order', () async {
      // Mutation: hand back readback's RGBA unswapped, and the base level of
      // a BGRA texture answers in a different order from its other levels.
      final fake = _fake()
        ..answerReadback = (TextureHandle _, ScreenRect region) =>
            ByteData.sublistView(Uint8List.fromList(<int>[1, 2, 3, 4]));
      final source = texture(fake, format: TextureFormat.b8g8r8a8UNormInt);
      final bytes = await fake.readbackLevel(
        TextureCopyLocation(source),
        width: 1,
        height: 1,
      );
      expect(Uint8List.sublistView(bytes), <int>[3, 2, 1, 4]);
    });

    test('another level is copied into a buffer and unpadded', () async {
      // Mutation: hand back the padded rows, and a level 3 texels wide
      // answers 256 bytes a row.
      final fake = _fake(copies: true);
      final source = texture(fake, mipLevelCount: 2);
      final bytes = await fake.readbackLevel(
        TextureCopyLocation(source, mipLevel: 1),
        width: 3,
        height: 2,
      );
      expect(bytes.lengthInBytes, 3 * 2 * 4);
      final copy = fake.calls.singleWhere(
        (RecordedCall c) => c.name == 'copyTextureToBuffer',
      );
      final args =
          copy.arguments!
              as ({
                TextureCopyLocation source,
                StorageBuffer destination,
                BufferTextureLayout layout,
                int width,
                int height,
                int depthOrArrayLayers,
              });
      expect(args.source.mipLevel, 1);
      expect(args.layout.bytesPerRow % 256, 0);
      expect(fake.readbacks, isEmpty);
    });

    test('another level is refused as bufferTextureCopy without it', () {
      final fake = _fake();
      final source = texture(fake, layers: 2);
      expect(
        fake.readbackLevel(
          TextureCopyLocation(source, z: 1),
          width: 1,
          height: 1,
        ),
        _refuses(DeviceFeature.bufferTextureCopy),
      );
    });

    test('a float or depth format is refused by its own feature', () {
      final fake = _fake();
      expect(
        fake.readbackLevel(
          TextureCopyLocation(
            texture(fake, format: TextureFormat.r16g16b16a16Float),
          ),
          width: 1,
          height: 1,
        ),
        _refuses(DeviceFeature.floatReadback),
      );
      expect(
        fake.readbackLevel(
          TextureCopyLocation(texture(fake, format: TextureFormat.d32Float)),
          width: 1,
          height: 1,
        ),
        _refuses(DeviceFeature.depthReadback),
      );
    });

    test('a level, a layer or a box the texture lacks is an ArgumentError', () {
      final fake = _fake();
      final source = texture(fake, mipLevelCount: 2);
      expect(
        () => checkReadbackLevel(
          TextureCopyLocation(source, mipLevel: 2),
          width: 1,
          height: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => checkReadbackLevel(
          TextureCopyLocation(source, z: 1),
          width: 1,
          height: 1,
        ),
        throwsArgumentError,
      );
      // Level 1 of an 8 × 4 texture is 4 × 2.
      expect(
        () => checkReadbackLevel(
          TextureCopyLocation(source, mipLevel: 1, x: 1),
          width: 4,
          height: 1,
        ),
        throwsArgumentError,
      );
      checkReadbackLevel(
        TextureCopyLocation(source, mipLevel: 1),
        width: 4,
        height: 2,
      );
      expect(
        () => checkReadbackLevel(
          TextureCopyLocation(
            texture(fake, format: TextureFormat.r8g8b8a8UNormIntSRGB),
          ),
          width: 1,
          height: 1,
        ),
        throwsArgumentError,
      );
    });

    test('the mask and the recorder read through the device', () async {
      // Mutation: drop the forward, and the wrapper copies through its own
      // default where the device below reads a level directly.
      final fake = _fake(copies: true);
      final source = texture(fake, mipLevelCount: 2);
      final masked = MaskedDevice(
        fake,
        disabledFeatures: const <DeviceFeature>{},
      );
      final recorder = RecordingDevice(fake);
      await masked.readbackLevel(
        TextureCopyLocation(source, mipLevel: 1),
        width: 1,
        height: 1,
      );
      await recorder.readbackLevel(
        TextureCopyLocation(source, mipLevel: 1),
        width: 1,
        height: 1,
      );
      expect(
        fake.calls.where((RecordedCall c) => c.name == 'copyTextureToBuffer'),
        hasLength(2),
      );
      expect(recorder.unrecorded, contains('readbackLevel'));
    });
  });
}
