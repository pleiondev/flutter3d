// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The id stage, which no hardware backend had ever been asked to draw.
///
/// `Renderer.pickPixel` draws every visible mesh again through `ObjectId`, reads
/// one pixel of an RGBA8 target back and decodes `r + g·256 + b·65536`. That
/// round trip is exercised on the software rasteriser and nowhere else, and the
/// two things it depends on are exactly the two a hardware backend can get
/// wrong quietly: the standard five-attribute vertex layout — which no other
/// check in this suite draws through — and a `FrameInfo` and an `IdInfo` block
/// packed the way the compiled stage expects them.
///
/// A wrong answer here is not a wrong picture. It is a click that selects the
/// object next to the one under the cursor, or nothing at all, on a device
/// nobody was picking on.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

import '../flutter3d_conformance.dart';

const int _size = 8;

/// What the id stages declare and these checks do not ask about, bound the
/// way the renderer's own id pass binds them for a mesh that neither morphs
/// nor is cut: the morph inputs of [vertex] with no target active
/// (`MorphInfo` and `morph_texture`, and `MorphInstanceInfo` and
/// `morph_instance_weights` besides on the instanced stage), and a
/// `ClipInfo` with no plane and no box on [fragment].
///
/// **Bound because they are declared, not because they are read.** A stage
/// that statically names a block or a sampler nobody bound has a descriptor
/// nobody wrote, which Vulkan leaves undefined; SwiftShader, the Android
/// emulator's Vulkan, read the unbound `ClipInfo` through a null pointer
/// inside its draw and took the whole emulator down with a segmentation
/// fault, three checks in a row.
void _bindUnasked(
  PassEncoder pass,
  ShaderHandle vertex,
  ShaderHandle fragment,
  TextureHandle texture, {
  bool instanced = false,
}) {
  pass
    ..bindUniformBlock(fragment, 'ClipInfo', <String, Float32List>{
      'clip_params': Float32List(4),
      'clip_planes': Float32List(24),
      'clip_box': Float32List(16),
    })
    ..bindUniformBlock(vertex, 'MorphInfo', <String, Float32List>{
      'morph_weights': Float32List(8),
      'morph_params': Float32List(4),
    })
    ..bindTexture(
      vertex,
      'morph_texture',
      texture,
      sampler: SamplerDescriptor.nearestClamp,
    );
  if (!instanced) return;
  pass
    ..bindUniformBlock(vertex, 'MorphInstanceInfo', <String, Float32List>{
      'instance_params': Float32List(4),
    })
    ..bindTexture(
      vertex,
      'morph_instance_weights',
      texture,
      sampler: SamplerDescriptor.nearestClamp,
    );
}

/// One draw through `MeshVertex`/`ObjectId` carrying a known id decodes back to
/// that id.
///
/// The id is 197121 — `0x030201`, one byte per channel and each of them
/// different, so a backend that transposed two channels or dropped one is a
/// different number rather than a near miss. It is written into `IdInfo.id` as
/// thirds of 255 the way `renderer_pick_pass.dart` writes it, and read back
/// through the same arithmetic the renderer decodes with.
///
/// `IdInfo.mask.x` is negative: the material is not masked, so the stage does
/// not sample. The texture is bound anyway, because the stage declares the
/// sampler and a declared sampler with nothing in it is undefined on one
/// backend and a dropped draw on another — which is the rule the renderer's own
/// call site keeps and the reason it is worth keeping here.
///
/// **The five-attribute layout is half of what is being asked.** `MeshVertex`
/// reads position, normal, texcoord, tangent and colour in that order, 64 bytes
/// a vertex, and every other draw in this suite goes through the debug-line or
/// particle stages instead. A backend whose attribute offsets disagree with
/// that declaration reads the tangent as the position and draws nothing where
/// the triangle was — which this reports as the clear colour, id zero.
///
/// Mutations watched go red:
///
///  * the decode below, `+ green * 256` changed to `+ green` — the check
///    reports 196611 against 197121;
///  * `ObjectIdShader` in `cpu_shaders_debug.dart`, returning
///    `Vector4(id.x, id.z, id.y, 1)` — the check reports 131841 and names the
///    two channels that swapped.
Future<void> checkObjectIdDrawsAndDecodes(GraphicsDevice device) async {
  final vertex = device.shaders['MeshVertex'];
  final fragment = device.shaders['ObjectId'];
  require(
    vertex != null && fragment != null,
    'the MeshVertex or ObjectId stages are missing, so picking by pixel cannot '
    'be asked about at all',
  );

  const id = 1 + 2 * 256 + 3 * 65536;

  final white = ByteData(4)
    ..setUint8(0, 255)
    ..setUint8(1, 255)
    ..setUint8(2, 255)
    ..setUint8(3, 255);
  final albedo = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: white,
  );

  final target = device.createTexture(
    const RenderTargetDescriptor(
      width: _size,
      height: _size,
      // Eight bits a channel and no more, which is what makes the encoding
      // exact: the renderer's decode is only right because a byte in is a byte
      // out.
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
  );

  final identity = Float32List.fromList(Matrix4.identity().storage);
  final pass = device.beginRenderPass(
    RenderPassDescriptor(
      colors: <ColorTarget>[
        ColorTarget(
          texture: target,
          loadAction: LoadAction.clear,
          // Zero is the id nothing has, exactly as the pick pass clears it.
          clearValue: ClearColor.transparentBlack,
        ),
      ],
    ),
  );
  pass
    ..setPrimitiveType(PrimitiveType.triangle)
    ..setCullMode(CullMode.none)
    // No depth attachment, so no depth test — and the id stage never blends.
    ..setBlend(null)
    ..bindPipeline(
      device.createPipelineFrom(
        PipelineDescriptor(vertex: vertex!, fragment: fragment!),
      ),
    )
    ..bindUniformBlock(vertex, 'FrameInfo', <String, Float32List>{
      'mvp': identity,
      'model': identity,
      'normal_matrix': identity,
    })
    ..bindUniformBlock(fragment, 'IdInfo', <String, Float32List>{
      'id': Float32List.fromList(<double>[
        (id & 0xFF) / 255.0,
        ((id >> 8) & 0xFF) / 255.0,
        ((id >> 16) & 0xFF) / 255.0,
        1.0,
      ]),
      // Negative cutoff: not a masked material, so nothing is discarded.
      'mask': Float32List.fromList(<double>[-1.0, 1.0, 0.0, 0.0]),
    })
    ..bindTexture(fragment, 'base_color_texture', albedo);
  _bindUnasked(pass, vertex, fragment, albedo);
  pass
    ..bindVertexData(ByteData.sublistView(_fullFrameTriangle), 3)
    ..bindIndexData(
      ByteData.sublistView(Uint16List.fromList(<int>[0, 1, 2])),
      IndexType.int16,
      3,
    )
    ..draw();
  pass.submit();

  final read = await device.readback(target);
  final bytes = read.buffer.asUint8List();
  final at = ((_size ~/ 2) * _size + _size ~/ 2) * 4;
  final red = bytes[at];
  final green = bytes[at + 1];
  final blue = bytes[at + 2];
  final decoded = red + green * 256 + blue * 65536;

  require(
    decoded == id,
    'the id stage drew $decoded where $id was bound — the centre pixel came '
    'back ($red, $green, $blue) against the (1, 2, 3) that were written into '
    'IdInfo.id. Zero means the triangle never landed, which on this stage is '
    'the standard vertex layout or the FrameInfo block disagreeing with what '
    'MeshVertex declares; any other number is the three id bytes arriving in a '
    'different order or a channel of them being lost.',
  );
}

/// A triangle covering the frame in the layout `MeshVertex` declares: position,
/// normal, texcoord, tangent, colour — sixteen floats a vertex.
///
/// Written out rather than built, because the point of the check is that this
/// exact shape is what the stage reads. Opaque white vertex colour, because the
/// masked path multiplies by its alpha and a zero there would discard every
/// fragment on a backend that took the masked branch when it should not.
final Float32List _fullFrameTriangle = Float32List.fromList(<double>[
  // position       normal      texcoord   tangent          colour
  -1, -1, 0.5, /**/ 0, 0, 1, /**/ 0, 0, /**/ 1, 0, 0, 1, /**/ 1, 1, 1, 1,
  3, -1, 0.5, /* */ 0, 0, 1, /**/ 2, 0, /**/ 1, 0, 0, 1, /**/ 1, 1, 1, 1,
  -1, 3, 0.5, /* */ 0, 0, 1, /**/ 0, 2, /**/ 1, 0, 0, 1, /**/ 1, 1, 1, 1,
]);

/// A batch drawn through `MeshInstancedVertex`/`ObjectId` with its copies
/// numbered writes each copy's own id: the batch's first plus the copy's
/// index — revision 2 of `f3d.object_ids`, what lets a tap name one atom of
/// fifty thousand.
///
/// Two copies of a quad over the left half of the frame, the second moved a
/// half to the right, each record's own four numbers carrying its index as
/// the renderer's pick pass writes them, and `IdInfo.mask.z` one. The first
/// id is `0x0102FF`, so the second copy's `0x010300` carries out of the red
/// byte into the green: a stage that added in the bytes rather than in the
/// whole number, or split it back wrongly, answers a different number.
///
/// **The instanced layout is the other half of what is asked.** No other
/// check draws through slot 1 stepping per instance; a backend that steps it
/// per vertex, or reads `i_data` from the wrong offset, draws both copies
/// over each other or names them both the first.
///
/// Mutations watched go red:
///
///  * `ObjectIdShader` ignoring `mask.z` — the right half reports 66303
///    against 66304;
///  * the stage adding the index to the red byte alone — the right half
///    reports 66048, its carry lost.
Future<void> checkObjectIdNumbersInstances(GraphicsDevice device) async {
  final vertex = device.shaders['MeshInstancedVertex'];
  final fragment = device.shaders['ObjectId'];
  require(
    vertex != null && fragment != null,
    'the MeshInstancedVertex or ObjectId stages are missing, so picking an '
    'instance cannot be asked about at all',
  );

  const first = 0xFF + 2 * 256 + 1 * 65536;

  final white = ByteData(4)
    ..setUint8(0, 255)
    ..setUint8(1, 255)
    ..setUint8(2, 255)
    ..setUint8(3, 255);
  final albedo = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: white,
  );
  final target = device.createTexture(
    const RenderTargetDescriptor(
      width: _size,
      height: _size,
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
  );

  // Twenty floats a copy: three rows of its transform, a tint, and its own
  // four numbers, the first of them its index.
  final records = Float32List.fromList(<double>[
    // row 0         row 1          row 2          tint          own
    1, 0, 0, 0, /**/ 0, 1, 0, 0, /**/ 0, 0, 1, 0, /**/ 1, 1, 1, 1, 0, 0, 0, 0,
    1, 0, 0, 1, /**/ 0, 1, 0, 0, /**/ 0, 0, 1, 0, /**/ 1, 1, 1, 1, 1, 0, 0, 0,
  ]);

  final identity = Float32List.fromList(Matrix4.identity().storage);
  final pass = device.beginRenderPass(
    RenderPassDescriptor(
      colors: <ColorTarget>[
        ColorTarget(
          texture: target,
          loadAction: LoadAction.clear,
          clearValue: ClearColor.transparentBlack,
        ),
      ],
    ),
  );
  pass
    ..setPrimitiveType(PrimitiveType.triangle)
    ..setCullMode(CullMode.none)
    ..setBlend(null)
    ..bindPipeline(
      device.createPipelineFrom(
        PipelineDescriptor(
          vertex: vertex!,
          fragment: fragment!,
          layout: _instancedLayout,
        ),
      ),
    )
    ..bindUniformBlock(vertex, 'FrameInfo', <String, Float32List>{
      'mvp': identity,
      'model': identity,
      'normal_matrix': identity,
    })
    ..bindUniformBlock(fragment, 'IdInfo', <String, Float32List>{
      'id': Float32List.fromList(<double>[
        (first & 0xFF) / 255.0,
        ((first >> 8) & 0xFF) / 255.0,
        ((first >> 16) & 0xFF) / 255.0,
        1.0,
      ]),
      // Not masked; the copies numbered.
      'mask': Float32List.fromList(<double>[-1.0, 1.0, 1.0, 0.0]),
    })
    ..bindTexture(fragment, 'base_color_texture', albedo);
  _bindUnasked(pass, vertex, fragment, albedo, instanced: true);
  pass
    ..bindVertexData(ByteData.sublistView(_leftHalfQuad), 4)
    ..bindVertexData(ByteData.sublistView(records), 2, slot: 1)
    ..bindIndexData(
      ByteData.sublistView(Uint16List.fromList(<int>[0, 1, 2, 2, 1, 3])),
      IndexType.int16,
      6,
    )
    ..draw(instanceCount: 2);
  pass.submit();

  final read = await device.readback(target);
  final bytes = read.buffer.asUint8List();
  int decodeAt(int x) {
    final at = ((_size ~/ 2) * _size + x) * 4;
    return bytes[at] + bytes[at + 1] * 256 + bytes[at + 2] * 65536;
  }

  final left = decodeAt(_size ~/ 4);
  final right = decodeAt(_size * 3 ~/ 4);
  require(
    left == first && right == first + 1,
    'the id stage drew $left and $right for copies 0 and 1 of a batch whose '
    'first id is $first, where $first and ${first + 1} were owed. Zero means '
    'a copy never landed — the instanced layout disagreeing with what '
    'MeshInstancedVertex declares, or slot 1 stepping per vertex; both '
    'answering $first means the index in the record\'s own four numbers did '
    'not reach the id stage; ${first + 1 - 256} on the right is the carry out '
    'of the red byte lost.',
  );
}

/// A quad over the left half of the frame in `MeshVertex`'s layout, four
/// vertices: the instanced stage reads the same five attributes from slot 0.
final Float32List _leftHalfQuad = Float32List.fromList(<double>[
  // position       normal      texcoord   tangent          colour
  -1, -1, 0.5, /**/ 0, 0, 1, /**/ 0, 0, /**/ 1, 0, 0, 1, /**/ 1, 1, 1, 1,
  0, -1, 0.5, /* */ 0, 0, 1, /**/ 1, 0, /**/ 1, 0, 0, 1, /**/ 1, 1, 1, 1,
  -1, 1, 0.5, /* */ 0, 0, 1, /**/ 0, 1, /**/ 1, 0, 0, 1, /**/ 1, 1, 1, 1,
  0, 1, 0.5, /*  */ 0, 0, 1, /**/ 1, 1, /**/ 1, 0, 0, 1, /**/ 1, 1, 1, 1,
]);

/// The two slots the instanced stage reads: the five attributes of a vertex,
/// sixty-four bytes apart, and a copy's record, eighty bytes apart and
/// stepping per instance — the layout the renderer declares for every batch.
const VertexLayoutDescriptor _instancedLayout = VertexLayoutDescriptor(
  <BufferLayout>[
    BufferLayout(
      strideInBytes: 64,
      attributes: <InputAttribute>[
        InputAttribute(name: 'position', format: VertexFormat.float32x3),
        InputAttribute(
          name: 'normal',
          format: VertexFormat.float32x3,
          offsetInBytes: 12,
        ),
        InputAttribute(
          name: 'texcoord',
          format: VertexFormat.float32x2,
          offsetInBytes: 24,
        ),
        InputAttribute(
          name: 'tangent',
          format: VertexFormat.float32x4,
          offsetInBytes: 32,
        ),
        InputAttribute(
          name: 'color',
          format: VertexFormat.float32x4,
          offsetInBytes: 48,
        ),
      ],
    ),
    BufferLayout(
      strideInBytes: 80,
      stepMode: VertexStepMode.instance,
      attributes: <InputAttribute>[
        InputAttribute(name: 'i_row0', format: VertexFormat.float32x4),
        InputAttribute(
          name: 'i_row1',
          format: VertexFormat.float32x4,
          offsetInBytes: 16,
        ),
        InputAttribute(
          name: 'i_row2',
          format: VertexFormat.float32x4,
          offsetInBytes: 32,
        ),
        InputAttribute(
          name: 'i_color',
          format: VertexFormat.float32x4,
          offsetInBytes: 48,
        ),
        InputAttribute(
          name: 'i_data',
          format: VertexFormat.float32x4,
          offsetInBytes: 64,
        ),
      ],
    ),
  ],
);

/// One draw through `MeshVertex`/`ObjectIdDepth` writes the id into its first
/// attachment and the surface's depth on the view axis into its second, as
/// the four bytes `Renderer.pick` decodes — what `PickResult.depth` and
/// `position` are read from.
///
/// The surface is placed 3.3 m down the view axis by the model matrix alone,
/// so the depth comes from `v_world_position` against `PickDepthInfo` and
/// not from the clip position: 3.3 is a float whose mantissa fills all three
/// low bytes, so a byte dropped, swapped or carried wrongly is a different
/// number rather than a near miss.
///
/// **Arithmetic the GLSL ES target can do.** The stage splits the float with
/// `log2`, `exp2`, `floor` and `mod`, since `impellerc`'s GLSL ES output has
/// no bit casts; a backend whose `log2` rounds across a power of two is held
/// to the one-step correction the stage makes.
///
/// Mutations watched go red:
///
///  * `ObjectIdDepthShader` in `cpu_shaders_debug.dart` measuring from the
///    clip position — the check reports 0.5 against 3.3;
///  * the decode below reading the bytes high first — a depth off by orders
///    of magnitude.
Future<void> checkObjectIdDepthEncodes(GraphicsDevice device) async {
  final vertex = device.shaders['MeshVertex'];
  final fragment = device.shaders['ObjectIdDepth'];
  if (vertex == null || fragment == null) {
    decline(
      device,
      'has no ObjectIdDepth stage, so a pick on it answers without a depth',
    );
  }
  if (device.limits.maxColorAttachments < 2) {
    decline(
      device,
      'opens ${device.limits.maxColorAttachments} colour attachment, and the '
      'depth is a second, so a pick on it answers without a depth',
    );
  }
  const id = 1 + 2 * 256 + 3 * 65536;
  const depth = 3.3;

  final white = ByteData(4)
    ..setUint8(0, 255)
    ..setUint8(1, 255)
    ..setUint8(2, 255)
    ..setUint8(3, 255);
  final albedo = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: white,
  );
  RenderTargetDescriptor target() => const RenderTargetDescriptor(
    width: _size,
    height: _size,
    format: TextureFormat.r8g8b8a8UNormInt,
  );
  final ids = device.createTexture(target());
  final depths = device.createTexture(target());

  final identity = Float32List.fromList(Matrix4.identity().storage);
  // The triangle's own z is 0.5; the model moves it to −3.3 in the world.
  final model = Float32List.fromList(
    Matrix4.translationValues(0.0, 0.0, -(depth + 0.5)).storage,
  );
  final pass = device.beginRenderPass(
    RenderPassDescriptor(
      colors: <ColorTarget>[
        for (final texture in <TextureHandle>[ids, depths])
          ColorTarget(
            texture: texture,
            loadAction: LoadAction.clear,
            clearValue: ClearColor.transparentBlack,
          ),
      ],
    ),
  );
  pass
    ..setPrimitiveType(PrimitiveType.triangle)
    ..setCullMode(CullMode.none)
    ..setBlend(null)
    ..bindPipeline(
      device.createPipelineFrom(
        PipelineDescriptor(vertex: vertex, fragment: fragment),
      ),
    )
    ..bindUniformBlock(vertex, 'FrameInfo', <String, Float32List>{
      'mvp': identity,
      'model': model,
      'normal_matrix': identity,
    })
    ..bindUniformBlock(fragment, 'IdInfo', <String, Float32List>{
      'id': Float32List.fromList(<double>[
        (id & 0xFF) / 255.0,
        ((id >> 8) & 0xFF) / 255.0,
        ((id >> 16) & 0xFF) / 255.0,
        1.0,
      ]),
      'mask': Float32List.fromList(<double>[-1.0, 1.0, 0.0, 0.0]),
    })
    ..bindUniformBlock(fragment, 'PickDepthInfo', <String, Float32List>{
      'eye': Float32List(4),
      'forward': Float32List.fromList(<double>[0.0, 0.0, -1.0, 0.0]),
    })
    ..bindTexture(fragment, 'base_color_texture', albedo);
  _bindUnasked(pass, vertex, fragment, albedo);
  pass
    ..bindVertexData(ByteData.sublistView(_fullFrameTriangle), 3)
    ..bindIndexData(
      ByteData.sublistView(Uint16List.fromList(<int>[0, 1, 2])),
      IndexType.int16,
      3,
    )
    ..draw();
  pass.submit();

  final at = ((_size ~/ 2) * _size + _size ~/ 2) * 4;
  final idBytes = (await device.readback(ids)).buffer.asUint8List();
  final read = (await device.readback(depths)).buffer.asUint8List();
  final decodedId =
      idBytes[at] + idBytes[at + 1] * 256 + idBytes[at + 2] * 65536;
  final bits = read[at] | (read[at + 1] << 8) | (read[at + 2] << 16);
  final biased = read[at + 3];
  final decoded = biased == 0
      ? 0.0
      : (1.0 + bits / 8388608.0) * math.pow(2.0, biased - 127);
  require(
    decodedId == id,
    'the depth stage drew id $decodedId where $id was bound: the first '
    'attachment is the id target, and the second output must not take its '
    'place.',
  );
  require(
    (decoded - depth).abs() < 1e-5,
    'the depth stage wrote ${read.sublist(at, at + 4)}, which decodes to '
    '$decoded, where the surface is $depth m down the view axis. Zero bytes '
    'mean the second attachment was never written; 0.5 is the clip '
    'position\'s depth rather than the world\'s.',
  );
}
