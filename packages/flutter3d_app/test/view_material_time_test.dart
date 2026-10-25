/// A view hands its time to the materials it draws: what a stage of the
/// material language's version 5 reads as `time` is the seconds the view's
/// `TimeSource` answered, so a world stepped by hand or replayed from a log
/// draws its materials at the world's time.
///
///     flutter test test/view_material_time_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_core/flutter3d_core.dart'
    show describeMaterial, parseMaterial;
import 'package:flutter3d_hardware/testing.dart'
    show FakeBackend, RecordedUniformBlock;
import 'package:flutter_test/flutter_test.dart';

const String _pulse = '''
f3dmat 5
material acme_view_Pulse {
  fragment { return vec4(albedo * (0.5 + 0.5 * sin(time)), alpha); }
}
''';

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

/// The `f3d_frame` the last frame [device] recorded bound to the pulse.
List<double>? _frame(FakeBackend device) {
  List<double>? found;
  for (final pass in device.passes) {
    for (final block in pass.commands.whereType<RecordedUniformBlock>()) {
      if (block.shader.name.startsWith('acme_view_Pulse') &&
          block.block == 'MaterialParams') {
        found = block.members['f3d_frame'];
      }
    }
  }
  return found;
}

void main() {
  testWidgets("a material's time is the view's, moved by hand", (tester) async {
    final device = FakeBackend();
    final time = ManualTime();
    final program = parseMaterial(_pulse);
    final model = describeMaterial(
      program,
    ).lightingModel(label: 'Pulse', shaderName: 'acme_view_Pulse');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 32,
          height: 24,
          child: Flutter3dView(
            time: time,
            device: DeviceSettings(device: device, presenter: _noPresenter),
            view: const ViewSettings(warmUp: false),
            onCreated: (engine) => engine.scene.add(
              MeshNode(
                DeviceMesh.upload(device, const PlaneShape().build()),
                RenderMaterial(
                  lighting: model,
                  parameters: MaterialParameters(schema: program.schema),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    // Mutation: hand the renderer the view's settings as they are, and the
    // material reads the renderer's clock, which ran while the world stood.
    expect(_frame(device)?[0], 0.0);
    time.advance(1.25);
    await tester.pump(const Duration(microseconds: 16667));
    await tester.pump(const Duration(microseconds: 16667));
    expect(_frame(device)?[0], closeTo(1.25, 1e-6));
    expect(_frame(device)?[1], 0.0);
  });
}
