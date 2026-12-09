/// A stage the engine adds in a 1.x minor is optional at `Renderer.create`;
/// only the 1.0 stages are required.
///
/// A backend built against 1.0 carries the 1.0 stages and no others, and the
/// HAL promises it keeps working through every 1.x minor. So the renderer
/// refuses a library without a 1.0 stage, as it always has, and answers a
/// later stage the library lacks with null and one warning: the feature that
/// stage draws is off, and the frame draws the rest.
library;

import 'dart:io';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_core/src/engine/render/renderer.dart'
    show RendererInternals;
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_shaders/flutter3d_shaders.dart'
    show MissingShaderStageException;
import 'package:test/test.dart';

void main() {
  group('rendererStage', () {
    test('a stage newer than 1.0 the library lacks is off, told once', () {
      // Mutation: refuse every missing stage, as `Renderer.create` did. A
      // backend built against 1.0 then stops opening at the first minor
      // that adds a stage.
      final issues = <Issue>[];
      final stage = RendererInternals.stage(
        FakeShaderLibrary(missing: const <String>{'PickIds'}),
        'PickIds',
        backend: 'fake',
        onIssue: issues.add,
      );
      expect(stage, isNull);
      expect(issues, hasLength(1));
      expect(issues.single.severity, Severity.warning);
      expect(issues.single.message, contains('"PickIds"'));
    });

    test('a 1.0 stage the library lacks is refused by name', () {
      // Mutation: answer null for every missing stage. A library built by
      // another flutter3d then draws black frames instead of saying so.
      final issues = <Issue>[];
      expect(
        () => RendererInternals.stage(
          FakeShaderLibrary(missing: const <String>{'Composite'}),
          'Composite',
          backend: 'fake',
          onIssue: issues.add,
        ),
        throwsA(isA<MissingShaderStageException>()),
      );
      expect(issues, isEmpty);
    });

    test('a stage the library has is answered whatever its age', () {
      final library = FakeShaderLibrary();
      expect(
        RendererInternals.stage(library, 'Composite', backend: 'fake'),
        isNotNull,
      );
      expect(
        RendererInternals.stage(library, 'PickIds', backend: 'fake'),
        isNotNull,
      );
    });
  });

  test('every stage Renderer.create requires is a 1.0 stage', () {
    // The frozen set only means something if the renderer cannot require a
    // stage outside it. Mutation: add `require('PickIds')` to the
    // renderer's constructor; this then names it.
    final source = File('lib/src/engine/render/renderer.dart')
        .readAsStringSync();
    final required = RegExp(r"require\('(\w+)'\)")
        .allMatches(source)
        .map((Match m) => m.group(1)!)
        .toSet();
    expect(required, isNotEmpty);
    expect(required.difference(RendererInternals.stages10), isEmpty);
  });

  test('a renderer is created over a library with every 1.0 stage', () {
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    expect(renderer.device, same(device));
    renderer.dispose();
    device.dispose();
  });
}
