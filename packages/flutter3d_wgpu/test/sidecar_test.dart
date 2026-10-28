/// The sidecar against the contract's compute and sharing checks: the four
/// kernels give the bytes the CPU gives, a texture carries by copy, and zero
/// copy is refused by name.
///
/// **Not the whole suite**: the sidecar computes and draws nothing, so the
/// checks that open a render pass are not its to pass. A machine with no
/// wgpu sidecar — no adapter, or a build without wgpu-native — skips each
/// check with the reason, never passes it.
library;

import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_conformance/flutter3d_conformance.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_shaders/kernel.dart';
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:flutter3d_wgpu/src/wgpu_bindings.dart'
    show wgpuPowerHigh, wgpuPowerLow, wgpuPowerNone;
import 'package:flutter3d_wgpu/src/wgpu_device.dart'
    show WgpuComputeDevice, wgpuPowerCode;
import 'package:test/test.dart';

/// The backend a run asks for, by `F3D_WGPU_BACKEND` (`dx12`, `vulkan`,
/// `metal`, `gl`); the platform's own when it is unset. CI's Windows job
/// sets `dx12` and `F3D_WGPU_FALLBACK=1`, so every check below runs on
/// Direct3D 12 through WARP.
final WgpuBackend? _asked = switch (Platform.environment['F3D_WGPU_BACKEND']) {
  null || '' => null,
  final String name =>
    WgpuBackend.byName(name) ??
        (throw ArgumentError('F3D_WGPU_BACKEND=$name names no backend')),
};

/// Whether the run asks for the software adapter (`F3D_WGPU_FALLBACK=1`).
final bool _fallback = Platform.environment['F3D_WGPU_FALLBACK'] == '1';

/// The sidecar, or null with the reason recorded as a skip — except in a
/// run that asked for a backend by name, where no adapter is a failure: a
/// CI job set up for Direct3D 12 that skipped every check would be green
/// for nothing.
Future<GraphicsDevice?> _open() async {
  try {
    return await WgpuSidecar.open(backend: _asked, fallbackAdapter: _fallback);
  } on DeviceUnavailableException catch (refused) {
    if (_asked != null) rethrow;
    markTestSkipped('no wgpu sidecar here: ${refused.message}');
    return null;
  }
}

/// What the platform's own order opens first, where the machine has it.
WgpuBackend get _platformFirst => Platform.isWindows
    ? WgpuBackend.dx12
    : Platform.isMacOS || Platform.isIOS
    ? WgpuBackend.metal
    : WgpuBackend.vulkan;

void main() {
  for (final check in <ConformanceCheck>[
    ...computeChecks,
    ...sharingChecks,
    ...frameChecks,
  ]) {
    test('sidecar: ${check.name}', () async {
      final device = await _open();
      if (device == null) return;
      try {
        await check.run(device);
      } on ConformanceDeclinedException catch (declined) {
        markTestSkipped('sidecar: ${declined.reason}');
      } finally {
        device.dispose();
      }
    });
  }

  test('the sidecar computes, draws nothing, and says so by name', () async {
    // Mutation: report the drawing features, and a frame places a render
    // node on a device that cannot open a pass.
    final device = await _open();
    if (device == null) return;
    try {
      expect(device.features.has(DeviceFeature.compute), isTrue);
      expect(device.features.has(DeviceFeature.sharedTextures), isFalse);
      expect(WgpuSidecar.adapterName(device), isNotEmpty);
      // Mutation: answer `DeviceLimits.webgpuDefaults`, and a caller sizing
      // a pass from the limits plans eight colour attachments and four
      // samples on a device that opens no pass at all.
      final limits = device.limits;
      expect(
        <int>[
          limits.maxColorAttachments,
          limits.maxColorAttachmentBytesPerSample,
          limits.maxSampleCount,
          limits.maxVertexBuffers,
          limits.maxVertexAttributes,
          limits.maxInterStageShaderVariables,
        ],
        <int>[0, 0, 1, 0, 0, 0],
      );
      expect(
        limits.maxComputeInvocationsPerWorkgroup,
        DeviceLimits.webgpuDefaults.maxComputeInvocationsPerWorkgroup,
      );
      expect(
        () => device.beginRenderPass(const RenderPassDescriptor(colors: [])),
        throwsA(
          isA<DeviceResourceException>().having(
            (e) => e.reason,
            'reason',
            contains('draws nothing'),
          ),
        ),
      );
    } finally {
      // Mutation: dispose without a word on `lost`, as the sidecar did, and
      // an engine holding it as its compute executor never hears it is gone.
      final losses = <DeviceLoss>[];
      device.lost.listen(losses.add);
      device
        ..dispose()
        ..dispose();
      await Future<void>.delayed(Duration.zero);
      expect(losses.map((DeviceLoss l) => l.reason), <DeviceLossReason>[
        DeviceLossReason.destroyed,
      ]);
      expect(device.isLost, isTrue);
    }
  });

  test(
    'the engine\'s splat sort runs on the sidecar from its kernels',
    () async {
      // Kernel language 3 end to end: workgroup memory, barriers and a
      // uniform block, bound by name as the renderer binds them. Mutation:
      // answer no engine stage, as the sidecar did, or bind no uniform
      // block, and the splats come back unsorted or not at all.
      final device = await _open();
      if (device == null) return;
      try {
        const count = 700;
        final random = math.Random(7);
        final keys = <int>[
          for (var i = 0; i < count; i++) random.nextInt(1 << 16),
        ];
        final tiles = (count + 255) ~/ 256;
        StorageBuffer buffer(int bytes, [List<int>? values]) {
          final contents = ByteData(bytes);
          for (final (i, v) in (values ?? const <int>[]).indexed) {
            contents.setUint32(i * 4, v, Endian.little);
          }
          return device.createBuffer(
            BufferDescriptor(
              lengthInBytes: bytes,
              usage: BufferUsage.standardStorage | BufferUsage.hostReadable,
            ),
            contents: contents,
          );
        }

        final stages = <ShaderHandle>[
          for (final name in const <String>[
            'SplatSortCount',
            'SplatSortScan',
            'SplatSortScatter',
          ])
            device.shaders[name]!,
        ];
        final [countStage, scanStage, scatterStage] = stages;
        final pipelines = <ComputePipelineHandle>[
          for (final s in stages) device.createComputePipeline(s),
        ];
        final keysA = buffer(count * 4, keys);
        final keysB = buffer(count * 4);
        final orderB = buffer(count * 4);
        final counts = buffer(tiles * 256 * 4);
        final indices = buffer(count * 6 * 4);
        final pass = device.beginComputePass();
        for (final shift in const <int>[0, 8]) {
          final last = shift == 8;
          final info = <String, Float32List>{
            'sort': Float32List.fromList(<double>[
              count.toDouble(),
              shift.toDouble(),
              tiles.toDouble(),
              if (last) 2.0 else 0.0,
            ]),
          };
          final keysIn = last ? keysB : keysA;
          pass
            ..bindPipeline(pipelines[0])
            ..bindStorageBuffer(countStage, 'SortKeys', keysIn)
            ..bindStorageBuffer(countStage, 'SortCounts', counts);
          expect(pass.bindUniformBlock(countStage, 'SortInfo', info), isTrue);
          pass
            ..dispatch(tiles)
            ..bindPipeline(pipelines[1])
            ..bindStorageBuffer(scanStage, 'SortCounts', counts)
            ..bindUniformBlock(scanStage, 'SortInfo', info)
            ..dispatch(1)
            ..bindPipeline(pipelines[2])
            ..bindStorageBuffer(scatterStage, 'SortKeysIn', keysIn)
            ..bindStorageBuffer(
              scatterStage,
              'SortOrderIn',
              last ? orderB : keysA,
            )
            ..bindStorageBuffer(scatterStage, 'SortOffsets', counts)
            ..bindStorageBuffer(
              scatterStage,
              'SortKeysOut',
              last ? keysA : keysB,
            )
            ..bindStorageBuffer(
              scatterStage,
              'SortOrderOut',
              last ? indices : orderB,
            )
            ..bindUniformBlock(scatterStage, 'SortInfo', info)
            ..dispatch(tiles);
        }
        pass.submit();
        final out = await device.readBuffer(indices);
        final order = <int>[for (var i = 0; i < count; i++) i]
          ..sort((a, b) {
            final byKey = keys[a].compareTo(keys[b]);
            return byKey != 0 ? byKey : a.compareTo(b);
          });
        expect(
          <int>[
            for (var i = 0; i < count * 6; i++)
              out.getUint32(i * 4, Endian.little),
          ],
          <int>[
            for (final splat in order)
              for (var k = 0; k < 6; k++) splat * 6 + k,
          ],
        );
      } finally {
        device.dispose();
      }
    },
  );

  test('a kernel whose image is not RGBA8 is refused by name', () async {
    // The sidecar makes RGBA8 textures only. Mutation: load it anyway, and
    // the kernel fails at its first bind instead of at the load, where the
    // placement can pass the sidecar over.
    final device = await _open();
    if (device == null) return;
    try {
      final bundle = kernelBundle(
        'floats',
        ComputeKernel.parseAll('''
kernel 3
compute Floats {
  workgroup 1;
  image target: rgba32float;
  kernel { store(target, 0, 0, vec4(1.0)); }
}
'''),
      );
      await expectLater(
        device.loadShaders(bundle.encode()),
        throwsA(
          isA<ShaderBundleException>().having(
            (e) => e.reason,
            'reason',
            allOf(contains('"target"'), contains('rgba32float')),
          ),
        ),
      );
    } finally {
      device.dispose();
    }
  });

  test('a read back through the pool comes back whole, twice, and a bad '
      'range is refused at the call', () async {
    // Mutation: hand a staging buffer back to the pool still mapped, and the
    // second read of the same buffer fails to map.
    final device = await _open();
    if (device == null) return;
    try {
      final bytes = ByteData(64 * 1024);
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        bytes.setUint32(i, i, Endian.little);
      }
      final buffer = device.createBuffer(
        BufferDescriptor(
          lengthInBytes: bytes.lengthInBytes,
          usage: BufferUsage.standardStorage | BufferUsage.hostReadable,
        ),
        contents: bytes,
      );
      await device.readBuffer(buffer);
      final read = device.readBuffer(buffer);
      final back = await read;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        expect(back.getUint32(i, Endian.little), i);
      }
      // A misaligned range is refused at the call, as WebGPU refuses it.
      final stage = (await device.loadShaders(
        kernelBundle(
          'probe',
          ComputeKernel.parseAll(conformanceKernels),
        ).encode(),
      ))['PrefixSum']!;
      final pass = device.beginComputePass()
        ..bindPipeline(device.createComputePipeline(stage));
      expect(
        () => pass.bindStorageBuffer(stage, 'sums', buffer, offsetInBytes: 4),
        throwsRangeError,
      );
      expect(() => pass.dispatch(1 << 20), throwsRangeError);
    } finally {
      device.dispose();
    }
  });

  test('the sidecar says which backend it opened, and it is the one '
      'decided', () async {
    // Mutation: create the instance with every backend again, and on a
    // Windows machine the report says vulkan where dx12 was the decision;
    // or answer `other` for every adapter, and nobody knows what ran.
    final device = await _open();
    if (device == null) return;
    try {
      final info = WgpuSidecar.adapterInfo(device)!;
      expect(info.name, WgpuSidecar.adapterName(device));
      if (_asked case final asked?) {
        expect(info.backend, asked);
        expect(info.isFallback, _fallback);
      } else if (Platform.isMacOS) {
        // Metal is the only backend the sidecar opens on Apple platforms.
        expect(info.backend, WgpuBackend.metal);
        expect(info.isFallback, isFalse);
      } else {
        expect(info.backend, isNot(WgpuBackend.other));
        expect(<WgpuBackend>[
          _platformFirst,
          if (Platform.isWindows) WgpuBackend.vulkan else WgpuBackend.gl,
        ], contains(info.backend));
      }
      expect(WgpuSidecar.adapterInfo(FakeBackend()), isNull);
      // Mutation: answer from `device is WgpuComputeDevice` again, and a
      // validator around the sidecar has no adapter.
      final wrapped = ValidatingDevice(device);
      expect(WgpuSidecar.adapterInfo(wrapped)?.name, info.name);
      expect(WgpuSidecar.adapterName(wrapped), info.name);
      // The sidecar is not the drawing device, though both answer `wgpu`.
      expect(WgpuDrawing.adapterInfo(device), isNull);
      expect(WgpuDrawing.draws(wrapped), isFalse);
      expect(device.extension<WgpuAdapterExtension>()?.name, 'wgpu.sidecar');
    } finally {
      device.dispose();
    }
  });

  test(
    'a backend the machine does not have is refused, never replaced',
    () async {
      // Mutation: fall back to the platform's order when the backend asked
      // for has no adapter, and a run asked for Direct3D 12 computes on
      // something else while saying it passed.
      final device = await _open();
      if (device == null) return;
      device.dispose();
      final missing = Platform.isWindows ? WgpuBackend.metal : WgpuBackend.dx12;
      await expectLater(
        WgpuSidecar.open(backend: missing),
        throwsA(
          isA<DeviceUnavailableException>().having(
            (e) => e.message,
            'message',
            contains(missing.name),
          ),
        ),
      );
      expect(
        () => WgpuSidecar.open(backend: WgpuBackend.other),
        throwsArgumentError,
      );
    },
  );

  test('the backends are an open set with stable names', () {
    expect(WgpuBackend.values.map((b) => b.name), <String>[
      'dx12',
      'vulkan',
      'metal',
      'gl',
      'other',
    ]);
    expect(WgpuBackend.byName('dx12'), same(WgpuBackend.dx12));
    expect(WgpuBackend.byName('a backend from a newer version'), isNull);
  });

  test('a registry places compute on the sidecar before the CPU', () async {
    final registry = DeviceRegistry<Object>();
    final registration = registerWgpuSidecar(registry);
    final refused = <String>[];
    // A drawing device without compute: the hardware package's fake.
    final executors = await registry.computeExecutors(
      FakeBackend(),
      onIssue: (issue) => refused.add(issue.message),
    );
    registration.cancel();
    if (executors.sidecar == null) {
      markTestSkipped('no wgpu sidecar here: ${refused.join('; ')}');
      return;
    }
    expect(executors.place(step: 'blur').placement, ComputePlacement.sidecar);
    executors.sidecar!.dispose();
  });

  test('a device wgpu loses is told on lost as unknown, once', () async {
    // Mutation: drop the `_hearLoss` at `beginFrame` and in `debugLose`, or
    // have f3d_wgpu_lost answer 0. The loss then reaches nobody, and a frame
    // computes on a device that is gone. (wgpu-native v29 calls no lost
    // callback for a destroy it was asked for; f3d_wgpu_lose calls the
    // sidecar's as wgpu calls it for a driver's.)
    final device = await _open();
    if (device == null) return;
    final losses = <DeviceLoss>[];
    final heard = device.lost.listen(losses.add);
    (device as WgpuComputeDevice).debugLose();
    device.beginFrame();
    await Future<void>.delayed(Duration.zero);
    expect(losses.map((DeviceLoss l) => l.reason), <DeviceLossReason>[
      DeviceLossReason.unknown,
    ]);
    expect(device.isLost, isTrue);
    device.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(losses.last.reason, DeviceLossReason.destroyed);
    await heard.cancel();
  });

  test('a device request reaches the adapter', () async {
    // Mutation: hand f3d_wgpu_open_on's high-performance again whatever the
    // request says. The code then answers high for none.
    expect(wgpuPowerCode(null), wgpuPowerNone);
    expect(wgpuPowerCode(PowerPreference.none), wgpuPowerNone);
    expect(wgpuPowerCode(PowerPreference.lowPower), wgpuPowerLow);
    expect(wgpuPowerCode(PowerPreference.highPerformance), wgpuPowerHigh);
    final GraphicsDevice device;
    try {
      device = await WgpuSidecar.open(
        backend: _asked,
        fallbackAdapter: _fallback,
        request: const DeviceRequest.compute(
          powerPreference: PowerPreference.lowPower,
          validation: true,
          label: 'sidecar under test',
        ),
      );
    } on DeviceUnavailableException catch (refused) {
      if (_asked != null) rethrow;
      markTestSkipped('no wgpu sidecar here: ${refused.message}');
      return;
    }
    expect(device.features.has(DeviceFeature.compute), isTrue);
    device.dispose();
  });

  // A texture wider than any adapter allows: the sidecar hands the size to
  // wgpu unchecked, and wgpu refuses it outside the sidecar's own scopes.
  const tooWide = TextureDescriptor(
    width: 1 << 20,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
  );

  test('an error scope catches a deliberate validation error', () async {
    // Mutation: leave `popErrorScope` to the base class, and the error is
    // only ever a frame's report on `errors`, never the scope's.
    final device = await _open();
    if (device == null) return;
    final heard = <DeviceError>[];
    final listening = device.errors.listen(heard.add);
    try {
      device
        ..pushErrorScope(DeviceErrorFilter.outOfMemory)
        ..pushErrorScope(DeviceErrorFilter.validation)
        ..createTexture(tooWide);
      final caught = await device.popErrorScope();
      expect(caught.single.kind, DeviceErrorKind.validation);
      expect(caught.single.message, isNotEmpty);
      expect(await device.popErrorScope(), isEmpty);
      device.endFrame();
      await Future<void>.delayed(Duration.zero);
      expect(heard, isEmpty, reason: 'a caught error is not reported again');
      await expectLater(device.popErrorScope(), throwsStateError);
    } finally {
      await listening.cancel();
      device.dispose();
    }
  });

  test('a refusal outside any scope is reported when the frame ends', () async {
    // Mutation: hear errors only at `beginFrame`, and a frame's refusal
    // waits for the next frame to be told.
    final device = await _open();
    if (device == null) return;
    final heard = <DeviceError>[];
    final listening = device.errors.listen(heard.add);
    try {
      device
        ..createTexture(tooWide)
        ..endFrame();
      await Future<void>.delayed(Duration.zero);
      expect(heard.single.kind, DeviceErrorKind.validation);
    } finally {
      await listening.cancel();
      device.dispose();
    }
  });
}
