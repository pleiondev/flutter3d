/// What the tests of the steps with stages of this package's own install
/// into: a renderer on the recording device, the `RuntimeShaders` a
/// `Flutter3dView` hands its plugins, built for the software rasteriser, a
/// scene with a camera, and what each frame bound to a stage.
///
/// The recording device draws no picture, so what is held is what reaches
/// the stage: which frames draw it, and the uniforms it draws with. The
/// pictures are the goldens' on the four backends.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/data_plugins.dart'
    show RuntimeBackends, RuntimeShaders;
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dPlugin, PluginManager, PluginRegistry;
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:vector_math/vector_math.dart';

/// A renderer on a [FakeBackend], with [shaders] beside its steps.
final class RuntimeStage {
  RuntimeStage._(this.device, this.renderer, this.shaders, this.camera);

  factory RuntimeStage() {
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    final shaders = RuntimeShaders(
      backend: RuntimeBackends.cpu,
      loadShaders: device.loadShaders,
      addMaterials: renderer.renderSteps.addMaterials,
    );
    final camera = CameraNode()
      ..setPosition(0.0, 2.0, 4.0)
      ..lookAt(Vector3.zero());
    return RuntimeStage._(device, renderer, shaders, camera);
  }

  /// The frame's width and height: wider than tall, so an aspect that is
  /// not one shows.
  static const int width = 32, height = 24;

  final FakeBackend device;
  final Renderer renderer;
  final RuntimeShaders shaders;
  final CameraNode camera;

  /// A plugin host over the renderer's steps and [shaders], with [plugins]
  /// installed.
  PluginManager install(Iterable<Flutter3dPlugin> plugins) => PluginTestHost(
    registries: <PluginRegistry>[renderer.renderSteps, shaders],
  ).install(plugins);

  /// A plugin host over the renderer's steps alone, as an engine put
  /// together by hand has, with [plugins] installed.
  PluginManager installWithoutShaders(Iterable<Flutter3dPlugin> plugins) =>
      PluginTestHost(
        registries: <PluginRegistry>[renderer.renderSteps],
      ).install(plugins);

  /// One frame drawn, and the `MaterialParams` block each draw of the stage
  /// [stage] was handed in it, by member.
  ({FrameResult result, List<Map<String, List<double>>> params}) frame(
    String stage,
  ) {
    final before = device.passes.length;
    final result = renderer.render(
      width: width,
      height: height,
      scene: Scene()..add(camera),
      views: <CameraView>[CameraView(camera: camera)],
    );
    return (
      result: result,
      params: <Map<String, List<double>>>[
        for (final pass in device.passes.skip(before))
          for (final block in pass.recordedOf<RecordedUniformBlock>())
            if (block.shader.name == stage && block.block == 'MaterialParams')
              <String, List<double>>{
                for (final MapEntry(:key, :value) in block.members.entries)
                  key: List<double>.of(value),
              },
      ],
    );
  }
}

/// [values] as the 32-bit floats a uniform carries them in.
List<double> f32(List<double> values) => Float32List.fromList(values).toList();
