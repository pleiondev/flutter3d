/// Creating and releasing the GL objects that outlive a single pass.
///
/// **Persistent, not transient.** The buffers a pass makes for `submit`-time
/// geometry are already deleted at the end of the pass that made them — see
/// `WebGlEncoder.submit` — because their lifetime is the pass. A texture from
/// [webglCreateTexture] or [webglCreateCubeTextureFromPixels] has no such
/// moment: WebGL2 objects are explicitly deletable, unlike flutter_gpu's
/// `Texture`, so nothing frees these unless something tracks them and calls
/// `gl.deleteTexture`/`gl.deleteRenderbuffer`/`gl.deleteBuffer` itself. That
/// tracking and the eventual deletion are what this file is for;
/// [WebGlDevice] owns the lists these functions are handed and is the only
/// caller.
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:web/web.dart' as web;

import 'webgl_formats.dart';
import 'webgl_types.dart';

/// The texture unit every creation and upload here binds on, which no
/// program's sampler is given.
///
/// **A texture made in the middle of a draw must not land on its samplers.**
/// `bindTexture` binds on whichever unit is active, and the encoder leaves the
/// last sampler it bound active. A texture created or written between two
/// `bindTexture`s of a draw — a table uploaded the first time a draw asks for
/// it — replaced the texture of the slot bound before it, so a material read
/// its roughness from the rectangle-light table. The encoder points a unit
/// before every bind it makes, so moving the creations away is all it takes.
/// WebGL2 guarantees at least 32 combined units, and a program's samplers are
/// numbered from zero, a stage holding sixteen at most.
const int kUploadTextureUnit = 31;

void _bindForUpload(
  web.WebGL2RenderingContext gl,
  int target,
  web.WebGLTexture? texture,
) => webglBindForUpload(gl, target, texture);

/// Binds [texture] to [target] on [kUploadTextureUnit] — for every file that
/// creates or writes a texture outside a draw. See [kUploadTextureUnit].
void webglBindForUpload(
  web.WebGL2RenderingContext gl,
  int target,
  web.WebGLTexture? texture,
) {
  gl.activeTexture(web.WebGLRenderingContext.TEXTURE0 + kUploadTextureUnit);
  gl.bindTexture(target, texture);
}

/// Wraps [backend] and [spec] into the [TextureHandle] every creation path
/// here returns.
TextureHandle webglTextureHandle(
  WebGlTexture backend,
  RenderTargetDescriptor spec,
) => wrapTexture(
  backend: backend,
  width: spec.width,
  height: spec.height,
  format: spec.format,
  sampleCount: spec.sampleCount,
  storageMode: spec.storageMode,
);

/// [faces] in `+X, −X, +Y, −Y, +Z, −Z` order as one cube texture, or null when
/// they disagree about size or count. See `GraphicsDevice.createCubeTextureFromPixels`.
TextureHandle? webglCreateCubeTextureFromPixels(
  web.WebGL2RenderingContext gl,
  List<web.WebGLTexture> persistentTextures, {
  required int size,
  required TextureFormat format,
  required List<ByteData> faces,
  List<List<ByteData>>? mipLevels,
}) {
  if (faces.length != 6) return null;
  // Measured and uploaded in [format]'s own texels, through the same table the
  // 2D path reads. Four bytes and `RGBA`/`UNSIGNED_BYTE` for every face was
  // right for RGBA8 alone: a half-float radiance cube was refused at the size
  // check, and one whose bytes happened to measure four a texel was uploaded
  // through a transfer pair its storage does not accept — `INVALID_OPERATION`,
  // and a cube of zeros.
  final transfer = webglTransferOf(format);
  if (transfer == null) return null;
  final texelBytes = transfer.texelBytes;
  for (final face in faces) {
    if (face.lengthInBytes != size * size * texelBytes) return null;
  }
  // Checked before a single byte is uploaded: `texStorage2D` fixes the level
  // count immutably, so a chain that turns out to be malformed halfway through
  // leaves a texture that cannot be corrected, only thrown away.
  final levels = mipLevels ?? const <List<ByteData>>[];
  var check = size;
  for (final level in levels) {
    if (level.length != 6) return null;
    check = check > 1 ? check >> 1 : 1;
    for (final face in level) {
      if (face.lengthInBytes != check * check * texelBytes) return null;
    }
  }

  final texture = gl.createTexture();
  if (texture != null) persistentTextures.add(texture);
  _bindForUpload(gl, web.WebGLRenderingContext.TEXTURE_CUBE_MAP, texture);
  gl.texStorage2D(
    web.WebGLRenderingContext.TEXTURE_CUBE_MAP,
    1 + levels.length,
    textureFormatToGl(format),
    size,
    size,
  );

  // The six face targets are **consecutive constants** starting at
  // `TEXTURE_CUBE_MAP_POSITIVE_X`, in the order +X, −X, +Y, −Y, +Z, −Z — the
  // same order the interface documents and the same order Impeller's slices
  // take. That the two agree is what the conformance check is for; that they
  // are consecutive is what makes this a loop rather than a table.
  void upload(int level, int side, List<ByteData> six) {
    for (var i = 0; i < 6; i++) {
      gl.texSubImage2D(
        web.WebGLRenderingContext.TEXTURE_CUBE_MAP_POSITIVE_X + i,
        level,
        0,
        0,
        side.toJS,
        side.toJS,
        transfer.format.toJS,
        transfer.type,
        webglTransferView(six[i], transfer.type),
      );
    }
  }

  // See the 2D path: rows of one- and two-byte texels are not four-aligned.
  final tight = texelBytes < 4;
  if (tight) gl.pixelStorei(web.WebGLRenderingContext.UNPACK_ALIGNMENT, 1);
  upload(0, size, faces);
  var side = size;
  for (var level = 0; level < levels.length; level++) {
    side = side > 1 ? side >> 1 : 1;
    upload(level + 1, side, levels[level]);
  }
  if (tight) gl.pixelStorei(web.WebGLRenderingContext.UNPACK_ALIGNMENT, 4);

  return wrapTexture(
    backend: WebGlTexture(
      texture: texture,
      target: web.WebGLRenderingContext.TEXTURE_CUBE_MAP,
      levels: 1 + levels.length,
    ),
    width: size,
    height: size,
    format: format,
    type: TextureType.textureCube,
  );
}

/// A cube a pass may draw into, [mipLevels] levels deep and empty. See
/// `GraphicsDevice.createCubeRenderTarget`.
///
/// `texStorage2D` on the cube target allocates every face of every level at
/// once, immutably, which is what makes each of them attachable through
/// `framebufferTexture2D` with a face target and a level — and what makes the
/// texture complete for a mipmap filter without a single upload. The level
/// count is trimmed the way the upload path trims it, to a chain that reaches
/// one by one and no further.
TextureHandle webglCreateCubeRenderTarget(
  web.WebGL2RenderingContext gl,
  List<web.WebGLTexture> persistentTextures, {
  required int size,
  required TextureFormat format,
  int mipLevels = 1,
}) {
  final fullChain = size <= 1 ? 1 : size.bitLength;
  final levels = mipLevels < 1
      ? 1
      : (mipLevels > fullChain ? fullChain : mipLevels);
  final texture = gl.createTexture();
  if (texture != null) persistentTextures.add(texture);
  _bindForUpload(gl, web.WebGLRenderingContext.TEXTURE_CUBE_MAP, texture);
  gl.texStorage2D(
    web.WebGLRenderingContext.TEXTURE_CUBE_MAP,
    levels,
    textureFormatToGl(format),
    size,
    size,
  );
  return wrapTexture(
    backend: WebGlTexture(
      texture: texture,
      target: web.WebGLRenderingContext.TEXTURE_CUBE_MAP,
      // Drawn rather than uploaded. Nothing reads a face back through
      // `readPixels`, so the flag decides nothing today; it is stated so a
      // reader that does finds the answer written down.
      rendered: true,
      levels: levels,
    ),
    width: size,
    height: size,
    format: format,
    type: TextureType.textureCube,
  );
}

/// A texture or renderbuffer matching [spec], with a chain [levels] deep.
/// See `GraphicsDevice.createTexture`.
TextureHandle webglCreateTexture(
  web.WebGL2RenderingContext gl,
  List<web.WebGLTexture> persistentTextures,
  List<web.WebGLRenderbuffer> persistentRenderbuffers,
  RenderTargetDescriptor spec, {
  int levels = 1,
  bool rendered = true,
}) {
  final internal = textureFormatToGl(spec.format);
  if (spec.sampleCount > 1 || spec.storageMode == StorageMode.deviceTransient) {
    // Multisampled or attachment-only: a renderbuffer. Cannot be sampled,
    // which is what `deviceTransient` already promises on the other backend.
    final buffer = gl.createRenderbuffer();
    if (buffer != null) persistentRenderbuffers.add(buffer);
    gl.bindRenderbuffer(web.WebGLRenderingContext.RENDERBUFFER, buffer);
    if (spec.sampleCount > 1) {
      gl.renderbufferStorageMultisample(
        web.WebGLRenderingContext.RENDERBUFFER,
        spec.sampleCount,
        internal,
        spec.width,
        spec.height,
      );
    } else {
      gl.renderbufferStorage(
        web.WebGLRenderingContext.RENDERBUFFER,
        internal,
        spec.width,
        spec.height,
      );
    }
    return webglTextureHandle(
      WebGlTexture(renderbuffer: buffer, rendered: rendered),
      spec,
    );
  }

  final texture = gl.createTexture();
  if (texture != null) persistentTextures.add(texture);
  _bindForUpload(gl, web.WebGLRenderingContext.TEXTURE_2D, texture);
  gl.texStorage2D(
    web.WebGLRenderingContext.TEXTURE_2D,
    levels,
    internal,
    spec.width,
    spec.height,
  );
  return webglTextureHandle(
    WebGlTexture(texture: texture, rendered: rendered, levels: levels),
    spec,
  );
}

/// A texture already holding [pixels] and, optionally, [mipLevels] below it.
/// See `GraphicsDevice.createTextureFromPixels`.
TextureHandle? webglCreateTextureFromPixels(
  web.WebGL2RenderingContext gl,
  List<web.WebGLTexture> persistentTextures,
  List<web.WebGLRenderbuffer> persistentRenderbuffers,
  CompressedTextureSupport compressedSupport, {
  required int width,
  required int height,
  required TextureFormat format,
  required ByteData pixels,
  List<ByteData>? mipLevels,
}) {
  if (format.isCompressed) {
    return _webglCreateCompressedTextureFromPixels(
      gl,
      persistentTextures,
      compressedSupport,
      width: width,
      height: height,
      format: format,
      pixels: pixels,
      mipLevels: mipLevels,
    );
  }

  // Four bytes a texel used to be the whole of the size question here, because
  // RGBA8 was the only format the engine uploaded from the CPU. Morph deltas
  // are `r32g32b32a32Float` — sixteen — and a constant four refused them
  // silently, which is a model drawing its base shape and no error anywhere.
  // WebGL has no padding to ask about, unlike Impeller's base mip size, so the
  // texel size is still the whole of it — and the transfer pair travels with
  // it, because each sized format accepts one. See [webglTransferOf].
  final transfer = webglTransferOf(format);
  if (transfer == null) return null;
  final texelBytes = transfer.texelBytes;
  if (pixels.lengthInBytes != width * height * texelBytes) return null;

  // The levels are held to the same rule, and were held to none. `texSubImage2D`
  // reads as many bytes as the rectangle needs and ignores the rest, so a level
  // built with the wrong arithmetic was uploaded from its prefix and sampled as
  // a plausible, wrong picture the moment anything minified. Asked before the
  // allocation, as the base is, so a refusal costs no texture.
  if (mipLevels != null) {
    var w = width;
    var h = height;
    for (final level in mipLevels) {
      w = w > 1 ? w >> 1 : 1;
      h = h > 1 ? h >> 1 : 1;
      if (level.lengthInBytes != w * h * texelBytes) return null;
    }
  }

  // **Allocated with the whole chain up front.** `texStorage2D` fixes the
  // number of levels for the texture's life, and a level written into a
  // texture allocated for one is an INVALID_OPERATION — dropped, with the
  // frame coming back looking merely unfiltered. So the count is decided
  // here and the levels are filled afterwards.
  final levels = mipLevels == null ? 1 : mipLevels.length + 1;
  final handle = webglCreateTexture(
    gl,
    persistentTextures,
    persistentRenderbuffers,
    RenderTargetDescriptor(width: width, height: height, format: format),
    levels: levels,
    // Its rows come from the caller, not from a draw, so they are already the
    // way up the engine states an image. See [WebGlTexture.rendered].
    rendered: false,
  );
  final backend = handle.backend as WebGlTexture;
  _bindForUpload(gl, web.WebGLRenderingContext.TEXTURE_2D, backend.texture);

  // `texSubImage2D` wants the *transfer* format and type, which are not the
  // internal format the storage was allocated with — [webglTransferOf] says
  // which pair this storage accepts.
  //
  // One- and two-byte texels leave rows whose length is not a multiple of
  // four, and GL's default unpack alignment of four would read each such row
  // from the wrong place. Set for the upload and put back after it, because
  // the setting is context state and every other upload here assumes four.
  final tight = texelBytes < 4;
  if (tight) gl.pixelStorei(web.WebGLRenderingContext.UNPACK_ALIGNMENT, 1);

  void upload(int level, int w, int h, ByteData bytes) {
    gl.texSubImage2D(
      web.WebGLRenderingContext.TEXTURE_2D,
      level,
      0,
      0,
      w.toJS,
      h.toJS,
      transfer.format.toJS,
      transfer.type,
      webglTransferView(bytes, transfer.type),
    );
  }

  upload(0, width, height, pixels);
  if (mipLevels != null) {
    var w = width;
    var h = height;
    for (var i = 0; i < mipLevels.length; i++) {
      w = w > 1 ? w >> 1 : 1;
      h = h > 1 ? h >> 1 : 1;
      upload(i + 1, w, h, mipLevels[i]);
    }
    // Without this the texture is incomplete for any minifying filter and
    // samples as black — the same failure mode as the float-linear extension,
    // and just as silent. `glGenerateMipmap` is deliberately not called: the
    // levels are the engine's, identical on three backends, and generating a
    // second set here would put this backend one filter away from the others.
    // An image the browser decoded is the exception, and a different call:
    // its pixels never reach Dart, so its chain is the GPU's
    // (`webgl_image_decode.dart`).
    gl.texParameteri(
      web.WebGLRenderingContext.TEXTURE_2D,
      web.WebGL2RenderingContext.TEXTURE_MAX_LEVEL,
      mipLevels.length,
    );
  }
  if (tight) gl.pixelStorei(web.WebGLRenderingContext.UNPACK_ALIGNMENT, 4);
  return handle;
}

/// [bytes] as the typed array `texSubImage2D` wants beside [type].
///
/// `FLOAT` wants a `Float32Array` and `HALF_FLOAT` a `Uint16Array`; handing
/// either a byte view is a type error in the browser rather than a
/// reinterpretation. Views, not copies — the bytes are read before this
/// returns to the caller.
///
/// The same holds for every other type a format in [webglTransferOf] names:
/// `BYTE` wants an `Int8Array`, `SHORT` an `Int16Array`, `UNSIGNED_SHORT` a
/// `Uint16Array`, `INT` an `Int32Array`, and `UNSIGNED_INT` and the packed
/// `*_REV` / `UNSIGNED_INT_24_8` types a `Uint32Array`.
JSAny webglTransferView(ByteData bytes, int type) => switch (type) {
  web.WebGLRenderingContext.FLOAT => Float32List.view(
    bytes.buffer,
    bytes.offsetInBytes,
    bytes.lengthInBytes ~/ 4,
  ).toJS,
  web.WebGL2RenderingContext.HALF_FLOAT ||
  web.WebGLRenderingContext.UNSIGNED_SHORT => Uint16List.view(
    bytes.buffer,
    bytes.offsetInBytes,
    bytes.lengthInBytes ~/ 2,
  ).toJS,
  web.WebGLRenderingContext.BYTE => Int8List.view(
    bytes.buffer,
    bytes.offsetInBytes,
    bytes.lengthInBytes,
  ).toJS,
  web.WebGLRenderingContext.SHORT => Int16List.view(
    bytes.buffer,
    bytes.offsetInBytes,
    bytes.lengthInBytes ~/ 2,
  ).toJS,
  web.WebGLRenderingContext.INT => Int32List.view(
    bytes.buffer,
    bytes.offsetInBytes,
    bytes.lengthInBytes ~/ 4,
  ).toJS,
  web.WebGLRenderingContext.UNSIGNED_INT ||
  web.WebGL2RenderingContext.UNSIGNED_INT_2_10_10_10_REV ||
  web.WebGL2RenderingContext.UNSIGNED_INT_10F_11F_11F_REV ||
  web.WebGL2RenderingContext.UNSIGNED_INT_5_9_9_9_REV ||
  web.WebGL2RenderingContext.UNSIGNED_INT_24_8 => Uint32List.view(
    bytes.buffer,
    bytes.offsetInBytes,
    bytes.lengthInBytes ~/ 4,
  ).toJS,
  _ => Uint8List.view(
    bytes.buffer,
    bytes.offsetInBytes,
    bytes.lengthInBytes,
  ).toJS,
};

/// Writes [rgba] into [rect] of [target]'s base level. See
/// `GraphicsDevice.overwriteTexture` — the caller already refused any
/// format but [readbackFormats]' own two, so this is always a plain RGBA8
/// region, `UNSIGNED_BYTE` and nothing else.
void webglOverwriteTexture(
  web.WebGL2RenderingContext gl,
  TextureHandle target,
  ByteData rgba,
  ScreenRect rect,
) {
  final backend = target.backend as WebGlTexture;
  final texture = backend.texture;
  if (texture == null) {
    // A renderbuffer — a multisampled or `deviceTransient` target — has no
    // `texSubImage2D`, and binding null in its place makes the write an
    // `INVALID_OPERATION` that nothing reports.
    throw webglRefusal(
      'overwriteTexture',
      'overwriteTexture: this target is attachment-only (multisampled or '
          'deviceTransient) and has no texels to write on this backend',
    );
  }
  final bytes = Uint8List.view(
    rgba.buffer,
    rgba.offsetInBytes,
    rgba.lengthInBytes,
  );
  // **A texture a pass drew is stored the other way up**, which is the
  // distinction `WebGlTexture.rendered` carries and `readback` already draws:
  // the region is stated from the top, and GL counts a rendered texture's rows
  // from the bottom. So the rectangle moves to `height - y - h` and its rows go
  // in reversed — or a region read back, edited and written back lands
  // mirrored about the texture's middle, upside down.
  final y = backend.rendered ? target.height - rect.y - rect.height : rect.y;
  final rows = backend.rendered ? _rowsReversed(bytes, rect) : bytes;
  _bindForUpload(gl, web.WebGLRenderingContext.TEXTURE_2D, texture);
  gl.texSubImage2D(
    web.WebGLRenderingContext.TEXTURE_2D,
    0,
    rect.x,
    y,
    rect.width.toJS,
    rect.height.toJS,
    web.WebGLRenderingContext.RGBA.toJS,
    web.WebGLRenderingContext.UNSIGNED_BYTE,
    rows.toJS,
  );
}

/// [bytes], [rect]'s rows of RGBA8, in the opposite order.
Uint8List _rowsReversed(Uint8List bytes, ScreenRect rect) {
  final stride = rect.width * 4;
  final out = Uint8List(bytes.length);
  for (var row = 0; row < rect.height; row++) {
    out.setRange(
      row * stride,
      row * stride + stride,
      bytes,
      (rect.height - 1 - row) * stride,
    );
  }
  return out;
}

/// The compressed-format half of [webglCreateTextureFromPixels].
///
/// Split out rather than threaded through the RGBA8 path above as another
/// branch of `upload`: the two disagree about the size check (block-rounded
/// against [TextureFormatCompression.blockLayout] here, `width * height * 4`
/// there), about which GL call fills a level (`compressedTexSubImage2D`, not
/// `texSubImage2D` — a compressed level cannot go through the same call with
/// a different format enum, because `texSubImage2D` expects to decode pixels
/// from what it is handed and a compressed level is not decodable that way),
/// and about where the internal format comes from
/// ([compressedTextureFormatToGl], which needs [compressedSupport] to know
/// whether the extension a format needs is even in this context — a question
/// [textureFormatToGl] never has to answer, because it refuses every
/// compressed value unconditionally). Sharing [webglCreateTexture] for the
/// allocation would have meant teaching it a third format-resolution rule to
/// stay agnostic between two paths this different.
TextureHandle? _webglCreateCompressedTextureFromPixels(
  web.WebGL2RenderingContext gl,
  List<web.WebGLTexture> persistentTextures,
  CompressedTextureSupport compressedSupport, {
  required int width,
  required int height,
  required TextureFormat format,
  required ByteData pixels,
  List<ByteData>? mipLevels,
}) {
  final internal = compressedTextureFormatToGl(format, compressedSupport);
  final layout = format.blockLayout;

  int levelByteLength(int w, int h) {
    final blocksWide = (w + layout.blockWidth - 1) ~/ layout.blockWidth;
    final blocksHigh = (h + layout.blockHeight - 1) ~/ layout.blockHeight;
    return blocksWide * blocksHigh * layout.bytesPerBlock;
  }

  if (pixels.lengthInBytes != levelByteLength(width, height)) return null;

  // Every level's size checked before a single byte is uploaded, for the
  // same reason `webglCreateCubeTextureFromPixels` checks its whole chain
  // first: `texStorage2D` fixes the level count immutably, so a chain that
  // turns out malformed halfway through leaves a texture nothing can correct.
  if (mipLevels != null) {
    var w = width, h = height;
    for (final level in mipLevels) {
      w = w > 1 ? w >> 1 : 1;
      h = h > 1 ? h >> 1 : 1;
      if (level.lengthInBytes != levelByteLength(w, h)) return null;
    }
  }

  final texture = gl.createTexture();
  if (texture != null) persistentTextures.add(texture);
  _bindForUpload(gl, web.WebGLRenderingContext.TEXTURE_2D, texture);
  gl.texStorage2D(
    web.WebGLRenderingContext.TEXTURE_2D,
    mipLevels == null ? 1 : mipLevels.length + 1,
    internal,
    width,
    height,
  );

  void upload(int level, int w, int h, ByteData bytes) {
    gl.compressedTexSubImage2D(
      web.WebGLRenderingContext.TEXTURE_2D,
      level,
      0,
      0,
      w,
      h,
      internal,
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes).toJS,
    );
  }

  upload(0, width, height, pixels);
  if (mipLevels != null) {
    var w = width;
    var h = height;
    for (var i = 0; i < mipLevels.length; i++) {
      w = w > 1 ? w >> 1 : 1;
      h = h > 1 ? h >> 1 : 1;
      upload(i + 1, w, h, mipLevels[i]);
    }
    gl.texParameteri(
      web.WebGLRenderingContext.TEXTURE_2D,
      web.WebGL2RenderingContext.TEXTURE_MAX_LEVEL,
      mipLevels.length,
    );
  }

  return webglTextureHandle(
    WebGlTexture(
      texture: texture,
      rendered: false,
      levels: mipLevels == null ? 1 : mipLevels.length + 1,
    ),
    RenderTargetDescriptor(width: width, height: height, format: format),
  );
}

/// Geometry uploaded once and bound many times, until the device that made it
/// is disposed. See `GraphicsDevice.uploadGeometry`.
GeometryBuffer webglUploadGeometry(
  web.WebGL2RenderingContext gl,
  List<web.WebGLBuffer> persistentBuffers,
  Map<web.WebGLBuffer, int> bufferTargets,
  ByteData bytes,
  GeometryUsage usage, {
  void Function(GeometryBuffer)? release,
}) {
  final buffer = gl.createBuffer();
  if (buffer != null) persistentBuffers.add(buffer);
  // **WebGL binds a buffer to its target for life.** One bound to
  // ARRAY_BUFFER can never afterwards be bound to ELEMENT_ARRAY_BUFFER, and
  // the attempt is an INVALID_OPERATION: the draw is dropped and the frame
  // comes back the clear colour with nothing logged.
  //
  // There is no neutral target to park it on either — COPY_WRITE_BUFFER
  // commits it just as ARRAY_BUFFER does, which is what the harness found the
  // hard way. So [usage] has to be known here, and that is why the contract
  // carries it.
  final target = switch (usage) {
    GeometryUsage.vertices => web.WebGLRenderingContext.ARRAY_BUFFER,
    GeometryUsage.indices => web.WebGLRenderingContext.ELEMENT_ARRAY_BUFFER,
    _ => throw webglRefusal(
      'webglUploadGeometry',
      'WebGL2 has no buffer target for $usage',
    ),
  };
  gl.bindBuffer(target, buffer);
  gl.bufferData(
    target,
    bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes).toJS,
    web.WebGLRenderingContext.STATIC_DRAW,
  );
  // Remembered so `webglOverwriteGeometry` can rebind the same buffer to the
  // target it was made against, since nothing in `GeometryBuffer` itself
  // carries a `GeometryUsage` to ask a second time.
  if (buffer != null) bufferTargets[buffer] = target;
  return wrapGeometry(
    backend: buffer!,
    offsetInBytes: 0,
    lengthInBytes: bytes.lengthInBytes,
    release: release,
  );
}

/// Writes into an existing buffer, bound to whatever target
/// [webglUploadGeometry] made it against. See `GraphicsDevice.overwriteGeometry`.
void webglOverwriteGeometry(
  web.WebGL2RenderingContext gl,
  Map<web.WebGLBuffer, int> bufferTargets,
  GeometryBuffer geometryTarget,
  int offsetInBytes,
  ByteData bytes,
) {
  final buffer = geometryTarget.backend as web.WebGLBuffer;
  final glTarget = bufferTargets[buffer];
  if (glTarget == null) {
    throw ArgumentError(
      'overwriteGeometry: $buffer was not made by this device',
    );
  }
  if (offsetInBytes < 0 ||
      offsetInBytes + bytes.lengthInBytes > geometryTarget.lengthInBytes) {
    throw ArgumentError(
      'overwriteGeometry: $offsetInBytes + ${bytes.lengthInBytes} does not '
      'fit inside a ${geometryTarget.lengthInBytes}-byte buffer',
    );
  }
  final at = geometryTarget.offsetInBytes + offsetInBytes;
  gl.bindBuffer(glTarget, buffer);
  gl.bufferSubData(
    glTarget,
    at,
    bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes).toJS,
  );
}

/// Deletes one texture's GL objects and stops tracking them.
///
/// A `WebGLTexture` the driver holds is not something the collector reclaims,
/// so this is the only thing that frees one before the whole device goes. See
/// `GraphicsDevice.releaseTexture` for why a renderer needs that: a resize
/// remakes every full-screen target, and until this existed the old ones
/// stayed in the driver for the life of the tab.
///
/// Returns whether anything was deleted, which is false for a handle this
/// device does not hold — a double release, or one from another device.
bool webglReleaseTexture(
  web.WebGL2RenderingContext gl,
  WebGlTexture backend,
  List<web.WebGLTexture> persistentTextures,
  List<web.WebGLRenderbuffer> persistentRenderbuffers,
) {
  var released = false;
  final texture = backend.texture;
  if (texture != null && persistentTextures.remove(texture)) {
    gl.deleteTexture(texture);
    released = true;
  }
  final renderbuffer = backend.renderbuffer;
  if (renderbuffer != null && persistentRenderbuffers.remove(renderbuffer)) {
    gl.deleteRenderbuffer(renderbuffer);
    released = true;
  }
  return released;
}

/// Deletes one geometry buffer and stops tracking it. See
/// [webglReleaseTexture].
/// Takes [buffer] as an `Object` and finds it by identity, deliberately: an
/// `is` test against an interop type is a question about JavaScript rather
/// than about a Dart class, and the analyser is right that it is not
/// platform-consistent. Membership in the list this device fills is a better
/// question anyway — it also rejects a buffer from another device.
bool webglReleaseBuffer(
  web.WebGL2RenderingContext gl,
  Object buffer,
  List<web.WebGLBuffer> persistentBuffers,
) {
  final at = persistentBuffers.indexWhere(
    (web.WebGLBuffer it) => identical(it, buffer),
  );
  if (at < 0) return false;
  gl.deleteBuffer(persistentBuffers.removeAt(at));
  return true;
}

/// Deletes every tracked texture, renderbuffer and buffer, and empties the
/// three lists. See `GraphicsDevice.dispose`.
void webglDisposePersistentResources(
  web.WebGL2RenderingContext gl,
  List<web.WebGLTexture> persistentTextures,
  List<web.WebGLRenderbuffer> persistentRenderbuffers,
  List<web.WebGLBuffer> persistentBuffers,
) {
  for (final texture in persistentTextures) {
    gl.deleteTexture(texture);
  }
  persistentTextures.clear();
  for (final buffer in persistentRenderbuffers) {
    gl.deleteRenderbuffer(buffer);
  }
  persistentRenderbuffers.clear();
  for (final buffer in persistentBuffers) {
    gl.deleteBuffer(buffer);
  }
  persistentBuffers.clear();
}
