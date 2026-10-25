import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_level_scene/flutter3d_level_scene.dart'
    show meshDataOf;
import 'package:flutter3d_sim/flutter3d_sim.dart';

/// The level's ground, drawn in the editor while it is sculpted and painted.
///
/// **The editor drew no ground at all before**, because `LevelLoader` draws
/// brushes and a game draws its own terrain in its own material; a field
/// nobody can see is a field nobody can sculpt. So the ground is drawn here
/// in the terrain-layers material, its splat map bound as
/// `material_layer_mask`, so what a stroke paints is what the picture shows.
///
/// **The mesh covers the field with texture coordinates from nought to one**
/// both ways, as [TerrainLayerMask] covers it corner to corner: the mesh is
/// built at the origin with one texture repeat across its width, the depth's
/// coordinate stretched to match, and the node placed at the field's corner.
final class TerrainView {
  /// A view that uploads through [device].
  TerrainView(this.device);

  /// What meshes and the mask are uploaded through.
  final GraphicsDevice device;

  /// The ground's node, once [place] has put one in a scene.
  MeshNode? get node => _node;
  MeshNode? _node;

  TextureHandle? _mask;
  (int, int)? _maskSize;

  /// Puts [field] into [scene], painted by [mask] (layer nought everywhere
  /// when null). A field already drawn is replaced.
  void place(Scene scene, Heightfield field, TerrainLayerMask? mask) {
    final layers = mask ?? TerrainLayerMask(field.columns, field.rows);
    final texture = _maskFor(layers);
    final mesh = _mesh = DeviceMesh.upload(device, _meshDataOf(field));
    final node = MeshNode(
      mesh,
      RenderMaterial(
        name: 'editor terrain',
        lighting: LightingModel.terrainLayers,
        // The mask alone decides, not the height and slope rules: an author
        // painting snow on a valley floor means it.
        parameters: MaterialParameters.over(<String, Float32List>{
          'soften': Float32List.fromList(<double>[2.0, 0.08, 1.0, 0.0]),
        }),
        extraTextures: <String, TextureHandle>{'material_layer_mask': texture},
      ),
      name: 'terrain',
    )..setPosition(field.origin.x, 0.0, field.origin.z);
    scene.add(node);
    _node = node;
  }

  DeviceMesh? _mesh;

  /// Draws [field]'s heights as they are now: what a stroke calls once a
  /// frame while the pointer is down. The vertices are overwritten in place,
  /// so a stroke uploads no new mesh per frame.
  void heightsChanged(Heightfield field) {
    final mesh = _mesh;
    if (mesh == null || mesh.isDisposed) return;
    final data = _meshDataOf(field);
    if (data.vertices.length ~/ data.layout.floatsPerVertex !=
        mesh.vertexCount) {
      return;
    }
    mesh.overwriteVertices(device, 0, data.vertices.buffer.asByteData());
  }

  /// Uploads [mask] again after a dab of paint.
  void maskChanged(TerrainLayerMask mask) {
    final texture = _mask;
    if (texture == null || _maskSize != (mask.width, mask.height)) return;
    device.writeTexture(texture, mask.rgba.buffer.asByteData());
  }

  TextureHandle _maskFor(TerrainLayerMask mask) {
    final size = (mask.width, mask.height);
    final kept = _mask;
    if (kept != null && _maskSize == size) {
      device.writeTexture(kept, mask.rgba.buffer.asByteData());
      return kept;
    }
    _maskSize = size;
    return _mask = device.createTextureFromPixels(
      width: mask.width,
      height: mask.height,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: Uint8List.fromList(mask.rgba).buffer.asByteData(),
    );
  }

  /// [field]'s surface at the origin, its texture coordinates over the
  /// field from nought to one.
  MeshData _meshDataOf(Heightfield field) {
    final atOrigin = Heightfield(
      columns: field.columns,
      rows: field.rows,
      cellSize: field.cellSize,
      heights: field.copyOfSamples(),
    );
    final surface = const HeightfieldGeometry().build(
      atOrigin,
      material: 'terrain',
      metersPerTexture: field.width,
    );
    final stretch = field.depth == 0.0 ? 1.0 : field.width / field.depth;
    final uv = surface.texcoords;
    for (var i = 1; i < uv.length; i += 2) {
      uv[i] *= stretch;
    }
    return meshDataOf(surface);
  }
}
