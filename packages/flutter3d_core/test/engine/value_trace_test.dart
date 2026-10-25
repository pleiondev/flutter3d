/// Each frame-graph resource is checked after the pass that wrote it, and
/// the first pass that wrote a NaN, an infinity or a value out of its
/// declared range is named — `B3`.
///
///     dart test test/engine/value_trace_test.dart
///
/// Mutation: take the `checkWrite` loop out of `Renderer.render` and the
/// third and fourth tests find nothing; drop `ranges` from
/// `_compileAfresh` and the declared range is null, the out-of-range value
/// passing as good; check after the whole frame instead of after each pass
/// and the fourth test blames the wrong pass.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show RenderAnchor;
import 'package:test/test.dart';

const ResourceId _mask = ResourceId('app.mask');

/// Makes [_mask], declared to hold shares of one, and remembers the texture
/// it stood on.
final class _Mask extends RenderNode {
  TextureHandle? texture;

  @override
  String get name => 'app.mask';

  @override
  void setup(FrameGraphBuilder builder) {
    builder
      ..create(
        const ResourceDesc(
          id: _mask,
          format: TextureFormat.r16g16b16a16Float,
          size: AbsolutePixels(4, 2),
        ),
      )
      ..declareRange(_mask, ValueRange.unit);
  }

  @override
  void execute(RenderFrame frame) {
    final made = frame.resources.texture(_mask);
    texture = made;
    frame.resources.provide(_mask, made);
  }
}

/// Reads [_mask] into the scene's colour, in place, remembering the texture
/// it left the colour on.
final class _Apply extends RenderNode {
  TextureHandle? texture;

  @override
  String get name => 'app.apply';

  @override
  List<ResourceId> get reads => const <ResourceId>[
    _mask,
    FrameResourceIds.hdrColor,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final made = frame.resources.texture(FrameResourceIds.hdrColor);
    texture = made;
    frame.resources.provide(FrameResourceIds.hdrColor, made);
  }
}

typedef _Stage = ({Renderer renderer, Scene scene, _Mask mask, _Apply apply});

_Stage _stage() {
  final device = FakeBackend();
  final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(),
      ),
    )
    ..add(camera);
  final renderer = Renderer.create(device: device);
  final mask = _Mask();
  final apply = _Apply();
  renderer.renderSteps
    ..addNode(mask, at: RenderAnchor.afterScene)
    ..addNode(
      apply,
      at: RenderAnchor.afterScene,
      after: const <String>['app.mask'],
    );
  return (renderer: renderer, scene: scene, mask: mask, apply: apply);
}

void _draw(_Stage it) => it.renderer.render(
  width: 32,
  height: 24,
  scene: it.scene,
  views: <CameraView>[CameraView(camera: it.scene.cameras.single)],
);

/// Zeros the size of [texture], RGBA.
Float32List _zeros(TextureHandle texture) =>
    Float32List(texture.width * texture.height * 4);

void main() {
  test('a declared range reaches the compiled frame', () {
    final graph = FrameGraph()
      ..addExternal(FrameResourceIds.hdrColor)
      ..addNode(_Mask())
      ..addNode(_Apply());
    final compiled = graph.compile(
      outputs: const <ResourceId>[FrameResourceIds.hdrColor],
    );
    expect(compiled.rangeOf(_mask), ValueRange.unit);
    expect(compiled.rangeOf(FrameResourceIds.hdrColor), isNull);
  });

  test('the scan names the first bad value, its texel and its fault', () {
    final floats = Float32List(4 * 2 * 4)
      ..[(1 * 4 + 2) * 4 + 1] = 2.0
      ..[(1 * 4 + 3) * 4] = double.nan;
    final found = ValueTracer.scan(
      floats,
      width: 4,
      height: 2,
      range: ValueRange.unit,
    )!;
    expect(found.fault, ValueFault.aboveRange);
    expect((found.x, found.y, found.channel), (2, 1, 1));
    expect(found.count, 2);

    final nanOnly = ValueTracer.scan(floats, width: 4, height: 2)!;
    expect(nanOnly.fault, ValueFault.nan);
    expect((nanOnly.x, nanOnly.y, nanOnly.channel), (3, 1, 0));
    expect(nanOnly.toJson()['value'], 'NaN');

    // An alpha the range leaves out is not held to it.
    final alpha = Float32List(4)..[3] = 7.0;
    expect(
      ValueTracer.scan(
        alpha,
        width: 1,
        height: 1,
        range: const ValueRange(min: 0.0, max: 1.0, channels: 3),
      ),
      isNull,
    );
  });

  test('a value out of the declared range is named with its pass', () {
    final it = _stage();
    final traces = <ValueTrace>[];
    it.renderer.valueTracer = ValueTracer(
      readFloats: (TextureHandle texture) {
        final floats = _zeros(texture);
        if (identical(texture, it.mask.texture)) {
          floats[(1 * texture.width + 2) * 4] = 1.5;
        }
        return floats;
      },
      onTrace: traces.add,
    );

    _draw(it);

    expect(traces, hasLength(1));
    final trace = traces.single;
    expect(it.renderer.valueTracer!.last, same(trace));
    final first = trace.first!;
    expect(first.pass, 'app.mask');
    expect(first.resource, 'app.mask');
    expect(first.fault, ValueFault.aboveRange);
    expect((first.x, first.y, first.channel), (2, 1, 0));
    expect(first.value, 1.5);
    expect(first.range, ValueRange.unit);
    expect(trace.findings, hasLength(1));
    expect(trace.checked, greaterThan(1));
    expect(first.toString(), contains('"app.mask" wrote 1.5, above 1.0'));
  });

  test('the first pass to write a NaN is blamed, not those that carry it', () {
    final it = _stage();
    final poisoned = <TextureHandle>{};
    it.renderer.valueTracer = ValueTracer(
      readFloats: (TextureHandle texture) {
        // From the moment the apply pass draws, its texture holds a NaN,
        // and so does anything a later pass read it into place on.
        if (identical(texture, it.apply.texture)) poisoned.add(texture);
        final floats = _zeros(texture);
        if (poisoned.contains(texture)) floats[0] = double.nan;
        return floats;
      },
    );

    _draw(it);

    final trace = it.renderer.valueTracer!.last!;
    expect(trace.isClean, isFalse);
    expect(trace.first!.pass, 'app.apply');
    expect(trace.first!.resource, 'f3d.hdr_color');
    expect(trace.first!.fault, ValueFault.nan);
    // The engine's own range for the scene's colour.
    expect(trace.first!.range, ValueTracer.engineRanges['f3d.hdr_color']);
    for (final later in trace.findings.skip(1)) {
      expect(later.passIndex, greaterThan(trace.first!.passIndex));
    }
  });

  test('a backend with no float readback is unchecked, not clean', () {
    final it = _stage();
    it.renderer.valueTracer = ValueTracer(
      readFloats: (TextureHandle texture) => null,
    );

    _draw(it);

    final trace = it.renderer.valueTracer!.last!;
    expect(trace.checked, 0);
    expect(trace.isClean, isTrue);
    expect(trace.unchecked, isNotEmpty);
    expect(trace.unchecked.first.why, contains('software backend'));
  });

  test('without a tracer nothing is read', () {
    final it = _stage();
    var reads = 0;
    final tracer = ValueTracer(
      readFloats: (TextureHandle texture) {
        reads++;
        return null;
      },
    );
    _draw(it);
    expect(reads, 0);
    expect(tracer.last, isNull);
  });
}
