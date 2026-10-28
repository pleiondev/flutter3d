/// The wgpu drawing device is opened over the browser's own table of the
/// engine's WGSL, not a copy of it in a second model.
library;

import 'package:flutter3d_app/src/wgpu_engine_stages.dart';
import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one table, one model, for both WebGPU devices', () {
    // Mutation: build the table field by field into a model of its own
    // again, and a field the copy forgets is lost on the native device.
    expect(wgpuEngineStages, same(webGpuEngineShaders));
    expect(wgpuEngineStages.names, isNotEmpty);
  });
}
