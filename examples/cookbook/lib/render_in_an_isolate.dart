/// Render in an isolate: a model drawn on the software rasteriser away from
/// the UI thread and handed back as a PNG, the path a home-screen widget, a
/// share card or a thumbnail made in the background takes.
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';

void main() => runApp(const MaterialApp(home: RenderInAnIsolate()));

/// The model at [path] drawn 96 pixels square, as PNG bytes. Everything
/// happens in an isolate of its own: no GPU, no widget, nothing from the
/// asset bundle (which only the UI isolate can read), so the file is read
/// from disk and the device is the software rasteriser.
Future<Uint8List> renderPng(String path) => Isolate.run(() async {
  final shaders = CpuShaderLibrary(builtinCpuShaders());
  final device = CpuDevice(width: 96, height: 96, shaders: shaders);
  final model = await decodeModel(
    ModelLoadRequest(source: FileAssetSource(path)),
  );
  final asset = await ModelAsset.fromDocument(model, device: device);
  // A sun along -z, as the camera looks: the model lit from the front.
  final scene = Scene()..add(LightNode());
  asset.instantiateFitted(scene, length: 2.0, axis: 1);
  final camera = CameraNode()
    ..setPosition(0.0, 0.3, 3.5)
    ..lookAt(Vector3.zero());
  final frame = Renderer.create(device: device).render(
    width: 96,
    height: 96,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
  );
  // A fresh buffer of exactly the frame's bytes, top row first.
  final rgba = await device.readback(frame.frame);
  return encodePng(rgba.buffer.asUint8List(), 96, 96);
});

/// The robot rendered once, in the background, the first time it is shown.
final Future<Uint8List> robot = renderPng(
  'assets_src/models/RobotExpressive.glb',
);

/// The PNG [renderPng] made, shown as an ordinary image once it arrives.
class RenderInAnIsolate extends StatelessWidget {
  /// Takes nothing: the model and the size are fixed.
  const RenderInAnIsolate({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: robot,
    builder: (context, png) =>
        png.hasData ? Image.memory(png.data!) : const SizedBox(),
  );
}
