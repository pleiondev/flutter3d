/// Every shader the engine asks for, in WGSL, beside the reflection a
/// `GPUShaderModule` cannot be asked for: [webGpuEngineShaders].
///
/// **Generated here, kept in `flutter3d_shaders` since 1.0.0-rc.4.**
/// `tool/generate_shaders.dart` writes the table into
/// `package:flutter3d_shaders/engine_wgsl.dart`, which is plain Dart, so the
/// native wgpu device can be opened over it by a program with no Flutter in
/// its graph; this library exports it under the name it always had.
library;

export 'package:flutter3d_shaders/engine_wgsl.dart' show webGpuEngineShaders;
