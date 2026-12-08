// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show DocumentFormatException, UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dFormatException;
// The generated uniform tables are shared by the engine and its backends,
// released together, and are nobody else's API.
// ignore: implementation_imports
import 'package:flutter3d_shaders/internal.dart' show ProbeInfoBlock;
import 'package:vector_math/vector_math.dart';

import '../assets/image_decoder.dart';
import '../platform/background.dart';
import 'panorama_faces.dart';
import 'sky_settings.dart';

/// A prefiltered environment cube as [EnvironmentMap] builds it: the
/// [texture], whose mip levels hold the environment convolved by
/// roughness, and how many [levels] it has, which `SkySettings`'s and a
/// material's environment slots want beside it.
///
/// The caller owns [texture] and releases it with the device.
final class EnvironmentCube {
  /// A cube [texture] of [levels] mip levels, from mirror to rough.
  const EnvironmentCube(this.texture, this.levels);

  /// The cube, its levels from mirror to rough.
  final TextureHandle texture;

  /// How many mip levels [texture] holds.
  final int levels;
}

/// Builds the cube a surface reflects: one environment, convolved by roughness.
///
/// **This is the whole of image-based lighting's data.** A rough surface does
/// not reflect one direction, it gathers a lobe around it — so the environment
/// is convolved once per roughness and the results become the mip levels of one
/// cube. The shader then samples the level that matches the surface, and a
/// mirror and a matte wall read the same texture at different levels.
///
/// **Convolved here on the host, and the same lobe is convolved on the
/// device.** The device does it for a reflection probe — a full-screen pass
/// per face per level, `ColorTarget.mipLevel` naming each, with the same fixed
/// spiral and GGX lobe as [prefilter] — because a probe is drawn on a
/// machine holding a frame budget and its picture never leaves the GPU. An
/// environment built from bytes the host already has stays here: the two
/// callers are a sky at thirty-two pixels and a studio at sixteen, where the
/// convolution is a fraction of a millisecond and the bytes are the same on
/// every backend, which is what keeps the golden sets comparable. The engine
/// builds 2D mip chains at the same seam — see `MipChain.build`.
///
/// The cost is stated rather than discovered: this is O(faces × texels × taps)
/// in Dart, so a 128-pixel environment is a fraction of a second and a
/// 512-pixel one is not something to do while a level is on screen — that
/// size wants uploading as a base level and filtering the way a probe is,
/// which is what [fromHdr] does, in floats.
abstract final class EnvironmentMap {
  /// Whether [device] can hold the cube every `from…` builds — ask before
  /// building one, since a device without cubes is refused with
  /// `UnsupportedCapabilityException` (it answered null before 1.0).
  static bool isSupportedOn(GraphicsDevice device) =>
      device.features.has(DeviceFeature.cubeTextures);

  /// Faces in the order the hardware layer documents: +X, −X, +Y, −Y, +Z, −Z.
  ///
  /// [size] is the edge of the base level, which is also the sharpest
  /// reflection this can produce. [levels] is how many convolved levels follow
  /// it; the last is the roughest and doubles as the diffuse term — see
  /// [diffuseLevel].
  ///
  /// Returns null when the input does not describe six square faces, for the
  /// same reason the upload does: an environment that disagrees with itself
  /// should cost a texture rather than a frame.
  static List<List<ByteData>>? prefilter(
    List<ByteData> faces, {
    required int size,
    int levels = 4,
    int samples = 64,
  }) {
    if (faces.length != 6 || levels < 1) return null;
    for (final face in faces) {
      if (face.lengthInBytes != size * size * 4) return null;
    }

    final source = _Cube(faces, size);
    final chain = <List<ByteData>>[];
    var side = size;
    for (var level = 1; level <= levels; level++) {
      side = side > 1 ? side >> 1 : 1;
      // Roughness across the chain rather than across the mips a filter would
      // pick: level one is already blurred, and the last is fully rough. A
      // linear ramp is what the shader's `roughness * levels` assumes, so the
      // two have to agree or a surface reads the wrong lobe.
      final roughness = level / levels;
      chain.add(_convolve(source, side, roughness, samples));
    }
    return chain;
  }

  /// Reads six cube faces off a single LDR panorama — `mat-16`'s own
  /// "custom panorama" preset, feeding straight into [prefilter].
  ///
  /// [panorama] is a plain equirectangular image: longitude wraps the whole
  /// width, latitude runs from the north pole at row zero to the south pole
  /// at the last row — the ordinary layout every panorama tool exports to,
  /// and the same one `.hdr` (`mat-17`, a separate row for the float and
  /// RGBE-decoded half of this) will read too.
  ///
  /// Faces come out in [_directionFor]'s own order, so a caller hands them
  /// to [prefilter] unchanged. **Nearest-texel by default** — this is the
  /// convolution's base level, and [prefilter] already reads it through
  /// [_Cube.sample], which is nearest for the same reason stated there: nine
  /// times out of ten in this pipeline a texel is one tap among dozens
  /// averaged together, and interpolating it first buys nothing a golden can
  /// see, and the golden sets were recorded from these bytes.
  ///
  /// **[bilinear] for a sharp base level of a real photograph**: the four
  /// panorama pixels around each direction, weighted by where it falls
  /// between them, wrapping across the seam at the panorama's left and right
  /// edges and clamped at the poles. The mirror level is the base level, so
  /// this is what a polished product shows of a studio; nearest leaves its
  /// softboxes stair-stepped wherever a face samples the panorama more
  /// finely than the panorama holds.
  ///
  /// Returns null when [panorama] does not hold `width × height` pixels, or
  /// when either dimension or [size] is not positive — the same "cost a
  /// texture, not a frame" rule [prefilter] and the upload path already
  /// keep.
  static List<ByteData>? equirectToCubeFaces(
    ByteData panorama, {
    required int width,
    required int height,
    required int size,
    bool bilinear = false,
  }) {
    if (width <= 0 || height <= 0 || size <= 0) return null;
    if (panorama.lengthInBytes != width * height * 4) return null;

    final faces = <ByteData>[];
    for (var face = 0; face < 6; face++) {
      final data = ByteData(size * size * 4);
      for (var y = 0; y < size; y++) {
        final v = (y + 0.5) / size * 2.0 - 1.0;
        for (var x = 0; x < size; x++) {
          final u = (x + 0.5) / size * 2.0 - 1.0;
          final dir = _directionFor(face, u, v);
          final dst = (y * size + x) * 4;

          if (bilinear) {
            final tap = _EquirectTap.at(dir, width, height);
            for (var c = 0; c < 4; c++) {
              final value = tap.blend(
                panorama.getUint8(tap.i00 * 4 + c).toDouble(),
                panorama.getUint8(tap.i10 * 4 + c).toDouble(),
                panorama.getUint8(tap.i01 * 4 + c).toDouble(),
                panorama.getUint8(tap.i11 * 4 + c).toDouble(),
              );
              data.setUint8(dst + c, value.round().clamp(0, 255));
            }
            continue;
          }

          // Longitude about the up axis, zero at −Z so a panorama's own
          // centre column faces the same way `_directionFor(4, 0, 0)` (+Z)
          // does not — an arbitrary seam placement, and the one thing this
          // function does not have an acceptance test for.
          final lon = math.atan2(dir.x, -dir.z);
          final lat = math.asin(dir.y.clamp(-1.0, 1.0));
          final px = ((lon / (2 * math.pi) + 0.5) * width).floor().clamp(
            0,
            width - 1,
          );
          // Row zero is the north pole (`lat` at its most positive), which
          // is the acceptance this row names directly: a panorama whose top
          // row is white and bottom row is black reads back as a white +Y
          // face and a black −Y face.
          final py = ((0.5 - lat / math.pi) * height).floor().clamp(
            0,
            height - 1,
          );

          final src = (py * width + px) * 4;
          data
            ..setUint8(dst, panorama.getUint8(src))
            ..setUint8(dst + 1, panorama.getUint8(src + 1))
            ..setUint8(dst + 2, panorama.getUint8(src + 2))
            ..setUint8(dst + 3, panorama.getUint8(src + 3));
        }
      }
      faces.add(data);
    }
    return faces;
  }

  /// The environment a scene's own sky makes, uploaded and ready to reflect.
  ///
  /// **The cheapest environment there is: one a scene already has.** A sky is a
  /// function from direction to colour and that is exactly what an environment
  /// map holds, so a scene with a sky needs no photograph, no asset and no
  /// authoring — the six faces are rendered from [sky] by asking it the
  /// direction each texel looks along.
  ///
  /// **Throws rather than answering null, since 1.0** (decision 4):
  /// `UnsupportedCapabilityException` where the device cannot hold a cube (ask
  /// [isSupportedOn]), an [ArgumentError] for a sky that is off, and the
  /// device's `DeviceResourceException` where the upload refuses. A caller
  /// that would rather keep the flat ambient asks first.
  ///
  /// **Low dynamic range, and that is a real limitation rather than an
  /// oversight.** The faces are eight bits a channel, so a sun bright enough to
  /// blow past white in the sky pass is clamped to white here and reflects less
  /// than it should. A float format would fix it and costs four times the
  /// memory and a conformance answer from every backend; this is the version
  /// worth having first.
  static EnvironmentCube fromSky(
    GraphicsDevice device,
    SkySettings sky, {
    int size = 32,
    int levels = 4,
  }) {
    _requireCubes(device);
    if (!sky.enabled) {
      throw ArgumentError.value(
        sky,
        'sky',
        'is off, so it has no environment to give; ask sky.enabled first',
      );
    }

    final faces = <ByteData>[];
    final color = Vector3.zero();
    for (var face = 0; face < 6; face++) {
      final data = ByteData(size * size * 4);
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final u = (x + 0.5) / size * 2.0 - 1.0;
          final v = (y + 0.5) / size * 2.0 - 1.0;
          color.setFrom(sky.sample(_directionFor(face, u, v)));
          final at = (y * size + x) * 4;
          data.setUint8(at, (color.x * 255.0).round().clamp(0, 255));
          data.setUint8(at + 1, (color.y * 255.0).round().clamp(0, 255));
          data.setUint8(at + 2, (color.z * 255.0).round().clamp(0, 255));
          data.setUint8(at + 3, 255);
        }
      }
      faces.add(data);
    }

    return _upload(device, faces, size: size, levels: levels);
  }

  /// The same thing from a panorama the caller already has as pixels —
  /// `ux-49`.
  ///
  /// **Two steps that both already existed, joined.**
  /// [equirectToCubeFaces] turns an equirectangular image into six faces and
  /// [prefilter] convolves them by roughness; this is the upload between
  /// them, written once rather than at every call site that wants a sky out
  /// of a file.
  ///
  /// [panorama] is RGBA8, `width × height` pixels, row zero at the top —
  /// which is what [equirectToCubeFaces] already documents and what a
  /// Radiance `.hdr` decodes to once its floats are scaled into bytes. The
  /// eight-bit limit [fromSky]'s own comment states applies here for the same
  /// reason and with more cost: a sun four hundred times brighter than the
  /// sky around it clamps to white.
  ///
  /// Throws `UnsupportedCapabilityException` where the device has no cube textures
  /// ([isSupportedOn]), an [ArgumentError] where the pixels do not match the
  /// size given, and the device's `DeviceResourceException` where the upload
  /// refuses.
  static EnvironmentCube fromPanorama(
    GraphicsDevice device,
    ByteData panorama, {
    required int width,
    required int height,
    int size = 32,
    int levels = 4,
  }) {
    _requireCubes(device);
    final faces =
        equirectToCubeFaces(
          panorama,
          width: width,
          height: height,
          size: size,
        ) ??
        (throw ArgumentError.value(
          panorama,
          'panorama',
          'is not ${width}x$height RGBA8 pixels with a positive cube size',
        ));
    return _upload(device, faces, size: size, levels: levels);
  }

  /// The environment a Radiance image makes, kept in a float format and
  /// filtered on the device — so a sun four hundred times brighter than the
  /// sky around it stays a sun.
  ///
  /// **The light a studio photograph holds is in its brightest pixels.**
  /// [fromPanorama] and [fromEncoded] keep eight bits a channel, which
  /// clamps a softbox and the sky beside it to the same white; a metal
  /// then reflects a grey studio, and the shadowed side of a product is lit
  /// as brightly as the side facing the light. Here the faces are cut from
  /// [image]'s floats with `bilinear` sampling, uploaded as half floats
  /// (up to 65 504 a channel, which a photographed sun's disc can pass; it
  /// is kept at that), and convolved into a cube of the device's HDR colour
  /// format.
  ///
  /// **Filtered on the device, as a reflection probe is**: one full-screen
  /// pass per face per level through the `ProbePrefilter` stage, the same
  /// fixed spiral and GGX lobe [prefilter] takes on the host, so a level
  /// built here is the lobe the lit shaders expect at that roughness. Each
  /// level reads a box-filtered copy of the photograph at twice its own
  /// size rather than the base, so a small bright source contributes its
  /// whole energy to a rough level instead of falling between the taps.
  /// The host's share is cutting the faces and halving them, which is
  /// linear in the texels; the convolution, which is not, is the device's.
  ///
  /// [size] is the base level's edge, and the sharpest reflection the cube
  /// gives; [levels] is how many convolved levels follow it, the last the
  /// roughest. Levels beyond what every backend allocates for [size] are
  /// trimmed, as a probe's are, and [EnvironmentCube.levels] says how many
  /// there are — hand it to `Scene.environmentLevels` beside the texture.
  ///
  /// Throws `UnsupportedCapabilityException` where the device has no cube
  /// textures ([isSupportedOn]) or cannot draw into a mip level
  /// (`DeviceFeature.renderToMipLevel`) — [fromPanorama] over [hdrToRgba8]
  /// is the eight-bit way there — an [ArgumentError] for a [size] or
  /// [levels] below one or an image whose pixels do not match its size, a
  /// [StateError] where the device's bundle has no `ProbePrefilter` stage,
  /// and the device's `DeviceResourceException` where an allocation
  /// refuses. The caller owns the cube, as every `from…`'s.
  static EnvironmentCube fromHdr(
    GraphicsDevice device,
    HdrImage image, {
    int size = 128,
    int levels = 5,
  }) {
    _requireCubes(device);
    if (!device.features.has(DeviceFeature.renderToMipLevel)) {
      throw UnsupportedCapabilityException(
        DeviceFeature.renderToMipLevel,
        backend: device.backendName,
        reason:
            'a float environment is convolved on the device, one mip level '
            'at a time, as a reflection probe is',
      );
    }
    if (size < 1) {
      throw ArgumentError.value(size, 'size', 'must be at least one');
    }
    if (levels < 1) {
      throw ArgumentError.value(levels, 'levels', 'must be at least one');
    }
    if (image.width < 1 ||
        image.height < 1 ||
        image.rgb.length != image.width * image.height * 3) {
      throw ArgumentError.value(
        image,
        'image',
        'does not hold width x height RGB pixels',
      );
    }
    return _convolveOnDevice(
      device,
      _hdrFaces(image, size),
      size: size,
      levels: levels,
    );
  }

  /// [base], six float faces of [size], uploaded as half floats and
  /// convolved on [device] into a cube of [levels] levels below its base
  /// (trimmed as a probe's are): [fromHdr]'s device half, and
  /// [fromImageLight]'s for a file that gives a single level.
  static EnvironmentCube _convolveOnDevice(
    GraphicsDevice device,
    List<Float32List> base, {
    required int size,
    required int levels,
  }) {
    final vertex = device.shaders['FullscreenVertex'];
    final convolve = device.shaders['ProbePrefilter'];
    if (vertex == null || convolve == null) {
      throw StateError(
        'A float environment is convolved through the "ProbePrefilter" and '
        '"FullscreenVertex" stages, and the device\'s bundle lacks one. '
        'Rebuild the backend\'s shader bundle.',
      );
    }

    // The chain every backend allocates stops one short of one by one —
    // `_newProbeState`'s rule, for the reason it gives.
    final chain = math.min(levels, math.max(1, size.bitLength - 2));
    // The copies each level reads: the level above it, box-filtered.
    final halves = <List<Float32List>>[];
    var side = size;
    var above = base;
    for (var level = 1; level < chain; level++) {
      above = _halved(above, side);
      side = math.max(1, side >> 1);
      halves.add(above);
    }
    final capture = device.createCubeTextureFromPixels(
      size: size,
      format: TextureFormat.r16g16b16a16Float,
      faces: <ByteData>[for (final face in base) _halfFloats(face)],
      mipLevels: <List<ByteData>>[
        for (final level in halves)
          <ByteData>[for (final face in level) _halfFloats(face)],
      ],
    );
    final filtered = device.createCubeRenderTarget(
      size: size,
      format: device.hdrColorFormat,
      mipLevels: chain + 1,
    );

    final pipeline = device.createPipelineFrom(
      PipelineDescriptor(vertex: vertex, fragment: convolve),
    );
    // The renderer's full-screen triangle: uv with v nought at row zero on
    // either framebuffer origin.
    final flip = device.framebufferOrigin == FramebufferOrigin.bottomLeft;
    final top = flip ? 2.0 : -1.0;
    final bottom = flip ? 0.0 : 1.0;
    final triangle = device.uploadGeometry(
      Float32List.fromList(<double>[
        -1.0, -1.0, 0.0, bottom, //
        3.0, -1.0, 2.0, bottom, //
        -1.0, 3.0, 0.0, top, //
      ]).buffer.asByteData(),
      GeometryUsage.vertices,
    );
    final indices = device.uploadGeometry(
      Uint16List.fromList(<int>[0, 1, 2]).buffer.asByteData(),
      GeometryUsage.indices,
    );
    final info = ProbeInfoBlock();
    try {
      for (var level = 0; level <= chain; level++) {
        final edge = math.max(1, size >> level);
        final rect = ScreenRect(width: edge, height: edge);
        info.params
          ..[1] = level / chain
          // Level n reads the copy at twice its own size; the mirror reads
          // the base.
          ..[2] = math.max(0, level - 1).toDouble()
          ..[3] = level == 0 ? 1.0 : _kDeviceTaps.toDouble();
        for (var face = 0; face < 6; face++) {
          info.params[0] = face.toDouble();
          final pass = device.beginRenderPass(
            RenderPassDescriptor(
              label: 'environment from HDR',
              colors: <ColorTarget>[
                ColorTarget(
                  texture: filtered,
                  face: face,
                  mipLevel: level,
                  loadAction: LoadAction.dontCare,
                ),
              ],
            ),
          );
          pass
            ..setState(
              PassState(
                primitiveType: PrimitiveType.triangle,
                cullMode: CullMode.none,
                depthWrite: false,
                depthCompare: CompareFunction.always,
                viewport: PassViewport.ofRect(rect),
                scissor: rect,
              ),
            )
            ..bindPipeline(pipeline)
            ..bindVertexBuffer(triangle, 3)
            ..bindIndexBuffer(indices, IndexType.int16, 3)
            ..bindTexture(
              convolve,
              'capture_texture',
              capture,
              sampler: SamplerDescriptor.linearClamp,
            )
            ..bindBlock(convolve, info)
            ..draw()
            ..submit();
        }
      }
    } finally {
      device
        ..releasePipeline(pipeline)
        ..releaseGeometry(triangle)
        ..releaseGeometry(indices)
        ..releaseTexture(capture);
    }
    return EnvironmentCube(filtered, chain);
  }

  /// The environment a model file lights itself with — glTF's
  /// `EXT_lights_image_based`, as [ModelDocument.imageLights] read it.
  ///
  /// [light] is an index into those, and the one the file's own scene
  /// names by default ([ModelDocument.sceneImageLight]), or the first. Its
  /// faces are decoded with [decodeImage] and read as colour textures are
  /// in glTF, sRGB-encoded, into linear half floats; the file's own levels
  /// are its roughness chain and are uploaded as they are, mirror first.
  /// A file that gives only the sharpest level is convolved on the device
  /// as [fromHdr] convolves, into five levels, or through eight bits on
  /// the host where the device cannot draw into a mip level.
  ///
  /// The cube says nothing of the light's turn or strength: give
  /// `Scene.environmentRotation` the light's [ModelImageLight.yaw] and
  /// `Scene.environmentIntensity` its [ModelImageLight.intensity] beside
  /// it.
  ///
  /// Throws `UnsupportedCapabilityException` where the device has no cube
  /// textures, an [ArgumentError] where the document has no such light or
  /// the light has no levels, a [FormatException] for a face the decoder
  /// cannot read or whose size is not its level's, and the device's
  /// `DeviceResourceException` where the upload refuses.
  static Future<EnvironmentCube> fromImageLight(
    GraphicsDevice device,
    ModelDocument document, {
    int? light,
    required ImageDecoder decodeImage,
  }) async {
    _requireCubes(device);
    final lights = document.imageLights;
    final index = light ?? document.sceneImageLight ?? 0;
    if (index < 0 || index >= lights.length) {
      throw ArgumentError.value(
        index,
        'light',
        'is not one of the ${lights.length} image-based lights the '
            'document holds',
      );
    }
    final chosen = lights[index];
    final size = chosen.specularImageSize;
    if (chosen.specularImages.isEmpty || size < 1) {
      throw ArgumentError.value(
        index,
        'light',
        'names an image-based light with no specular levels',
      );
    }

    final levels = <List<Float32List>>[];
    for (var level = 0; level < chosen.specularImages.length; level++) {
      final side = math.max(1, size >> level);
      final faces = <Float32List>[];
      for (final image in chosen.specularImages[level]) {
        final decoded = await decodeImage(document.images[image].bytes);
        if (decoded == null) {
          throw DocumentFormatException(
            'image $image, a face of level $level of an image-based light, '
            'is not an image the decoder reads',
          );
        }
        if (decoded.width != side || decoded.height != side) {
          throw DocumentFormatException(
            'image $image is ${decoded.width}x${decoded.height}, and level '
            '$level of a light $size texels across is ${side}x$side',
          );
        }
        faces.add(_srgbToLinear(decoded.pixels));
      }
      levels.add(faces);
    }

    if (levels.length > 1) {
      final texture = device.createCubeTextureFromPixels(
        size: size,
        format: TextureFormat.r16g16b16a16Float,
        faces: <ByteData>[for (final face in levels.first) _halfFloats(face)],
        mipLevels: <List<ByteData>>[
          for (final level in levels.skip(1))
            <ByteData>[for (final face in level) _halfFloats(face)],
        ],
      );
      return EnvironmentCube(texture, levels.length - 1);
    }
    if (device.features.has(DeviceFeature.renderToMipLevel)) {
      return _convolveOnDevice(device, levels.first, size: size, levels: 5);
    }
    return _upload(
      device,
      <ByteData>[for (final face in levels.first) _bytesOf(face)],
      size: size,
      levels: 4,
    );
  }

  /// Taps per texel below the mirror level: what [prefilter] and a probe
  /// take, so the three build the same lobe.
  static const int _kDeviceTaps = 64;

  static void _requireCubes(GraphicsDevice device) {
    if (!isSupportedOn(device)) {
      throw UnsupportedCapabilityException(
        DeviceFeature.cubeTextures,
        backend: device.backendName,
        reason: 'an environment map is a cube',
      );
    }
  }

  static EnvironmentCube _upload(
    GraphicsDevice device,
    List<ByteData> faces, {
    required int size,
    required int levels,
  }) {
    final chain =
        prefilter(faces, size: size, levels: levels) ??
        (throw ArgumentError.value(levels, 'levels', 'must be at least one'));
    final texture = device.createCubeTextureFromPixels(
      size: size,
      format: TextureFormat.r8g8b8a8UNormInt,
      faces: faces,
      mipLevels: chain,
    );
    return EnvironmentCube(texture, levels);
  }

  /// The same thing from a panorama file's bytes: a Radiance `.hdr`, or any
  /// image [decodeImage] reads.
  ///
  /// **The file, not the pixels, because a file is what changes.** A game
  /// that loads its sky from an asset and wants the edit drawn under a hot
  /// swap has the bytes and nothing else; deciding which decoder they need
  /// belongs beside the upload rather than at every caller that watches a
  /// file. A `.hdr` is told apart by its header, so the name of the file
  /// plays no part.
  ///
  /// **Off the calling isolate.** A `.hdr` is decoded, cut into faces and
  /// convolved on an isolate of its own, and an image [decodeImage] read is
  /// cut and convolved there: a 2048-pixel panorama is tens of milliseconds
  /// of reading and the convolution is more, which is jank however fast
  /// either is. Only the upload stays here, because the device does. In the
  /// browser the same work goes to the decode worker when one is running
  /// (`WebDecodeWorker`) and is done in place when not.
  ///
  /// Throws `UnsupportedCapabilityException` before any work where the
  /// device has no cube textures, an [ArgumentError] for a [size] or
  /// [levels] below one, a [PanoramaFormatException] for bytes neither
  /// reader takes, and everything [fromPanorama] throws.
  static Future<EnvironmentCube> fromEncoded(
    GraphicsDevice device,
    Uint8List bytes, {
    required ImageDecoder decodeImage,
    int size = 32,
    int levels = 4,
  }) async {
    _requireCubes(device);
    if (size < 1) {
      throw ArgumentError.value(size, 'size', 'must be at least one');
    }
    if (levels < 1) {
      throw ArgumentError.value(levels, 'levels', 'must be at least one');
    }
    const unreadable = PanoramaFormatException(
      'the bytes are neither a Radiance .hdr nor an image the decoder reads',
    );
    final PanoramaFaces prepared;
    if (hdrSizeOf(bytes) != null) {
      prepared =
          await hdrPanoramaFacesInBackground(
            bytes,
            size: size,
            levels: levels,
          ) ??
          (throw unreadable);
    } else {
      final image = await decodeImage(bytes) ?? (throw unreadable);
      final pixels = ByteData.sublistView(image.pixels);
      prepared =
          await panoramaFacesInBackground(
            pixels,
            width: image.width,
            height: image.height,
            size: size,
            levels: levels,
          ) ??
          (throw ArgumentError.value(
            pixels,
            'panorama',
            'is not ${image.width}x${image.height} RGBA8 pixels',
          ));
    }
    final texture = device.createCubeTextureFromPixels(
      size: prepared.size,
      format: TextureFormat.r8g8b8a8UNormInt,
      faces: prepared.faces,
      mipLevels: prepared.chain,
    );
    return EnvironmentCube(texture, levels);
  }

  /// A Radiance image as the RGBA8 [fromPanorama] reads.
  ///
  /// **Clamped rather than tone-mapped.** The cube is eight bits a channel —
  /// [fromSky] says why, and that this is a real limitation — so a sun four
  /// hundred times brighter than the sky around it becomes white either way.
  /// Rolling the highlights off first would darken everything else to buy
  /// detail in a region the cube cannot hold anyway, and would make the
  /// indirect light a panorama gives differ from the indirect light the same
  /// picture gives as a PNG.
  static ByteData hdrToRgba8(HdrImage image) {
    int byte(double value) => (value * 255.0).round().clamp(0, 255);
    final out = ByteData(image.width * image.height * 4);
    for (var i = 0; i < image.width * image.height; i++) {
      out
        ..setUint8(i * 4, byte(image.rgb[i * 3]))
        ..setUint8(i * 4 + 1, byte(image.rgb[i * 3 + 1]))
        ..setUint8(i * 4 + 2, byte(image.rgb[i * 3 + 2]))
        ..setUint8(i * 4 + 3, 255);
    }
    return out;
  }

  /// Which level of the chain a shader should treat as the diffuse term.
  ///
  /// The roughest one. At roughness one the GGX lobe's reflected taps fall
  /// evenly over the sphere, and weighted by the cosine they are the Lambert
  /// convolution of the upper hemisphere, so this level is an irradiance map
  /// up to the sampling: sixty-four taps, half of them below the horizon, at
  /// a sixteenth of the base resolution. What it still is not is a separate
  /// data set tuned for the diffuse term alone.
  ///
  /// Taken that way because the alternative is a second data set — nine
  /// spherical-harmonic coefficients in their own uniform block — for a term
  /// that is already the least directional thing in the frame. One cube, one
  /// binding, and the error is smaller than the one the flat ambient it
  /// replaces was making.
  ///
  /// Nothing here calls it — the shaders index the chain themselves, from the
  /// same rule written in GLSL. It is for a caller preparing its own cube map
  /// outside this engine, who needs to know which level the diffuse lookup will
  /// land on so it can convolve that one properly.
  static int diffuseLevel(int levels) => levels;
}

/// The six faces, sampled by direction.
final class _Cube {
  _Cube(this.faces, this.size);

  final List<ByteData> faces;
  final int size;

  /// Nearest-texel lookup along [dir].
  ///
  /// Nearest rather than bilinear on purpose: every tap of the convolution is
  /// averaged with sixty-three others, so filtering each one buys nothing an
  /// eye can find and costs four reads instead of one.
  void sample(Vector3 dir, Vector4 out) {
    final ax = dir.x.abs();
    final ay = dir.y.abs();
    final az = dir.z.abs();

    int face;
    double u;
    double v;
    double major;
    if (ax >= ay && ax >= az) {
      major = ax;
      face = dir.x > 0 ? 0 : 1;
      u = dir.x > 0 ? -dir.z : dir.z;
      v = -dir.y;
    } else if (ay >= az) {
      major = ay;
      face = dir.y > 0 ? 2 : 3;
      u = dir.x;
      v = dir.y > 0 ? dir.z : -dir.z;
    } else {
      major = az;
      face = dir.z > 0 ? 4 : 5;
      u = dir.z > 0 ? dir.x : -dir.x;
      v = -dir.y;
    }

    final inv = 0.5 / math.max(major, 1e-8);
    final sx = ((u * inv + 0.5) * size).floor().clamp(0, size - 1);
    final sy = ((v * inv + 0.5) * size).floor().clamp(0, size - 1);
    final at = (sy * size + sx) * 4;
    final data = faces[face];
    out.setValues(
      data.getUint8(at) / 255.0,
      data.getUint8(at + 1) / 255.0,
      data.getUint8(at + 2) / 255.0,
      data.getUint8(at + 3) / 255.0,
    );
  }
}

/// Where a direction falls in an equirectangular panorama, as the four
/// pixels around it and the weights between them.
///
/// The same longitude and latitude `EnvironmentMap.equirectToCubeFaces`
/// takes for its nearest pixel, measured to pixel centres: across the seam
/// at the left and right edges the neighbour is the pixel on the other edge,
/// since longitude wraps, and above the first row or below the last the
/// rows are clamped, since latitude does not.
final class _EquirectTap {
  _EquirectTap._(this.i00, this.i10, this.i01, this.i11, this.tx, this.ty);

  factory _EquirectTap.at(Vector3 dir, int width, int height) {
    final lon = math.atan2(dir.x, -dir.z);
    final lat = math.asin(dir.y.clamp(-1.0, 1.0));
    final fx = (lon / (2 * math.pi) + 0.5) * width - 0.5;
    final fy = (0.5 - lat / math.pi) * height - 0.5;
    final x0 = fx.floor();
    final y0 = fy.floor();
    final left = x0 % width;
    final right = (x0 + 1) % width;
    final top = y0.clamp(0, height - 1);
    final bottom = (y0 + 1).clamp(0, height - 1);
    return _EquirectTap._(
      top * width + left,
      top * width + right,
      bottom * width + left,
      bottom * width + right,
      fx - x0,
      fy - y0,
    );
  }

  /// Pixel indices: top left, top right, bottom left, bottom right.
  final int i00;
  final int i10;
  final int i01;
  final int i11;

  /// How far towards the right pixel, nought to one.
  final double tx;

  /// How far towards the bottom pixel, nought to one.
  final double ty;

  /// The four values weighted by where the direction fell between them.
  double blend(double a00, double a10, double a01, double a11) {
    final top = a00 + (a10 - a00) * tx;
    final bottom = a01 + (a11 - a01) * tx;
    return top + (bottom - top) * ty;
  }
}

/// Six faces of [size] cut from [image]'s floats, bilinear, RGBA with alpha
/// at one: `EnvironmentMap.fromHdr`'s base level.
List<Float32List> _hdrFaces(HdrImage image, int size) {
  final rgb = image.rgb;
  return <Float32List>[
    for (var face = 0; face < 6; face++)
      () {
        final out = Float32List(size * size * 4);
        for (var y = 0; y < size; y++) {
          final v = (y + 0.5) / size * 2.0 - 1.0;
          for (var x = 0; x < size; x++) {
            final u = (x + 0.5) / size * 2.0 - 1.0;
            final tap = _EquirectTap.at(
              _directionFor(face, u, v),
              image.width,
              image.height,
            );
            final at = (y * size + x) * 4;
            for (var c = 0; c < 3; c++) {
              out[at + c] = tap.blend(
                rgb[tap.i00 * 3 + c],
                rgb[tap.i10 * 3 + c],
                rgb[tap.i01 * 3 + c],
                rgb[tap.i11 * 3 + c],
              );
            }
            out[at + 3] = 1.0;
          }
        }
        return out;
      }(),
  ];
}

/// [faces], [side] a side, at half the size: each texel the mean of the
/// four it covers, so the light a level holds is the light the one above
/// held.
List<Float32List> _halved(List<Float32List> faces, int side) {
  final half = math.max(1, side >> 1);
  return <Float32List>[
    for (final face in faces)
      () {
        final out = Float32List(half * half * 4);
        for (var y = 0; y < half; y++) {
          for (var x = 0; x < half; x++) {
            final x0 = math.min(x * 2, side - 1);
            final x1 = math.min(x * 2 + 1, side - 1);
            final y0 = math.min(y * 2, side - 1);
            final y1 = math.min(y * 2 + 1, side - 1);
            for (var c = 0; c < 4; c++) {
              out[(y * half + x) * 4 + c] =
                  (face[(y0 * side + x0) * 4 + c] +
                      face[(y0 * side + x1) * 4 + c] +
                      face[(y1 * side + x0) * 4 + c] +
                      face[(y1 * side + x1) * 4 + c]) *
                  0.25;
            }
          }
        }
        return out;
      }(),
  ];
}

/// RGBA8 [pixels], sRGB-encoded, as linear floats with alpha at one.
Float32List _srgbToLinear(Uint8List pixels) {
  final table = Float32List(256);
  for (var i = 0; i < 256; i++) {
    final c = i / 255.0;
    table[i] = c <= 0.04045
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }
  final out = Float32List(pixels.length);
  for (var i = 0; i < pixels.length; i += 4) {
    out
      ..[i] = table[pixels[i]]
      ..[i + 1] = table[pixels[i + 1]]
      ..[i + 2] = table[pixels[i + 2]]
      ..[i + 3] = 1.0;
  }
  return out;
}

/// Linear floats as the RGBA8 the host prefilter reads, clamped.
ByteData _bytesOf(Float32List floats) {
  final out = ByteData(floats.length);
  for (var i = 0; i < floats.length; i++) {
    out.setUint8(i, (floats[i] * 255.0).round().clamp(0, 255));
  }
  return out;
}

/// [floats] as the bytes of `TextureFormat.r16g16b16a16Float`, little-endian.
ByteData _halfFloats(Float32List floats) {
  final out = ByteData(floats.length * 2);
  for (var i = 0; i < floats.length; i++) {
    out.setUint16(i * 2, _toHalf(floats[i]), Endian.little);
  }
  return out;
}

final Float32List _halfScratch = Float32List(1);
final Uint32List _halfScratchBits = Uint32List.view(_halfScratch.buffer);

/// [value] as an IEEE half float, rounded to the nearest: nought for a
/// negative or a NaN, which light is not, and the largest finite half for
/// anything past it, so a photographed sun stays the brightest thing in the
/// cube rather than becoming an infinity the filter spreads.
int _toHalf(double value) {
  if (!(value > 0.0)) return 0;
  if (value >= 65504.0) return 0x7bff;
  _halfScratch[0] = value;
  final bits = _halfScratchBits[0];
  final exponent = ((bits >> 23) & 0xff) - 112;
  final mantissa = bits & 0x7fffff;
  if (exponent <= 0) {
    // Below the smallest normal half: a subnormal, or nothing.
    if (exponent < -10) return 0;
    final full = mantissa | 0x800000;
    final shift = 14 - exponent;
    return (full >> shift) + ((full >> (shift - 1)) & 1);
  }
  final half = (exponent << 10 | mantissa >> 13) + ((mantissa >> 12) & 1);
  return math.min(half, 0x7bff);
}

/// The direction a texel of [face] at ([u], [v]) in [-1, 1] looks along.
///
/// The inverse of `_Cube.sample`'s mapping, and the two have to stay inverses:
/// a convolution that gathers from directions its own faces do not produce is a
/// cube with six seams in it.
Vector3 _directionFor(int face, double u, double v) {
  switch (face) {
    case 0:
      return Vector3(1.0, -v, -u)..normalize();
    case 1:
      return Vector3(-1.0, -v, u)..normalize();
    case 2:
      return Vector3(u, 1.0, v)..normalize();
    case 3:
      return Vector3(u, -1.0, -v)..normalize();
    case 4:
      return Vector3(u, -v, 1.0)..normalize();
    default:
      return Vector3(-u, -v, -1.0)..normalize();
  }
}

/// One tap of the lobe, in a frame whose z axis is the texel's direction.
///
/// A half vector drawn from GGX about the axis — which stands for the normal,
/// the view and the reflection at once — at the inverse-CDF cosine for [e],
/// turned [phi] about the axis, and the tap is the axis reflected about it.
/// The half vector's sine is whatever the cosine leaves of the unit length;
/// shrinking it any further is what once collapsed every rough level onto
/// its own axis.
Vector3 _ggxTap(double e, double phi, double alpha2) {
  final cosH = math.sqrt((1.0 - e) / (1.0 + (alpha2 - 1.0) * e));
  final sinH = math.sqrt(math.max(1.0 - cosH * cosH, 0.0));
  return Vector3(
    2.0 * cosH * sinH * math.cos(phi),
    2.0 * cosH * sinH * math.sin(phi),
    2.0 * cosH * cosH - 1.0,
  );
}

/// One level: every texel gathers the GGX lobe of [roughness] about its own
/// direction, the split sum's prefiltered radiance.
///
/// Importance-sampled through [_ggxTap] and weighted by the cosine to the
/// axis; a tap reflected below the horizon is dropped. At full roughness the
/// reflected taps fall uniformly over the sphere, so the cosine weight makes
/// the last level a true cosine convolution of the upper hemisphere — the
/// irradiance [EnvironmentMap.diffuseLevel] reads it as.
///
/// Every tap reads the base level at one point: no filtered importance
/// sampling, because the source has no mips of its own to read a wider
/// footprint from. Sixty-four points across a wide lobe can leave a faint
/// pattern behind a small bright feature.
List<ByteData> _convolve(
  _Cube source,
  int side,
  double roughness,
  int samples,
) {
  // The GGX width. Squared first because roughness is authored perceptually,
  // the same alpha the lit shaders' specular term uses.
  final alpha = math.max(roughness * roughness, 1e-3);
  final alpha2 = alpha * alpha;

  // A fixed spiral rather than random directions: the same input has to produce
  // the same bytes on every machine and every run, or a golden means nothing.
  final golden = math.pi * (3.0 - math.sqrt(5.0));
  final taps = <Vector3>[
    for (var i = 0; i < samples; i++)
      _ggxTap((i + 0.5) / samples, golden * i, alpha2),
  ];

  final out = <ByteData>[];
  final sampled = Vector4.zero();
  for (var face = 0; face < 6; face++) {
    final data = ByteData(side * side * 4);
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final u = (x + 0.5) / side * 2.0 - 1.0;
        final v = (y + 0.5) / side * 2.0 - 1.0;
        final axis = _directionFor(face, u, v);

        // A frame about the axis, so the tap set is reused rather than rebuilt.
        final up = axis.z.abs() < 0.999
            ? Vector3(0.0, 0.0, 1.0)
            : Vector3(1.0, 0.0, 0.0);
        final right = up.cross(axis)..normalize();
        final ahead = axis.cross(right);

        var r = 0.0;
        var g = 0.0;
        var b = 0.0;
        var weight = 0.0;
        for (final tap in taps) {
          final dir = right * tap.x + ahead * tap.y + axis * tap.z;
          final cosine = dir.dot(axis);
          if (cosine <= 0.0) continue;
          source.sample(dir, sampled);
          r += sampled.x * cosine;
          g += sampled.y * cosine;
          b += sampled.z * cosine;
          weight += cosine;
        }
        final scale = weight > 0.0 ? 1.0 / weight : 0.0;
        final at = (y * side + x) * 4;
        data.setUint8(at, ((r * scale) * 255.0).round().clamp(0, 255));
        data.setUint8(at + 1, ((g * scale) * 255.0).round().clamp(0, 255));
        data.setUint8(at + 2, ((b * scale) * 255.0).round().clamp(0, 255));
        data.setUint8(at + 3, 255);
      }
    }
    out.add(data);
  }
  return out;
}

/// Bytes [EnvironmentMap.fromEncoded] was handed that are neither a Radiance
/// `.hdr` nor an image its decoder reads.
final class PanoramaFormatException extends Flutter3dFormatException {
  /// The exception, saying why in [message].
  const PanoramaFormatException(this.message);

  @override
  final String message;

  @override
  String toString() => 'PanoramaFormatException: $message';
}
