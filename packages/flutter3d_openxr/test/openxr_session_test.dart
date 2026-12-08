// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `OpenXrSession` over the scripted runtime: OpenXR's lifecycle in the
/// contract's words, a frame as the engine reads it, the layers handed
/// back, the copy into the runtime's images, and a headset session
/// recorded and replayed bit for bit.
///
///     flutter test test/openxr_session_test.dart
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_openxr/flutter3d_openxr.dart';
import 'package:flutter3d_openxr/testing.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

/// A device that holds real pixels.
GraphicsDevice _cpu() => CpuDevice(
  width: 8,
  height: 8,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// A session over [runtime] that never waits on a clock.
OpenXrSession _session(FakeOpenXrRuntime runtime, {OpenXrSettings? settings}) =>
    OpenXrSession(
      runtime: runtime,
      settings:
          settings ??
          const OpenXrSettings(
            startTimeout: Duration(seconds: 1),
            pollInterval: Duration.zero,
          ),
    );

/// The head at frame [index]: walking forward and turning, so no two
/// frames agree.
RigidPose _headAt(int index) => RigidPose(
  position: Vector3(0.01 * index, 1.6, -0.02 * index),
  orientation: Quaternion.axisAngle(Vector3(0, 1, 0), 0.013 * index),
);

/// A frame with a moving head, a Touch controller in the right hand with
/// its trigger pulled from frame 2, and a tracked left hand.
OpenXrFrameData _handsFrame(int index) {
  final base = FakeOpenXrRuntime.standardFrame(index);
  return OpenXrFrameData(
    displayTimeNanos: base.displayTimeNanos,
    periodNanos: base.periodNanos,
    views: base.views,
    head: _headAt(index),
    hands: <XrHand, OpenXrHandData>{
      XrHand.right: OpenXrHandData(
        grip: RigidPose(
          position: Vector3(0.2, 1.2, -0.3 - 0.001 * index),
          orientation: Quaternion.identity(),
        ),
        aim: RigidPose.identity(),
        profile: 'oculus-touch-v3',
        controls: <XrControl, XrControlReading>{
          XrControl.trigger: XrControlReading(
            pressed: index >= 2,
            value: index >= 2 ? 1.0 : 0.0,
          ),
        },
      ),
      XrHand.left: OpenXrHandData(
        joints: <RigidPose?>[
          for (var j = 0; j < 26; j++)
            j == XrHandJoint.indexTip.index
                ? RigidPose(
                    position: Vector3(-0.2, 1.3 + 0.001 * index, -0.3),
                    orientation: Quaternion.identity(),
                  )
                : null,
        ],
      ),
    },
  );
}

void main() {
  group('capabilities', () {
    test('are what the enabled extensions and blend modes give', () {
      final session = _session(FakeOpenXrRuntime());
      expect(session.runtimeName, 'OpenXR (Fake Oculus)');
      expect(
        session.capabilities,
        unorderedEquals(<XrCapability>[
          XrCapability.immersiveVr,
          XrCapability.immersiveAr,
          XrCapability.passthrough,
          XrCapability.hands,
          XrCapability.haptics,
          XrCapability.quadLayers,
          XrCapability.cylinderLayers,
        ]),
      );
      // Mutation: report anchors for any runtime and a request for them
      // starts a session that has none.
      expect(session.capabilities, isNot(contains(XrCapability.anchors)));
      expect(session.capabilities, isNot(contains(XrCapability.inline)));
    });

    test('an opaque runtime without passthrough is VR only', () {
      final session = _session(
        FakeOpenXrRuntime(
          system: FakeOpenXrRuntime.quest(
            extensions: <String>{OpenXrExtensions.vulkan},
          ),
        ),
      );
      expect(session.capabilities, isNot(contains(XrCapability.immersiveAr)));
      expect(session.capabilities, isNot(contains(XrCapability.hands)));
      expect(
        session.capabilities,
        isNot(contains(XrCapability.cylinderLayers)),
      );
    });

    test('only the extensions the session asks for are enabled', () {
      final runtime = FakeOpenXrRuntime();
      _session(runtime).capabilities;
      expect(runtime.opened!.extensions, OpenXrExtensions.requested);
      expect(runtime.opened!.extensions, contains(OpenXrExtensions.vulkan));
    });

    test('no runtime is an OpenXrException naming the call', () {
      final session = _session(
        FakeOpenXrRuntime(
          failOpen: const OpenXrException(
            'xrCreateInstance',
            OpenXrException.runtimeUnavailable,
          ),
        ),
      );
      expect(
        () => session.capabilities,
        throwsA(
          isA<OpenXrException>().having(
            (e) => e.result,
            'result',
            OpenXrException.runtimeUnavailable,
          ),
        ),
      );
    });
  });

  group('the lifecycle', () {
    test('starts in OpenXR order and reaches focus', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      final seen = <XrSessionState>[];
      session.states.listen(seen.add);
      await session.start(const XrSessionRequest());
      // Mutation: begin before the runtime says ready, and xrBeginSession
      // comes before the session exists.
      expect(runtime.calls, <String>[
        'xrCreateInstance',
        'xrCreateSession',
        'xrBeginSession',
      ]);
      expect(runtime.created!.space, XrSpace.localFloor);
      expect(session.state, XrSessionState.focused);
      await session.waitFrame();
      expect(seen, <XrSessionState>[
        XrSessionState.ready,
        XrSessionState.visible,
        XrSessionState.focused,
      ]);
      // Synchronized is folded into ready: no state the contract lacks.
      expect(session.openXrState, OpenXrSessionStates.focused);
    });

    test('a missing capability is refused before a session is made', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      await expectLater(
        session.start(
          const XrSessionRequest(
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
      expect(runtime.calls, isNot(contains('xrCreateSession')));
      expect(session.state, XrSessionState.idle);
    });

    test('a space the runtime does not make is refused by name', () async {
      final runtime = FakeOpenXrRuntime(
        system: FakeOpenXrRuntime.quest(
          spaces: const <XrSpace>{XrSpace.viewer, XrSpace.local},
        ),
      );
      final session = _session(runtime);
      await expectLater(
        session.start(const XrSessionRequest(space: XrSpace.stage)),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('stage'),
          ),
        ),
      );
      expect(runtime.isDisposed, isTrue);
    });

    test('a runtime that stops the session is ended in its order', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      await session.start(const XrSessionRequest());
      await session.waitFrame();
      runtime.moveTo(OpenXrSessionStates.stopping);
      // Mutation: miss the stop in `waitFrame` and a frame is waited for
      // on a session OpenXR has stopped.
      final seen = <XrSessionState>[];
      session.states.listen(seen.add);
      await expectLater(session.waitFrame(), throwsStateError);
      // Stopping, ended by the session, exiting by the runtime: destroyed.
      expect(seen, <XrSessionState>[
        XrSessionState.stopping,
        XrSessionState.ended,
      ]);
      expect(runtime.calls.sublist(runtime.calls.length - 2), <String>[
        'xrEndSession',
        'xrDestroyInstance',
      ]);
      await session.end();
      expect(session.state, XrSessionState.ended);
      expect(runtime.isDisposed, isTrue);
    });

    test('a lost runtime loses the session', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      await session.start(const XrSessionRequest());
      runtime.moveTo(OpenXrSessionStates.lossPending);
      await expectLater(session.waitFrame(), throwsStateError);
      expect(session.state, XrSessionState.lost);
      expect(runtime.isDisposed, isTrue);
    });

    test(
      'end asks to exit, ends on stopping and destroys on exiting',
      () async {
        final runtime = FakeOpenXrRuntime();
        final session = _session(runtime);
        await session.start(const XrSessionRequest());
        await session.end();
        expect(runtime.calls.sublist(3), <String>[
          'xrRequestExitSession',
          'xrEndSession',
          'xrDestroyInstance',
        ]);
        expect(session.state, XrSessionState.ended);
      },
    );
  });

  group('a frame', () {
    test(
      'carries the display time, the eyes, the poses and the controls',
      () async {
        final runtime = FakeOpenXrRuntime(frameAt: _handsFrame);
        final session = _session(runtime);
        await session.start(
          const XrSessionRequest(optional: <XrCapability>{XrCapability.hands}),
        );
        expect(runtime.created!.hands, isTrue);
        await session.waitFrame();
        await session.waitFrame();
        final frame = await session.waitFrame();
        expect(frame.index, 2);
        // Nanoseconds to seconds by one division, the same on every machine.
        expect(
          frame.predictedDisplaySeconds,
          (100000000000 + 2 * 11111111) / 1e9,
        );
        expect(frame.predictedDisplayPeriodSeconds, 11111111 / 1e9);
        expect(frame.views, hasLength(2));
        expect(frame.views.first.fieldOfView.left, -0.94);
        expect(frame.poses[XrPoseSources.head], _headAt(2));
        expect(frame.poses, contains(XrPoseSources.grip(XrHand.right)));
        expect(frame.poses, contains(XrPoseSources.aim(XrHand.right)));
        expect(frame.poses.keys.where((k) => k.contains('.hand.')), <String>[
          XrPoseSources.joint(XrHand.left, XrHandJoint.indexTip),
        ]);
        final controller = frame.inputs.singleWhere((s) => !s.isHand);
        expect(controller.hand, XrHand.right);
        expect(controller.profiles, <String>['oculus-touch-v3']);
        expect(
          frame
              .controlReadings[XrActionSource.sourceId(
                XrHand.right,
                XrControl.trigger,
              )]!
              .pressed,
          isTrue,
        );
        expect(frame.inputs.singleWhere((s) => s.isHand).hand, XrHand.left);
      },
    );

    test('ends with its own display time and the projection layer', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      await session.start(const XrSessionRequest());
      final device = _cpu();
      final swapchain =
          session.createSwapchain(
                const XrSwapchainRequest(
                  width: 4,
                  height: 2,
                  format: TextureFormat.r8g8b8a8UNormInt,
                ),
              )
              as OpenXrSwapchain;
      await session.waitFrame();
      final frame = await session.waitFrame();
      final image = swapchain.acquire(device);
      await swapchain.release();
      session.endFrame(
        XrFrameEnd(
          frame: frame,
          layers: <XrLayer>[
            XrProjectionLayer(
              space: frame.space,
              swapchain: swapchain,
              image: image,
              views: frame.views,
            ),
          ],
        ),
      );
      final end = runtime.ended.single;
      // Mutation: hand back the latest frame's time and a frame drawn
      // late is shown at the wrong moment.
      expect(end.displayTimeNanos, 100000000000 + 11111111);
      expect(end.blendMode, OpenXrBlendMode.opaque);
      final layer = end.layers.single as OpenXrProjectionSubmit;
      expect(layer.swapchain, swapchain.info.id);
      expect((layer.width, layer.height), (4, 2));
      expect(layer.views, hasLength(2));
      expect(
        () => session.endFrame(XrFrameEnd(frame: frame)),
        throwsStateError,
      );
    });

    test(
      'immersive AR composes over the room the way the runtime can',
      () async {
        final layered = FakeOpenXrRuntime();
        final overLayer = _session(layered);
        await overLayer.start(
          const XrSessionRequest(mode: XrCapability.immersiveAr),
        );
        expect(overLayer.blendMode, OpenXrBlendMode.opaque);
        expect(overLayer.usesPassthrough, isTrue);
        expect(layered.created!.passthrough, isTrue);
        final frame = await overLayer.waitFrame();
        overLayer.endFrame(
          XrFrameEnd(
            frame: frame,
            layers: <XrLayer>[
              XrQuadLayer(
                space: frame.space,
                pose: RigidPose.identity(),
                width: 1,
                height: 1,
                image: _cpu().createTexture(
                  const TextureDescriptor(
                    width: 2,
                    height: 2,
                    format: TextureFormat.r8g8b8a8UNormInt,
                  ),
                ),
              ),
            ],
          ),
        );
        // The cameras under everything; the quad waits for its first copy.
        expect(
          layered.ended.single.layers.first,
          isA<OpenXrPassthroughSubmit>(),
        );

        final blended = FakeOpenXrRuntime(
          system: FakeOpenXrRuntime.quest(
            blendModes: const <OpenXrBlendMode>{
              OpenXrBlendMode.opaque,
              OpenXrBlendMode.alphaBlend,
            },
          ),
        );
        final overAlpha = _session(blended);
        await overAlpha.start(
          const XrSessionRequest(mode: XrCapability.immersiveAr),
        );
        // Mutation: prefer the passthrough layer to the runtime's own blend.
        expect(overAlpha.blendMode, OpenXrBlendMode.alphaBlend);
        expect(overAlpha.usesPassthrough, isFalse);
        expect(blended.created!.blendMode, OpenXrBlendMode.alphaBlend);
      },
    );

    test('a panel is shown from its first finished copy', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      await session.start(const XrSessionRequest());
      final device = _cpu();
      final swapchain = session.createSwapchain(
        const XrSwapchainRequest(
          width: 2,
          height: 2,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      final panel = device.createTexture(
        const TextureDescriptor(
          width: 2,
          height: 2,
          format: TextureFormat.r8g8b8a8UNormInt,
        ),
      );
      await device.overwriteTexture(
        panel,
        ByteData.sublistView(
          Uint8List.fromList(<int>[
            for (var i = 0; i < 4; i++) ...<int>[9, 8, 7, 255],
          ]),
        ),
      );
      Future<void> frameWith() async {
        final frame = await session.waitFrame();
        final image = swapchain.acquire(device);
        await swapchain.release();
        session.endFrame(
          XrFrameEnd(
            frame: frame,
            layers: <XrLayer>[
              XrProjectionLayer(
                space: frame.space,
                swapchain: swapchain,
                image: image,
                views: frame.views,
              ),
              XrCylinderLayer(
                space: frame.space,
                pose: RigidPose.identity(),
                radius: 1.5,
                centralAngle: 0.5,
                height: 0.4,
                image: panel,
              ),
            ],
          ),
        );
      }

      await frameWith();
      expect(runtime.ended.last.layers, hasLength(1));
      await pumpEventQueue();
      await frameWith();
      final cylinder = runtime.ended.last.layers.last as OpenXrCylinderSubmit;
      expect(cylinder.radius, 1.5);
      final chain = runtime.swapchains[cylinder.swapchain];
      // The panel's bytes, in the sRGB twin of its format.
      expect(chain.create.format, TextureFormat.r8g8b8a8UNormIntSRGB.name);
      expect(chain.writtenLayers.single.bytes.sublist(0, 4), <int>[
        9,
        8,
        7,
        255,
      ]);
    });

    test('a pulse reaches the runtime in nanoseconds', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      await session.start(const XrSessionRequest());
      session.vibrate(
        const XrHaptic(
          hand: XrHand.left,
          amplitude: 2,
          duration: Duration(milliseconds: 40),
        ),
      );
      final pulse = runtime.vibrations.single;
      expect(pulse.hand, XrHand.left);
      expect(pulse.amplitude, 1.0);
      expect(pulse.durationNanos, 40000000);
      expect(pulse.frequency, isNull);
    });
  });

  group('the swapchain', () {
    test('copies each eye into its layer of the runtime image', () async {
      final runtime = FakeOpenXrRuntime();
      final session = _session(runtime);
      await session.start(const XrSessionRequest());
      final device = _cpu();
      final swapchain =
          session.createSwapchain(
                const XrSwapchainRequest(
                  width: 2,
                  height: 1,
                  format: TextureFormat.r8g8b8a8UNormInt,
                ),
              )
              as OpenXrSwapchain;
      final made = runtime.swapchains.single;
      // A display-encoded frame goes into the sRGB twin, byte for byte.
      expect(made.create.format, TextureFormat.r8g8b8a8UNormIntSRGB.name);
      expect(made.create.arraySize, 2);
      final image = swapchain.acquire(device);
      expect(swapchain.mode, SharingMode.hostCopy);
      final eyes = <List<int>>[
        <int>[10, 20, 30, 255, 11, 21, 31, 255],
        <int>[200, 100, 50, 255, 201, 101, 51, 255],
      ];
      for (final (layer, bytes) in eyes.indexed) {
        final staging = device.createBuffer(
          BufferDescriptor(
            lengthInBytes: 256,
            usage: BufferUsage.copySource | BufferUsage.hostWritable,
          ),
          contents: ByteData.sublistView(
            Uint8List(256)..setRange(0, bytes.length, bytes),
          ),
        );
        device.beginTransferPass()
          ..copyBufferToTexture(
            staging,
            const BufferTextureLayout(bytesPerRow: 256),
            TextureCopyLocation(image, z: layer),
            width: 2,
            height: 1,
          )
          ..submit();
      }
      await swapchain.release();
      // Mutation: copy layer 0 into both and the right eye sees the left's.
      expect(made.writtenAt(0, 0), eyes[0]);
      expect(made.writtenAt(0, 1), eyes[1]);
      expect(made.held, isNull);
      expect(made.releases, <int>[0]);
      // The next frame takes the next image of the ring.
      swapchain.acquire(device);
      expect(made.held, 1);
      await swapchain.release();
    });

    test('the image calls take requests, whose defaults are the first '
        'layer and no fence', () {
      // Mutation: give a call back its positional ints, and a port written
      // against the seam breaks the day a depth swapchain adds one.
      final write = OpenXrImageWrite(
        swapchain: 2,
        image: 1,
        texels: ByteData(4),
      );
      expect((write.swapchain, write.image, write.layer), (2, 1, 0));
      expect(const OpenXrImageRelease(swapchain: 2).fenceValue, 0);
      final runtime = FakeOpenXrRuntime(zeroCopyImages: true);
      final made = runtime.createSwapchain(
        OpenXrSwapchainCreate(
          format: runtime.system.swapchainFormats.first,
          width: 2,
          height: 1,
        ),
      );
      final index = runtime.acquireImage(
        OpenXrImageAcquire(swapchain: made.id),
      );
      expect(
        runtime.imageHandle(OpenXrImageRef(swapchain: made.id, image: index)),
        isNotNull,
      );
      expect(
        runtime.swapchainFence(OpenXrSwapchainRef(swapchain: made.id)),
        isNull,
      );
      runtime.releaseImage(
        OpenXrImageRelease(swapchain: made.id, fenceValue: 3),
      );
      expect(runtime.swapchains.single.releases, <int>[3]);
    });

    test('zero copy where the device imports, refused by name where not', () {
      final device = _cpu();
      const handle = NativeHandle(NativeHandleKind.androidHardwareBuffer, 1);
      // No backend imports a runtime image today: the copy it is.
      expect(OpenXrSwapchain.chooseMode(device, handle), SharingMode.hostCopy);
      expect(OpenXrSwapchain.chooseMode(device, null), SharingMode.hostCopy);
      expect(
        () => OpenXrSwapchain.chooseMode(
          device,
          handle,
          demand: SharingMode.zeroCopy,
        ),
        throwsA(
          isA<SharingException>()
              .having((e) => e.consumer, 'consumer', openXrRuntimeSide)
              .having((e) => e.reason, 'reason', contains('sharedTextures')),
        ),
      );
    });

    test('a format the runtime lacks is met by its red-blue twin', () {
      final offered = <String>{TextureFormat.b8g8r8a8UNormIntSRGB.name};
      expect(
        OpenXrSwapchain.runtimeFormatFor(
          TextureFormat.r8g8b8a8UNormInt.name,
          offered,
        ),
        TextureFormat.b8g8r8a8UNormIntSRGB.name,
      );
      final swapped = OpenXrSwapchain.matchOrder(
        ByteData.sublistView(Uint8List.fromList(<int>[1, 2, 3, 4])),
        TextureFormat.r8g8b8a8UNormInt.name,
        TextureFormat.b8g8r8a8UNormIntSRGB.name,
      );
      expect(Uint8List.sublistView(swapped), <int>[3, 2, 1, 4]);
      expect(
        OpenXrSwapchain.runtimeFormatFor(
          TextureFormat.r16g16b16a16Float.name,
          offered,
        ),
        isNull,
      );
    });
  });

  group("the room's depth", () {
    /// A 2 × 2 image a layer, each eye's from its own camera at the eye's
    /// angles: the left all at the near plane, the right with its top row at
    /// the far plane, stored bottom row first.
    OpenXrDepthImage image({double far = double.infinity}) {
      final views = FakeOpenXrRuntime.standardFrame(0).views;
      return OpenXrDepthImage(
        width: 2,
        height: 2,
        nearZ: 0.1,
        farZ: far,
        views: <OpenXrDepthView>[
          for (final (i, eye) in views.indexed)
            OpenXrDepthView(
              pose: eye.pose,
              fieldOfView: eye.fieldOfView,
              texels: Uint16List.fromList(
                i == 0
                    ? const <int>[0, 0, 0, 0]
                    : const <int>[32768, 32768, 65535, 65535],
              ),
            ),
        ],
      );
    }

    test('is a capability where the extension and the system have it', () {
      final measuring = _session(
        FakeOpenXrRuntime(
          system: FakeOpenXrRuntime.quest(environmentDepth: true),
        ),
      );
      expect(measuring.capabilities, contains(XrCapability.depthOcclusion));
      // Mutation: report it for the extension alone, and a headset whose
      // system measures nothing starts a session asked for occlusion.
      final blind = _session(
        FakeOpenXrRuntime(
          system: OpenXrSystemInfo(
            runtimeName: 'blind',
            systemName: 'blind',
            extensions: <String>{
              OpenXrExtensions.vulkan,
              OpenXrExtensions.environmentDepth,
            },
            views: FakeOpenXrRuntime.quest().views,
            blendModes: const <OpenXrBlendMode>{OpenXrBlendMode.opaque},
            swapchainFormats: FakeOpenXrRuntime.quest().swapchainFormats,
          ),
        ),
      );
      expect(blind.capabilities, isNot(contains(XrCapability.depthOcclusion)));
      expect(
        OpenXrExtensions.requested,
        contains(OpenXrExtensions.environmentDepth),
      );
    });

    test('reaches each eye in metres, and stays between images', () async {
      final runtime = FakeOpenXrRuntime(
        system: FakeOpenXrRuntime.quest(environmentDepth: true),
        // A new image every third frame, as a runtime measuring at 30 Hz
        // under a 90 Hz display.
        depthAt: (index) => index % 3 == 0 ? image() : null,
      );
      final session = _session(runtime);
      await session.start(
        const XrSessionRequest(
          mode: XrCapability.immersiveAr,
          optional: <XrCapability>{XrCapability.depthOcclusion},
        ),
      );
      // Mutation: start the session without the depth, and the runtime's
      // provider never runs.
      expect(runtime.created!.environmentDepth, isTrue);
      final first = await session.waitFrame();
      expect(first.depths, hasLength(2));
      expect(first.depths.map((d) => d.view), <int>[0, 1]);
      expect(first.depth, same(first.depths.first));
      // The left layer is all at the near plane.
      expect(first.depths[0].distances, everyElement(closeTo(0.1, 1e-6)));
      // The right: half way through the window depth of a projection with
      // no far plane is twice the near plane; the far plane is nothing.
      final right = first.depths[1].distances;
      expect(right[0], closeTo(0.2, 1e-4));
      expect(right[2], double.infinity);
      // Mutation: hand only the frames with a new image their depth, and the
      // occlusion blinks out two frames in three.
      final between = await session.waitFrame();
      expect(between.depths, hasLength(2));
      expect(between.depths.first, same(first.depths.first));
      expect(between.depths.last, same(first.depths.last));
      expect(
        runtime.calls.where((c) => c == 'xrAcquireEnvironmentDepthImageMETA'),
        hasLength(1),
      );
      await session.end();
    });

    test('is not started for a session that does not ask', () async {
      final runtime = FakeOpenXrRuntime(
        system: FakeOpenXrRuntime.quest(environmentDepth: true),
        depthAt: (_) => image(),
      );
      final session = _session(runtime);
      await session.start(const XrSessionRequest());
      expect(runtime.created!.environmentDepth, isFalse);
      expect((await session.waitFrame()).depths, isEmpty);
      await session.end();
    });

    test('a finite far plane, and a layer placed on its eye', () {
      // Mutation: read the window depth as linear and a texel half way is
      // half the far plane, not near the near one.
      final finite = image(far: 10.0);
      expect(finite.metersOf(0), closeTo(0.1, 1e-9));
      expect(finite.metersOf(32768), closeTo(0.198, 1e-3));
      expect(finite.metersOf(65535), double.infinity);

      // The same angles: the identity across, and down turned over because
      // the first row is the bottom.
      final eyes = FakeOpenXrRuntime.standardFrame(0).views;
      final same = finite.toEnvironmentDepths(eyes).first.fromView;
      expect(same, <Matcher>[
        closeTo(1, 1e-6),
        closeTo(0, 1e-6),
        closeTo(0, 1e-6),
        closeTo(0, 1e-6),
        closeTo(-1, 1e-6),
        closeTo(1, 1e-6),
      ]);

      // A depth camera seeing twice as wide (in tangents) as a symmetric
      // eye: the eye's middle reads the image's middle and its edges a
      // quarter in. Mutation: place by the angles rather than their
      // tangents, and the edges land elsewhere.
      const eye = XrFieldOfView(left: -0.5, right: 0.5, up: 0.5, down: -0.5);
      final wide = XrFieldOfView(
        left: -math.atan(2 * math.tan(0.5)),
        right: math.atan(2 * math.tan(0.5)),
        up: math.atan(2 * math.tan(0.5)),
        down: -math.atan(2 * math.tan(0.5)),
      );
      final placed =
          OpenXrDepthImage(
                width: 1,
                height: 1,
                nearZ: 0.1,
                farZ: double.infinity,
                rowsFromTop: true,
                views: <OpenXrDepthView>[
                  OpenXrDepthView(
                    pose: RigidPose.identity(),
                    fieldOfView: wide,
                    texels: Uint16List(1),
                  ),
                ],
              )
              .toEnvironmentDepths(<XrView>[
                XrView(index: 0, pose: RigidPose.identity(), fieldOfView: eye),
              ])
              .single
              .fromView;
      double u(double x, double y) => placed[0] * x + placed[1] * y + placed[2];
      double v(double x, double y) => placed[3] * x + placed[4] * y + placed[5];
      expect(u(0.5, 0.5), closeTo(0.5, 1e-6));
      expect(u(0.0, 0.5), closeTo(0.25, 1e-6));
      expect(v(0.5, 1.0), closeTo(0.75, 1e-6));
      expect(
        () => OpenXrDepthImage(
          width: 2,
          height: 2,
          nearZ: 0.1,
          farZ: 1.0,
          views: <OpenXrDepthView>[
            OpenXrDepthView(
              pose: RigidPose.identity(),
              fieldOfView: eye,
              texels: Uint16List(3),
            ),
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  test('a headset session recorded on a tape replays bit for bit', () async {
    const steps = 24;
    final runtime = FakeOpenXrRuntime(frameAt: _handsFrame);
    final session = _session(runtime);
    await session.start(
      const XrSessionRequest(optional: <XrCapability>{XrCapability.hands}),
    );
    final live = EngineLoop(input: InputState());
    XrPoses.install(live);
    final recorder = InputTapeRecorder(seed: 3);
    live.recorders.add(recorder);
    final frames = <XrFrame>[];
    for (var i = 0; i < steps; i++) {
      frames.add(await session.waitFrame());
    }
    var step = 0;
    live.onStepInput((input) {
      for (final external in frames[step++].toInputs()) {
        input.feedExternal(external);
      }
    });
    List<Map<String, RigidPose?>> watch(EngineLoop loop) =>
        <Map<String, RigidPose?>>[
          for (var i = 0; i < steps; i++)
            () {
              loop.runSteps(1);
              final poses = loop.world.resource<XrPoses>()!;
              return <String, RigidPose?>{
                for (final source in poses.sources) source: poses[source],
              };
            }(),
        ];
    final seen = watch(live);
    expect(seen.last[XrPoseSources.head], _headAt(steps - 1));
    expect(
      seen.last[XrPoseSources.joint(XrHand.left, XrHandJoint.indexTip)],
      isNotNull,
    );

    final tape = InputTape.fromJson(
      jsonDecode(jsonEncode(recorder.tape.toJson())) as Map<String, Object?>,
    );
    final replay = EngineLoop(input: InputState())
      ..playback = InputTapePlayback.tape(tape);
    XrPoses.install(replay);
    // Mutation: put the display time in a float rather than the frame's own
    // nanoseconds and the source times differ; drop a hand's joints from
    // `posesOf` and the replay misses them.
    expect(watch(replay), seen);
    final heads = <double?>[
      for (final frame in tape.frames)
        for (final input in frame.external)
          if (input.source == XrPoseSources.head) input.sourceSeconds,
    ];
    expect(heads.first, 100.0);
    await session.end();
  });
}
