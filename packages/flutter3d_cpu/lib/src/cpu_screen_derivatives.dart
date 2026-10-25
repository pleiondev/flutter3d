/// The engine's own stages that read a triangle's screen derivatives
/// whether or not anything bound to the pass has a mip chain.
library;

import 'cpu_shader_stage.dart';

/// A fragment stage that reads [FragmentContext.ddx] and
/// [FragmentContext.ddy] on every triangle — `A6`.
///
/// The encoder fills them only when a bound texture has levels to pick
/// between, which was every reader they had. The metal-rough model's
/// geometric specular anti-aliasing reads how fast the normal turns across
/// the pixel, textured or not, and marks itself with this.
///
/// A stage written outside this package mixes it in to have them on every
/// triangle; one that does not still gets them whenever it samples a mipped
/// texture, as before.
base mixin CpuScreenDerivatives on CpuFragmentShader {}
