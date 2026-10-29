/// The same two questions, asked of the browser half.
///
///     flutter test --platform chrome test/backend_choice_web_test.dart
///
/// **The web half could not be asked from the VM run, and said so.** Its
/// companion file explains that a VM test *is* the native half by construction,
/// and left the browser side to be covered "from the other side" — by
/// `flutter3d_webgl`'s own suite and by the games' web builds. That covered the
/// backend; it did not cover the choice. Nothing anywhere ran the four lines in
/// `backend_web.dart` that decide which browser backend a build opens, and the
/// day a second browser backend arrived those four lines stopped being obvious.
///
/// So: a browser run, over the same shape the VM test asserts, plus the one
/// thing that is new — which browser backend an ordinary web build draws
/// through. WebGPU since 1.0.0, WebGL2 where a build passes
/// `FLUTTER3D_WEBGPU=false`; run it both ways:
///
///     flutter test --platform chrome test/backend_choice_web_test.dart
///     flutter test --platform chrome --dart-define=FLUTTER3D_WEBGPU=false \
///         test/backend_choice_web_test.dart
///
/// A decision with nothing holding it is a default that moves.
@TestOn('browser')
library;

import 'package:flutter3d/flutter3d.dart' show DeviceUnavailableException;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/src/cpu_frame_presenter.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart'
    show CpuDevice, CpuShaderLibrary, builtinCpuShaders;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show RenderTargetDescriptor, TextureFormat;
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart' show WebGpuDevice;
import 'package:flutter_test/flutter_test.dart';

const bool _webGpuAsked = bool.fromEnvironment(
  'FLUTTER3D_WEBGPU',
  defaultValue: true,
);

/// Whether this browser opens a WebGPU device at all: an adapter handed
/// out, not merely `navigator.gpu` present.
Future<bool> _webGpuOpens() async {
  try {
    (await WebGpuDevice.open(width: 32, height: 24)).dispose();
    return true;
  } on DeviceUnavailableException {
    return false;
  }
}

void main() {
  test('a web build opens WebGPU first, and WebGL2 when told not to', () async {
    // Named rather than merely counted as a `GraphicsDevice`, because *which*
    // one is the whole assertion. Chrome under `flutter test` hands out a real
    // WebGPU adapter, so with nothing asked the device that arrives is
    // WebGPU's; with the probe compiled out, WebGL2's. The fallback wired the
    // wrong way round, or the default moved back, fails one run or the other.
    //
    // **A browser with no adapter to hand out takes the fallback.** Chrome on
    // a machine with no GPU and no Vulkan, as on the forge's Linux runner,
    // has no WebGPU, and there the build must open WebGL2 rather than fail:
    // the same assertion from the other side. WebGPU is asked first on its
    // own, so a browser that has an adapter is still held to opening it.
    final webGpu = _webGpuAsked && await _webGpuOpens();
    if (_webGpuAsked && !webGpu) {
      // ignore: avoid_print
      print('this browser hands out no WebGPU adapter: held to the fallback');
    }
    final device = await openDevice(width: 32, height: 24);

    expect(device, webGpu ? isA<WebGpuDevice>() : isA<WebGlDevice>());
    expect(
      device.shaders['MeshVertex'],
      isNotNull,
      reason: 'a device with no shader library cannot draw a frame',
    );
    device.dispose();
  });

  test('and says it draws at a size the caller chose', () {
    // The opposite of the native half's answer, and for a reason that is a
    // property of the backend rather than a preference: a WebGL canvas resets
    // its drawing buffer when it is resized, so the frame is drawn at one size
    // and stretched to the layout by CSS.
    expect(fixedResolution, isTrue);
  });

  test('a software device a page made itself is presented there too', () {
    // A browser build never opens the software rasteriser, but a page can
    // hand a view one (a replay, a test, a fallback of its own), and the view
    // then asks for its presenter. Mutation: take the CpuDevice presenter out
    // of the web registry, and this throws "no presenter added for
    // CpuDevice", as the reef's and the valley's replays did in Chrome.
    final device = CpuDevice(
      width: 8,
      height: 4,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    addTearDown(device.dispose);
    final frame = device.createTexture(
      const RenderTargetDescriptor(
        width: 8,
        height: 4,
        format: TextureFormat.r16g16b16a16Float,
      ),
    );
    expect(presentFrame(device, frame), isA<CpuFrame>());
  });
}
