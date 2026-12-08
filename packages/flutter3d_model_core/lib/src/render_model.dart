// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// `ModelStudio`: a decoded model — a GLB as a converter or a catalogue
/// reads it — drawn to stills and turntables with no window behind it.
///
/// **What a product catalogue asks a build machine for.** A shop with a
/// thousand models wants a thumbnail of each and a turn of each, made in CI
/// on a machine with no GPU, the same bytes every time. [renderProject] draws
/// a modeller's project, which is the wrong door for that: a project is the
/// editor's document, and its scene builder leaves textures out because the
/// editor decodes them elsewhere. A product picture without its textures is
/// not a product picture, so this draws the [ModelDocument] itself, maps and
/// all, decoded in pure Dart.
///
/// **It takes its device**, as [renderProject] does and for the same reason:
/// this package says what a picture of a model is, not which backend draws
/// it. `flutter3d render` hands it `flutter3d_cpu`'s `CpuDevice`.
///
/// **The model is uploaded once and photographed many times.** A turntable
/// of thirty-six frames is thirty-six renders of one scene with the camera
/// moved, so [ModelStudio.open] does the decoding and uploading, and
/// [ModelStudio.shoot] only places the camera and draws.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LightType, LinearColor;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

/// A model on a device, lit as a studio lights a product, ready to be drawn
/// from any angle.
///
/// The key and fill lights are the pair `sceneFromProject` lights every
/// project with, so a model reads as bright here as in the modeller; the
/// model's own lights and cameras are not used — a catalogue wants every
/// product lit the same way, whatever the file was exported with.
final class ModelStudio {
  ModelStudio._({
    required this.device,
    required this.width,
    required this.height,
    required this.background,
    required this.warnings,
    required this._renderer,
    required this._scene,
    required this._settings,
    required this._meshes,
    required this._textures,
  }) : _bounds = _worldBounds(_scene.meshes);

  /// [document] uploaded to [device], for pictures [width] by [height]
  /// pixels against [background] — transparent unless given, so a thumbnail
  /// lies over whatever page it is put on.
  ///
  /// [shadows] turns the key light's shadow on. Off by default: a product
  /// floats on nothing for its shadow to fall on, and on the software
  /// rasteriser the cascades are most of a frame's time.
  ///
  /// [codecs] are the texture codecs a caller's plugins brought, so an image
  /// in a plugin's format reads as itself and not as missing.
  ///
  /// **What it cannot draw it says, in [warnings], and draws the rest**: an
  /// image no pure-Dart decoder reads leaves its material on its factors; a
  /// skinned surface stands in its bind pose; a morphed one in its base
  /// shape; a texture transform is not applied.
  ///
  /// Throws an [ArgumentError] for a size below one pixel.
  static Future<ModelStudio> open(
    ModelDocument document, {
    required GraphicsDevice device,
    required int width,
    required int height,
    LinearColor background = LinearColor.transparent,
    bool shadows = false,
    TextureCodecs? codecs,
  }) async {
    if (width < 1 || height < 1) {
      throw ArgumentError(
        'a picture is at least one pixel; got $width×$height',
      );
    }
    final warnings = <String>[...document.warnings];
    final textures = <TextureHandle>[];
    final textureCache = <(int, bool), TextureHandle?>{};
    Future<TextureHandle?> textureFor(TextureBinding? binding) async {
      if (binding == null) return null;
      final index = binding.imageIndex;
      if (index < 0 || index >= document.images.length) return null;
      final key = (index, binding.sampling.useMipmaps);
      if (textureCache.containsKey(key)) return textureCache[key];
      TextureHandle? uploaded;
      try {
        uploaded = await uploadEncodedImage(
          device,
          document.images[index].bytes,
          decodeImage: decodeImagePure,
          sampling: binding.sampling,
          platformDecode: false,
          codecs: codecs,
          onIssue: (issue) => warnings.add('images[$index]: ${issue.message}'),
        );
        textures.add(uploaded);
      } on Object catch (error) {
        // One picture costs a picture, not the model.
        warnings.add(
          'images[$index] could not be decoded ($error); its material '
          'draws with its factors',
        );
      }
      return textureCache[key] = uploaded;
    }

    final materials = <int, RenderMaterial>{};
    Future<RenderMaterial> materialAt(int? index) async {
      if (index == null || index < 0 || index >= document.materials.length) {
        return RenderMaterial(lighting: LightingModel.pbr);
      }
      if (materials[index] case final done?) return done;
      final source = document.materials[index];
      if (MaterialMap.values.any((map) => map.of(source)?.transform != null)) {
        warnings.add(
          'materials[$index] (${source.name ?? 'unnamed'}) moves its maps '
          'with a texture transform, which a still draws untransformed',
        );
      }
      SamplerDescriptor? sampler(TextureBinding? b) =>
          b == null ? null : samplerOptionsFor(b.sampling);
      return materials[index] = RenderMaterial(
        name: source.name,
        lighting:
            (source.lightingModel ??
                    (source.unlit ? LightingModel.unlit : LightingModel.pbr))
                .withLayers(source.extensions),
        baseColor: source.baseColor,
        metallic: source.metallic,
        roughness: source.roughness,
        albedo: await textureFor(source.baseColorTexture),
        albedoSampler: sampler(source.baseColorTexture),
        normal: await textureFor(source.normalTexture),
        normalSampler: sampler(source.normalTexture),
        normalScale: source.normalScale,
        metallicRoughness: await textureFor(source.metallicRoughnessTexture),
        metallicRoughnessSampler: sampler(source.metallicRoughnessTexture),
        occlusion: await textureFor(source.occlusionTexture),
        occlusionSampler: sampler(source.occlusionTexture),
        occlusionStrength: source.occlusionStrength,
        occlusionAffects: source.occlusionAffects,
        emissiveTexture: await textureFor(source.emissiveTexture),
        emissiveSampler: sampler(source.emissiveTexture),
        emissive: source.emissive,
        emissiveStrength:
            source.emissiveStrength * RenderMaterial.defaultEmissiveStrength,
        alphaMode: switch (source.alphaMode) {
          SurfaceAlphaMode.mask => MaterialAlphaMode.mask,
          SurfaceAlphaMode.blend => MaterialAlphaMode.blend,
          _ => MaterialAlphaMode.opaque,
        },
        alphaCutoff: source.alphaCutoff,
        doubleSided: source.doubleSided,
        extensions: source.extensions,
        physicalMaterial: source.physicalMaterial,
      );
    }

    final scene = Scene()
      ..add(
        LightNode(type: LightType.directional, name: 'key')
          ..intensity = 3.2 * LightNode.legacyUnit
          ..setLocalForward(Vector3(-0.5, -1.0, -0.6)),
      )
      ..add(
        LightNode(type: LightType.directional, name: 'fill')
          ..intensity = 1.1 * LightNode.legacyUnit
          ..setLocalForward(Vector3(0.7, -0.3, 0.8)),
      );
    final meshes = <DeviceMesh>[];
    final uploads = <MeshData, DeviceMesh>{};
    DeviceMesh upload(MeshData mesh) => uploads.putIfAbsent(mesh, () {
      final uploaded = DeviceMesh.upload(device, mesh, keepSourceData: false);
      meshes.add(uploaded);
      return uploaded;
    });

    final nodes = document.nodes;
    final skinnedSeen = <int>{};
    final morphedSeen = <int>{};
    Future<SceneNode> place(int index, Set<int> path) async {
      final model = nodes[index];
      final node = SceneNode(name: model.name)
        ..setPositionFrom(model.translation)
        ..setRotation(model.rotation)
        ..setScale(model.scale.x, model.scale.y, model.scale.z);
      for (final s in model.surfaces) {
        if (s < 0 || s >= document.surfaces.length) continue;
        final surface = document.surfaces[s];
        if (surface.mesh.vertexCount == 0) continue;
        final material = await materialAt(surface.materialIndex);
        if (surface.mesh.morphTargets.isNotEmpty && morphedSeen.add(s)) {
          warnings.add(
            'surfaces[$s] (${surface.name ?? 'unnamed'}) is morphed and is '
            'drawn in its base shape',
          );
        }
        if (surface.skinIndex != null) {
          // A skinned surface's vertices are in the skeleton's space, not the
          // node's: hung under the node it would be placed twice.
          if (skinnedSeen.add(s)) {
            warnings.add(
              'surfaces[$s] (${surface.name ?? 'unnamed'}) is skinned and '
              'stands in its bind pose',
            );
            scene.add(
              MeshNode(
                upload(surface.mesh.convertedTo(VertexLayout.standard)),
                material,
                name: surface.name,
              ),
            );
          }
          continue;
        }
        node.add(MeshNode(upload(surface.mesh), material, name: surface.name));
      }
      for (final child in model.children) {
        // A cycle in a hand-written file is drawn once, not forever.
        if (child < 0 || child >= nodes.length || path.contains(child)) {
          continue;
        }
        node.add(await place(child, <int>{...path, child}));
      }
      return node;
    }

    for (final root in document.roots) {
      scene.add(await place(root, <int>{root}));
    }
    if (scene.meshes.isEmpty) {
      warnings.add('the model draws nothing: it has no surface with vertices');
    }

    return ModelStudio._(
      device: device,
      width: width,
      height: height,
      background: background,
      warnings: List<String>.unmodifiable(warnings),
      renderer: Renderer.create(device: device),
      scene: scene,
      settings: RenderSettings(shadows: ShadowSettings(enabled: shadows)),
      meshes: meshes,
      textures: textures,
    );
  }

  /// The device the model is on. The caller's: [dispose] leaves it open.
  final GraphicsDevice device;

  /// Width of every picture, in pixels.
  final int width;

  /// Height of every picture, in pixels.
  final int height;

  /// What shows where the model does not.
  final LinearColor background;

  /// What the model asked for that a still does not draw, one sentence each.
  final List<String> warnings;

  final Renderer _renderer;
  final Scene _scene;
  final RenderSettings _settings;
  final List<DeviceMesh> _meshes;
  final List<TextureHandle> _textures;
  final Aabb3? _bounds;
  bool _disposed = false;

  /// The model from [yaw] round and [pitch] up, in radians, as RGBA bytes
  /// with straight alpha, top row first — what [encodeCompressedPng] writes.
  ///
  /// [yaw] nought looks at the model's front, down its `-Z`, and grows
  /// towards its right, the way `RenderProjectView` names its views; the
  /// default is the three-quarter view from above that `RenderProjectView
  /// .iso` is. The camera stands where the model's bounding sphere fills the
  /// narrower side of the frame with a margin, at the same distance from
  /// every angle, so a turntable does not breathe.
  Future<Uint8List> shoot({
    double yaw = math.pi / 4,
    double pitch = math.pi / 6,
  }) async {
    if (_disposed) throw StateError('this studio was disposed');
    final camera = CameraNode(name: 'studio');
    _place(camera, yaw: yaw, pitch: pitch);
    _scene.add(camera);
    final FrameResult frame;
    try {
      frame = _renderer.render(
        width: width,
        height: height,
        scene: _scene,
        views: <CameraView>[CameraView(camera: camera, clearColor: background)],
        settings: _settings,
      );
    } finally {
      _scene.remove(camera);
    }
    final pixels = await device.readback(frame.frame);
    return unpremultiplied(
      Uint8List.fromList(
        pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
      ),
    );
  }

  /// [shoot] as a PNG.
  Future<Uint8List> shootPng({
    double yaw = math.pi / 4,
    double pitch = math.pi / 6,
  }) async =>
      encodeCompressedPng(width, height, await shoot(yaw: yaw, pitch: pitch));

  /// [frames] pictures of the model turning once round, at [pitch], starting
  /// from [startYaw]: frame `i` is at `startYaw + i / frames` of a turn, so
  /// the last frame is one step short of the first and the loop has no
  /// repeated frame at its seam.
  Future<List<Uint8List>> turntable({
    int frames = 36,
    double pitch = math.pi / 9,
    double startYaw = 0.0,
  }) async {
    if (frames < 1) {
      throw ArgumentError.value(frames, 'frames', 'a turn needs a frame');
    }
    return <Uint8List>[
      for (var i = 0; i < frames; i++)
        await shoot(yaw: startYaw + 2 * math.pi * i / frames, pitch: pitch),
    ];
  }

  /// Gives back everything [open] put on the device — the meshes, the
  /// decoded textures and the renderer's own targets — and leaves the device
  /// itself to its owner. A second call does nothing.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final mesh in _meshes) {
      mesh.dispose();
    }
    for (final texture in _textures) {
      device.releaseTexture(texture);
    }
    _renderer.dispose();
  }

  void _place(CameraNode camera, {required double yaw, required double pitch}) {
    final box = _bounds;
    final center = box?.center ?? Vector3.zero();
    final radius = box == null
        ? 1.0
        : math.max(box.min.distanceTo(box.max) / 2, 1e-5);
    const fieldOfView = math.pi / 6;
    // The narrower of the two fields fits the sphere: a tall picture of a
    // wide chair would otherwise lose its arms off the sides.
    final aspect = width / height;
    final horizontal = 2 * math.atan(math.tan(fieldOfView / 2) * aspect);
    final distance =
        radius / math.sin(math.min(fieldOfView, horizontal) / 2) * 1.1;
    camera.projection = PerspectiveProjection(
      fieldOfView: fieldOfView,
      near: math.max(distance - radius * 1.5, distance * 0.01),
      far: distance + radius * 1.5,
    );
    final clamped = pitch.clamp(-math.pi / 2 + 0.01, math.pi / 2 - 0.01);
    final cosPitch = math.cos(clamped);
    camera
      ..setPosition(
        center.x + math.sin(yaw) * cosPitch * distance,
        center.y + math.sin(clamped) * distance,
        center.z + math.cos(yaw) * cosPitch * distance,
      )
      ..lookAt(center);
  }

  static Aabb3? _worldBounds(Iterable<MeshNode> nodes) {
    Aabb3? box;
    for (final node in nodes) {
      final world = Aabb3.copy(node.mesh.bounds)..transform(node.sceneMatrix);
      box = box == null ? world : (box..hull(world));
    }
    return box;
  }
}

/// [premultiplied] — RGBA bytes as `GraphicsDevice.readback` hands them,
/// colour already multiplied by alpha — with the multiplication undone, in
/// place, which is what a PNG holds. A pixel of alpha nought is left black.
Uint8List unpremultiplied(Uint8List premultiplied) {
  for (var i = 0; i + 3 < premultiplied.length; i += 4) {
    final a = premultiplied[i + 3];
    if (a == 255) continue;
    if (a == 0) {
      premultiplied[i] = premultiplied[i + 1] = premultiplied[i + 2] = 0;
      continue;
    }
    for (var c = 0; c < 3; c++) {
      premultiplied[i + c] = math.min(
        255,
        (premultiplied[i + c] * 255 + a ~/ 2) ~/ a,
      );
    }
  }
  return premultiplied;
}

/// [frames] — RGBA bytes [width] by [height] each, straight alpha, as
/// [ModelStudio.turntable] answers them — as one animated PNG that loops
/// for ever, each frame shown for [frameTime].
///
/// **APNG rather than a GIF or a video**: every browser a catalogue page
/// runs in plays it in an `<img>`, it keeps the eight bits of alpha a
/// thumbnail over a page needs, which a GIF's one bit does not, and a
/// reader that does not know the animation chunks shows the first frame,
/// which is still the product. Each frame replaces the last whole
/// (`APNG_BLEND_OP_SOURCE`), so a transparent background does not pile one
/// frame on another.
Uint8List encodeTurntable(
  List<Uint8List> frames, {
  required int width,
  required int height,
  Duration frameTime = const Duration(milliseconds: 83),
}) {
  if (frames.isEmpty) {
    throw ArgumentError.value(frames, 'frames', 'an animation needs a frame');
  }
  final out = BytesBuilder(copy: false)
    ..add(const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  var sequence = 0;
  void chunk(String type, List<int> data) {
    final typed = <int>[...type.codeUnits, ...data];
    out
      ..add(_u32(data.length))
      ..add(typed)
      ..add(_u32(_crc32(typed)));
  }

  // A delay of milliseconds over a thousand, which every reader takes; a
  // nought would mean "as fast as you can", which nobody asked for.
  final delay = math.max(1, frameTime.inMilliseconds).clamp(1, 65535);
  for (final (index, rgba) in frames.indexed) {
    if (rgba.length != width * height * 4) {
      throw ArgumentError(
        'frame $index is ${rgba.length} bytes; a $width×$height frame is '
        '${width * height * 4}',
      );
    }
    final png = _chunks(encodeCompressedPng(width, height, rgba));
    if (index == 0) {
      chunk('IHDR', png.ihdr);
      chunk('acTL', <int>[..._u32(frames.length), ..._u32(0)]);
    }
    chunk('fcTL', <int>[
      ..._u32(sequence++),
      ..._u32(width),
      ..._u32(height),
      ..._u32(0),
      ..._u32(0),
      ..._u16(delay),
      ..._u16(1000),
      0, // APNG_DISPOSE_OP_NONE
      0, // APNG_BLEND_OP_SOURCE
    ]);
    for (final data in png.idat) {
      if (index == 0) {
        chunk('IDAT', data);
      } else {
        chunk('fdAT', <int>[..._u32(sequence++), ...data]);
      }
    }
  }
  chunk('IEND', const <int>[]);
  return out.takeBytes();
}

/// The header and image data of a PNG [encodeCompressedPng] wrote.
({List<int> ihdr, List<Uint8List> idat}) _chunks(Uint8List png) {
  final view = ByteData.sublistView(png);
  List<int>? ihdr;
  final idat = <Uint8List>[];
  var at = 8;
  while (at + 8 <= png.length) {
    final length = view.getUint32(at);
    final type = String.fromCharCodes(png, at + 4, at + 8);
    final data = Uint8List.sublistView(png, at + 8, at + 8 + length);
    if (type == 'IHDR') ihdr = data;
    if (type == 'IDAT') idat.add(data);
    at += 12 + length;
  }
  if (ihdr == null) throw StateError('the encoder wrote a PNG with no header');
  return (ihdr: ihdr, idat: idat);
}

List<int> _u32(int v) => <int>[
  (v >> 24) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 8) & 0xFF,
  v & 0xFF,
];

List<int> _u16(int v) => <int>[(v >> 8) & 0xFF, v & 0xFF];

final Uint32List _crcTable = Uint32List.fromList(<int>[
  for (var n = 0; n < 256; n++)
    () {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      return c;
    }(),
]);

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
  }
  return crc ^ 0xFFFFFFFF;
}
