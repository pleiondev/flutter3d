/// A `Model3D` says where its load stands, in the states every loader
/// speaks (`AssetLoadState`), so a viewer's progress reads the widget the
/// way it reads a cache.
///
///     flutter test test/scene_widgets_model_load_state_test.dart
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

CpuDevice _device() => CpuDevice(
  width: 32,
  height: 24,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.contain,
  FilterQuality quality = FilterQuality.low,
}) => const SizedBox.expand();

Future<void> _pump(WidgetTester tester, Widget model) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Scene3D(
        device: DeviceSettings(device: _device(), presenter: _noPresenter),
        view: const ViewSettings(frames: FrameDemand.onRequest, warmUp: false),
        children: <Widget>[model],
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a load of the caller\'s own goes loading, then uploaded', (
    tester,
  ) async {
    // Mutation: drop the call in `_place`, and a viewer's bar never ends.
    final arrived = Completer<ModelAsset>();
    final told = <AssetLoadTransition<String>>[];
    late GraphicsDevice device;
    await _pump(
      tester,
      Model3D(
        load: (GraphicsDevice d) {
          device = d;
          return arrived.future;
        },
        onLoadState: told.add,
      ),
    );
    expect(told.map((t) => t.state), <AssetLoadState>[AssetLoadState.loading]);

    arrived.complete(
      await ModelAsset.fromDocument(const PlainModelDocument(), device: device),
    );
    await tester.pump();
    await tester.pump();
    expect(told.map((t) => t.state), <AssetLoadState>[
      AssetLoadState.loading,
      AssetLoadState.uploaded,
    ]);
    // Each move says where it came from, keyed as the node is named.
    expect(told.first.previous, isNull);
    expect(told.last.previous, AssetLoadState.loading);
    expect(told.map((t) => t.key), everyElement('model'));
  });

  testWidgets('a load that fails ends failed, and why goes where it went '
      'before', (tester) async {
    final states = <AssetLoadState>[];
    final failures = <Model3DFailure>[];
    await _pump(
      tester,
      Model3D(
        load: (GraphicsDevice device) async =>
            throw const FormatException('not a model'),
        onLoadState: (AssetLoadTransition<String> t) => states.add(t.state),
        onError: failures.add,
      ),
    );
    await tester.pump();
    expect(states, <AssetLoadState>[
      AssetLoadState.loading,
      AssetLoadState.failed,
    ]);
    expect(failures, hasLength(1));
  });

  testWidgets('a widget gone while it loads is told nothing more', (
    tester,
  ) async {
    final arrived = Completer<ModelAsset>();
    final states = <AssetLoadState>[];
    await _pump(
      tester,
      Model3D(
        load: (GraphicsDevice device) => arrived.future,
        onLoadState: (AssetLoadTransition<String> t) => states.add(t.state),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    arrived.completeError(StateError('too late'), StackTrace.current);
    await tester.pump();
    expect(states, <AssetLoadState>[AssetLoadState.loading]);
  });
}
