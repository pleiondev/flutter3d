/// The cross-backend parity probe: one frame drawn by the game's renderer
/// and again by the software reference rasteriser, with what they disagree
/// about — the debug command `ext.flutter3d.render.parity`, the editor's
/// `render.parity` tool and the bundle a bug report carries.
///
/// **What it answers.** "This looks wrong on the phone" is a report about a
/// backend or about the scene, and nobody can tell which from one picture.
/// The software rasteriser is the engine's reference: every stage is a Dart
/// transcription a debugger steps through, and its goldens are held to
/// zero. So the probe draws the same scene, views and settings on it and
/// puts the two frames side by side with a picture of where they part. A
/// frame that agrees says the scene is wrong; one that disagrees in a patch
/// names the backend and, through the capture beside it, the pass.
///
/// **The same scene, not a copy of it.** Rebuilding the game's scene on a
/// second device would mean knowing every kind of node a game can hold.
/// Instead each mesh is uploaded to the software device from the vertices
/// its `DeviceMesh` keeps, each texture read back from the GPU and uploaded
/// beside it, and the scene's own nodes are pointed at the copies for the
/// one software render — synchronously, so no game frame falls between —
/// and pointed back before anything else runs. What cannot be copied (a
/// mesh that kept no vertices, a material with textures of its own kind,
/// the environment cube) is left out of the software frame and named in
/// [ParityReport.notMirrored], because a difference it causes is the probe's
/// and not the backend's.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';

import 'render_inspection.dart' show refusal;

/// What the probe draws: [scene] through [views] into a [width] by [height]
/// frame with [settings] — the arguments the game hands `Renderer.render`.
final class ParityFrame {
  /// The frame the game draws, as it draws it.
  const ParityFrame({
    required this.scene,
    required this.views,
    required this.width,
    required this.height,
    this.settings = const RenderSettings(),
  });

  /// The scene drawn on both devices.
  final Scene scene;

  /// The views it is drawn through.
  final List<CameraView> views;

  /// Width of the frame in pixels.
  final int width;

  /// Height of the frame in pixels.
  final int height;

  /// The settings both frames are drawn with.
  final RenderSettings settings;
}

/// One frame on two devices, and what they disagree about.
final class ParityReport {
  /// A report of [gpu] against [cpu], both RGBA [width] by [height].
  const ParityReport({
    required this.width,
    required this.height,
    required this.backend,
    required this.backendName,
    required this.gpu,
    required this.cpu,
    required this.difference,
    required this.differing,
    required this.worstChannel,
    this.notMirrored = const <String>[],
    this.cpuRefused,
    this.capture,
  });

  /// Width of both frames in pixels.
  final int width;

  /// Height of both frames in pixels.
  final int height;

  /// The game's backend, as `GraphicsDevice.backendId` names it: compared
  /// against `BackendId.webgl` and the others, never as free text.
  final BackendId backend;

  /// The game's backend as its device names itself to a person
  /// (`GraphicsDevice.backendName`, "WebGL2"), for a report's heading.
  final String backendName;

  /// The game renderer's frame: RGBA, premultiplied, top row first.
  final Uint8List gpu;

  /// The software reference's frame, the same layout. All zeros when
  /// [cpuRefused] says why it could not be drawn.
  final Uint8List cpu;

  /// [differenceImage] of [cpu] against [gpu]: red where they disagree.
  final Uint8List difference;

  /// How many pixels disagree past the probe's threshold — the count
  /// `compareFrames` gives.
  final int differing;

  /// The largest single-channel distance anywhere in the two frames.
  final int worstChannel;

  /// How many pixels each frame has.
  int get pixels => width * height;

  /// The share of pixels that disagree, in percent.
  double get percent => pixels == 0 ? 0.0 : 100.0 * differing / pixels;

  /// What the software frame left out, one sentence each.
  final List<String> notMirrored;

  /// Why the software frame could not be drawn, or null when it was.
  final String? cpuRefused;

  /// The game renderer's frame recorded pass by pass, when it was asked for.
  final FrameCapture? capture;

  /// What a bug-report bundle says in `format`.
  static const String fileFormat = 'f3d.parityReport';

  /// The layout [toJson] writes.
  static const int fileVersion = 1;

  /// The numbers alone, for a tool's answer: no pictures.
  Map<String, Object?> summary() => <String, Object?>{
    'width': width,
    'height': height,
    'backend': backend.name,
    'backendName': backendName,
    'differing': differing,
    'pixels': pixels,
    'percent': percent,
    'worstChannel': worstChannel,
    'notMirrored': notMirrored,
    'cpuRefused': cpuRefused,
  };

  /// The bundle a bug report attaches: [summary], the three frames as
  /// base64 PNGs (`gpu`, `cpu`, `difference`), [notes] when given, and the
  /// capture under `capture` with a thumbnail of each pass's images.
  Map<String, Object?> toJson({String? notes}) => <String, Object?>{
    'format': fileFormat,
    'version': fileVersion,
    'generator': 'flutter3d',
    ...summary(),
    'notes': ?notes,
    'gpu': base64Encode(encodePng(_straight(gpu), width, height)),
    'cpu': base64Encode(encodePng(_straight(cpu), width, height)),
    'difference': base64Encode(encodePng(difference, width, height)),
    'capture': ?capture?.toJson(),
  };

  @override
  String toString() =>
      'ParityReport($backend ${width}x$height: $differing differ, worst '
      'channel $worstChannel'
      '${notMirrored.isEmpty ? '' : ', ${notMirrored.length} not mirrored'}'
      '${cpuRefused == null ? '' : ', software refused: $cpuRefused'})';
}

/// What [probeParity] asks its `reference` for: a device to draw the
/// software frame on, [width] by [height] pixels.
///
/// **One object, so the probe can ask more later** — a format, a colour
/// space, a sample count, the features the game's device has — without a
/// second signature; a factory written against 1.0 reads the fields it
/// knows. The probe makes it, so its constructor is the engine's.
final class ParityReferenceRequest {
  const ParityReferenceRequest._({required this.width, required this.height});

  /// Width of the frame the reference draws, in pixels.
  final int width;

  /// Height of the frame the reference draws, in pixels.
  final int height;

  @override
  String toString() => 'ParityReferenceRequest(${width}x$height)';
}

/// [frame] drawn by [renderer] and by a fresh software renderer on a
/// device [reference] makes for the [ParityReferenceRequest] it is handed
/// (a [CpuDevice] with the built-in stages unless given), compared at
/// [channel] steps.
///
/// **The game renderer draws one extra frame** for the probe, outside its
/// own loop, so a temporal step's history moves on by one; the probe is a
/// debugging command and says so. The software frame is that renderer's
/// first, so a temporal step there starts from nothing: an image that
/// differs only along moving edges under TAA is that, not a backend.
///
/// With [capture], the game renderer's frame is recorded pass by pass as
/// well, for the bundle.
Future<ParityReport> probeParity(
  Renderer renderer,
  ParityFrame frame, {
  GraphicsDevice Function(ParityReferenceRequest request)? reference,
  bool capture = false,
  int channel = 8,
}) async {
  final gpuDevice = renderer.device;
  final captured = capture ? renderer.captureNextFrame(draws: true) : null;
  final drawn = renderer.render(
    width: frame.width,
    height: frame.height,
    scene: frame.scene,
    views: frame.views,
    settings: frame.settings,
  );
  final gpu = _bytes(await gpuDevice.readback(drawn.frame));
  final recorded = await captured;

  final cpuDevice =
      reference?.call(
        ParityReferenceRequest._(width: frame.width, height: frame.height),
      ) ??
      CpuDevice(
        width: frame.width,
        height: frame.height,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
  final notMirrored = <String>[];
  final mirror = _Mirror(gpuDevice, cpuDevice, notMirrored);
  Uint8List cpu;
  String? refused;
  try {
    await mirror.readTextures(frame.scene);
    final software = Renderer.create(device: cpuDevice);
    try {
      final result = mirror.swapped(
        frame.scene,
        () => software.render(
          width: frame.width,
          height: frame.height,
          scene: frame.scene,
          views: frame.views,
          settings: frame.settings,
        ),
      );
      cpu = _bytes(await cpuDevice.readback(result.frame));
    } finally {
      software.dispose();
    }
  } on Object catch (error) {
    refused = '$error';
    cpu = Uint8List(gpu.length);
  } finally {
    mirror.release();
    if (reference == null) cpuDevice.dispose();
  }

  final compared = compareFrames(cpu, gpu, channel: channel);
  return ParityReport(
    width: frame.width,
    height: frame.height,
    backend: gpuDevice.backendId,
    backendName: gpuDevice.backendName,
    gpu: gpu,
    cpu: cpu,
    difference: differenceImage(cpu, gpu, channel: channel),
    differing: compared.differing,
    worstChannel: compared.worstChannel,
    notMirrored: List<String>.unmodifiable(notMirrored),
    cpuRefused: refused,
    capture: recorded,
  );
}

Uint8List _bytes(ByteData data) => Uint8List.fromList(
  data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
);

/// [premultiplied] with the multiplication undone, in a copy, for a PNG.
Uint8List _straight(Uint8List premultiplied) {
  final out = Uint8List.fromList(premultiplied);
  for (var i = 0; i + 3 < out.length; i += 4) {
    final a = out[i + 3];
    if (a == 255 || a == 0) continue;
    for (var c = 0; c < 3; c++) {
      out[i + c] = ((out[i + c] * 255 + a ~/ 2) ~/ a).clamp(0, 255);
    }
  }
  return out;
}

/// The software device's copies of one scene's meshes and textures, and
/// the swap that points the scene at them for one render.
final class _Mirror {
  _Mirror(this.gpu, this.cpu, this.notMirrored);

  final GraphicsDevice gpu;
  final GraphicsDevice cpu;
  final List<String> notMirrored;

  final Map<TextureHandle, TextureHandle?> _textures =
      Map<TextureHandle, TextureHandle?>.identity();
  final Map<MeshGeometry, DeviceMesh?> _meshes =
      Map<MeshGeometry, DeviceMesh?>.identity();

  /// Reads back every texture a mesh's material samples, before the swap:
  /// a readback is asynchronous, and the swap must not be.
  Future<void> readTextures(Scene scene) async {
    for (final node in scene.meshes) {
      for (final texture in _texturesOf(node.material)) {
        if (_textures.containsKey(texture)) continue;
        _textures[texture] = null;
        try {
          final pixels = await gpu.readback(texture);
          final copy = cpu.createTextureFromPixels(
            width: texture.width,
            height: texture.height,
            format: switch (texture.format) {
              TextureFormat.r8g8b8a8UNormIntSRGB ||
              TextureFormat.b8g8r8a8UNormIntSRGB =>
                TextureFormat.r8g8b8a8UNormIntSRGB,
              _ => TextureFormat.r8g8b8a8UNormInt,
            },
            pixels: pixels,
          );
          _textures[texture] = TextureColorSpace.assign(
            copy,
            TextureColorSpace.of(texture),
          );
        } on Object catch (error) {
          notMirrored.add(
            'a ${texture.width}×${texture.height} ${texture.format.name} '
            'texture of material "${node.material.name ?? 'unnamed'}" could '
            'not be read back ($error); the software frame draws without it',
          );
        }
      }
    }
  }

  /// [render] with every mirrored mesh, material texture and the scene's
  /// environment pointed at the software copies, and everything that could
  /// not be mirrored hidden; all of it put back before this returns.
  T swapped<T>(Scene scene, T Function() render) {
    final meshes = <(MeshNode, MeshGeometry)>[];
    final hidden = <SceneNode>[];
    final materials = <RenderMaterial, _Maps>{};
    final environment = scene.environment;
    try {
      if (environment != null) {
        notMirrored.add(
          'the scene\'s environment cube is not copied; the software frame '
          'is lit by the flat ambient',
        );
        scene.environment = null;
      }
      for (final node in scene.meshes.toList()) {
        if (!node.isVisible) continue;
        final copy = _meshFor(node);
        if (copy == null || node.material.extraTextures.isNotEmpty) {
          if (node.material.extraTextures.isNotEmpty) {
            notMirrored.add(
              '"${node.name ?? 'a mesh'}": its material binds textures of its '
              'own kind, which are not copied; left out of the software frame',
            );
          }
          node.isVisible = false;
          hidden.add(node);
          continue;
        }
        meshes.add((node, node.mesh));
        node.mesh = copy;
        materials.putIfAbsent(node.material, () {
          final kept = _Maps.of(node.material);
          kept
              .mapped((t) => t == null ? null : _textures[t])
              .applyTo(node.material);
          return kept;
        });
      }
      return render();
    } finally {
      for (final (node, mesh) in meshes) {
        node.mesh = mesh;
      }
      for (final node in hidden) {
        node.isVisible = true;
      }
      for (final MapEntry(key: material, value: kept) in materials.entries) {
        kept.applyTo(material);
      }
      scene.environment = environment;
    }
  }

  DeviceMesh? _meshFor(MeshNode node) => _meshes.putIfAbsent(node.mesh, () {
    final mesh = node.mesh;
    final source = mesh is DeviceMesh ? mesh.source : null;
    if (source == null) {
      notMirrored.add(
        '"${node.name ?? 'a mesh'}": its geometry kept no vertices on the CPU '
        '(${mesh is DeviceMesh ? 'keepSourceData: false' : mesh.runtimeType}); '
        'left out of the software frame',
      );
      return null;
    }
    return DeviceMesh.upload(cpu, source, keepSourceData: false);
  });

  /// Gives back every copy made on the software device.
  void release() {
    for (final mesh in _meshes.values) {
      mesh?.dispose();
    }
    for (final texture in _textures.values) {
      if (texture != null) cpu.releaseTexture(texture);
    }
  }

  static Iterable<TextureHandle> _texturesOf(RenderMaterial m) =>
      <TextureHandle>[
        ?m.albedo,
        ?m.normal,
        ?m.metallicRoughness,
        ?m.occlusion,
        ?m.emissiveTexture,
        ?m.lightmap,
        ?m.coatMap,
        ?m.sheenMap,
      ];
}

/// A material's eight texture slots, kept to be put back.
final class _Maps {
  const _Maps(this.slots);

  _Maps.of(RenderMaterial m)
    : slots = <TextureHandle?>[
        m.albedo,
        m.normal,
        m.metallicRoughness,
        m.occlusion,
        m.emissiveTexture,
        m.lightmap,
        m.coatMap,
        m.sheenMap,
      ];

  final List<TextureHandle?> slots;

  _Maps mapped(TextureHandle? Function(TextureHandle?) to) =>
      _Maps(<TextureHandle?>[for (final s in slots) to(s)]);

  void applyTo(RenderMaterial m) {
    m
      ..albedo = slots[0]
      ..normal = slots[1]
      ..metallicRoughness = slots[2]
      ..occlusion = slots[3]
      ..emissiveTexture = slots[4]
      ..lightmap = slots[5]
      ..coatMap = slots[6]
      ..sheenMap = slots[7];
  }
}

/// `parity`'s answer: [frame] probed on [renderer] as [parameters] ask —
/// `capture` (`true` to record the game's frame pass by pass into the
/// bundle), `notes` (free text written into it), `channel` (the threshold,
/// eight steps unless given) — as `{"bundle": ParityReport.toJson}`, or a
/// refusal saying what is missing.
Future<Map<String, Object?>> renderParity(
  Renderer? renderer,
  ParityFrame? frame,
  Map<String, String> parameters,
) async {
  if (renderer == null) {
    return refusal(
      'the game has no renderer yet; ask again once it is drawing',
    );
  }
  if (frame == null) {
    return refusal(
      'the game has not said what it draws: pass parityFrame to '
      'registerRenderExtensions, answering its scene, views, size and '
      'settings',
    );
  }
  final channel = switch (parameters['channel']) {
    null => 8,
    final given => int.tryParse(given),
  };
  if (channel == null || channel < 0 || channel > 255) {
    return refusal(
      'channel is how many steps a channel may differ by, 0 to 255; leave '
      'it out for 8',
    );
  }
  final report = await probeParity(
    renderer,
    frame,
    capture: parameters['capture'] == 'true',
    channel: channel,
  );
  return <String, Object?>{'bundle': report.toJson(notes: parameters['notes'])};
}
