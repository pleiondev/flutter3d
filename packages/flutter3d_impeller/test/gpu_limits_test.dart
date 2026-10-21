/// The limits this backend publishes where flutter_gpu publishes nothing.
///
/// `impellerLimits` runs on the VM when the two numbers flutter_gpu does
/// answer are handed in, which is how these run without an Impeller context.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/src/gpu_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('impellerLimits', () {
    test('the OpenGL ES path promises less than WebGPU\'s floor', () {
      // Mutation: drop the GLES branch. The GLES path then promises an
      // 8192-texel texture and a 64 KiB uniform block that a conformant
      // OpenGL ES 3.0 driver need not have.
      final gles = impellerLimits(
        renderToMip: false,
        msaa: false,
        maxSamplerAnisotropy: 1,
        minimumUniformByteAlignment: 256,
      );
      expect(gles.maxTextureDimension2D, 4096);
      expect(gles.maxUniformBufferBindingSize, 16384);
    });

    test('Metal and Vulkan keep the portable defaults', () {
      final native = impellerLimits(
        renderToMip: true,
        msaa: true,
        maxSamplerAnisotropy: 16,
        minimumUniformByteAlignment: 256,
      );
      const portable = DeviceLimits();
      expect(native.maxTextureDimension2D, portable.maxTextureDimension2D);
      expect(
        native.maxUniformBufferBindingSize,
        portable.maxUniformBufferBindingSize,
      );
      expect(native.maxSamplerAnisotropy, 16);
    });
  });
}
