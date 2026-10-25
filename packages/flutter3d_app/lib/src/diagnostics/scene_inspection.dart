/// The answers `ext.flutter3d.scene.*` gives: the running game's scene tree,
/// one node's properties, and a change to them.
///
/// **The live scene, not a copy drawn for the tool.** The render extensions
/// say what the GPU did with the frame; these say what the frame was made
/// of — which nodes there are, where each one is, what it is lit by — and
/// let a tool move a light or hide a mesh in the game that is running, the
/// way a person tunes a scene with an inspector beside it.
///
/// **Functions from a scene and a parameter map to a JSON map**, as
/// `render_inspection.dart`'s are, so the decisions — how a node is named,
/// what an unknown property is told, that a bad value changes nothing —
/// are tested without a VM. A refusal is an answer (`{"refused": "..."}`)
/// naming what was asked and what would work.
///
/// ## Naming a node
///
/// By its path from `Scene.root`, child indices joined by `/` (`0/2/1`; the
/// empty path is the root), which every node of [sceneTree] carries; or by
/// its name, the first in a depth-first walk with it. A path names one node
/// even where names repeat, and stays good until the tree above it changes.
library;

import 'dart:convert';

import 'package:flutter3d/flutter3d.dart';

import 'render_inspection.dart' show refusal;

/// The deepest [sceneTree] goes unless `depth` says otherwise.
const int sceneTreeDefaultDepth = 16;

/// The most nodes one [sceneTree] answer lists; past it the answer says
/// `truncated` and a caller asks again under a deeper `root`.
const int sceneTreeMaxNodes = 4000;

/// `tree`: the scene's nodes from `root` (a node, as the library says; the
/// scene's root when absent), each with its `path`, `name`, `type`,
/// `visible` and `children`, down to `depth` levels (16 by default).
///
/// A node below the depth, or past [sceneTreeMaxNodes], is counted in its
/// parent's `childCount` but not listed; `truncated` says whether any was.
Map<String, Object?> sceneTree(Scene scene, Map<String, String> parameters) {
  final at = _find(scene, parameters['root'] ?? '');
  if (at == null) return _unknown(parameters['root']!);
  final depth = switch (parameters['depth']) {
    null => sceneTreeDefaultDepth,
    final text => int.tryParse(text) ?? -1,
  };
  if (depth < 0) {
    return refusal('depth is a whole number of levels, 0 for the node alone');
  }
  var listed = 0;
  var truncated = false;
  Map<String, Object?> describe(SceneNode node, String path, int left) {
    listed++;
    final children = node.children;
    final shown = <Map<String, Object?>>[];
    for (final (index, child) in children.indexed) {
      if (left == 0 || listed >= sceneTreeMaxNodes) {
        truncated = true;
        break;
      }
      shown.add(
        describe(child, path.isEmpty ? '$index' : '$path/$index', left - 1),
      );
    }
    return <String, Object?>{
      'path': path,
      'name': node.name,
      'type': _typeOf(node),
      'visible': node.isVisible,
      'childCount': children.length,
      'children': shown,
    };
  }

  final tree = describe(at.$1, at.$2, depth);
  return <String, Object?>{
    'nodes': listed,
    'truncated': truncated,
    'tree': tree,
  };
}

/// `node`: every property the inspector reads of the node `node` names —
/// see [sceneNodeProperties].
Map<String, Object?> sceneNode(Scene scene, Map<String, String> parameters) {
  final name = parameters['node'];
  if (name == null) return refusal(_nodeTakes);
  final at = _find(scene, name);
  if (at == null) return _unknown(name);
  return sceneNodeProperties(at.$1, path: at.$2);
}

/// What the inspector says of [node], found at [path]: its `path`, `name`,
/// `type`, `visible`, `position`, `rotation` (a quaternion, x y z w),
/// `scale`, `worldPosition`, `layerMask`, `lightChannels` and
/// `childCount`; for a mesh its `material`, `tint`, `castsShadow`,
/// `drawOrder`, `frustumCulled` and scene-space `bounds`; for a light its
/// `lightType`, `color`, `intensity`, `range`, `castsShadow` and cone
/// angles. Which of them [sceneSet] writes is [sceneWritable].
Map<String, Object?> sceneNodeProperties(SceneNode node, {String? path}) {
  final world = node.worldPosition;
  final rotation = node.readRotation();
  return <String, Object?>{
    'path': ?path,
    'name': node.name,
    'type': _typeOf(node),
    'visible': node.isVisible,
    'position': _vector(node.readPosition()),
    'rotation': <double>[rotation.x, rotation.y, rotation.z, rotation.w],
    'scale': _vector(node.readScale()),
    'worldPosition': <double>[world.x, world.y, world.z],
    'layerMask': node.layerMask,
    'lightChannels': node.lightChannels,
    'childCount': node.children.length,
    'castsShadow': ?switch (node) {
      final MeshNode mesh => mesh.castsShadow,
      final LightNode light => light.castsShadow,
      _ => null,
    },
    if (node is MeshNode) ...<String, Object?>{
      'material': node.material.name,
      'tint': _color(node.tint),
      'drawOrder': node.drawOrder,
      'frustumCulled': node.frustumCulled,
      'bounds': <String, Object?>{
        'min': _vector(node.sceneBounds.min),
        'max': _vector(node.sceneBounds.max),
      },
    },
    if (node is LightNode) ...<String, Object?>{
      'lightType': node.type.name,
      'color': _color(node.color),
      'intensity': node.intensity,
      'range': node.range,
      'innerConeAngle': node.innerConeAngle,
      'outerConeAngle': node.outerConeAngle,
    },
  };
}

/// The properties [sceneSet] writes, by the kind of node that has them:
/// every node's under `node`, a mesh's under `mesh`, a light's under
/// `light`.
const Map<String, List<String>> sceneWritable = <String, List<String>>{
  'node': <String>[
    'name',
    'visible',
    'position',
    'rotation',
    'scale',
    'layerMask',
    'lightChannels',
  ],
  'mesh': <String>['tint', 'castsShadow', 'drawOrder', 'frustumCulled'],
  'light': <String>[
    'color',
    'intensity',
    'range',
    'castsShadow',
    'innerConeAngle',
    'outerConeAngle',
  ],
};

/// `set`: writes `values`, a JSON object of properties, onto the node
/// `node` names, and answers its properties after, as [sceneNode] does.
///
/// **All or nothing.** Every value is read before any is written, so a
/// call with one bad value changes nothing and says which value it was.
/// `position` and `scale` are three numbers (`scale` one number as well,
/// for a uniform scale), `rotation` a quaternion of four, x y z w, which
/// is normalised; a colour is three or four linear numbers; `name` is text
/// or null.
Map<String, Object?> sceneSet(Scene scene, Map<String, String> parameters) {
  final name = parameters['node'];
  if (name == null) return refusal(_nodeTakes);
  final at = _find(scene, name);
  if (at == null) return _unknown(name);
  final node = at.$1;
  final Object? decoded;
  try {
    decoded = jsonDecode(parameters['values'] ?? '');
  } on FormatException {
    return refusal(
      'values is a JSON object of properties, such as '
      '{"position": [0, 1, 0], "visible": false}',
    );
  }
  if (decoded is! Map<String, Object?> || decoded.isEmpty) {
    return refusal(
      'values is a JSON object of at least one property, such as '
      '{"position": [0, 1, 0]}',
    );
  }
  final writable = <String>{
    ...?sceneWritable['node'],
    if (node is MeshNode) ...?sceneWritable['mesh'],
    if (node is LightNode) ...?sceneWritable['light'],
  };
  final writes = <void Function()>[];
  for (final MapEntry(key: property, :value) in decoded.entries) {
    if (!writable.contains(property)) {
      return refusal(
        '"$property" is not a property a ${_typeOf(node)} writes; it writes '
        '${(writable.toList()..sort()).join(', ')}',
      );
    }
    final write = _writer(node, property, value);
    if (write == null) {
      return refusal(
        '"$property" cannot be ${jsonEncode(value)}: '
        '${_shapeOf[property] ?? 'see the node\'s own answer for its shape'}',
      );
    }
    writes.add(write);
  }
  for (final write in writes) {
    write();
  }
  return sceneNodeProperties(node, path: at.$2);
}

/// What each property's value looks like, for a refusal.
const Map<String, String> _shapeOf = <String, String>{
  'name': 'text, or null',
  'visible': 'true or false',
  'position': 'three numbers',
  'rotation': 'a quaternion of four numbers, x y z w, not all zero',
  'scale': 'one number or three',
  'layerMask': 'a whole number',
  'lightChannels': 'a whole number',
  'tint': 'three or four numbers, a linear colour',
  'color': 'three or four numbers, a linear colour',
  'castsShadow': 'true or false',
  'drawOrder': 'a whole number',
  'frustumCulled': 'true or false',
  'intensity': 'a number, zero or more',
  'range': 'a number, zero or more',
  'innerConeAngle': 'an angle in radians, zero or more',
  'outerConeAngle': 'an angle in radians, zero or more',
};

/// The write of [value] to [property] of [node], or null when [value] is
/// not that property's shape. Nothing is written until it is called.
void Function()? _writer(SceneNode node, String property, Object? value) {
  final numbers = switch (value) {
    final List<Object?> list when list.every((e) => e is num) => <double>[
      for (final e in list) (e! as num).toDouble(),
    ],
    _ => null,
  };
  final number = value is num && value.isFinite ? value.toDouble() : null;
  final whole = value is int ? value : null;
  final flag = value is bool ? value : null;
  final color = switch (numbers) {
    [final r, final g, final b] => LinearColor(r, g, b),
    [final r, final g, final b, final a] => LinearColor(r, g, b, a),
    _ => null,
  };
  final positive = number != null && number >= 0 ? number : null;
  return switch ((property, node)) {
    ('name', _) when value == null || value is String =>
      () => node.name = value as String?,
    ('visible', _) when flag != null => () => node.isVisible = flag,
    ('position', _) when numbers?.length == 3 => () => node.setPosition(
      numbers![0],
      numbers[1],
      numbers[2],
    ),
    ('rotation', _)
        when numbers?.length == 4 && numbers!.any((e) => e != 0.0) =>
      () => node.setRotation(
        Quaternion(numbers[0], numbers[1], numbers[2], numbers[3])..normalize(),
      ),
    ('scale', _) when number != null => () => node.setUniformScale(number),
    ('scale', _) when numbers?.length == 3 => () => node.setScale(
      numbers![0],
      numbers[1],
      numbers[2],
    ),
    ('layerMask', _) when whole != null => () => node.layerMask = whole,
    ('lightChannels', _) when whole != null => () => node.lightChannels = whole,
    ('tint', final MeshNode mesh) when color != null => () => mesh.tint = color,
    ('castsShadow', final MeshNode mesh) when flag != null =>
      () => mesh.castsShadow = flag,
    ('drawOrder', final MeshNode mesh) when whole != null =>
      () => mesh.drawOrder = whole,
    ('frustumCulled', final MeshNode mesh) when flag != null =>
      () => mesh.frustumCulled = flag,
    ('color', final LightNode light) when color != null =>
      () => light.color = color,
    ('intensity', final LightNode light) when positive != null =>
      () => light.intensity = positive,
    ('range', final LightNode light) when positive != null =>
      () => light.range = positive,
    ('castsShadow', final LightNode light) when flag != null =>
      () => light.castsShadow = flag,
    ('innerConeAngle', final LightNode light) when positive != null =>
      () => light.innerConeAngle = positive,
    ('outerConeAngle', final LightNode light) when positive != null =>
      () => light.outerConeAngle = positive,
    _ => null,
  };
}

const String _nodeTakes =
    'node names a node: its path from the scene\'s root, child indices '
    'joined by / as tree gives it, or its name';

Map<String, Object?> _unknown(String name) => refusal(
  'no node is "$name": name one by its path from tree (0/2/1, the empty '
  'path for the root) or by its name',
);

final RegExp _pathPattern = RegExp(r'^(\d+(/\d+)*)?$');

/// The node [name] names and its path, or null when none does.
(SceneNode, String)? _find(Scene scene, String name) {
  if (_pathPattern.hasMatch(name)) {
    var at = scene.root;
    for (final step in name.isEmpty ? const <String>[] : name.split('/')) {
      final index = int.parse(step);
      if (index >= at.children.length) return null;
      at = at.children[index];
    }
    return (at, name);
  }
  // By name: the first in a depth-first walk, with the path it was met at.
  (SceneNode, String)? walk(SceneNode node, String path) {
    if (node.name == name) return (node, path);
    for (final (index, child) in node.children.indexed) {
      if (walk(child, path.isEmpty ? '$index' : '$path/$index')
          case final found?) {
        return found;
      }
    }
    return null;
  }

  return walk(scene.root, '');
}

String _typeOf(SceneNode node) => switch (node) {
  MeshNode() => 'MeshNode',
  LightNode() => 'LightNode',
  CameraNode() => 'CameraNode',
  _ => node.runtimeType.toString(),
};

List<double> _vector(Vector3 v) => <double>[v.x, v.y, v.z];

List<double> _color(LinearColor c) => <double>[c.r, c.g, c.b, c.a];
