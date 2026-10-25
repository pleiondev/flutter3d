/// Puts the running game's scene on the VM service as
/// `ext.flutter3d.scene.*`: its tree, one node's properties, and a change to
/// them — the inspector a tool, or an agent through the editor's MCP
/// server, reads and tunes a running scene with.
///
/// ## What a caller sees
///
/// * `tree` — the nodes under `root` (the scene's root when absent), each
///   with its `path`, `name`, `type`, `visible`, `childCount` and listed
///   `children`, down to `depth` levels.
/// * `node` — every property the inspector reads of the node `node` names.
/// * `set` — `values`, a JSON object of properties, written onto the node
///   `node` names, all or none; answers the node's properties after.
///
/// A node is named by its path from the scene's root (`0/2/1`) or by its
/// name; what each answer holds and what `set` writes is
/// `scene_inspection.dart`'s. No frame is captured: each answer reads the
/// scene as it stands between frames, and a write shows in the next one.
///
/// **Harmless where the VM service is off**, as the render extensions are:
/// the entries are added and nothing reads the scene until a tool asks.
library;

import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_plugin_api/internal.dart'
    show registerFlutter3dExtension;

import 'render_inspection.dart' show isRefusal;
import 'scene_inspection.dart';

/// Registers `ext.flutter3d.scene.*` against whatever [scene] answers at the
/// moment of each request — null while the game has no scene, which is
/// refused with that reason.
///
/// Calling it again replaces the getter rather than registering twice, as
/// `registerRenderExtensions` does; that function calls this one with its
/// own `scene` when it is given one, so a game that registered the render
/// extensions with its scene has the inspector as well.
void registerSceneExtensions(Scene? Function() scene) {
  _scene = scene;
  if (_registered) return;
  _registered = true;

  void answer(
    String verb,
    Set<String> answers,
    Map<String, Object?> Function(Scene scene, Map<String, String> parameters)
    ask,
  ) {
    registerFlutter3dExtension('ext.flutter3d.scene.$verb', (
      method,
      parameters,
    ) async {
      final current = _scene();
      if (current == null) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          'the game registered no scene; pass one to registerSceneExtensions '
          'or registerRenderExtensions',
        );
      }
      final result = ask(current, parameters);
      if (isRefusal(result)) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.invalidParams,
          result['refused']! as String,
        );
      }
      return developer.ServiceExtensionResponse.result(jsonEncode(result));
    }, answers: answers);
  }

  answer('tree', const <String>{'nodes', 'truncated', 'tree'}, sceneTree);
  const properties = <String>{
    'path',
    'name',
    'type',
    'visible',
    'position',
    'rotation',
    'scale',
    'worldPosition',
    'layerMask',
    'lightChannels',
    'childCount',
    'castsShadow',
    'material',
    'tint',
    'drawOrder',
    'frustumCulled',
    'bounds',
    'lightType',
    'color',
    'intensity',
    'range',
    'innerConeAngle',
    'outerConeAngle',
  };
  answer('node', properties, sceneNode);
  answer('set', properties, sceneSet);
}

bool _registered = false;
Scene? Function() _scene = () => null;
