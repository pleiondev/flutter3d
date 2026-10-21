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
}
