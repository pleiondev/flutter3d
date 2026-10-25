/// WebGL2 as an implementation of `flutter3d_hardware`.
///
/// The second backend. Its value is not only that it runs on the web: it is the
/// first thing that can tell us whether the HAL is a seam or a description of
/// Impeller, because a fake backend can only confirm that an interface is
/// callable, never that it is implementable.
///
/// **Status: it draws the engine's scenes.** The engine names its stages —
/// `LightingModel.shaderName` and the renderer's `require` calls — and every
/// backend must ship a set answering to those names. This one's are generated:
/// `tool/generate_shaders.dart` translates `flutter3d_shaders` into GLSL ES
/// 3.00 and writes `engine_shaders.dart`, which `tool/ci.sh` regenerates and
/// diffs, because a table nobody diffed once held a sky from before the sky
/// was rewritten.
///
/// What it draws is measured rather than asserted. Every golden scene is
/// recorded here as well, and `test/cross_backend_test.dart` holds each one to
/// its own measured distance from the picture Impeller recorded — a budget per
/// scene rather than one tolerance over all of them, because a tolerance wide
/// enough for the worst scene stops watching the rest.
///
/// This paragraph said the opposite for as long as the shaders took to write,
/// which is the trap a status line sets: it is the first thing a reader of the
/// package sees, on pub.dev and in the IDE, and nothing fails when it goes out
/// of date.
library;

// The `webgl` section of a loadable bundle, as the packer writes it and the
// device reads it, is `package:flutter3d_shaders/translate.dart`'s since P8,
// where a build hook with no Flutter SDK can write one too; a caller that
// writes one imports it from there.

export 'src/webgl_backend_registration.dart';
export 'src/webgl_device.dart' show WebGlDevice;
export 'src/webgl_frame_presenter.dart';
export 'src/webgl_section_compiler.dart';
export 'src/webgl_shaders.dart' show ShaderSources;
export 'src/webgl_xr.dart' show WebGlXrCanvas;

// The encoder, the bundle and transfer encoders, the shader library, the
// handle types (`WebGl*`) and the capability gates (`webglGate*`,
// `webglRefuse*`) are not exported since 1.0. They are this backend's own
// business, and `package:web`'s WebGL types in a signature here would make
// every change to them a major release. The package's tests import them from
// `src/`.
