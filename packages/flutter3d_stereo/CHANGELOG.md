## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.

## 1.0.0-rc.3

- **Each eye of a `StereoRig` says which eye it is.** Its two views carry
  `CameraViewSettings.eye` (`left`, `right`), so a pipeline's
  `when: {eye: [...]}` holds for the right view without the application
  tagging them itself.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a head can be turned by a test.**
`ScriptedHeadTracker` is new. `LessonStereoView.onTick` is `onFrame`,
handed the frame being drawn, which is changed by hand; `RenderView` is
`CameraView` and a time in a `double` ends in `Seconds`, which `dart fix`
renames.

- **The stand-in lives in `testing.dart`.** `ScriptedHeadTracker`, new since the
  2026-10-14 upload, is exported by the new `package:flutter3d_stereo/testing.dart`,
  not the main library, so an app does not carry its tests' fake.
- **`ScriptedHeadTracker`, a head a test turns.** A pose is seen only while
  the tracker follows it, as a sensor nobody listens to reports nothing.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `HolderXrSession.fovY`, `StereoSurface.fovY`. The same values
  under the one name; serialized keys are unchanged, and `dart fix` renames
  the calls, the arguments and the overrides.
- **Breaking: one callback name has one shape.**
  `StereoSurface.onBeforeFrame` is `onBeforeDraw`, as the app's surface
  names its hook before a draw, and `StereoSurface.onFrame` hands the frame
  the view is drawing. `LessonStereoView.onTick` is `onFrame`, handed the
  `EngineFrame` as a view's `onFrame` is. `onBeforeFrame` and `onTick` meant
  something else, with another type, on the views and in Flame.
- **Breaking: a time in a `double` says seconds in its name.**
  `HolderXrSession.period` is `HolderXrSession.periodSeconds`; the value and
  its unit are what they were. `dart fix` carries each rename out.
- **Breaking: `RenderView` is `CameraView`.** `StereoRig` changed with it.
  `package:flutter/rendering.dart` exports a `RenderView` too, the root of a
  render tree, so a file importing both had to hide one.
  `RenderViewSettings` is `CameraViewSettings` and `FrameView.ofRenderView`
  is `FrameView.ofCameraView`; `dart fix` renames them.

## 1.0.0-rc.1

- **Breaking: `HeadPose` is `flutter3d_foundation`'s `RigidPose`.** Its
  turn is `orientation` where it said `rotation`, and
  `RigidPose.identity()` is `HeadPose.still()`.
- **New: one lesson player for a flat screen and a holder.**
  `applyLessonStepTo(viewer, step)` and `LessonPlayer.applyCurrentTo(viewer)`
  take any `SceneNode`, a flat viewer's camera or a rig's stage;
  `applyLessonStep` and `applyCurrent` keep taking a `StereoRig` and call
  them. The flat lesson viewer's own copy of the player is gone.
- **Stereo stands on the XR session.** `HolderXrSession` is a phone in a
  holder, or held up, as an inline `XrSession`: the head from a
  `HeadTracker`, the eyes turned with it, each frustum the holder's lenses'
  own as four angles. `StereoRig.applyFrame` takes the rig's head and eyes
  from any session's frame, a headset's or a holder's.
- **Breaking: `LessonStereoView` and `StereoSurface` are `final`.** A
  widget is composed, not subclassed; a class that extended one builds one
  instead.
- **Docs**: `StereoRig.interpupillaryDistance` says its default, 64 mm.
- **`StereoSurface.onListenerMoved` is handed a `ListenerPose`**, as
  `Flutter3dView`'s is: position, forward, up and the scene's origin.
- **Breaking: `StereoSurface` is a `Flutter3dView`.** It draws the rig's
  two views through the view, which owns the frame clock, focus and the
  pause a route change brings, so the pair redraws every frame without the
  caller rebuilding it; `onBeforeFrame` runs each frame before it is drawn,
  and `onListenerMoved` follows the left eye. The renderer is borrowed, as
  before. `verticalFieldOfView` is `fovY` on `StereoSurface`, on
  `StereoRig.fitToViewport` and on `StereoRig` itself. `dart fix` carries
  the renames. `LessonStereoView`'s step buttons read their tooltips from
  `Flutter3dAppLocalizations`.
- **Breaking: `headRotationFromSensor(displayRotationDegrees:)` is
  `displayRotation:`**, a `double` in radians (docs/CONTRACTS.md).
  `decodeSensorEvent` converts the platform's degrees where it reads them.
- **Each eye keeps its own past.** The rig's two `RenderView`s are kept for
  its life, and since 1.0 a view, not a camera, holds the reprojection's last
  frame; `StereoRig.dispose` gives back what renderers kept for them.

- **1.0.0 is a promise: strict semver from there.** This release candidate
  already keeps it. A patch fixes bugs and
  breaks nothing, a minor adds, and a break waits for a major. The whole
  public API is stable, with no experimental exceptions, and is held to the
  snapshot in `api/`. A deprecated name stays until the next major and for
  at least six months, and says what replaces it.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#the-api-is-a-snapshot)
  has the rules, and
  [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md)
  says which releases get fixes and on which platforms.

- **Breaking: `HeadTracker` is an `abstract base class`**, extended rather
  than implemented, so a member added in a minor release can arrive with a
  body. `start` and `stop` do nothing by default; a tracker says where the
  head is. `SensorHeadTracker` extends it.

**Moves with the stack to 1.0.0**, whose `flutter3d_hardware` gives
`PassEncoder.draw` a window of the bound indices and every `PassEncoder`
`setAlphaToCoverage`. Nothing in this package changed.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.0

**Moves with the stack to 0.8.0**, whose `flutter3d_hardware` changes
`PassEncoder.bindTexture` to return `bool` and makes every backend forget its
bindings at `bindPipeline`. Nothing in this package changed.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**`applyLessonStep` takes `restPositions`**, so a step's `offsets` place each
node at its rest position plus what the step names: a model taken apart in
layers, as the flat lesson player already did.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

* **The first publication, and the number skips from 0.1.1.** 0.1.0 and 0.1.1
  below were numbers this package carried inside the workspace; neither
  reached pub.dev, so nobody outside saw the ones passed over. The shelf goes
  out on one number so that one number names one tree, and `^0.7.0` on any
  `flutter3d_*` package resolves against every other. `doc/boundary-0.7.0.md`
  lists the thirteen that begin at this release.
* **A lesson plays through the rig, which neither entry below mentions.**
  `applyLessonStep(rig, step, nodes:)` moves the stage to an `edu_step`'s `at`
  and `yaw` and shows or hides the scene nodes the step names in `visible` and
  `hidden`; a node a step does not mention stays as the previous step left it.
  `LessonPlayer` holds which step of an `edu_sequence` a lesson is on, and
  `LessonStereoView` wraps a `StereoSurface` around one with a Previous and a
  Next button, since a phone in a holder has no keyboard. Its `viewer` defaults
  to `StereoViewer.cardboardV2`. Those lens numbers are the published ones and
  have not been checked against a real holder.
* **`LessonStereoView.onTick`.** Called once a frame beside
  `LessonPlayer.applyCurrent`, so a caller that resolved a level's
  `widget_surface` entities can `tick()` them and a `WidgetSurface` draws and
  updates in stereo. Nothing in the rendering path changed for it. Tapping a
  `WidgetSurface` through a stereo pair is not built.
* `flutter3d_sim` `^0.7.0` is a dependency, for `EntityDef`, and the floors on
  `flutter3d` and `flutter3d_app` are `^0.7.0`.

## 0.1.1

* **No API change.** `StereoSurface` shows a frame through `presentFrame` from
  `flutter3d_app` now, since `GraphicsDevice.present` is gone (mcp-01n) — a
  new dependency, not a new parameter, so nothing that already built against
  `StereoSurface` has to change.

## 0.1.0

**The stereo half of a headset, on hardware that is not one.** `StereoRig`
places two eyes under a head under a stage; `StereoSurface` draws them side by
side into one frame and applies the settings a pair can have; `SensorHeadTracker`
points the head with the device's own rotation sensor.

Nothing here names OpenXR. What a phone and a headset agree about is written
now; what they do not — the swapchain, the frame's timing, a predicted pose —
waits for a device to answer rather than being guessed at.

**And the holder the phone goes into.** `StereoViewer` carries the numbers
holders differ by — lens separation, screen-to-lens distance, the lens axis
above the tray, and the window the lens allows — with `cardboardV1` and
`cardboardV2` as the published profiles and `StereoScreen` for the size of the
glass. `StereoRig.applyViewer` turns those into an off-centre frustum per eye,
wider away from the nose than towards it, which is the shape a lens actually
looks through; `StereoSurface` takes a `viewer` and does it every frame.

Lens distortion is still uncorrected, and the package says so where somebody
choosing a holder will read it: undoing a lens curve wants a post-processing
pass in four shader dialects, and until that exists a wide-angle holder bows
straight lines near the rim.