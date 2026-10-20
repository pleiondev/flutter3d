/// A view whose drawn alpha is below one shows what is behind it.
///
///     flutter test test/view_alpha_test.dart
///
/// The frame's alpha is the scene's: a clear colour with alpha nought leaves
/// the background transparent through the composite, and the presenter shows
/// the widget behind the view there, premultiplied, as the WebGL2, WebGPU
/// and Impeller presenters do (`present_alpha_test.dart` in the first two).
/// Here on the software backend, through the presenter the view picks
/// itself.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 24;

void main() {
  setUp(() {
    TestWidgetsFlutterBinding
            .instance
            .platformDispatcher
            .views
            .first
            .devicePixelRatio =
        1.0;
  });

  testWidgets('a transparent clear shows the red box behind the view', (
    tester,
  ) async {
    // Mutation: write alpha one in the composite, or present the CPU frame
    // opaque, and the corner is the clear colour's black, not red.
    final device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final boundary = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: _size.toDouble(),
              height: _size.toDouble(),
              child: Stack(
                children: <Widget>[
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0xFFFF0000)),
                  ),
                  Positioned.fill(
                    child: Scene3D(
                      clearColor: LinearColor(0.0, 0.0, 0.0, 0.0),
                      device: DeviceSettings(device: device),
                      view: const ViewSettings(
                        frames: FrameDemand.onRequest,
                        warmUp: false,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    // The CPU presenter decodes its pixels on the real event loop.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ByteData bytes = (await tester.runAsync<ByteData?>(() async {
      final image = await render.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data;
    }))!;
    final pixels = bytes.buffer.asUint8List();
    expect(pixels.sublist(0, 4), <int>[255, 0, 0, 255]);
    final centre = ((_size ~/ 2) * _size + _size ~/ 2) * 4;
    expect(pixels.sublist(centre, centre + 4), <int>[255, 0, 0, 255]);
  });
}
