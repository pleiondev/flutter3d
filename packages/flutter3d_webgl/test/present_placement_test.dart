/// One device shows in many widgets, and none of them takes the keyboard.
///
///     flutter test --platform chrome test/present_placement_test.dart
///
/// The presenter showed the device's own canvas, and a canvas is one
/// element of the page: a second widget took it from the first, so a page
/// of product cards needed a device, and a WebGL context, a card, and met
/// the browser's cap on live contexts. Each presenter now owns a canvas the
/// frame is copied into. And the platform view's focus node sat in
/// Flutter's traversal, so a keyboard user tabbing through the page was
/// stranded on the picture.
///
/// The platform views are made by a registry of the test's own, as
/// Flutter's tests of `HtmlElementView` make them: the engine makes none
/// under `flutter test`.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter3d_webgl/src/webgl_device.dart'
    show WebGlDeviceInternals;
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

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
            made[args['id']! as int] = web.document.createElement(
              params['tagName']! as String,
            );
          }
          return null;
        });
  }

  final Map<int, web.Element> made = <int, web.Element>{};

  /// The canvases the presenters made.
  List<web.HTMLCanvasElement> get canvases => <web.HTMLCanvasElement>[
    for (final element in made.values) element as web.HTMLCanvasElement,
  ];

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

/// The green channel of [canvas]'s pixel at [x], [y].
int _green(web.HTMLCanvasElement canvas, int x, int y) {
  final context = canvas.getContext('2d')! as web.CanvasRenderingContext2D;
  return context.getImageData(x, y, 1, 1).data.toDart[1];
}

/// A device of [width] × [height] and a frame cleared to green on it.
Future<(WebGlDevice, TextureHandle)> _greenFrame(
  WidgetTester tester,
  int width,
  int height,
) async {
  final device = (await tester.runAsync(
    () => WebGlDevice.open(
      width: width,
      height: height,
      sources: webGlEngineShaders,
    ),
  ))!;
  addTearDown(device.dispose);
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

  testWidgets('two presenters of one device each show the frame on a canvas '
      'of their own', (tester) async {
    // Mutation: show the device's own canvas again — one element for two
    // widgets, and no canvas of the presenters' own.
    final (device, frame) = await _greenFrame(tester, 64, 32);
    Widget page() => Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: <Widget>[
          for (var card = 0; card < 2; card++)
            SizedBox(
              width: 64,
              height: 32,
              child: WebGlFramePresenter(device: device, frame: frame),
            ),
        ],
      ),
    );
    await tester.pumpWidget(page());
    await tester.pump();
    final canvases = views.canvases;
    expect(canvases, hasLength(2));
    for (final canvas in canvases) {
      expect(identical(canvas, device.canvas), isFalse);
      expect(canvas.width, 64);
      expect(canvas.height, 32);
      expect(_green(canvas, 0, 0), 255);
      expect(_green(canvas, 63, 31), 255);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a keyboard user tabs past the picture', (tester) async {
    // Mutation: leave the platform view in Flutter's traversal (no
    // `ExcludeFocus`) — the tab stops on the picture, not on what follows.
    final (device, frame) = await _greenFrame(tester, 16, 16);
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
              child: WebGlFramePresenter(device: device, frame: frame),
            ),
            Focus(focusNode: after, child: const SizedBox(width: 8, height: 8)),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(views.canvases, hasLength(1), reason: 'the platform view is made');
    before.requestFocus();
    await tester.pump();
    // What a tab does: the next node in the traversal takes the focus.
    before.nextFocus();
    await tester.pump();
    expect(after.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
