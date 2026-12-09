## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.

## 1.0.0-rc.3

- **`OpenXrRuntime.destroySwapchain` takes an `OpenXrSwapchainRef`**, as
  `swapchainFence` does, so every member of the extendable runtime takes a
  value it can grow.
- **A headset runs the engine through OpenXR.** `OpenXrSession` is an
  `XrSession` over the Khronos loader: Meta Quest, Android XR and Pico on
  Android, SteamVR and Monado on Windows and Linux. `Flutter3dView(xr:
  XrSettings(session: OpenXrSession()))` is the whole of it for an app.
- **OpenXR's lifecycle, in the contract's words.** The session begins when
  the runtime says ready, ends when it says stopping and is destroyed when
  it says exiting; `synchronized` reads as `XrSessionState.ready`, and a
  session the runtime loses is `lost`.
- **A frame as the engine reads it.** The runtime's display time in
  seconds, each eye's pose and angles, the head, each controller's grip and
  aim with every control read (Touch, Index, Vive, Windows Mixed Reality,
  Pico 4, hand interaction), and each tracked hand's 26 joints, under the
  tape's names, so a headset session records and replays bit for bit.
- **The frame goes into the runtime's images by copy.** Each eye is read
  back from the engine's device and written into its layer of the
  runtime's image, in the sRGB twin of the frame's format so the
  compositor decodes it once. `OpenXrSwapchain.chooseMode` takes zero copy
  where a device imports the runtime's image, refused by name where it is
  demanded and missing; no backend imports one yet.
- **Panels are layers of their own.** A quad or a cylinder panel's texture
  is copied into a swapchain of its own when it changes, and shown from the
  last copy that finished.
- **Passthrough, the runtime's way.** Immersive AR composes over the
  runtime's alpha blend where it has one, then additive, then the
  `XR_FB_passthrough` layer under an opaque projection;
  `OpenXrSettings.blendMode` chooses for itself. The display rate is asked
  for where the runtime lets the app choose (`refreshRate:`).
- **Only what the shim binds is asked for.** The instance enables the
  extensions the shim uses and nothing else, and a capability is reported
  only for one of them: eye gaze, anchors, planes, scene meshes, light
  estimation, depth occlusion and foveation are refused by name until a
  minor binds them.
- **A lesson in a headset.** `example/` stands the inner planets in front
  of the learner with a curved panel of text beside them; the trigger or a
  pinch goes on, with a pulse in the hand.
- **Testable without a headset.** Every native call sits behind
  `OpenXrRuntime`; `package:flutter3d_openxr/testing.dart` has
  `FakeOpenXrRuntime`, which answers in OpenXR's order and keeps every
  call. Each call takes one request object (`OpenXrImageAcquire`,
  `OpenXrImageRef`, `OpenXrImageWrite`, `OpenXrSwapchainRef`,
  `OpenXrImageRelease` beside the session's and the frame's), so a depth
  swapchain or a layer per view adds members, not parameters.
- **The build hook brings what it needs.** The shim in `csrc/` is compiled
  against the pinned OpenXR SDK 1.1.63 and Vulkan headers, each checked by
  its sha256, and the Khronos loader ships with the app on Android and
  Windows. Without the network the hook builds nothing and the session
  refuses to open, saying why.