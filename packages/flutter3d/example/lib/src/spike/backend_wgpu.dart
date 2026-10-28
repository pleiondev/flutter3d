/// The wgpu drawing device, for drawing the golden set through wgpu-native.
///
/// Selected at build time, as the software backend is:
///
///     flutter build macos --dart-define=wgpuBackend=true
///
/// which is what `tool/golden.sh --wgpu` does. On a Mac it draws on Metal,
/// on a Linux runner on Vulkan, Mesa's lavapipe where there is no GPU: the
/// same scenes, recorded into `flutter3d_wgpu/test/goldens` and held to
/// Impeller's set by `flutter3d_app/test/wgpu_cross_backend_test.dart`.
///
/// **Which adapter is the environment's**, by the names the package's own
/// tests read: `F3D_WGPU_BACKEND` (`metal`, `vulkan`, `dx12`, `gl`) and
/// `F3D_WGPU_FALLBACK=1` for the software adapter, so a CI runner asks for
/// lavapipe by name rather than taking whatever wgpu finds first.
library;

import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show openDevice;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu.dart'
    show webGpuFullscreenUvLocationOf;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';

/// Whether this build was asked for the wgpu drawing device.
const bool kUseWgpuBackend = bool.fromEnvironment('wgpuBackend');

/// The wgpu drawing device over the engine's WGSL, opened through a
/// registry of wgpu alone so `presentFrame` finds its presenter.
Future<GraphicsDevice> createWgpuBackend({
  required int width,
  required int height,
}) => openDevice(width: width, height: height, registry: _wgpuOnly());

/// Where the device's full-screen stages hand a run-time WGSL stage its
/// coordinates: those of [webGpuEngineShaders], which the device was opened
/// over; null for any other device.
int? wgpuFullscreenUvLocation(GraphicsDevice device) =>
    WgpuDrawing.draws(device)
    ? webGpuFullscreenUvLocationOf(webGpuEngineShaders)
    : null;

/// The adapter's backend `F3D_WGPU_BACKEND` names, or null for the
/// platform's own.
WgpuBackend? get _askedBackend =>
    switch (Platform.environment['F3D_WGPU_BACKEND']) {
      null || '' => null,
      final String name =>
        WgpuBackend.byName(name) ??
            (throw ArgumentError('F3D_WGPU_BACKEND=$name names no backend')),
    };

DeviceRegistry _wgpuOnly() => DeviceRegistry()
  ..addBackend(
    BackendId.wgpu,
    (DeviceRequest request) => WgpuDrawing.open(
      request: request,
      stages: webGpuEngineShaders,
      backend: _askedBackend,
      fallbackAdapter: Platform.environment['F3D_WGPU_FALLBACK'] == '1',
    ),
  )
  ..addPresenterWhere(WgpuDrawing.draws, _offScreen);

/// Shows nothing. A golden run reads its frame back from the device and
/// keeps its window off every screen, and a presenter that copied every
/// frame back as well would read the target twice a frame for a picture
/// nobody sees.
Widget _offScreen(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();
