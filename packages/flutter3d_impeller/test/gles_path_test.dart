/// What this backend does differently on flutter_gpu's OpenGL ES path, in the
/// parts that are decided without a context.
///
/// The pictures themselves are the conformance checks' on an Android
/// emulator (`tool/android_emulator_conformance.sh gles`); these hold the
/// decisions those runs rest on, so a change that undoes one fails here too.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/src/gpu_capabilities.dart';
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

  group('glesHasNoFormatFor', () {
    test('names the formats Impeller GLES has no GL format for', () {
      // Mutation: drop r8g8UNormInt. A video frame's chroma plane is then
      // made on GLES, and its first write ends the process in the engine.
      expect(
        glesHasNoFormatFor,
        containsAll(<TextureFormat>[
          TextureFormat.r8g8UNormInt,
          TextureFormat.d32FloatS8UInt,
          TextureFormat.unknown,
        ]),
      );
    });

    test('names the sRGB formats GLES holds as linear', () {
      expect(
        glesHasNoFormatFor,
        containsAll(<TextureFormat>[
          TextureFormat.r8g8b8a8UNormIntSRGB,
          TextureFormat.b8g8r8a8UNormIntSRGB,
        ]),
      );
    });

    test('leaves out every format the renderer draws with on GLES', () {
      for (final format in <TextureFormat>[
        TextureFormat.r8UNormInt,
        TextureFormat.r8g8b8a8UNormInt,
        TextureFormat.r16g16b16a16Float,
        TextureFormat.r32Float,
        TextureFormat.d24UnormS8Uint,
        TextureFormat.etc2RGB8UNormInt,
      ]) {
        expect(glesHasNoFormatFor, isNot(contains(format)), reason: '$format');
      }
    });
  });
}
