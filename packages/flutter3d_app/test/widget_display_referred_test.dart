/// A widget in the scene that keeps its colours — `A3`:
/// `WidgetTexture(displayReferred:)` and `WidgetSurface(displayReferred:)`,
/// both off by default.
///
///     flutter test test/widget_display_referred_test.dart
///
/// What the flag draws is held in `flutter3d_cpu`'s
/// `display_referred_test.dart`; here, that the widget's materials carry it
/// and that the default draws them as light, as before.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

GraphicsDevice _device() => CpuDevice(
  width: 4,
  height: 4,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a drawer makes unlit materials, display-referred when asked', () {
    final device = _device();
    final texture = device.createTexture(
      const RenderTargetDescriptor(
        width: 1,
        height: 1,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    final asLight = WidgetTexture(device).material(texture, name: 'tag');
    expect(asLight.displayReferred, isFalse);
    expect(asLight.lighting, LightingModel.unlit);
    expect(asLight.albedo, same(texture));
    expect(asLight.name, 'tag');
    final chosen = WidgetTexture(
      device,
      displayReferred: true,
    ).material(texture);
    expect(chosen.displayReferred, isTrue);
    expect(chosen.alphaMode, MaterialAlphaMode.blend);
  });

  testWidgets('a surface is drawn as light unless told otherwise', (
    tester,
  ) async {
    final device = _device();
    final plain = WidgetSurface(
      device: device,
      child: const ColoredBox(color: Color(0xFF112233)),
    );
    addTearDown(plain.dispose);
    expect(plain.node.material.displayReferred, isFalse);
    final chosen = WidgetSurface(
      device: device,
      displayReferred: true,
      child: const ColoredBox(color: Color(0xFF112233)),
    );
    addTearDown(chosen.dispose);
    expect(chosen.node.material.displayReferred, isTrue);
  });
}
