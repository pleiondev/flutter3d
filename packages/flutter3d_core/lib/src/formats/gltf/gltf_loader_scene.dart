/// The scene walk: turns glTF's `nodes`/`meshes`/`scenes` into engine
/// [ModelNode]s and flattened [ModelSurface] instances.
///
/// **A part of `gltf_loader.dart`, not a file of its own**, and the reason is
/// sharing rather than size: `_decodeScene` calls `_decodeMesh`, which lives in
/// `gltf_loader_mesh.dart`, and every phase of the pipeline reads the same
/// private JSON helpers (`_mapList`, `_intList`, `_asInt`, ...) declared at the
/// bottom of `gltf_loader.dart`. Making any of that public just so two files
/// could see each other would widen `GltfLoader`'s surface for no reader's
/// benefit; a `part` keeps the phases in their own files without doing that.
part of 'gltf_loader.dart';

extension _GltfSceneWalk on GltfLoader {
  // ---------------------------------------------------------------- scene walk

  _SceneGraph _decodeScene(
    Map<String, Object?> json,
    GltfAccessorReader reader,
    List<String> warnings,
    int lightCount,
    int cameraCount,
    _VariantScope variantScope,
  ) {
    final nodes = _mapList(json['nodes']);
    final meshes = _mapList(json['meshes']);
    final scenes = _mapList(json['scenes']);

    // `scene` picks the default; if absent, the spec leaves the choice to the
    // viewer and scene 0 is the universal convention.
    final sceneIndex = _asInt(json['scene']) ?? 0;
    List<int> roots;
    var sceneExtensionData = const <String, Object?>{};
    if (sceneIndex >= 0 && sceneIndex < scenes.length) {
      roots = _intList(scenes[sceneIndex]['nodes']);
      sceneExtensionData = _extensionDataOf(scenes[sceneIndex]);
    } else if (scenes.isNotEmpty) {
      roots = _intList(scenes.first['nodes']);
      sceneExtensionData = _extensionDataOf(scenes.first);
    } else {
      // No scenes at all: draw every mesh-bearing node so the file is not
      // silently empty.
      roots = <int>[for (var i = 0; i < nodes.length; i++) i];
      if (nodes.isNotEmpty) {
        warnings.add('No scenes defined; treating all nodes as roots.');
      }
    }

    // Meshes are decoded once and reused: a node graph may reference the same
    // mesh many times, and re-decoding it per node would multiply both work and
    // memory.
    final meshCache = <int, List<_DecodedPrimitive>>{};
    final splatCache = <int, List<_DecodedSplat>>{};
    final splats = <ModelSplat>[];
    final lineCache = <int, List<_DecodedLines>>{};
    final lines = <ModelLines>[];
    final instances = <ModelSurface>[];
    final onPath = <int>{};

    // Index-aligned with the glTF `nodes` array, because that is what animation
    // channels address. Every node is kept, including the transform-only ones:
    // those are precisely the ones an animation moves.
    final modelNodes = <ModelNode>[
      for (var i = 0; i < nodes.length; i++)
        _modelNodeFrom(
          nodes[i],
          i,
          lightCount,
          cameraCount,
          warnings,
          _instancesOf(nodes[i], i, reader, warnings),
        ),
    ];

    void visit(int nodeIndex, Matrix4 parentTransform) {
      if (nodeIndex < 0 || nodeIndex >= nodes.length) {
        warnings.add('Node index $nodeIndex is out of range; skipped.');
        return;
      }
      // A malformed file can make the hierarchy cyclic. Without this the walk
      // recurses until the stack dies.
      if (!onPath.add(nodeIndex)) {
        warnings.add('Node $nodeIndex forms a cycle; subtree skipped.');
        return;
      }

      final node = nodes[nodeIndex];
      // Typed, because `Matrix4.operator*` in vector_math is declared to take
      // and return `dynamic` — so without this the world transform is an
      // untyped value and every `world.determinant()` below it is a call
      // nothing checks.
      final Matrix4 world = parentTransform * _localTransform(node);

      final skinIndex = _asInt(node['skin']);
      final meshIndex = _asInt(node['mesh']);
      if (meshIndex != null && meshIndex >= 0 && meshIndex < meshes.length) {
        final primitives = meshCache.putIfAbsent(
          meshIndex,
          () => _decodeMesh(
            meshes[meshIndex],
            meshIndex,
            reader,
            warnings,
            variantScope,
          ),
        );
        // A mirroring transform reverses on-screen winding, so record it here
        // rather than making the renderer recompute the determinant per draw.
        final mirrored = world.determinant() < 0.0;
        final nodeName = node['name'];
        // glTF puts default weights on the mesh and lets the node that draws it
        // override them, so a node that says nothing wears the mesh's mood.
        final weights = node.containsKey('weights')
            ? _doubleList(node['weights'])
            : _doubleList(meshes[meshIndex]['weights']);

        for (final primitive in primitives) {
          modelNodes[nodeIndex].surfaces.add(instances.length);
          instances.add(
            ModelSurface(
              name: nodeName is String ? nodeName : null,
              mesh: primitive.mesh,
              // A skinned surface's vertices are already in the skin's own
              // space, so the node transform must NOT be baked in — the joints
              // place it. Baking it applies the node's placement twice, which
              // looks like a model launched away from its skeleton.
              transform: skinIndex == null ? world.clone() : Matrix4.identity(),
              materialIndex: primitive.materialIndex,
              skinIndex: skinIndex,
              flipWinding: skinIndex == null && mirrored,
              morphWeights: weights,
              authoredAttributes: primitive.authoredAttributes,
              meshName: primitive.meshName,
              variantMaterials: primitive.variantMaterials,
              extensionData: primitive.extensionData,
              meshExtensionData: primitive.meshExtensionData,
            ),
          );
        }

        // Splats follow the node, not the skin: the extension places them by
        // the node's global transform and says nothing of joints.
        for (final _DecodedSplat(:cloud, :colorSpace) in splatCache.putIfAbsent(
          meshIndex,
          () =>
              _decodeMeshSplats(meshes[meshIndex], meshIndex, reader, warnings),
        )) {
          splats.add(
            ModelSplat(
              node: nodeIndex,
              cloud: cloud,
              colorSpace: colorSpace,
              transform: world.clone(),
              meshIndex: meshIndex,
            ),
          );
        }

        // Lines and points follow the node as splats do: glTF skins
        // triangles' vertices, and a line primitive under a skin is placed by
        // its node.
        for (final decoded in lineCache.putIfAbsent(
          meshIndex,
          () =>
              _decodeMeshLines(meshes[meshIndex], meshIndex, reader, warnings),
        )) {
          lines.add(
            ModelLines(
              node: nodeIndex,
              positions: decoded.positions,
              indices: decoded.indices,
              colors: decoded.colors,
              points: decoded.points,
              materialIndex: decoded.materialIndex,
              transform: world.clone(),
              meshIndex: meshIndex,
            ),
          );
        }
      }

      // `MSFT_lod`: alternate, lower-detail *nodes* rather than an alternate
      // surface list on this one — this package's own document shape wants
      // the latter (`ModelNode.lods`, `ModelLod.surfaceIndices`), so each
      // sibling's own mesh is decoded here, at the base node's own place in
      // the walk, and folded into a `ModelLod` rather than left to become a
      // `ModelNode` of its own that nothing would ever draw. The sibling is
      // NOT visited through `children`/`roots` — same reasoning as the
      // writer's own: a level lives only inside `lods` once decoded.
      final nodeExtensionsForLod = node['extensions'];
      if (nodeExtensionsForLod is Map) {
        final lodBlock = nodeExtensionsForLod['MSFT_lod'];
        if (lodBlock is Map) {
          final ids = _intList(lodBlock['ids']);
          final extras = node['extras'];
          final coverage = extras is Map
              ? _doubleList(extras['MSFT_screencoverage'])
              : const <double>[];
          for (var levelIndex = 0; levelIndex < ids.length; levelIndex++) {
            final siblingIndex = ids[levelIndex];
            if (siblingIndex < 0 || siblingIndex >= nodes.length) {
              warnings.add(
                'Node $nodeIndex names MSFT_lod sibling $siblingIndex, out '
                'of range; that level skipped.',
              );
              continue;
            }
            final siblingMeshIndex = _asInt(nodes[siblingIndex]['mesh']);
            if (siblingMeshIndex == null ||
                siblingMeshIndex < 0 ||
                siblingMeshIndex >= meshes.length) {
              continue;
            }
            final siblingPrimitives = meshCache.putIfAbsent(
              siblingMeshIndex,
              () => _decodeMesh(
                meshes[siblingMeshIndex],
                siblingMeshIndex,
                reader,
                warnings,
                variantScope,
              ),
            );
            final surfaceIndices = <int>[];
            for (final primitive in siblingPrimitives) {
              surfaceIndices.add(instances.length);
              instances.add(
                ModelSurface(
                  mesh: primitive.mesh,
                  // The level replaces the base node's own surfaces at the
                  // same placement, so it draws with the base node's own
                  // world transform — not the (identity, per this writer)
                  // sibling node's, which nothing here walks to on its own.
                  transform: world.clone(),
                  materialIndex: primitive.materialIndex,
                  authoredAttributes: primitive.authoredAttributes,
                  meshName: primitive.meshName,
                  variantMaterials: primitive.variantMaterials,
                  extensionData: primitive.extensionData,
                  meshExtensionData: primitive.meshExtensionData,
                ),
              );
            }
            modelNodes[nodeIndex].lods.add(
              ModelLod(
                surfaceIndices: surfaceIndices,
                maxScreenFraction: levelIndex < coverage.length
                    ? coverage[levelIndex]
                    : 0.0,
              ),
            );
          }
        }
      }

      for (final child in _intList(node['children'])) {
        visit(child, world);
      }
      onPath.remove(nodeIndex);
    }

    for (final root in roots) {
      visit(root, Matrix4.identity());
    }
    return _SceneGraph(
      surfaces: instances,
      nodes: modelNodes,
      roots: roots.where((i) => i >= 0 && i < modelNodes.length).toList(),
      splats: splats,
      lines: lines,
      sceneExtensionData: sceneExtensionData,
    );
  }

  /// One glTF node as a [ModelNode], with its transform kept as TRS.
  ///
  /// A `matrix` node is decomposed, which loses shear — a trade-off worth
  /// making, because shear in authored assets is vanishingly rare. TRS is what the scene graph stores and what animation interpolates,
  /// so keeping a matrix here would only move the decomposition later.
  ModelNode _modelNodeFrom(
    Map<String, Object?> node,
    int nodeIndex,
    int lightCount,
    int cameraCount,
    List<String> warnings,
    List<Matrix4> instances,
  ) {
    final name = node['name'];
    final translation = Vector3.zero();
    final rotation = Quaternion.identity();
    final scale = Vector3(1.0, 1.0, 1.0);

    final matrix = node['matrix'];
    if (matrix is List && matrix.length == 16) {
      _localTransform(node).decompose(translation, rotation, scale);
    } else {
      final t = _vec3(node['translation']);
      if (t != null) translation.setFrom(t);
      final s = _vec3(node['scale']);
      if (s != null) scale.setFrom(s);
      final r = node['rotation'];
      if (r is List && r.length == 4) {
        rotation
          ..setValues(
            _asDouble(r[0]) ?? 0.0,
            _asDouble(r[1]) ?? 0.0,
            _asDouble(r[2]) ?? 0.0,
            _asDouble(r[3]) ?? 1.0,
          )
          ..normalize();
      }
    }

    var cameraIndex = _asInt(node['camera']);
    if (cameraIndex != null &&
        (cameraIndex < 0 || cameraIndex >= cameraCount)) {
      warnings.add(
        'Node $nodeIndex names camera $cameraIndex, out of range; ignored.',
      );
      cameraIndex = null;
    }

    // `node.extensions.KHR_lights_punctual.light` — distinct from the
    // document-level `extensions.KHR_lights_punctual.lights` array
    // `_decodeLights` reads; this is only which of those a node points at.
    int? lightIndex;
    final nodeExtensions = node['extensions'];
    if (nodeExtensions is Map) {
      final block = nodeExtensions['KHR_lights_punctual'];
      if (block is Map) {
        lightIndex = _asInt(block['light']);
      }
    }
    if (lightIndex != null && (lightIndex < 0 || lightIndex >= lightCount)) {
      warnings.add(
        'Node $nodeIndex names light $lightIndex, out of range; ignored.',
      );
      lightIndex = null;
    }

    return ModelNode(
      name: name is String ? name : null,
      translation: translation,
      rotation: rotation,
      scale: scale,
      children: _intList(node['children']),
      extras: _extrasOf(node),
      lightIndex: lightIndex,
      cameraIndex: cameraIndex,
      extensionData: _extensionDataOf(node),
      instances: instances,
    );
  }

  /// The copies `EXT_mesh_gpu_instancing` draws [node]'s mesh as, each a
  /// placement in the node's own space; empty for a node without the block,
  /// and for one whose block a reader could not trust, after saying why.
  ///
  /// **One copy, said, rather than a guess.** The extension's accessors
  /// must agree on how many copies there are; a file where they do not, or
  /// one naming an accessor that is not there, loads the node once with a
  /// warning, which is what a viewer without the extension would draw.
  /// `TRANSLATION`, `ROTATION` and `SCALE` are read, each defaulting to the
  /// identity where absent; an attribute of the file's own (`_ID`, `_COLOR`)
  /// is named in a warning, and a writer does not write it back.
  List<Matrix4> _instancesOf(
    Map<String, Object?> node,
    int nodeIndex,
    GltfAccessorReader reader,
    List<String> warnings,
  ) {
    const name = 'EXT_mesh_gpu_instancing';
    final block = switch (node['extensions']) {
      final Map<Object?, Object?> extensions => extensions[name],
      _ => null,
    };
    if (block == null) return const <Matrix4>[];
    final attributes = block is Map ? block['attributes'] : null;
    if (attributes is! Map || attributes.isEmpty) {
      warnings.add('Node $nodeIndex has an $name block with no attributes.');
      return const <Matrix4>[];
    }
    if (node['mesh'] == null) {
      warnings.add('Node $nodeIndex has $name but no mesh; nothing to copy.');
      return const <Matrix4>[];
    }
    for (final key in attributes.keys) {
      if (key is String && key.startsWith('_')) {
        warnings.add(
          'Node $nodeIndex: the instance attribute $key is not read; its '
          'copies are placed without it.',
        );
      }
    }
    final read = <String, Float32List>{};
    int? count;
    for (final (key, width) in const <(String, int)>[
      ('TRANSLATION', 3),
      ('ROTATION', 4),
      ('SCALE', 3),
    ]) {
      final accessor = _asInt(attributes[key]);
      if (accessor == null) continue;
      final Float32List floats;
      try {
        floats = reader.readAsFloats(accessor);
      } on GltfFormatException catch (e) {
        warnings.add(
          'Node $nodeIndex: $name $key cannot be read ($e); one copy drawn.',
        );
        return const <Matrix4>[];
      }
      final copies = floats.length ~/ width;
      if (floats.length != copies * width ||
          (count != null && copies != count)) {
        warnings.add(
          'Node $nodeIndex: $name $key has ${floats.length} values, not '
          '$width for each of ${count ?? copies} copies; one copy drawn.',
        );
        return const <Matrix4>[];
      }
      count = copies;
      read[key] = floats;
    }
    if (count == null || count == 0) {
      warnings.add('Node $nodeIndex: $name names no copies; one copy drawn.');
      return const <Matrix4>[];
    }
    final t = read['TRANSLATION'];
    final r = read['ROTATION'];
    final s = read['SCALE'];
    return <Matrix4>[
      for (var i = 0; i < count; i++)
        Matrix4.compose(
          t == null
              ? Vector3.zero()
              : Vector3(t[i * 3], t[i * 3 + 1], t[i * 3 + 2]),
          r == null
              ? Quaternion.identity()
              : Quaternion(
                  r[i * 4],
                  r[i * 4 + 1],
                  r[i * 4 + 2],
                  r[i * 4 + 3],
                ).normalized(),
          s == null
              ? Vector3(1.0, 1.0, 1.0)
              : Vector3(s[i * 3], s[i * 3 + 1], s[i * 3 + 2]),
        ),
    ];
  }

  /// Node-local transform: either an explicit matrix or a TRS triple, never
  /// both per the spec.
  Matrix4 _localTransform(Map<String, Object?> node) {
    final matrix = node['matrix'];
    if (matrix is List && matrix.length == 16) {
      // glTF stores matrices column-major, which is also vector_math's storage
      // order, so the values go straight in.
      final storage = Float32List(16);
      for (var i = 0; i < 16; i++) {
        storage[i] = _asDouble(matrix[i]) ?? 0.0;
      }
      return Matrix4.fromFloat32List(storage);
    }

    final translation = _vec3(node['translation']) ?? Vector3.zero();
    final scale = _vec3(node['scale']) ?? Vector3(1.0, 1.0, 1.0);
    final rotationList = node['rotation'];
    // glTF quaternions are stored xyzw; Quaternion(x, y, z, w) matches.
    final rotation = rotationList is List && rotationList.length == 4
        ? Quaternion(
            _asDouble(rotationList[0]) ?? 0.0,
            _asDouble(rotationList[1]) ?? 0.0,
            _asDouble(rotationList[2]) ?? 0.0,
            _asDouble(rotationList[3]) ?? 1.0,
          )
        : Quaternion.identity();

    return Matrix4.compose(translation, rotation.normalized(), scale);
  }
}

/// The scene walk's two outputs: the flattened surfaces and the hierarchy they
/// came from.
final class _SceneGraph {
  const _SceneGraph({
    required this.surfaces,
    required this.nodes,
    required this.roots,
    required this.splats,
    this.lines = const <ModelLines>[],
    this.sceneExtensionData = const <String, Object?>{},
  });

  /// The walked scene's `extensions` object.
  final Map<String, Object?> sceneExtensionData;

  final List<ModelSurface> surfaces;

  /// `KHR_gaussian_splatting` primitives, one per node that draws one.
  final List<ModelSplat> splats;

  /// Line and point primitives, one per node that draws one.
  final List<ModelLines> lines;

  /// Index-aligned with the file's `nodes` array.
  final List<ModelNode> nodes;

  final List<int> roots;
}
