/// A still with a transparent background, ready to lay over a page.
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: CutOutStill()));

/// The robot in a viewer, and an orange card beside it that takes a still of
/// the view when tapped, with the frame's alpha kept (`PhotoAlpha.keep`):
/// where the scene draws nothing the still is transparent, so the card shows
/// through round the robot as it would under a sticker, with no backdrop to
/// cut out afterwards. `savePhoto` takes the same `alpha:` and writes the
/// cut-out as a PNG.
class CutOutStill extends StatefulWidget {
  /// Takes nothing: no still is taken until the card is tapped.
  const CutOutStill({super.key});

  @override
  State<CutOutStill> createState() => _CutOutStillState();
}

class _CutOutStillState extends State<CutOutStill> {
  final viewer = ModelViewer3DController();
  ui.Image? still;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      Expanded(
        child: ModelViewer3D(
          source: 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1',
          semanticsLabel: 'A small robot that waves',
          controller: viewer,
        ),
      ),
      Expanded(
        child: GestureDetector(
          onTap: () async {
            final taken = await viewer.capture(alpha: PhotoAlpha.keep);
            setState(() => still = taken);
          },
          child: ColoredBox(
            color: Colors.orange,
            child: RawImage(image: still),
          ),
        ),
      ),
    ],
  );
}
