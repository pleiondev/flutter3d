/// flutter_gpu's per-format answer held to what the device allocates.
///
/// `probeFormatSupport` takes the allocation as a function, which is how
/// these run on the VM; on a device it is `gpuContext.createTexture`.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/src/gpu_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

const TextureFormatSupport _depthClaim = TextureFormatSupport(
  sampled: true,
  multisample: true,
  depthStencil: true,
);

const TextureFormatSupport _colourClaim = TextureFormatSupport(
  sampled: true,
  filterable: true,
  renderable: true,
  blendable: true,
  multisample: true,
  resolve: true,
);

void main() {
  test('a format the device makes in no form answers none', () {
    // SwiftShader's d24UnormS8Uint. Mutation: return the claim unprobed —
    // the format answers depthStencil and createTexture throws.
    final support = probeFormatSupport(
      _depthClaim,
      ({required bool renderTarget, required int samples}) => false,
    );
    expect(support, TextureFormatSupport.none);
  });

  test('an attachment the device will not make leaves it sampled', () {
    final support = probeFormatSupport(
      _colourClaim,
      ({required bool renderTarget, required int samples}) => !renderTarget,
    );
    expect(support.sampled, isTrue);
    expect(support.filterable, isTrue);
    expect(support.renderable, isFalse);
    expect(support.blendable, isFalse);
    expect(support.multisample, isFalse);
    expect(support.resolve, isFalse);
  });

  test('a multisampled texture it will not make takes the resolve too', () {
    final support = probeFormatSupport(
      _colourClaim,
      ({required bool renderTarget, required int samples}) => samples == 1,
    );
    expect(support.renderable, isTrue);
    expect(support.multisample, isFalse);
    expect(support.resolve, isFalse);
  });

  test('a claim the device keeps comes back whole', () {
    final asked = <(bool, int)>[];
    final support = probeFormatSupport(_colourClaim, ({
      required bool renderTarget,
      required int samples,
    }) {
      asked.add((renderTarget, samples));
      return true;
    });
    expect(support, _colourClaim);
    expect(asked, <(bool, int)>[(true, 1), (true, 4)]);
  });

  test('none is not probed', () {
    var asked = 0;
    probeFormatSupport(TextureFormatSupport.none, ({
      required bool renderTarget,
      required int samples,
    }) {
      asked++;
      return true;
    });
    expect(asked, 0);
  });

  test('Metal is never probed by allocating', () {
    // Mutation: probe on Metal as on Vulkan. On a Mac's debug build the
    // capability query then allocates d24UnormS8Uint, which Apple silicon
    // lacks, and Metal's validation ends the process.
    expect(
      probesByAllocation(compressed: false, renderToMip: true, metal: true),
      isFalse,
    );
    expect(
      probesByAllocation(compressed: false, renderToMip: true, metal: false),
      isTrue,
    );
    expect(
      probesByAllocation(compressed: false, renderToMip: false, metal: false),
      isFalse,
    );
    expect(
      probesByAllocation(compressed: true, renderToMip: true, metal: false),
      isFalse,
    );
  });

  test('Metal answers none for the depth-stencil Apple silicon lacks', () {
    // Mutation: drop it. The renderer or a check then allocates it on an
    // Apple-silicon Mac or an iPhone, and Metal's validation aborts.
    expect(metalHasNoFormatFor, contains(TextureFormat.d24UnormS8Uint));
    expect(metalHasNoFormatFor, isNot(contains(TextureFormat.d32FloatS8UInt)));
  });
}
