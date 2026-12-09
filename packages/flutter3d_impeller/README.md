# flutter3d_impeller

`flutter3d_hardware` over `flutter_gpu`: the backend a desktop or mobile build
draws through.

```dart
// Every backend opens this way. Impeller sizes its targets per frame and
// only checks that the size is one.
final device = await GpuRenderBackend.open(width: 1280, height: 720);
final renderer = Renderer.create(device: device);
```

Nothing else in the stack names `flutter_gpu`. Swapping this for another backend
changes one line of application wiring. That property is what the split exists
for, and there are two more backends to prove it with.

## The shader bundle

`flutter_gpu` wants shaders compiled ahead of time, so this package builds a
bundle:

    ./tool/build_shaders.sh

The bundle is gitignored and its format is tied to the SDK version, so a fresh
checkout has none until that runs. A test asserts it was built. It fails instead
of skipping on purpose, because "CI built only one bundle" is the trap that test
exists to catch.

**Run it again after every shader edit.** The sources live in
`flutter3d_shaders`, and editing one changes nothing an application loads until
this rebuilds. Forgetting shows up as `failed to bind texture`, not as a shader
behaving oddly: the renderer binds a slot the new GLSL declares and the compiled
binary does not have. The message names neither the shader nor the edit.

`dart run tool/structure.dart` compares the bundle against its sources and says
which are newer, so the mistake is a red rule instead of a lost afternoon. It
skips when there is no bundle, which is every checkout without `impellerc`.

The entry point lives here and not in `flutter3d`, and it has to. The script
calls `impellerc`, which is this backend's compiler and not the engine's
concern, and a scan holds the engine to naming no backend at all. An extension
package outside this repository runs the same build against its own shaders:

    dart run flutter3d_impeller:build_shaders

---

Part of [flutter3d](https://github.com/pleiondev/flutter3d), an independent
implementation of a 3D engine for Flutter. It is not a fork or a binding of
another engine, and it is not affiliated with Google or the Flutter project. It has four
switchable rendering backends: Impeller via Flutter GPU, WebGL2, WebGPU and a
software rasteriser. It loads glTF, OBJ and `.f3d`, and has six lighting models,
shadows, bloom, skinning, animation, BVH culling and picking, plus a
deterministic fixed-step game layer with collision, navigation, positional
audio, and gamepad and touch input. Four example games (shooter, platformer,
racing, strategy) are each built on a genre package:
[`flutter3d_game_shooter`](https://pub.dev/packages/flutter3d_game_shooter),
[`flutter3d_game_platformer`](https://pub.dev/packages/flutter3d_game_platformer),
[`flutter3d_game_racing`](https://pub.dev/packages/flutter3d_game_racing),
[`flutter3d_game_strategy`](https://pub.dev/packages/flutter3d_game_strategy).
A new game starts from the editor's scaffold, which writes one from a template:
<https://flutter3d.pleion.dev/first-project/>. Documentation:
<https://flutter3d.pleion.dev>.

## Compute on Flutter beta

On a Flutter whose `flutter_gpu` has the compute pass (flutter/flutter#193805,
Flutter beta from 3.51.0-0.1.pre), this backend computes, behind a user
define in the application's pubspec:

```yaml
hooks:
  user_defines:
    flutter3d_impeller:
      impellerCompute: true
```

A project whose engine bundle `flutter3d_build`'s hook writes (it has
`hook/build.dart` from `flutter3d_build:init`) sets the same key under its
own name as well, since the device loads that bundle instead of this
package's:

```yaml
hooks:
  user_defines:
    my_game:
      impellerCompute: true
```

The hook then compiles the engine's compute stages (the splat sort, the
prefix sum) into the bundle, translated from the kernel language to GLSL,
and the device lists `DeviceFeature.compute` on Metal and Vulkan. A frame
puts its compute steps there first, and a splat cloud sorts on the GPU.
On Flutter stable the define changes nothing but a line in the build log:
the device lists no compute, and every compute call throws
`UnsupportedCapabilityException` saying which is missing, the pass, a
device that computes (OpenGL ES never does) or the stages. Nothing is
promised on stable until a stable carries the pass. `SUPPORT.md`, under
"Flutter GPU", has what a pass binds and what it refuses.

To run the compute conformance checks on a Mac with such a beta:

    flutter test --enable-impeller --enable-flutter-gpu test/compute_gpu_test.dart

## No multiview

Impeller does not list `DeviceFeature.multiview`, and with the flutter_gpu this
release builds against (Flutter 3.50) it cannot. 3.50 has a 2D array texture
(`TextureType.texture2DArray`) that could hold a layer per view, but nothing
renders into all its layers at once: `ColorAttachment.slice` picks one layer;
`GpuContext.createRenderPipeline` takes two shaders and a vertex
layout and no view count; and `impellerc` gives a stage no view index to read.
A headset's two eyes are drawn a viewport at a time here. Where both eyes
should share one pass, `xrDevices()` in `flutter3d_app` opens the wgpu device
built with its `multiview` user define instead.
