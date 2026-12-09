import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

import '../flutter3d_conformance.dart';

/// `draw(instanceCount: n)` puts the geometry down n times.
///
/// Additive and coincident, so the answer is one number: three instances of a
/// quarter-brightness triangle read back at three quarters, and one instance
/// reads back at a quarter. A backend that ignores the count fails on the first
/// number, and one that draws the wrong number of them fails on the ratio.
///
/// **Worth a conformance check rather than a golden**, because the three
/// backends reach instancing three different ways — Impeller passes the count
/// to `drawIndexed`, WebGL2 switches to `drawElementsInstanced` and has to
/// manage attribute divisors that are sticky per location, and the software
/// backend repeats the whole rasterisation. A golden would catch it on one
/// backend and only for scenes that happen to use it.
Future<void> checkInstancedDraw(GraphicsDevice device) async {
  const size = 16;

  Future<double> brightnessWith(int instances) async {
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: size,
        height: size,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    final vertex = device.shaders['DebugLineVertex'];
    final fragment = device.shaders['DebugLine'];
    require(
      vertex != null && fragment != null,
      'the debug-line stages are missing, so this cannot draw anything',
    );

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
      ..bindPipeline(
        device.createPipelineFrom(
          PipelineDescriptor(vertex: vertex!, fragment: fragment!),
        ),
      )
      ..setPrimitiveType(PrimitiveType.triangle)
      ..setCullMode(CullMode.none)
      ..setBlend(BlendState.additive)
      ..bindUniformBlock(vertex, 'LineInfo', <String, Float32List>{
        'view_projection': Float32List.fromList(Matrix4.identity().storage),
      });

    // One triangle covering the target at a quarter brightness. The same shape
    // the depth-write reproduction uses, for the same reason: the arithmetic is
    // checkable by eye.
    final one = Float32List.fromList(<double>[
      -1, -1, 0.5, 0.25, 0, 0, 1, //
      3, -1, 0.5, 0.25, 0, 0, 1,
      -1, 3, 0.5, 0.25, 0, 0, 1,
    ]);
    final indices = Uint16List.fromList(<int>[0, 1, 2]);
    pass
      ..bindVertexData(ByteData.sublistView(one), 3)
      ..bindIndexData(ByteData.sublistView(indices), IndexType.int16, 3)
      ..draw(instanceCount: instances)
      ..submit();

    final pixels = await device.readback(target);
    return pixels.buffer.asUint8List()[0] / 255.0;
  }

  final once = await brightnessWith(1);
  require(
    (once - 0.25).abs() < 0.02,
    'a single instance drew $once where a quarter was expected, so this '
    'check cannot say anything about three',
  );

  final thrice = await brightnessWith(3);
  require(
    (thrice - 0.75).abs() < 0.02,
    'three instances drew $thrice where three quarters was expected — the '
    'count was ignored, or applied the wrong number of times',
  );
}

/// `draw(firstIndex:, indexCount:)` draws that window of the bound indices and
/// nothing else — `P7`.
///
/// One index buffer holds two triangles, each covering the whole target, the
/// first red and the second green. A window over the second must read back
/// green and a window over the first red, and a window over both green, since
/// the second is drawn over the first. A backend that ignores the start reads
/// red where green was asked for; one that ignores the count reads green where
/// red was.
///
/// **Four backends say where a window starts four different ways** — WebGPU
/// with a first index on the draw, WebGL2 with a byte offset, Impeller with a
/// narrower view of the buffer bound again, the software rasteriser by
/// counting — which is why it is asked of every device rather than of one.
///
/// And a window past the end of the binding is refused with a [RangeError]
/// before anything reaches the driver, which left alone would answer four
/// different ways (`PassEncoder.draw` lists them).
Future<void> checkIndexWindowDraw(GraphicsDevice device) async {
  const size = 8;
  final vertex = device.shaders['DebugLineVertex'];
  final fragment = device.shaders['DebugLine'];
  require(
    vertex != null && fragment != null,
    'the debug-line stages are missing, so this cannot draw anything',
  );
  final pipeline = device.createPipelineFrom(
    PipelineDescriptor(vertex: vertex!, fragment: fragment!),
  );

  final vertices = Float32List.fromList(<double>[
    -1, -1, 0.5, 1, 0, 0, 1, //
    3, -1, 0.5, 1, 0, 0, 1,
    -1, 3, 0.5, 1, 0, 0, 1,
    -1, -1, 0.5, 0, 1, 0, 1,
    3, -1, 0.5, 0, 1, 0, 1,
    -1, 3, 0.5, 0, 1, 0, 1,
  ]);
  final indices = Uint16List.fromList(<int>[0, 1, 2, 3, 4, 5]);

  Future<List<int>> colorOf({required int firstIndex, int? indexCount}) async {
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: size,
        height: size,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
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
      ..bindPipeline(pipeline)
      ..setPrimitiveType(PrimitiveType.triangle)
      ..setCullMode(CullMode.none)
      ..bindUniformBlock(vertex, 'LineInfo', <String, Float32List>{
        'view_projection': Float32List.fromList(Matrix4.identity().storage),
      })
      ..bindVertexData(ByteData.sublistView(vertices), 6)
      ..bindIndexData(ByteData.sublistView(indices), IndexType.int16, 6)
      ..draw(firstIndex: firstIndex, indexCount: indexCount)
      ..submit();
    final pixels = await device.readback(target);
    final bytes = pixels.buffer.asUint8List();
    final at = ((size ~/ 2) * size + size ~/ 2) * 4;
    return <int>[bytes[at], bytes[at + 1], bytes[at + 2]];
  }

  bool near(List<int> got, List<int> want) =>
      Iterable<int>.generate(got.length)
          .every((int i) => (got[i] - want[i]).abs() <= 8);

  const red = <int>[255, 0, 0];
  const green = <int>[0, 255, 0];

  // Mutation: drop `firstIndex +` from the `_indexAt` call in
  // `CpuEncoder._drawOnce`. The second triangle is then read from the first
  // three indices and this reads back red.
  final second = await colorOf(firstIndex: 3, indexCount: 3);
  require(
    near(second, green),
    'a window of three indices from index 3 drew $second where the second '
    'triangle\'s green was expected — the start of the window was ignored',
  );

  final first = await colorOf(firstIndex: 0, indexCount: 3);
  require(
    near(first, red),
    'a window of the first three indices drew $first where the first '
    'triangle\'s red was expected — the count was ignored and both were drawn',
  );

  final both = await colorOf(firstIndex: 0);
  require(
    near(both, green),
    'a draw with no count drew $both where the second triangle, drawn last, '
    'was expected — a missing count must read to the end of the binding',
  );

  // The refusal is asked in a pass of its own, which is submitted afterwards
  // whatever happened, so a backend that does not refuse still leaves the
  // device as the next check expects it.
  final target = device.createTexture(
    const RenderTargetDescriptor(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
  );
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
    ..bindPipeline(pipeline)
    ..setPrimitiveType(PrimitiveType.triangle)
    ..setCullMode(CullMode.none)
    ..bindUniformBlock(vertex, 'LineInfo', <String, Float32List>{
      'view_projection': Float32List.fromList(Matrix4.identity().storage),
    })
    ..bindVertexData(ByteData.sublistView(vertices), 6)
    ..bindIndexData(ByteData.sublistView(indices), IndexType.int16, 6);
  final refused = () {
    try {
      pass.draw(firstIndex: 4, indexCount: 3);
      return false;
    } on RangeError {
      return true;
    }
  }();
  pass.submit();
  require(
    refused,
    'a window of three indices from index 4 of a binding of six was not '
    'refused. It reads past the end, and every backend has to say so the same '
    'way rather than leave it to a driver',
  );
}

/// A buffer uploaded for a use is bound for that use, and draws.
///
/// **This check used to assert nothing.** It uploaded sixty-four zero bytes
/// twice, once under each [GeometryUsage], and returned — so it passed on a
/// backend that took the argument and threw it away, which is the only backend
/// it was written for. `GeometryUsage` is documented as "not a hint" precisely
/// because WebGL binds a buffer to its target for life: a buffer uploaded as
/// vertices can never afterwards be bound as indices, the attempt is an
/// `INVALID_OPERATION`, the draw is dropped, and the frame comes back the clear
/// colour with nothing logged. Nothing short of drawing can tell.
///
/// So it draws, and through the *persistent* buffers — `uploadGeometry` and
/// `bindVertexBuffer`/`bindIndexBuffer` — which every mesh in the engine uses
/// and which no other check here touches: the rest bind bytes built for the
/// frame. A backend that uploaded both under one target, or that lost the
/// distinction between them, reads back the clear colour.
///
/// It moved out of [coreChecks] to get here. It cannot be answered without a
/// pipeline, and a list that promises "clears, uploads and readback only" was
/// the wrong place to keep a question that needs a draw.
Future<void> checkGeometryUsage(GraphicsDevice device) async {
  const size = 16;

  final target = device.createTexture(
    const RenderTargetDescriptor(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
    ),
  );
  final vertex = device.shaders['DebugLineVertex'];
  final fragment = device.shaders['DebugLine'];
  require(
    vertex != null && fragment != null,
    'the debug-line stages are missing, so this cannot draw anything',
  );

  // Four vertices, of which the indices name the last three: a triangle
  // covering the target, opaque red. The first is far off screen, so a backend
  // that drew vertices in order instead of through the buffer it was handed
  // draws a sliver nobody can see and this reads back the clear colour. Naming
  // 0, 1, 2 would have let exactly that pass.
  final vertices = Float32List.fromList(<double>[
    -9, -9, 0.5, 1, 0, 0, 1, //
    -1, -1, 0.5, 1, 0, 0, 1,
    3, -1, 0.5, 1, 0, 0, 1,
    -1, 3, 0.5, 1, 0, 0, 1,
  ]);
  final indices = Uint16List.fromList(<int>[1, 2, 3]);

  final vertexBuffer = device.uploadGeometry(
    ByteData.sublistView(vertices),
    GeometryUsage.vertices,
  );
  final indexBuffer = device.uploadGeometry(
    ByteData.sublistView(indices),
    GeometryUsage.indices,
  );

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
    ..bindPipeline(
      device.createPipelineFrom(
        PipelineDescriptor(vertex: vertex!, fragment: fragment!),
      ),
    )
    ..setPrimitiveType(PrimitiveType.triangle)
    ..setCullMode(CullMode.none)
    ..bindUniformBlock(vertex, 'LineInfo', <String, Float32List>{
      'view_projection': Float32List.fromList(Matrix4.identity().storage),
    })
    ..bindVertexBuffer(vertexBuffer, 4)
    ..bindIndexBuffer(indexBuffer, IndexType.int16, 3)
    ..draw()
    ..submit();

  final pixels = await device.readback(target);
  final red = pixels.buffer.asUint8List()[0];
  // Mutation: drop the bytes on the floor in `CpuPassEncoder.bindIndexBuffer` —
  // the software backend then reads back the clear colour and fails here, which
  // the version of this check that only uploaded could not do.
  require(
    red > 250,
    'an indexed draw through buffers uploaded as vertices and as indices left '
    'the clear colour ($red, not 255). The two uses were not kept apart, or '
    'the persistent buffers are not bindable the way the engine binds them',
  );
}

/// Six faces, six directions, six colours.
///
/// The face order — +X, −X, +Y, −Y, +Z, −Z — is documented once, on
/// `GraphicsDevice.createCubeTextureFromPixels`, and each backend reaches it
/// differently: Impeller by slice index, WebGL by six consecutive face targets,
/// the software rasteriser by a table it holds itself. **A transposed pair is
/// invisible in any picture** — a sky with two faces swapped is complete,
/// seamless and simply wrong — so it is checked here rather than looked at.
///
/// Drawn rather than read back, because reading a cube face is not something
/// the interface offers and adding it for a test would be adding a member with
/// one caller. The sky pair is what samples a cube in this engine, so that is
/// what this uses.
///
/// **This used to allocate the six faces and never look at one.** It asserted
/// that a handle came back, that it called itself a cube, that it reported six
/// slices, and that five faces were refused — every one of which a backend with
/// its face table transposed passes, which is the single thing the check is
/// named for. The colours were built and thrown away. Three files cited it as
/// what catches a transposed pair while it could not have caught one, and
/// `checkUniformMemberMismatchIsRefused` already named it in its own doc as the
/// check that passed by construction.
Future<void> checkCubeFaces(GraphicsDevice device) async {
  if (!device.features.has(DeviceFeature.cubeTextures)) {
    // Not a failure: the interface says to ask, and a device that answers false
    // is entitled to. What would be a failure is answering true and then not
    // doing it, which is what everything below checks.
    decline(device, 'has no cube textures, so no face is sampled');
  }

  const size = 4;
  // Every channel is 0 or 255, and that is arithmetic rather than taste: the
  // cube-sky stage decodes its texel from sRGB, and those two values are the
  // only ones the decode maps onto themselves. Any other colour would come back
  // shifted and the tolerance would have to hide it.
  const colors = <List<int>>[
    <int>[255, 0, 0],
    <int>[0, 255, 0],
    <int>[0, 0, 255],
    <int>[255, 255, 0],
    <int>[255, 0, 255],
    <int>[0, 255, 255],
  ];
  const names = <String>['+X', '−X', '+Y', '−Y', '+Z', '−Z'];

  final faces = <ByteData>[
    for (final color in colors)
      ByteData.sublistView(
        Uint8List.fromList(<int>[
          for (var i = 0; i < size * size; i++) ...<int>[
            color[0],
            color[1],
            color[2],
            255,
          ],
        ]),
      ),
  ];

  final cube = device.createCubeTextureFromPixels(
    size: size,
    format: TextureFormat.r8g8b8a8UNormInt,
    faces: faces,
  );
  require(
    cube.dimension == TextureDimension.cube,
    'the handle came back as ${cube.dimension.name} rather than a cube',
  );
  require(
    cube.sliceCount == 6,
    'a cube reported ${cube.sliceCount} slices rather than six',
  );

  require(
    refusesResource(
      () => device.createCubeTextureFromPixels(
        size: size,
        format: TextureFormat.r8g8b8a8UNormInt,
        faces: faces.take(5).toList(),
      ),
    ),
    'five faces made a cube; the sixth is whatever the allocation held',
  );

  // Everything above holds the *allocation*. What follows is the rule this
  // check is named for, and the only part a transposed face table can fail.
  final vertex = device.shaders['SkyCubeVertex'];
  final fragment = device.shaders['SkyCube'];
  require(
    vertex != null && fragment != null,
    'the cube-sky stages are missing, so no direction can be pointed at a '
    'face',
  );
  final pipeline = device.createPipelineFrom(
    PipelineDescriptor(vertex: vertex!, fragment: fragment!),
  );

  // The six axes, in the order `createCubeTextureFromPixels` documents its
  // faces. Written on all three corners of the triangle, so the interpolated
  // ray is the same everywhere and the answer cannot depend on which end of a
  // target row zero is.
  const axes = <List<double>>[
    <double>[1, 0, 0],
    <double>[-1, 0, 0],
    <double>[0, 1, 0],
    <double>[0, -1, 0],
    <double>[0, 0, 1],
    <double>[0, 0, -1],
  ];
  final indices = Uint16List.fromList(<int>[0, 1, 2]);

  for (var face = 0; face < 6; face++) {
    final target = device.createTexture(
      const RenderTargetDescriptor(
        width: size,
        height: size,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    // Ten floats a vertex: `sky_cube.vert` takes its depth with the corner
    // (`vec3 position`, `A2.8`), here the far plane less a hair the ordinary
    // way round — the pass has no depth to test it against — then the ray
    // and the tint.
    final triangle = Float32List.fromList(<double>[
      for (final corner in const <List<double>>[
        <double>[-1, -1],
        <double>[3, -1],
        <double>[-1, 3],
      ]) ...<double>[...corner, 0.999999, ...axes[face], 1, 1, 1, 1],
    ]);

    final pass = device.beginRenderPass(
      RenderPassDescriptor(
        colors: <ColorTarget>[
          ColorTarget(
            texture: target,
            loadAction: LoadAction.clear,
            // Grey, so a draw that never happened is told apart from a face
            // whose colour is black in some channel.
            clearValue: ClearColor(0.5, 0.5, 0.5, 1.0),
          ),
        ],
      ),
    );
    pass
      ..setPrimitiveType(PrimitiveType.triangle)
      ..setCullMode(CullMode.none)
      ..bindPipeline(pipeline)
      ..bindTexture(
        fragment,
        'sky_texture',
        cube,
        sampler: SamplerDescriptor.linearClamp,
      )
      ..bindVertexData(ByteData.sublistView(triangle), 3)
      ..bindIndexData(ByteData.sublistView(indices), IndexType.int16, 3)
      ..draw()
      ..submit();

    final read = await device.readback(target);
    final bytes = read.buffer.asUint8List();
    final at = ((size ~/ 2) * size + size ~/ 2) * 4;
    final got = <int>[bytes[at], bytes[at + 1], bytes[at + 2]];

    bool matches(List<int> want) =>
        Iterable<int>.generate(got.length)
            .every((int i) => (got[i] - want[i]).abs() <= 8);

    // Naming the face whose colour did arrive is the whole diagnostic: a
    // transposition reads as "you got −Y where +Y was asked for", which says
    // which two entries of the upload table changed places.
    //
    // Mutation: swap the `+Y` and `−Y` arms of `BoundTexture.sampleCube`'s
    // face table in `flutter3d_cpu`. The check then reports "a ray down +Y
    // sampled [255, 255, 0] ... That is face 3, −Y", which is the transposed
    // sky this exists for and which nothing else in the repository catches on
    // a hardware backend.
    final landed = colors.indexWhere(matches);
    require(
      matches(colors[face]),
      'a ray down ${names[face]} sampled $got where ${colors[face]} was '
      'uploaded as face $face. '
      '${landed < 0 ? 'That is no face\'s colour, so the cube was not sampled '
                'at all.' : 'That is face $landed, ${names[landed]} — two '
                'entries of the upload table have changed places.'} '
      'The order is +X, −X, +Y, −Y, +Z, −Z; see '
      'GraphicsDevice.createCubeTextureFromPixels.',
    );
  }
}
