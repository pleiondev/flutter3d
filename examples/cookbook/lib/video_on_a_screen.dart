/// A video on a screen in the scene, a new frame written each time it draws.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: VideoOnAScreen()));

/// A screen in the scene showing a test pattern that scrolls: each frame is
/// written into one `VideoTexture`, which the screen's material keeps, so the
/// new picture shows with nothing rebound. A camera stream or a decoder hands
/// `write` its frames the same way, in RGBA, BGRA or YUV with its own strides.
class VideoOnAScreen extends StatefulWidget {
  /// Takes nothing: the texture is made once the view has opened its device.
  const VideoOnAScreen({super.key});

  @override
  State<VideoOnAScreen> createState() => _VideoOnAScreenState();
}

class _VideoOnAScreenState extends State<VideoOnAScreen> {
  final pixels = Uint8List(64 * 36 * 4);
  VideoTexture? screen;
  var shown = 0;

  void nextFrame(EngineFrame frame) {
    for (var i = 0, at = shown++; i < pixels.length; i += 4) {
      pixels.setAll(i, <int>[(i ~/ 4 + at) % 64 * 4, 90, 160, 255]);
    }
    screen?.write(VideoFrame.rgba(pixels, width: 64, height: 36)).ignore();
  }

  @override
  Widget build(BuildContext context) => Scene3D(
    onCreated: (scene) => setState(
      () => screen = VideoTexture(scene.device, width: 64, height: 36),
    ),
    onFrame: nextFrame,
    children: <Widget>[
      Camera3D(position: Vector3(0.0, 0.0, 3.0), target: Vector3.zero()),
      const Light3D.sun(),
      if (screen case final screen?)
        Material3D(
          albedo: screen.texture,
          children: <Widget>[
            Mesh3D(shape: CuboidShape(size: Vector3(3.2, 1.8, 0.05))),
          ],
        ),
    ],
  );
}
