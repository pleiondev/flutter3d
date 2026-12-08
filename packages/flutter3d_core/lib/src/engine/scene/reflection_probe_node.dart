// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show DeviceFeature, GraphicsDevice;
import 'package:vector_math/vector_math.dart' as vm;

import 'mesh_node.dart';
import 'scene.dart';
import 'scene_node.dart';

/// The room a [ReflectionProbeNode] stands in, as a box — `F1`: what its
/// reflections are projected onto, and the volume it lights and blends
/// across.
///
/// **Box projection.** A cube captured at one point and read by direction
/// alone puts every wall at infinity: a floor near the door reflects the
/// wall behind the probe, not the one behind itself. With a box, the
/// reflected ray is followed from the fragment to the box's wall and the
/// cube is read towards that point, so the walls stay where they are as
/// the eye and the surface move. The box should hug the room's walls; a box
/// smaller than the room pulls the reflection in, a larger one pushes it
/// out towards the bare cube.
///
/// **Blend volume.** A mesh whose bounds centre is inside the box takes
/// this probe instead of the nearest by [ReflectionProbeNode.radius]. Within
/// [blendDistance] of the box's walls the probe's weight falls to nought,
/// and a mesh in two boxes' bands takes both, mixed by weight, so walking
/// through a doorway crosses from one room's reflection to the next instead
/// of snapping. Where the boxes overlap without bands the smaller box wins,
/// an alcove over the hall it opens off.
///
/// In the probe's own frame: [center] is from the probe's position, and the
/// box turns with the probe about the vertical. A tilt is not kept; a room
/// stands on its floor.
final class ProbeBox {
  /// A box of [size] around [center], fading over [blendDistance] inside
  /// its walls.
  ///
  /// Asserts a size above nought on every axis and a blend distance of
  /// nought or more.
  ProbeBox({
    required vm.Vector3 size,
    vm.Vector3? center,
    this.blendDistance = 0.0,
  }) : size = vm.Vector3.copy(size),
       center = center == null ? vm.Vector3.zero() : vm.Vector3.copy(center),
       assert(
         size.x > 0.0 && size.y > 0.0 && size.z > 0.0,
         'a box needs room on every axis',
       ),
       assert(blendDistance >= 0.0, 'a blend cannot reach outside the box');

  /// The box's extent along the probe's own axes, in metres. A copy;
  /// changing it changes the box.
  final vm.Vector3 size;

  /// The box's centre relative to the probe, in the probe's own frame, in
  /// metres: a probe hung at head height in a room whose box sits on the
  /// floor. A copy; changing it changes the box.
  final vm.Vector3 center;

  /// How far inside the walls the probe's weight falls from one to nought,
  /// in metres. Nought is a hard edge.
  final double blendDistance;

  /// How much of [ReflectionProbeNode]'s light a point at [local] takes, in
  /// the box's frame (from its centre, along its axes): one deep inside,
  /// falling to nought over [blendDistance] towards the walls, nought
  /// outside.
  double weightAt(vm.Vector3 local) {
    final inside = math.min(
      size.x * 0.5 - local.x.abs(),
      math.min(size.y * 0.5 - local.y.abs(), size.z * 0.5 - local.z.abs()),
    );
    if (inside < 0.0) return 0.0;
    if (blendDistance <= 0.0) return 1.0;
    return math.min(1.0, inside / blendDistance);
  }

  /// The box's volume, in cubic metres: what decides between two boxes that
  /// both hold a point fully.
  double get volume => size.x * size.y * size.z;
}

/// A point the scene is reflected from.
///
/// A probe is the scene seen from where this node sits, drawn into the six
/// faces of a cube and convolved down a chain of roughness levels, so that a
/// physical material near it reflects the room it is in rather than a sky it
/// cannot see. It is a node because *where* is the whole of what it says: a
/// probe parented to a car goes where the car goes, and a probe placed in a
/// room stays in it.
///
/// **One per object, the nearest, unless a box says otherwise.** A lit mesh
/// takes the probe nearest its bounds' centre among those whose [radius]
/// reaches it, and falls back to the scene's environment when none does. A
/// probe with a [box] instead lights what stands in the box, projects its
/// reflections onto the box's walls, and blends with a neighbour's across
/// the box's [ProbeBox.blendDistance] — see [ProbeBox].
///
/// Two ways of keeping one current, chosen by [refreshFaceEveryFrame]:
///
///  * **Off**, the default: the six faces are captured together on the first
///    frame the probe is seen and then kept, until [invalidate] says the scene
///    around it changed. What a dungeon wants — one per room at load.
///  * **On**: one face is re-captured every frame, so the cube is six frames
///    behind at worst and the cost per frame is one view of the scene plus
///    the filter. What a car wants — its body reflects the track going past.
///
/// The convolution runs whenever a face was drawn, on every backend that can
/// draw into a mip level — see `GraphicsDevice.supportsRenderToMip`. A device
/// that cannot is not given a probe at all, and the material reads what it
/// read before.
final class ReflectionProbeNode extends SceneNode {
  /// A probe of 64-pixel faces with four levels, refreshed once rather than
  /// every frame.
  ///
  /// Asserts a face of at least four pixels, at least one level,
  /// `0 < near < far` and an intensity of nought or more.
  ReflectionProbeNode({
    this.radius = 0.0,
    this.intensity = 1.0,
    this.faceSize = 64,
    this.levels = 4,
    this.refreshFaceEveryFrame = false,
    this.near = 0.05,
    this.far = 200.0,
    this.box,
    super.name,
  }) : assert(faceSize >= 4, 'a face needs room for a chain below it'),
       assert(levels >= 1, 'a probe with no levels reflects one roughness'),
       assert(near > 0.0 && far > near, 'expected 0 < near < far'),
       assert(intensity >= 0.0, 'a probe cannot take light away');

  /// How far a mesh may be from this probe and still reflect it, measured to
  /// the mesh's bounds centre. Zero reaches everything.
  /// In metres. Not read while there is a [box], which says where the probe
  /// reaches instead.
  double radius;

  /// The room this probe stands in: its reflections projected onto the
  /// box's walls, and the volume it lights and blends across. Null, the
  /// default, is a probe read by direction alone and reaching [radius], as
  /// before boxes.
  ProbeBox? box;

  /// The weight this probe's light has at [scenePoint] (scene space): what
  /// [ProbeBox.weightAt] says in the box's frame, or null without a [box].
  ///
  /// The renderer's own question, asked of each mesh's bounds centre.
  double? boxWeightAt(vm.Vector3 scenePoint) {
    final box = this.box;
    if (box == null) return null;
    final m = sceneMatrix.storage;
    final turn = boxTurn;
    final c = math.cos(turn);
    final s = math.sin(turn);
    // The box's centre, the probe's position plus its offset turned.
    final cx = m[12] + c * box.center.x + s * box.center.z;
    final cy = m[13] + box.center.y;
    final cz = m[14] - s * box.center.x + c * box.center.z;
    final px = scenePoint.x - cx;
    final pz = scenePoint.z - cz;
    return box.weightAt(
      vm.Vector3(c * px - s * pz, scenePoint.y - cy, s * px + c * pz),
    );
  }

  /// The probe's turn about +Y in scene space, in radians: the one turn a
  /// [box] follows. Read off where the probe's own x axis points.
  double get boxTurn {
    final m = sceneMatrix.storage;
    return math.atan2(-m[2], m[0]);
  }

  /// How strongly what this probe captured lights the surfaces that read it.
  ///
  /// One is the room as it was drawn. **Its own knob, not the scene's
  /// ambient strength**, and the difference is what a dark room shows: a sky
  /// environment stands in for indirect light and shares
  /// `Scene.ambientIntensity` with the flat ambient, so a scene that dims
  /// one dims both; a probe is that light *measured* — the torch-lit walls
  /// at the strength the frame drew them — and a crypt whose ambient is six
  /// per cent would reflect its walls at six per cent, which is a room nobody
  /// can see. Where a probe is read the flat ambient is not, so the two never
  /// add.
  double intensity;

  /// The edge of each face in pixels; the sharpest reflection this can hold.
  ///
  /// Sixty-four is enough for a car body and a mirror ball at the sizes the
  /// games draw them, and keeps a runtime probe at a fraction of a frame:
  /// six faces of sixty-four at four levels is under a megabyte of HDR.
  final int faceSize;

  /// How many convolved levels follow the base; the last is the roughest and
  /// doubles as the diffuse term, as `EnvironmentMap.diffuseLevel` says.
  final int levels;

  /// Whether one face is re-captured each frame, or all six once and kept.
  final bool refreshFaceEveryFrame;

  /// Where each face's view begins. Whatever is nearer than this is not in
  /// the reflection — which is one way to keep a probe's own object out of it.
  final double near;

  /// Where each face's view ends, in metres.
  final double far;

  /// Meshes never drawn into this probe.
  ///
  /// A probe inside a car body would otherwise capture the inside of the car,
  /// and a mirror ball would reflect itself. Named per probe rather than as a
  /// flag on the mesh, because the same mesh is rightly in every *other*
  /// probe's view.
  final Set<MeshNode> excluded = <MeshNode>{};

  /// Says a kept probe no longer shows the scene around it.
  ///
  /// For a probe that is not [refreshFaceEveryFrame]: the six faces are
  /// re-captured on the next frame. A counter rather than a flag, for the
  /// reason `Scene.staticShadowGeneration` is one — the renderer compares
  /// against what it last drew, so nothing has to be cleared at the right
  /// moment.
  void invalidate() => _generation++;

  /// Bumped by [invalidate]; a renderer redraws the probe when it differs
  /// from the one it last drew at.
  int get generation => _generation;
  int _generation = 0;

  /// Whether every face stands at the current generation.
  ///
  /// False until the renderer has drawn all six, and false again from
  /// [invalidate] until it has drawn them again. What a level holds its
  /// visibility culling for: a kept probe is captured on the first frame it
  /// is seen, and a culler that had already hidden every room but the
  /// player's would leave the probe a picture of walls with nothing beyond
  /// them.
  bool get isCaptured => _capturedGeneration == _generation;
  int _capturedGeneration = -1;

  /// Records that the renderer has drawn every face at the current
  /// generation. The renderer's to call, after a capture.
  void markCaptured() => _capturedGeneration = _generation;

  /// Whether [device] can build a probe at all: a cube a pass can aim at one
  /// face of, and a level below the base it can aim at too.
  ///
  /// The renderer's own test for building one, shared so that whoever waits
  /// on [isCaptured] can tell "not yet" from "never" — on flutter_gpu over
  /// OpenGL ES no probe is drawn, and a level that held its culling for one
  /// would hold it for the whole run.
  static bool supportedOn(GraphicsDevice device) =>
      device.features.has(DeviceFeature.cubeTextures) &&
      device.features.has(DeviceFeature.renderToMipLevel);

  @override
  void onAttachedToScene(Scene scene) => scene.registerProbe(this);

  @override
  void onDetachedFromScene(Scene scene) => scene.unregisterProbe(this);
}
