/// `WebXrSession` against a browser whose XR system is a stand-in: the
/// session asks for what it should, reads the frames, the input, planes,
/// rays and anchors back in the engine's words, and the picture the engine
/// hands back lands upright in each view's viewport of the layer.
///
///     flutter test --platform chrome test/web_xr_session_web_test.dart
///
/// No headset or phone is in the room, so `navigator.xr` is a script of
/// this file's own with WebXR's names: what it cannot prove is that a real
/// browser's frames arrive as the specification says, which the hardware
/// proof does. What it does prove runs on the real WebGL2: the copy of the
/// engine's image into this session's own context, and the blit into the
/// layer's framebuffer, read back pixel by pixel.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter3d_webgl/flutter3d_webgl.dart';
import 'package:flutter_test/flutter_test.dart';

/// A WebXR system with nothing behind it: sessions that hand out frames
/// when told to (`tick`), two eyes at 1.6 m, a layer of 8×4 whose views are
/// its halves and whose framebuffer is the session's own canvas, a hit at
/// 1.6 m ahead on the floor, one plane, and anchors.
const String _fakeXr = r'''
(function () {
  const pose = (x, y, z) => ({
    transform: {
      position: { x: x, y: y, z: z, w: 1 },
      orientation: { x: 0, y: 0, z: 0, w: 1 },
    },
  });
  function projection(l, r, b, t) {
    const n = 0.1, f = 100;
    l = n * Math.tan(l); r = n * Math.tan(r);
    b = n * Math.tan(b); t = n * Math.tan(t);
    return new Float32Array([
      2 * n / (r - l), 0, 0, 0,
      0, 2 * n / (t - b), 0, 0,
      (r + l) / (r - l), (t + b) / (t - b), -(f + n) / (f - n), -1,
      0, 0, -2 * f * n / (f - n), 0,
    ]);
  }
  window.XRWebGLLayer = class {
    constructor(session, gl, options) {
      this.framebuffer = null;
      this.framebufferWidth = 8;
      this.framebufferHeight = 4;
      this.options = options;
      session.gl = gl;
      session.layer = this;
      // What each upload into the session's context was made from: an
      // element the device handed over, or pixels read back.
      session.uploads = [];
      const texImage2D = gl.texImage2D;
      gl.texImage2D = function (...args) {
        const source = args[args.length - 1];
        session.uploads.push(ArrayBuffer.isView(source) ? 'pixels' : 'element');
        return texImage2D.apply(gl, args);
      };
    }
    getViewport(view) { return view.viewport; }
  };
  window.XRRay = class {
    constructor(origin, direction) { this.origin = origin; this.direction = direction; }
  };
  window.XRRigidTransform = class {
    constructor(position, orientation) {
      this.position = position; this.orientation = orientation;
    }
  };
  class Frame {
    constructor(session) { this.session = session; }
    getViewerPose(space) {
      const eye = (x, l, r, viewport) => Object.assign(pose(x, 1.6, 0), {
        projectionMatrix: projection(l, r, -0.96, 0.87),
        viewport: viewport,
      });
      return Object.assign(pose(0, 1.6, 0), {
        views: [
          eye(-0.032, -0.94, 0.79, { x: 0, y: 0, width: 4, height: 4 }),
          eye(0.032, -0.79, 0.94, { x: 4, y: 0, width: 4, height: 4 }),
        ],
      });
    }
    getPose(space, base) {
      if (space.kind === 'aim') return pose(0.2, 1.2, -0.3);
      if (space.kind === 'plane') return pose(0, 0, -2);
      return null;
    }
    getHitTestResults(source) {
      return [{ getPose: (base) => pose(0, 0, -1.6) }];
    }
    createAnchor(transform, space) {
      this.session.anchors.push(transform);
      return Promise.resolve({ anchorSpace: { kind: 'anchor' } });
    }
    getJointPose(joint, base) { return null; }
    get detectedPlanes() { return this.session.planes; }
    getDepthInformation(view) {
      if (!this.session.init.depthSensing) throw new DOMException('no depth');
      return {
        width: 2,
        height: 1,
        rawValueToMeters: 0.001,
        data: new Uint16Array([1500, 0]).buffer,
        normDepthBufferFromNormView: {
          matrix: new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
        },
      };
    }
  }
  class Session extends EventTarget {
    constructor(mode, init) {
      super();
      this.mode = mode;
      this.init = init;
      this.callbacks = [];
      this.inputSources = [];
      this.anchors = [];
      this.hitSources = [];
      this.visibilityState = 'visible';
      this.ended = false;
      this.planes = new Set([{
        planeSpace: { kind: 'plane' },
        polygon: [
          { x: -1, y: 0, z: -0.5, w: 1 }, { x: 1, y: 0, z: -0.5, w: 1 },
          { x: 1, y: 0, z: 0.5, w: 1 }, { x: -1, y: 0, z: 0.5, w: 1 },
        ],
        orientation: 'horizontal',
        lastChangedTime: 1,
      }]);
      this.enabledFeatures = ['viewer', 'local']
        .concat(init.requiredFeatures || [], init.optionalFeatures || []);
      this.depthUsage = init.depthSensing ? 'cpu-optimized' : undefined;
      this.depthDataFormat = init.depthSensing ? 'luminance-alpha' : undefined;
    }
    requestReferenceSpace(type) { return Promise.resolve({ kind: type }); }
    requestAnimationFrame(callback) {
      this.callbacks.push(callback);
      return this.callbacks.length;
    }
    updateRenderState(state) { this.renderState = state; }
    end() {
      this.ended = true;
      this.dispatchEvent(new Event('end'));
      return Promise.resolve();
    }
    requestHitTestSource(options) {
      const source = { options: options, cancelled: false };
      source.cancel = () => { source.cancelled = true; };
      this.hitSources.push(source);
      return Promise.resolve(source);
    }
    tick(time) {
      const callbacks = this.callbacks;
      this.callbacks = [];
      const frame = new Frame(this);
      for (const callback of callbacks) callback(time, frame);
    }
    select(type, source) {
      const event = new Event(type);
      event.inputSource = source;
      this.dispatchEvent(event);
    }
    pixel(x, y) {
      const out = new Uint8Array(4);
      this.gl.bindFramebuffer(this.gl.READ_FRAMEBUFFER, null);
      this.gl.readPixels(x, y, 1, 1, this.gl.RGBA, this.gl.UNSIGNED_BYTE, out);
      return Array.from(out);
    }
  }
  return function makeFakeXr(options) {
    return {
      requests: [],
      isSessionSupported(mode) { return Promise.resolve(mode !== 'immersive-vr'); },
      requestSession(mode, init) {
        this.requests.push(mode);
        if (options.refuse) {
          return Promise.reject(new DOMException('no gesture', options.refuse));
        }
        this.last = new Session(mode, init);
        return Promise.resolve(this.last);
      },
    };
  };
})()
''';

extension type _FakeSystem._(JSObject _) implements JSObject {
  external JSArray<JSString> get requests;
  external _FakeSession get last;
}

extension type _FakeSession._(JSObject _) implements JSObject {
  external JSObject get init;
  external JSArray<JSObject> get inputSources;
  external JSArray<JSObject> get anchors;
  external JSArray<JSObject> get hitSources;
  external bool get ended;
  external JSArray<JSString> get uploads;
  external void tick(double time);
  external void select(String type, JSObject source);
  external JSArray<JSNumber> pixel(int x, int y);
}

_FakeSystem _system({String? refuse}) {
  final make = globalContext.callMethod<JSFunction>('eval'.toJS, _fakeXr.toJS);
  return make.callAsFunction(null, <String, Object?>{'refuse': refuse}.jsify())!
      as _FakeSystem;
}

List<int> _rgba(JSArray<JSNumber> pixel) => <int>[
  for (final channel in pixel.toDart) channel.toDartInt,
];

/// Four by four RGBA8 texels: [top] in the upper two rows, [bottom] below.
Uint8List _halves(List<int> top, List<int> bottom) => Uint8List.fromList(<int>[
  for (var row = 0; row < 4; row++)
    for (var column = 0; column < 4; column++) ...(row < 2 ? top : bottom),
]);

void main() {
  test('the browser is asked what it supports, in its own names', () async {
    final found = await WebXrSession.query(system: _system());
    expect(found, contains(XrCapability.immersiveAr));
    expect(found, contains(XrCapability.hitTest));
    expect(found, contains(XrCapability.inline));
    expect(found, isNot(contains(XrCapability.immersiveVr)));
  });

  test('a phone\'s AR session: frames, input, planes, rays, anchors, and '
      'the picture in the layer', () async {
    final system = _system();
    final session = WebXrSession(system: system);
    await session.begin(
      const XrSessionRequest(
        mode: XrCapability.immersiveAr,
        optional: <XrCapability>{
          XrCapability.hitTest,
          XrCapability.anchors,
          XrCapability.planes,
        },
      ),
    );
    // `start` takes the session `begin` asked for; the browser is asked
    // once.
    await session.start(const XrSessionRequest(mode: XrCapability.immersiveAr));
    expect(system.requests.toDart.map((m) => m.toDart), <String>[
      'immersive-ar',
    ]);
    final fake = system.last;
    final optional = fake.init.getProperty<JSArray<JSString>>(
      'optionalFeatures'.toJS,
    );
    expect(optional.toDart.map((f) => f.toDart), <String>[
      'local-floor',
      'hit-test',
      'anchors',
      'plane-detection',
    ]);
    expect(session.state, XrSessionState.ready);
    expect(session.capabilities, contains(XrCapability.hitTest));
    expect(session.capabilities, contains(XrCapability.passthrough));

    // A tap on the screen: a transient source, held while selecting.
    final tap =
        <String, Object?>{
              'handedness': 'none',
              'targetRaySpace': <String, String>{'kind': 'aim'},
              'profiles': <String>['generic-touchscreen'],
            }.jsify()!
            as JSObject;
    fake.inputSources.setProperty(0.toJS, tap);
    fake.select('selectstart', tap);

    final next = session.waitFrame();
    fake.tick(1000);
    final frame = await next;
    expect(session.state, XrSessionState.focused);
    expect(frame.space, XrSpace.localFloor);
    expect(frame.predictedDisplaySeconds, 1.0);
    expect(frame.views, hasLength(2));
    expect(frame.views.first.fieldOfView.left, closeTo(-0.94, 1e-6));
    expect(frame.views.last.fieldOfView.right, closeTo(0.94, 1e-6));
    expect(frame.views.last.pose.position.x, closeTo(0.032, 1e-6));
    expect(frame.poses[XrPoseSources.head]!.position.y, closeTo(1.6, 1e-6));
    expect(
      frame.poses[XrPoseSources.aim(XrHand.none)]!.position.z,
      closeTo(-0.3, 1e-6),
    );
    final input = frame.inputs.single;
    expect(input.controls[XrControl.trigger]!.pressed, isTrue);
    expect(input.profiles, <String>['generic-touchscreen']);
    final plane = frame.planes.single;
    expect(plane.width, 2.0);
    expect(plane.depth, 1.0);
    expect(plane.pose.position.z, closeTo(-2.0, 1e-6));

    // The engine draws: the left eye red over green, the right blue. The
    // device is wrapped, as a debug build wraps it, and still hands its
    // canvas over rather than a readback.
    final webgl = await WebGlDevice.open(
      width: 8,
      height: 4,
      sources: webGlEngineShaders,
    );
    addTearDown(webgl.dispose);
    final device = ValidatingDevice(webgl);
    final swapchain = session.createSwapchain(
      const XrSwapchainRequest(
        width: 64,
        height: 64,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    // The layer's size a view, not the request's.
    expect(swapchain.descriptor.width, 4);
    expect(swapchain.descriptor.height, 4);
    final image = swapchain.acquire(device);
    final red = <int>[255, 0, 0, 255];
    final green = <int>[0, 255, 0, 255];
    final blue = <int>[0, 0, 255, 255];
    final left = device.createTextureFromPixels(
      width: 4,
      height: 4,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(_halves(red, green)),
    );
    final right = device.createTextureFromPixels(
      width: 4,
      height: 4,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(_halves(blue, blue)),
    );
    device.beginTransferPass(label: 'test views')
      ..copyTextureToTexture(
        TextureCopyLocation(left),
        TextureCopyLocation(image),
        width: 4,
        height: 4,
      )
      ..copyTextureToTexture(
        TextureCopyLocation(right),
        TextureCopyLocation(image, z: 1),
        width: 4,
        height: 4,
      )
      ..submit();
    await swapchain.release();
    session.endFrame(XrFrameEnd(frame: frame));
    final shown = session.framesShown;
    final after = session.waitFrame();
    fake.tick(1016);
    await after;
    // Mutation: drop `UNPACK_FLIP_Y_WEBGL` and the left eye is green over
    // red; blit from slot 0 for every view and the right eye is red.
    expect(session.framesShown, shown + 1);
    // Mutation: find the canvas by the device's class, and the wrapped
    // device's frame arrives as pixels read back.
    expect(fake.uploads.toDart.map((u) => u.toDart), <String>['element']);
    // GL's rows count up from the bottom: y 3 is the viewport's top row.
    expect(_rgba(fake.pixel(1, 3)), red);
    expect(_rgba(fake.pixel(1, 0)), green);
    expect(_rgba(fake.pixel(6, 3)), blue);
    expect(_rgba(fake.pixel(6, 0)), blue);

    // A ray from the eyes, answered in the browser's next frame.
    final hits = session.hitTest(XrHitTestRequest());
    await pumpEventQueue();
    fake.tick(1033);
    final hit = (await hits).single;
    expect(hit.pose.position.z, closeTo(-1.6, 1e-6));
    expect(hit.space, XrSpace.localFloor);
    final source = fake.hitSources.toDart.single;
    expect(source.getProperty<JSBoolean>('cancelled'.toJS).toDart, isTrue);

    // An anchor where it hit, made in the next frame.
    final placed = session.placeAnchor(hit.anchor);
    fake.tick(1050);
    final anchor = await placed;
    expect(anchor.id, 'webxr-anchor-1');
    expect(fake.anchors.toDart, hasLength(1));
    expect(
      () => session.restoreAnchor(anchor.id),
      throwsA(isA<UnsupportedCapabilityException>()),
    );

    // The frame the anchor was made in waited for nobody; it is the newest
    // until the next arrives.
    expect((await session.waitFrame()).predictedDisplaySeconds, 1.05);
    fake.select('selectend', tap);
    final released = session.waitFrame();
    fake.tick(1066);
    expect(
      (await released).inputs.single.controls[XrControl.trigger]!.pressed,
      isFalse,
    );

    swapchain.dispose();
    await session.end();
    expect(session.state, XrSessionState.ended);
    expect(fake.ended, isTrue);
  });

  test(
    'the room\'s depth is asked for on the CPU and arrives in metres',
    () async {
      // Mutation: leave `depthSensing` out of the request, and a browser
      // refuses the session; read the data as floats, and the millimetres
      // come back as nonsense.
      final system = _system();
      final session = WebXrSession(system: system);
      await session.begin(
        const XrSessionRequest(
          mode: XrCapability.immersiveAr,
          optional: <XrCapability>{XrCapability.depthOcclusion},
        ),
      );
      final fake = system.last;
      final optional = fake.init.getProperty<JSArray<JSString>>(
        'optionalFeatures'.toJS,
      );
      expect(optional.toDart.map((f) => f.toDart), contains('depth-sensing'));
      expect(fake.init.getProperty<JSObject?>('depthSensing'.toJS), isNotNull);
      expect(session.capabilities, contains(XrCapability.depthOcclusion));
      final next = session.waitFrame();
      fake.tick(1000);
      final frame = await next;
      final depth = frame.depth!;
      expect(depth.width, 2);
      expect(depth.distances[0], closeTo(1.5, 1e-6));
      expect(depth.distances[1], double.infinity);
      expect(depth.fromView, <double>[1, 0, 0, 0, 1, 0]);
      // Each eye's own depth, since 1.0.0-rc.3. Mutation: read the first view
      // alone, and a headset's right eye is drawn over the hand in front of
      // it.
      expect(frame.depths.map((d) => d.view), <int>[0, 1]);
      await session.end();
    },
  );

  test('what this session cannot give is refused before the browser is '
      'asked', () async {
    final system = _system();
    final session = WebXrSession(system: system);
    await expectLater(
      session.start(
        const XrSessionRequest(
          mode: XrCapability.immersiveVr,
          required: <XrCapability>{XrCapability.eyeGaze},
        ),
      ),
      throwsA(
        isA<UnsupportedCapabilityException>().having(
          (e) => e.feature,
          'feature',
          XrCapability.eyeGaze,
        ),
      ),
    );
    expect(system.requests.toDart, isEmpty);
  });

  test('a session asked for outside a gesture says how to ask', () async {
    final session = WebXrSession(system: _system(refuse: 'SecurityError'));
    await expectLater(
      session.begin(const XrSessionRequest(mode: XrCapability.immersiveAr)),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('begin'),
        ),
      ),
    );
    final refused = WebXrSession(system: _system(refuse: 'NotSupportedError'));
    await expectLater(
      refused.begin(
        const XrSessionRequest(
          mode: XrCapability.immersiveAr,
          required: <XrCapability>{XrCapability.anchors},
        ),
      ),
      throwsA(
        isA<UnsupportedCapabilityException>().having(
          (e) => e.feature,
          'feature',
          XrCapability.anchors,
        ),
      ),
    );
  });
}
