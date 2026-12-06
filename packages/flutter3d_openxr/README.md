# flutter3d_openxr

A headset for this engine: an `XrSession` over the OpenXR loader, for Meta
Quest, Android XR and Pico headsets on Android and for SteamVR or Monado on
Windows and Linux.

```dart
Flutter3dView(
  xr: XrSettings(
    session: OpenXrSession(),
    request: const XrSessionRequest(
      optional: {XrCapability.hands},
    ),
  ),
  scene: scene,
)
```

The view drives the session as it drives any `XrSession`: the runtime paces
the frames, its predicted display time is the loop's clock, the eyes are
placed where the runtime says they will be, and the frame goes back to the
runtime as its projection layer. Poses, controls and tracked hands go on the
tape, so a headset session records and replays like any other run, and a
server can verify it.

## What a session does

| OpenXR | The contract |
|---|---|
| `READY`, `SYNCHRONIZED` | `XrSessionState.ready`; the session begins itself |
| `VISIBLE`, `FOCUSED` | `visible`, `focused` |
| `STOPPING` | `stopping`; the session ends itself |
| `EXITING` | `ended`; everything is destroyed |
| `LOSS_PENDING` | `lost` |
| `xrWaitFrame`, `xrLocateViews` | `XrFrame`: display time, eyes, poses, controls |
| `xrEndFrame` | `XrFrameEnd`'s layers: the projection, panels, passthrough |
| `xrApplyHapticFeedback` | `XrSession.vibrate` |

Capabilities come from what the runtime enabled: hands with
`XR_EXT_hand_tracking`, cylinder panels with
`XR_KHR_composition_layer_cylinder`, immersive AR and passthrough where the
runtime blends with the room or has `XR_FB_passthrough`, depth occlusion
with `XR_META_environment_depth` where the system measures the room. A
session that asks for depth occlusion starts the runtime's depth provider;
each image comes back per eye in metres, placed on its eye by the two fields
of view, and hides the scene behind a hand or a table in that eye
(`EnvironmentOcclusionNode`). The runtime measures slower than it shows, so
the latest image stands until the next. Anchors, planes, scene meshes and
light estimation are vendors' spatial extensions this version does not bind,
and the session refuses them by name.

## How the frame reaches the headset

The engine draws on its own device. The runtime wants its own images, made on
a Vulkan device it created. Between the two the frame travels by copy: each
eye is read back from the engine's texture and written into its layer of the
runtime's image (2K's `SharedTexture` copy through host memory), in the sRGB
twin of the frame's format so the compositor decodes the display-encoded bytes
once. `OpenXrSwapchain` takes zero copy where a device can import the
runtime's image; no backend can yet, so the copy is what runs, and it costs a
readback of both eyes every frame.

Both eyes are drawn in one scene pass where the device has multiview
(`RenderSettings.multiview`). Impeller has none: flutter_gpu has no 2D array
texture, no layered render target and no view index in its stages. The wgpu
device has it when the application is built with `flutter3d_wgpu`'s
`multiview` user define, on a Vulkan, Metal or Direct3D 12 adapter that can;
`xrDevices()` from `flutter3d_app`, handed to `Flutter3dView` as its
`devices`, opens wgpu there and the platform's own device everywhere else.
Elsewhere the eyes are drawn a viewport at a time, and the frame says why.

## Building

The build hook compiles the shim in `csrc/` against the pinned OpenXR SDK and
Vulkan headers and ships the Khronos loader with the app on Android and
Windows; Linux uses the system's loader. iOS and the web have no OpenXR, and
the hook builds nothing there.

An Android app that should launch in the headset puts the immersive intent
categories on its activity; `example/` shows the manifest.

## Testing without a headset

```dart
import 'package:flutter3d_openxr/testing.dart';

final runtime = FakeOpenXrRuntime();
final session = OpenXrSession(runtime: runtime);
```

`FakeOpenXrRuntime` answers every call in OpenXR's order, scripts the
runtime's states and frames, and keeps what the session did: the calls, the
frames ended, the bytes written into each image.
