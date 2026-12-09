/// One minimal class per base code outside this repository implements,
/// written the way an outside project writes it: `extends` (or `with`) and
/// the members the base leaves abstract, nothing more.
///
/// **What it is for is compiling.** `implementedOutside` in
/// `tool/structure/repository.dart` lists the bases (decision 6 of
/// `tasks/1.0-stability.md`), and the structure rule `a base implemented
/// outside gains a member only with a body` names a member added without a
/// default since the last release. This package is the same promise held by
/// the compiler: a bodiless member added to any of these bases makes the
/// class here abstract-incomplete, and the `analyze` step of CI fails on it.
/// So a class here gains a member only when the base's contract really asks
/// an implementation for a new one, which is a major release.
///
/// Every body throws: nothing here runs, and a body that pretended to work
/// would be a second implementation nobody tests.
library;

import 'dart:typed_data';

import 'package:flame_flutter3d/flame_flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show Storage;
import 'package:flutter3d_audio_core/flutter3d_audio_core.dart';
import 'package:flutter3d_core/flutter3d_core.dart'
    show LightingModelAddon, RenderStepAddon;
import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:flutter3d_net/flutter3d_net.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

Never _outside() => throw UnimplementedError('written to compile, not to run');

/// The HAL: a drawing device.
final class OutsideDevice extends GraphicsDevice {
  @override
  CommandEncoder beginRenderPass(RenderPassDescriptor descriptor) => _outside();
  @override
  DepthRange get depthRange => _outside();
  @override
  DeviceFeatures get features => _outside();
  @override
  DeviceLimits get limits => _outside();
  @override
  FramebufferOrigin get framebufferOrigin => _outside();
  @override
  Future<ByteData> readback(TextureHandle texture, {ScreenRect? region}) =>
      _outside();
  @override
  Future<LoadedShaderLibrary> loadShaders(ByteData bytes) => _outside();
  @override
  Future<void> overwriteTexture(
    TextureHandle target,
    ByteData rgba, {
    ScreenRect? region,
    int mipLevel = 0,
  }) => _outside();
  @override
  GeometryBuffer uploadGeometry(ByteData bytes, GeometryUsage usage) =>
      _outside();
  @override
  PipelineHandle createPipeline(
    ShaderHandle vertex,
    ShaderHandle fragment, {
    VertexLayoutDescriptor? layout,
  }) => _outside();
  @override
  ShaderLibrary get shaders => _outside();
  @override
  TextureFormat get defaultColorFormat => _outside();
  @override
  TextureFormat get defaultDepthStencilFormat => _outside();
  @override
  TextureFormat get hdrColorFormat => _outside();
  @override
  TextureFormatSupport textureFormatSupport(TextureFormat format) => _outside();
  @override
  TextureHandle createCubeRenderTarget({
    required int size,
    required TextureFormat format,
    int mipLevels = 1,
  }) => _outside();
  @override
  TextureHandle createCubeTextureFromPixels({
    required int size,
    required TextureFormat format,
    required List<ByteData> faces,
    List<List<ByteData>>? mipLevels,
  }) => _outside();
  @override
  TextureHandle createTextureFromPixels({
    required int width,
    required int height,
    required TextureFormat format,
    required ByteData pixels,
    List<ByteData>? mipLevels,
  }) => _outside();
  @override
  int get preferredSampleCount => _outside();
  @override
  void beginFrame() => _outside();
  @override
  void dispose() => _outside();
  @override
  void onFrameComplete(void Function() whenDone) => _outside();
  @override
  void overwriteGeometry(
    GeometryBuffer target,
    int offsetInBytes,
    ByteData bytes,
  ) => _outside();
  @override
  void releaseGeometry(GeometryBuffer geometry) => _outside();
  @override
  TextureHandle createTexture(TextureDescriptor descriptor) => _outside();
  @override
  void releaseTexture(TextureHandle texture) => _outside();
}

/// A physics backend.
final class OutsidePhysics extends PhysicsBackend {
  @override
  String get name => _outside();
}

/// Audio: a mixer behind the engine.
final class OutsideAudio extends AudioBackend {
  @override
  Future<void> preload(String asset) => _outside();
  @override
  VoiceId? start(VoiceStart voice) => _outside();
  @override
  bool isAlive(VoiceId voice) => _outside();
  @override
  void stop(VoiceId voice) => _outside();
  @override
  void update(VoiceUpdate voice) => _outside();
}

/// A model decoder.
final class OutsideDecoder extends ModelDecoder {
  @override
  Future<ModelDocument> decode(ModelDecodeContext context) => _outside();
  @override
  bool handles(ModelProbe probe) => _outside();
}

/// A model writer.
final class OutsideWriter extends ModelWriter {
  @override
  ModelWrite write(ModelWriteContext context) => _outside();
  @override
  String get name => _outside();
  @override
  String get says => _outside();
  @override
  String get suffix => _outside();
}

/// A network transport between peers.
final class OutsideWire extends PeerWire {
  @override
  void send(PeerSend context) => _outside();
}

/// A network transport to the model hub.
final class OutsideHubTransport extends HubTransport {
  @override
  Future<HubTransportResponse> load(HubTransportRequest request) => _outside();
}

/// Storage for documents.
final class OutsideStorage extends Storage {
  @override
  Future<String?> read(String name) => _outside();
  @override
  Future<void> remove(String name) => _outside();
  @override
  Future<void> write(String name, String contents) => _outside();
}

/// Where telemetry uploads go.
final class OutsideTelemetrySink extends TelemetrySink {
  @override
  Future<TelemetrySent> deliver(TelemetryUpload upload) => _outside();
}

/// A plugin.
final class OutsidePlugin extends Flutter3dPlugin {
  @override
  PluginManifest get manifest => _outside();
  @override
  void install(PluginHost host) => _outside();
}

/// A plugin: a genre.
final class OutsideGenre extends GenrePlugin<Object> {
  @override
  PluginManifest get manifest => _outside();
  @override
  Snapshot captureSimulation(Object simulation) => _outside();
  @override
  String get systemName => _outside();
  @override
  void restoreSimulation(GenreRestoreContext<Object> restore) => _outside();
  @override
  void stepSimulation(GenreStepContext<Object> step) => _outside();
}

/// A plugin: lighting models.
final class OutsideLighting extends LightingModelAddon {
  /// Lighting models of nobody's.
  const OutsideLighting() : super(id: 'outside.lighting', models: const []);
}

/// A plugin: render steps.
final class OutsideRenderSteps extends RenderStepAddon {
  /// Render steps of nobody's.
  const OutsideRenderSteps()
    : super(id: 'outside.render_steps', provides: const []);
}

/// The Flame clock a game mixes in.
final class OutsideClock with StepClock {}
