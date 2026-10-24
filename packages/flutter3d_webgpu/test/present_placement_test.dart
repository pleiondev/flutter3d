/// One device shows in many widgets, a context per canvas, and none of
/// them takes the keyboard.
///
///     flutter test --platform chrome test/present_placement_test.dart
///
/// The presenter showed the device's own canvas, and a canvas is one
/// element of the page: a second widget took it from the first. Each
/// presenter now owns a canvas, configured for the device, that the frame
/// is copied into. And the platform view's focus node sat in Flutter's
/// traversal, so a keyboard user tabbing through the page was stranded on
/// the picture.
///
/// The platform views are made by a registry of the test's own, as
/// Flutter's tests of `HtmlElementView` make them: the engine makes none
/// under `flutter test`.
@TestOn('browser')
@JS()
library;

import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart';
import 'package:flutter_test/flutter_test.dart';

import 'quad_stages.dart';

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external _Element createElement(String tag);
}

extension type _Element._(JSObject _) implements JSObject {
  external int get width;
  external int get height;
  external JSObject? getContext(String id);
}

extension type _Context._(JSObject _) implements JSObject {
  external JSObject? getConfiguration();
}

/// The engine's half of making a platform view, done here: the elements
/// made, by id.
final class _Views implements ui_web.PlatformViewRegistry {
  _Views() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, (
          MethodCall call,
        ) async {
          if (call.method == 'create') {
            final args = call.arguments as Map<Object?, Object?>;
            final params = args['params']! as Map<Object?, Object?>;
            made[args['id']! as int] = _document.createElement(
              params['tagName']! as String,
            );
          }
          return null;
        });
  }

  final Map<int, _Element> made = <int, _Element>{};

  @override
  bool registerViewFactory(
    String viewType,
    // The registry's own signature, which this implements.
    // ignore: prefer-explicit-function-type
    Function viewFactory, {
    bool isVisible = true,
  }) => true;

  @override
  Object getViewById(int viewId) => made[viewId]!;

  void dispose() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform_views, null);
}

/// A device and a frame of [width] × [height] on it, or null where the
/// browser hands out no WebGPU adapter.
Future<(WebGpuDevice, TextureHandle)?> _frame(
  WidgetTester tester,
  int width,
  int height,
) async {
  final WebGpuDevice? device;
  try {
    device = await tester.runAsync(
      () => WebGpuDevice.open(width: 8, height: 8, stages: quadStages),
    );
  } on DeviceUnavailableException {
    return null;
  }
  addTearDown(device!.dispose);
  final frame = device.createTexture(
    RenderTargetDescriptor(
      width: width,
      height: height,
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
  );
  device
      .beginRenderPass(
        RenderPassDescriptor(
          colors: <ColorTarget>[
            ColorTarget(
              texture: frame,
              clearValue: ClearColor(0.0, 1.0, 0.0, 1.0),
            ),
          ],
        ),
      )
      .submit();
  return (device, frame);
}

void main() {
  late _Views views;

  setUp(() {
    views = _Views();
    ui_web.debugOverridePlatformViewRegistry(views);
  });

  tearDown(() {
    ui_web.debugOverridePlatformViewRegistry(null);
    views.dispose();
  });

  testWidgets('two presenters of one device each configure a canvas of '
      'their own and take the frame\'s size', (tester) async {
    // Mutation: show the device's own canvas again — no canvas of the
    // presenters' own, and nothing configured on one.
    final made = await _frame(tester, 48, 24);
    if (made == null) {
      markTestSkipped('no WebGPU in this browser');
      return;
    }
    final (device, frame) = made;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: <Widget>[
            for (var card = 0; card < 2; card++)
              SizedBox(
                width: 48,
                height: 24,
                child: WebGpuFramePresenter(device: device, frame: frame),
              ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(views.made, hasLength(2));
    for (final canvas in views.made.values) {
      expect(canvas.width, 48);
      expect(canvas.height, 24);
      final context = canvas.getContext('webgpu')! as _Context;
      expect(context.getConfiguration(), isNotNull);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a keyboard user tabs past the picture', (tester) async {
    // Mutation: leave the platform view in Flutter's traversal (no
    // `ExcludeFocus`) — the tab stops on the picture, not on what follows.
    final made = await _frame(tester, 16, 16);
    if (made == null) {
      markTestSkipped('no WebGPU in this browser');
      return;
    }
    final (device, frame) = made;
    final before = FocusNode(debugLabel: 'before');
    final after = FocusNode(debugLabel: 'after');
    addTearDown(before.dispose);
    addTearDown(after.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: <Widget>[
            Focus(
              focusNode: before,
              child: const SizedBox(width: 8, height: 8),
            ),
            SizedBox(
              width: 16,
              height: 16,
              child: WebGpuFramePresenter(device: device, frame: frame),
            ),
            Focus(focusNode: after, child: const SizedBox(width: 8, height: 8)),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(views.made, hasLength(1), reason: 'the platform view is made');
    before.requestFocus();
    await tester.pump();
    // What a tab does: the next node in the traversal takes the focus.
    before.nextFocus();
    await tester.pump();
    expect(after.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
