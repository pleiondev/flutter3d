import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

import 'particle.dart';
import 'particle_system.dart';
import 'ribbon_trail.dart';

/// A [RibbonTrail] behind every live particle of a [ParticleSystem]:
/// sparks that streak, fireworks that leave lines, rain that falls as
/// strokes rather than dots.
///
/// **One trail a particle, for its whole life.** A particle is followed
/// from the step it is first seen to the step it dies; its trail then
/// stays where it was laid and fades over the trail's lifetime, as a spark's
/// streak does after the spark is out. A particle the pool hands out again
/// starts a trail of its own rather than drawing a line from where the last
/// one died.
///
/// **A fixed number of trails** ([maxTrails]), made once with [trail] and
/// reused: a particle born while every trail is busy goes without one and
/// is counted in [dropped], as the system drops a particle it has no room
/// for. [ParticleTrailsNode] draws them all as one mesh.
final class ParticleTrails {
  /// Trails for [system]'s particles, at most [maxTrails] at once, each
  /// made by [trail] (a white ribbon a few centimetres wide by default).
  ///
  /// When [tinted], a trail takes each point's colour from its particle's
  /// colour at the time, so a spark that cools from white to red leaves a
  /// streak that does the same.
  ParticleTrails({
    required this.system,
    this.maxTrails = 128,
    RibbonTrail Function()? trail,
    this.tinted = true,
  }) : trails = List<RibbonTrail>.unmodifiable(
         List<RibbonTrail>.generate(
           maxTrails,
           (_) => (trail ?? _defaultTrail)(),
         ),
       ) {
    if (maxTrails < 1) {
      throw ArgumentError.value(maxTrails, 'maxTrails', 'no room for one');
    }
    final capacity = trails.first.capacity;
    if (trails.any((t) => t.capacity != capacity)) {
      throw ArgumentError('every trail needs the same capacity');
    }
    _free.addAll(Iterable<int>.generate(maxTrails).toList().reversed);
  }

  static RibbonTrail _defaultTrail() =>
      RibbonTrail(capacity: 16, lifetimeSeconds: 0.3, width: 0.04);

  /// The system whose particles are followed.
  final ParticleSystem system;

  /// How many trails there are, busy or not.
  final int maxTrails;

  /// Whether a trail takes its particle's colour.
  final bool tinted;

  /// Every trail, by slot; one no particle has laid points in is empty.
  final List<RibbonTrail> trails;

  /// The slot each followed particle's trail is in, and the age it was
  /// last seen at.
  final Map<Particle, (int, double)> _following =
      Map<Particle, (int, double)>.identity();

  /// Slots whose particle died, fading out.
  final Set<int> _fading = <int>{};

  /// Slots with nothing in them, the next one taken last.
  final List<int> _free = <int>[];

  /// How many particles were followed by no trail since [resetDropped],
  /// because every trail was busy.
  int get dropped => _dropped;
  int _dropped = 0;

  /// Starts [dropped] from nought again.
  void resetDropped() => _dropped = 0;

  /// How many particles are followed now.
  int get following => _following.length;

  /// The trail behind [particle], or null when it has none.
  RibbonTrail? trailOf(Particle particle) => switch (_following[particle]) {
    (final slot, _) => trails[slot],
    null => null,
  };

  final Vector3 _head = Vector3.zero();

  /// Ages every trail by [dt] seconds, moves each live particle's trail to
  /// where the particle is now, and lets the trails of the particles that
  /// died fade: call it after the system's own `update`, each frame.
  void update(double dt) {
    for (final trail in trails) {
      trail.update(dt);
    }
    final seen = Set<Particle>.identity();
    for (var i = 0; i < system.aliveCount; i++) {
      final particle = system.aliveAt(i);
      seen.add(particle);
      final kept = switch (_following[particle]) {
        (final slot, final age) when particle.ageSeconds >= age => slot,
        // Younger than when last seen: it died and was born again between
        // two frames, and the old trail is the dead one's.
        (final slot, _) => _letGo(particle, slot),
        null => null,
      };
      final slot = kept ?? (_free.isEmpty ? null : _free.removeLast());
      if (slot == null) {
        _dropped++;
        continue;
      }
      _following[particle] = (slot, particle.ageSeconds);
      final rgba = particle.linearRgba;
      trails[slot].moveTo(
        _head..setFrom(particle.position),
        color: tinted ? LinearColor(rgba.x, rgba.y, rgba.z, rgba.w) : null,
      );
    }
    final died = _following.keys.where((p) => !seen.contains(p)).toList();
    for (final gone in died) {
      _letGo(gone, _following[gone]!.$1);
    }
    _fading.removeWhere((slot) {
      if (trails[slot].count > 0) return false;
      _free.add(slot);
      return true;
    });
  }

  /// Stops following [particle], leaving its trail in [slot] to fade; null
  /// for the caller's next slot.
  int? _letGo(Particle particle, int slot) {
    _following.remove(particle);
    _fading.add(slot);
    return null;
  }

  /// Lets go of every trail: a restart.
  void clear() {
    for (final trail in trails) {
      trail.clear();
    }
    _following.clear();
    _fading.clear();
    _free
      ..clear()
      ..addAll(Iterable<int>.generate(maxTrails).toList().reversed);
  }

  /// Floats every trail's vertices take in [writeVertices].
  int get floatsPerTrail =>
      trails.first.capacity * 2 * RibbonTrail.floatsPerVertex;

  /// Writes every trail's vertices into [out], slot after slot, turned to
  /// face [eye], and answers how many trails have points to draw. An empty
  /// trail is written as triangles of no area.
  int writeVertices(Float32List out, Vector3 eye) {
    final each = floatsPerTrail;
    var drawn = 0;
    for (var slot = 0; slot < maxTrails; slot++) {
      final view = Float32List.sublistView(out, slot * each, (slot + 1) * each);
      if (trails[slot].writeVertices(view, eye) > 1) drawn++;
    }
    return drawn;
  }

  /// The triangles of every trail, each slot's after the one before.
  Uint32List indices() {
    final capacity = trails.first.capacity;
    final one = RibbonTrail.indicesFor(capacity);
    final out = Uint32List(one.length * maxTrails);
    for (var slot = 0; slot < maxTrails; slot++) {
      final base = slot * capacity * 2;
      for (var i = 0; i < one.length; i++) {
        out[slot * one.length + i] = one[i] + base;
      }
    }
    return out;
  }
}

/// [ParticleTrails], drawn: one mesh with room for every trail, rewritten
/// in place each [update], in the material a [RibbonTrail] draws with.
///
/// The particles' positions are the system's scene space, so the node sits
/// at the scene's root with no transform of its own.
final class ParticleTrailsNode extends MeshNode {
  ParticleTrailsNode._(
    this._device,
    this.trails,
    DeviceMesh mesh,
    RenderMaterial material,
    this._vertices, {
    super.name,
  }) : super(mesh, material) {
    castsShadow = false;
  }

  /// A node drawing [trails] on [device], with [material] or the ribbon's
  /// own, additive unless [additive] is false: a streak is light.
  factory ParticleTrailsNode({
    required GraphicsDevice device,
    required ParticleTrails trails,
    RenderMaterial? material,
    bool additive = true,
    String? name,
  }) {
    final vertices = Float32List(trails.floatsPerTrail * trails.maxTrails);
    trails.writeVertices(vertices, Vector3.zero());
    final mesh = DeviceMesh.upload(
      device,
      MeshData(
        layout: VertexLayout.standard,
        vertices: Float32List.fromList(vertices),
        indices: trails.indices(),
      ),
    );
    return ParticleTrailsNode._(
      device,
      trails,
      mesh,
      material ?? RibbonTrail.material(additive: additive),
      vertices,
      name: name,
    );
  }

  final GraphicsDevice _device;
  final Float32List _vertices;

  /// The trails drawn.
  final ParticleTrails trails;

  /// Moves the trails on by [dt] seconds and rewrites the mesh turned
  /// towards [eye], the camera's position in scene space.
  void update(double dt, Vector3 eye) {
    trails.update(dt);
    refresh(eye);
  }

  /// Rewrites the mesh from the trails as they are, turned towards [eye].
  void refresh(Vector3 eye) {
    trails.writeVertices(_vertices, eye);
    (mesh as DeviceMesh).overwriteVertices(
      _device,
      0,
      ByteData.sublistView(_vertices),
    );
    markBoundsDirty();
  }

  final Aabb3 _bounds = Aabb3();

  /// Round every point drawn, widened by the trails' width.
  ///
  /// Live: the object's own cache, read-only by contract.
  @override
  Aabb3 get localBounds {
    final p = Vector3.zero();
    var any = false;
    for (final trail in trails.trails) {
      for (var i = 0; i < trail.count; i++) {
        trail.pointAt(i, p);
        if (!any) {
          _bounds.min.setFrom(p);
          _bounds.max.setFrom(p);
          any = true;
        } else {
          Vector3.min(_bounds.min, p, _bounds.min);
          Vector3.max(_bounds.max, p, _bounds.max);
        }
      }
    }
    if (!any) {
      _bounds.min.setZero();
      _bounds.max.setZero();
      return _bounds;
    }
    final pad = Vector3.all(trails.trails.first.width);
    _bounds.min.sub(pad);
    _bounds.max.add(pad);
    return _bounds;
  }
}
