/// What this backend does differently on flutter_gpu's OpenGL ES path, in the
/// parts that are decided without a context.
///
/// The pictures themselves are the conformance checks' on an Android
/// emulator (`tool/android_emulator_conformance.sh gles`); these hold the
/// decisions those runs rest on, so a change that undoes one fails here too.
library;

import 'package:flutter3d_impeller/src/gpu_readback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GpuReadbackRoute', () {
    test('the OpenGL ES path reads through a raster-thread picture', () {
      // Mutation: answer ioImage here. On the emulator's GLES every check
      // that reads back a drawn picture then fails black, because the IO
      // context reads a texture the raster context wrote with no fence.
      expect(
        GpuReadbackRoute.forContext(renderToMip: false),
        GpuReadbackRoute.rasterPicture,
      );
    });

    test('Metal and Vulkan read the image directly', () {
      expect(
        GpuReadbackRoute.forContext(renderToMip: true),
        GpuReadbackRoute.ioImage,
      );
    });
  });
}
