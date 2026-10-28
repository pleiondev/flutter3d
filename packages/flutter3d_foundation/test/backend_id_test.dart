/// A backend's id is one word set, read from what people write.
///
///     dart test test/backend_id_test.dart
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

void main() {
  test('the engine\'s backends are read by id or device name, any case', () {
    // Mutation: drop `webgl2` from the aliases, and a manifest that says
    // `backends: [WebGL2]`, as a person reading the device's name would
    // write it, runs nowhere.
    expect(BackendId.normalize('WebGL2'), BackendId.webgl);
    expect(BackendId.normalize('webgl2'), BackendId.webgl);
    expect(BackendId.normalize('webgl'), BackendId.webgl);
    expect(BackendId.normalize('Impeller'), BackendId.impeller);
    expect(BackendId.normalize('WebGPU'), BackendId.webgpu);
    expect(BackendId.normalize('the software rasteriser'), BackendId.cpu);
    expect(BackendId.normalize('wgpu'), BackendId.wgpu);
    expect(BackendId.normalize('the wgpu sidecar'), BackendId.wgpu);
  });

  test('every id of the engine\'s own reads back as itself', () {
    for (final id in BackendId.values) {
      expect(BackendId.normalize(id), id);
    }
  });

  test('an outside backend is matched exactly, not by prefix', () {
    // Mutation: match by prefix, and `webgpu-dawn` takes the engine's
    // WebGPU compiler.
    expect(BackendId.normalize('webgpu-dawn'), const BackendId('webgpu-dawn'));
    expect(BackendId.normalize('Vulkan'), const BackendId('Vulkan'));
  });

  test('a dotted id is an outside backend\'s for good, never an alias', () {
    // Mutation: answer `isEngineSpace` true for a dotted id, and `doctor`
    // cannot tell an outside backend that took a bare engine-space id from
    // one that took its own. The alias table holds no dotted spelling
    // today, so `normalize` keeping one as written is held here for the
    // minor that adds one.
    expect(
      BackendId.normalize('my_vulkan.vulkan'),
      const BackendId('my_vulkan.vulkan'),
    );
    expect(BackendId.normalize('acme.WebGL2'), const BackendId('acme.WebGL2'));
    for (final id in BackendId.values) {
      expect(BackendId.isEngineSpace(id), isTrue, reason: id);
    }
    expect(BackendId.isEngineSpace('my_vulkan.vulkan'), isFalse);
    expect(BackendId.isEngineSpace('vulkan'), isTrue);
  });
}
