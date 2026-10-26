/// Whether this build carries WebGPU at all: the `FLUTTER3D_WEBGPU` define,
/// on unless a build passes `--dart-define=FLUTTER3D_WEBGPU=false`.
///
/// **One constant for every web file that reaches into `flutter3d_webgpu`.**
/// `backend_web.dart` says why the define exists: dart2js ships what is
/// reachable, and a constant is what folds a branch away. A runtime test of
/// the opened backend is not enough on its own, because the compiler cannot
/// see that a WebGL2-only build never opens WebGPU; the view's run-time
/// shaders guarded `webGpuMaterialHost()` with `backend == BackendId.webgpu`
/// alone, and a WebGL2-only build of the example carried the whole WGSL
/// table, about 6.4 MB of `main.dart.js`, for a device it never opens. So a
/// web file that calls into `flutter3d_webgpu` tests this first, and
/// `tool/structure.dart` holds every such file to it.
library;

/// Whether this build may open WebGPU; see the library's doc.
const bool webGpuInThisBuild = bool.fromEnvironment(
  'FLUTTER3D_WEBGPU',
  defaultValue: true,
);
