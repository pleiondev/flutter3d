/// The engine's stages a WebGPU device reads: only once the browser has
/// handed out an adapter, and offered afterwards as `WebGpuEngineStages`.
///
///     flutter test --platform chrome test/engine_stages_test.dart
///
/// The view tries WebGPU first and falls back to WebGL2, so in a browser
/// without WebGPU `WebGpuDevice.open` is the step before the page's real
/// device. Reading the stages first made that page fetch the WebGPU
/// bundle, 0.39 MB gzipped of the example's, beside the WebGL2 one it
/// draws with. And the view's run-time shaders splice a material into the
/// stages the device offers, never the compiled table, whose name alone
/// keeps it in `main.dart.js`.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart' show WebGpuEngineStages;
import 'package:flutter3d_webgpu/src/webgpu_device.dart';
import 'package:flutter_test/flutter_test.dart';

import 'quad_stages.dart';

/// Hides `navigator.gpu` until the test ends, as a browser without WebGPU
/// has none.
void _withoutWebGpu() {
  final object = globalContext['Object']! as JSObject;
  final prototype =
      (globalContext['Navigator']! as JSObject)['prototype']! as JSObject;
  final saved = object.callMethod<JSAny?>(
    'getOwnPropertyDescriptor'.toJS,
    prototype,
    'gpu'.toJS,
  );
  final hidden = JSObject()
    ..['configurable'] = true.toJS
    ..['get'] = (() => null).toJS;
  object.callMethod<JSAny?>(
    'defineProperty'.toJS,
    prototype,
    'gpu'.toJS,
    hidden,
  );
  addTearDown(() {
    if (saved == null) {
      prototype.delete('gpu'.toJS);
    } else {
      object.callMethod<JSAny?>(
        'defineProperty'.toJS,
        prototype,
        'gpu'.toJS,
        saved,
      );
    }
  });
}

void main() {
  test(
    'a browser without WebGPU is refused before the shaders are read',
    () async {
      // Mutation: read the engine's stages at the top of WebGpuDevice.open, as
      // before. The project's WebGPU bundle is asked for, and fetched, by a
      // page that is about to fall back to WebGL2.
      _withoutWebGpu();
      final asked = <String>[];
      await expectLater(
        WebGpuDevice.open(
          width: 4,
          height: 4,
          loadAsset: (String key) async {
            asked.add(key);
            return null;
          },
        ),
        throwsA(isA<DeviceUnavailableException>()),
      );
      expect(asked, isEmpty);
    },
  );

  test('an open device offers the stages it was opened over', () async {
    // Mutation: leave WebGpuEngineStages out of the device's extensions.
    // The view's run-time shaders find no stages and a plugin's material
    // on WebGPU is off.
    final WebGpuDevice device;
    try {
      device = await WebGpuDevice.open(width: 4, height: 4, stages: quadStages);
    } on DeviceUnavailableException {
      markTestSkipped('this browser hands out no WebGPU adapter');
      return;
    }
    addTearDown(device.dispose);
    expect(device.extension<WebGpuEngineStages>()?.stages, same(quadStages));
  });
}
