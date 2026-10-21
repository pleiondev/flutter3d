/// What `WebGpuDevice.open` asks the browser for, from a `DeviceRequest`.
///
/// Pure Dart: the adapter options and the device label are decided by
/// functions the VM can run, and `open` hands their answers to the browser.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgpu/src/webgpu_formats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('a device request reaches the adapter', () {
    test('the power preference is the request\'s, none by default', () {
      // Mutation: hard-code 'high-performance' again. A laptop asked for the
      // integrated GPU then wakes the discrete one.
      expect(webgpuPowerPreference(null), isNull);
      expect(
        webgpuPowerPreference(const DeviceRequest(width: 1, height: 1)),
        isNull,
      );
      expect(
        webgpuPowerPreference(
          const DeviceRequest(
            width: 1,
            height: 1,
            powerPreference: PowerPreference.lowPower,
          ),
        ),
        'low-power',
      );
      expect(
        webgpuPowerPreference(
          const DeviceRequest(
            width: 1,
            height: 1,
            powerPreference: PowerPreference.highPerformance,
          ),
        ),
        'high-performance',
      );
    });

    test('the label is the request\'s, the engine\'s name without one', () {
      // Mutation: hard-code 'flutter3d'. A GPU debugger then shows every
      // device of a page under one name.
      expect(webgpuDeviceLabel(null), 'flutter3d');
      expect(
        webgpuDeviceLabel(const DeviceRequest(width: 1, height: 1)),
        'flutter3d',
      );
      expect(
        webgpuDeviceLabel(
          const DeviceRequest(width: 1, height: 1, label: 'editor'),
        ),
        'editor',
      );
    });
  });
}
