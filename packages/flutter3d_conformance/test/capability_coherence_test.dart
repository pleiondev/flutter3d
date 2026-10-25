// The three capability checks that walk what a report says against what the
// device does: every format answer, the limits beside their features, and
// an index buffer that is also other data. Each is shown failing a device
// that is wrong in the one way it holds.
import 'package:flutter3d_conformance/flutter3d_conformance.dart';
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';

/// A device that answers what it is told to and makes what it is asked.
final class _Told extends GraphicsDevice {
  _Told({
    this.limits = const DeviceLimits(maxSampleCount: 1),
    this.support = TextureFormatSupport.none,
    this.makesEverything = false,
    this.aliasing,
  });

  static const List<DeviceFeature> listed = <DeviceFeature>[
    DeviceFeature.buffers,
  ];

  @override
  final DeviceLimits limits;

  final TextureFormatSupport support;

  /// Makes a texture of a format it answered none for.
  final bool makesEverything;

  /// What `createBuffer` throws for an index buffer that is other data too.
  final Object? aliasing;

  @override
  DeviceFeatures get features => DeviceFeatures(listed);

  @override
  int get preferredSampleCount => 1;

  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) => support;

  @override
  TextureHandle createTexture(TextureDescriptor descriptor) {
    if (support == TextureFormatSupport.none && !makesEverything) {
      throw refuseResource('createTexture', 'holds no ${descriptor.format}');
    }
    return wrapTexture(
      backend: Object(),
      width: descriptor.width,
      height: descriptor.height,
      format: descriptor.format,
    );
  }

  @override
  void releaseTexture(TextureHandle texture) {}

  @override
  StorageBuffer createBuffer(BufferDescriptor descriptor, {Object? contents}) {
    if (aliasing case final thrown?) {
      Error.throwWithStackTrace(thrown, StackTrace.current);
    }
    return wrapStorageBuffer(
      backend: Object(),
      lengthInBytes: descriptor.lengthInBytes,
      usage: descriptor.usage,
    );
  }

  @override
  void releaseStorageBuffer(StorageBuffer buffer) {}

  @override
  String get backendName => 'told';

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName} is not asked');
}

ConformanceCheck _check(String name) =>
    conformanceChecks.firstWhere((c) => c.name == name);

Matcher _failsWith(String text) => throwsA(
  isA<ConformanceFailureException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

void main() {
  group('every format answer is honest', () {
    final check = _check('every format answer is honest');

    test('passes a device that refuses what it answers none for', () async {
      await check.run(_Told());
    });

    test('fails a device that makes a format it answered none for', () async {
      // Mutation: drop the `none` half, and a backend whose table says no
      // while it allocates anyway passes.
      await expectLater(
        check.run(_Told(makesEverything: true)),
        _failsWith('answers none, and a render target of it was made'),
      );
    });

    test('asks a compressed format for one block of its own size', () async {
      // Mutation: ask every format at 4 by 4 again, and a device that holds
      // ASTC 8x8 to whole blocks fails a table that is true.
      await check.run(_WholeBlocks());
    });

    test('fails a device that cannot make what it answers', () async {
      // Mutation: drop the renderable probe, and a table that promises a
      // render target the device will not make passes.
      await expectLater(
        check.run(_ClaimsButRefuses()),
        _failsWith('answers renderable, and createTexture threw'),
      );
    });
  });

  group('the limits agree with the features', () {
    final check = _check('the limits agree with the features');

    test('passes a device whose limits match its features', () async {
      await check.run(_Told());
    });

    test('fails one view spelled as a limit without multiview', () async {
      // Mutation: accept any count below two without the feature, and the
      // two spellings of "no multiview" (0 and 1) both pass again.
      await expectLater(
        check.run(
          _Told(
            limits: const DeviceLimits(maxSampleCount: 1, maxMultiviewViews: 1),
          ),
        ),
        _failsWith('maxMultiviewViews is 1 without multiview'),
      );
    });

    test('fails samples above one without offscreenMultisample', () async {
      await expectLater(
        check.run(_Told(limits: const DeviceLimits())),
        _failsWith('offscreen-multisample is not reported'),
      );
    });
  });

  group('an index buffer that is also other data is made or refused', () {
    final check = _check(
      'an index buffer that is also other data is made or refused',
    );

    test('passes a device that makes it, and one that refuses it', () async {
      await check.run(_Told());
      await check.run(
        _Told(
          aliasing: const DeviceResourceException(
            operation: 'createBuffer',
            backend: 'told',
            reason: 'one buffer is index data or other data for life',
          ),
        ),
      );
    });

    test('fails a device that refuses it with an ArgumentError', () async {
      // Mutation: catch every error as a refusal, and a backend whose
      // caller has nothing typed to catch passes.
      await expectLater(
        check.run(_Told(aliasing: ArgumentError('index and vertex'))),
        _failsWith('refuses with DeviceResourceException'),
      );
    });
  });
}

/// Answers every format renderable and makes none of them.
final class _ClaimsButRefuses extends _Told {
  _ClaimsButRefuses()
    : super(support: const TextureFormatSupport(renderable: true));

  @override
  TextureHandle createTexture(TextureDescriptor descriptor) =>
      throw StateError('no');
}

/// Samples every compressed format and makes a texture of one only in whole
/// blocks, as wgpu holds the ASTC 8x8 family.
final class _WholeBlocks extends _Told {
  _WholeBlocks() : super(makesEverything: true);

  @override
  DeviceFeatures get features => DeviceFeatures(const <DeviceFeature>[
    ..._Told.listed,
    DeviceFeature.textureWrites,
  ]);

  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) =>
      format.isCompressed
      ? const TextureFormatSupport(sampled: true, filterable: true)
      : TextureFormatSupport.none;

  @override
  TextureHandle createTexture(TextureDescriptor descriptor) {
    final format = descriptor.format;
    if (!format.isCompressed || descriptor is RenderTargetDescriptor) {
      throw refuseResource('createTexture', 'holds no $format');
    }
    final block = format.blockLayout;
    if (descriptor.width % block.blockWidth != 0 ||
        descriptor.height % block.blockHeight != 0) {
      throw ArgumentError(
        '${descriptor.width}x${descriptor.height} is not whole $format blocks',
      );
    }
    return super.createTexture(descriptor);
  }
}
