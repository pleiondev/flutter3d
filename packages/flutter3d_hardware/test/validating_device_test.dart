// A device that holds every caller to the HAL's contract: each rule is
// broken once here, through a fake that would have let it pass, and the
// validator names it before the fake sees the call.
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

FakeBackend _fake() => FakeBackend(
  compute: true,
  extraFeatures: const <DeviceFeature>[
    DeviceFeature.textureWrites,
    DeviceFeature.buffers,
    DeviceFeature.bufferCopy,
  ],
);

const RenderTargetDescriptor _target = RenderTargetDescriptor(
  width: 2,
  height: 2,
  format: TextureFormat.r8g8b8a8UNormInt,
);

Matcher _broke(HalRule rule) =>
    throwsA(isA<HalContractViolation>().having((v) => v.rule, 'rule', rule));

RenderPassDescriptor _into(TextureHandle texture) =>
    RenderPassDescriptor(colors: <ColorTarget>[ColorTarget(texture: texture)]);

StorageBuffer _buffer(GraphicsDevice device, [int length = 16]) =>
    device.createBuffer(
      BufferDescriptor(
        lengthInBytes: length,
        usage: BufferUsage.storage | BufferUsage.copyDestination,
      ),
    );

void main() {
  test('a correct frame passes and reaches the device unchanged', () {
    // Mutation: report a violation for a correct call, and the validator is
    // noise nobody leaves switched on.
    final inner = _fake();
    final device = ValidatingDevice(inner);
    final target = device.createTexture(_target);
    final pipeline = device.createPipeline(
      device.shaders['v']!,
      device.shaders['f']!,
    );
    final quad = device.uploadGeometry(ByteData(48), GeometryUsage.vertices);
    device.beginFrame();
    device.beginRenderPass(_into(target))
      ..bindPipeline(pipeline)
      ..bindVertexBuffer(quad, 3)
      ..draw()
      ..submit();
    device.endFrame();
    expect(device.violations, isEmpty);
    expect(inner.passes, hasLength(1));
    expect(inner.endedFrames, 1);
  });

  test('a handle given back, or made elsewhere, is refused by name', () {
    // Mutation: drop either check, and a disposed texture draws on a
    // backend that frees late, or another device's handle reaches this
    // one's driver.
    final device = ValidatingDevice(_fake());
    final released = device.createTexture(_target);
    device.releaseTexture(released);
    expect(
      () => device.beginRenderPass(_into(released)),
      _broke(HalRule.handleReleased),
    );
    final disposed = device.createTexture(_target)..dispose();
    expect(() => device.readback(disposed), _broke(HalRule.handleReleased));
    // A fake names its textures by a serial; one this device never reached
    // stands for another device's, as a real backend's object would.
    final other = _fake();
    for (var i = 0; i < 4; i++) {
      other.createTexture(_target);
    }
    final foreign = other.createTexture(_target);
    expect(
      () => device.beginRenderPass(_into(foreign)),
      _broke(HalRule.handleForeign),
    );
  });

  test('a slice of an uploaded buffer is this device\'s own', () {
    // Mutation: track handles rather than what they stand for, and every
    // slice a renderer binds reads as foreign.
    final device = ValidatingDevice(_fake());
    final target = device.createTexture(_target);
    final geometry = device.uploadGeometry(
      ByteData(96),
      GeometryUsage.vertices,
    );
    final pipeline = device.createPipeline(
      device.shaders['v']!,
      device.shaders['f']!,
    );
    device.beginRenderPass(_into(target))
      ..bindPipeline(pipeline)
      ..bindVertexBuffer(geometry.slice(offset: 48, length: 48), 3)
      ..draw()
      ..submit();
    expect(device.violations, isEmpty);
  });

  test('a frame\'s ends match and nothing is left open at its end', () {
    // Mutation: drop the frame check, and a renderer that forgets endFrame
    // leaves a batching backend holding the frame; drop the open check, and
    // a pass never submitted is lost without a word.
    final device = ValidatingDevice(_fake());
    expect(device.endFrame, _broke(HalRule.frameUnbalanced));
    device.beginFrame();
    expect(device.beginFrame, _broke(HalRule.frameUnbalanced));
    device.endFrame();
    device.beginFrame();
    device.beginRenderPass(_into(device.createTexture(_target)));
    expect(
      device.endFrame,
      throwsA(
        isA<HalContractViolation>()
            .having((v) => v.rule, 'rule', HalRule.openAtFrameEnd)
            .having((v) => v.message, 'message', contains('render pass')),
      ),
    );
    device.beginFrame();
    device.pushErrorScope(DeviceErrorFilter.validation);
    expect(device.endFrame, _broke(HalRule.openAtFrameEnd));
  });

  test('nothing is recorded into a pass after its submit', () {
    // Mutation: drop the check, and the overlay that once drew into a
    // submitted pass draws nothing again, silently.
    final device = ValidatingDevice(_fake());
    final pass = device.beginRenderPass(_into(device.createTexture(_target)))
      ..submit();
    expect(
      () => pass.setScissor(const ScreenRect(x: 0, y: 0, width: 1, height: 1)),
      _broke(HalRule.passAfterSubmit),
    );
    expect(pass.submit, _broke(HalRule.passAfterSubmit));
  });

  test('a draw needs a pipeline, and draw needs something to count', () {
    // Mutation: drop either, and the software rasteriser throws from deep
    // inside its draw while WebGPU invalidates the pass a frame later.
    final device = ValidatingDevice(_fake());
    final target = device.createTexture(_target);
    expect(
      () =>
          device.beginRenderPass(_into(target)).drawNonIndexed(vertexCount: 3),
      _broke(HalRule.drawWithoutPipeline),
    );
    final pipeline = device.createPipeline(
      device.shaders['v']!,
      device.shaders['f']!,
    );
    expect(
      () => device.beginRenderPass(_into(target))
        ..bindPipeline(pipeline)
        ..draw(),
      _broke(HalRule.drawWithoutVertices),
    );
  });

  test('a write lands inside what it writes', () {
    // Mutation: drop the range check, and WebGPU reports it a frame later
    // while the software rasteriser throws a RangeError naming nothing.
    final device = ValidatingDevice(_fake());
    expect(
      () => device.writeBuffer(_buffer(device), 12, ByteData(8)),
      _broke(HalRule.outOfRange),
    );
    final geometry = device.uploadGeometry(ByteData(8), GeometryUsage.vertices);
    expect(
      () => device.overwriteGeometry(geometry, 4, ByteData(8)),
      _broke(HalRule.outOfRange),
    );
    expect(
      () => device.overwriteTexture(
        device.createTexture(_target),
        ByteData(16),
        region: const ScreenRect(x: 1, y: 1, width: 2, height: 2),
      ),
      _broke(HalRule.outOfRange),
    );
  });

  test('a user reads and writes what it declared, among what it governs', () {
    // Mutation: drop the write check, and a node that declared hdrColor as
    // read draws into it with the graph none the wiser; drop `governs`, and
    // a node's own material texture reads as undeclared.
    final device = ValidatingDevice(_fake());
    final hdr = device.createTexture(_target);
    final bloom = device.createTexture(_target);
    final material = device.createTexture(_target);
    final pipeline = device.createPipeline(
      device.shaders['v']!,
      device.shaders['f']!,
    );
    device.pushDeclared(
      'bloom',
      reads: <Object>[hdr],
      writes: <Object>[bloom],
      governs: <Object>[hdr, bloom],
    );
    device.beginRenderPass(_into(bloom))
      ..bindPipeline(pipeline)
      ..bindTexture(device.shaders['f']!, 'source', hdr)
      ..bindTexture(device.shaders['f']!, 'lut', material)
      ..submit();
    expect(device.violations, isEmpty);
    expect(
      () => device.beginRenderPass(_into(hdr)),
      throwsA(
        isA<HalContractViolation>()
            .having((v) => v.rule, 'rule', HalRule.undeclaredWrite)
            .having((v) => v.user, 'user', 'bloom')
            .having((v) => v.message, 'message', contains('only as read')),
      ),
    );
    device.popDeclared();
    device.pushDeclared(
      'tonemap',
      writes: <Object>[hdr],
      governs: <Object>[hdr, bloom],
    );
    expect(() => device.readback(bloom), _broke(HalRule.undeclaredRead));
    device.popDeclared();
    expect(device.popDeclared, throwsStateError);
    // Outside any declaration nothing is checked.
    device.beginRenderPass(_into(hdr)).submit();
  });

  test('with a reporter, a violation is kept and the call goes on', () {
    // Mutation: throw even with a reporter, and an overlay listing a
    // frame's mistakes sees only the first.
    final inner = _fake();
    final seen = <HalContractViolation>[];
    final device = ValidatingDevice(inner, onViolation: seen.add);
    final buffer = _buffer(device);
    device.endFrame();
    device.writeBuffer(buffer, 12, ByteData(4));
    expect(seen.map((v) => v.rule), <HalRule>[HalRule.frameUnbalanced]);
    expect(device.violations, seen);
    expect(inner.endedFrames, 1);
  });

  test('the feature gates are kept, and the readback mixin follows inner', () {
    // Mutation: forward to inner rather than through the empty mask, and a
    // fake that records every call lets a gated one through.
    final device = ValidatingDevice(FakeBackend());
    expect(
      () => device.createQuerySet(QueryType.timestamp, 2),
      throwsA(isA<UnsupportedCapabilityException>()),
    );
    expect(device, isA<SynchronousBufferReadback>());
    expect(HalRule.byName('undeclaredWrite'), same(HalRule.undeclaredWrite));
    expect(HalRule.values.map((r) => r.name).toSet(), hasLength(10));
  });
}
