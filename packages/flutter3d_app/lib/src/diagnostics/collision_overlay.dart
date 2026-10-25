import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';

/// The collision world drawn over the scene: every collider as its shape,
/// and every contact the last step found as a cross and its normal.
///
/// **What a hit that seems to miss is checked against.** A collider has no
/// mesh, so the only way to see one was to build a mesh for it; this draws
/// each where the physics holds it, coloured by what it is — level
/// geometry, a moving or a sleeping body, a trigger
/// ([ColliderColors]) — and turned with its body when the body rotates.
///
/// **Read-only.** It reads the world's colliders and the dynamics' last
/// contacts and changes neither, so switching it on cannot change a run.
///
/// A box, a sphere and a capsule are drawn as themselves; a wedge, ground
/// and a shape of a game's own as the box that bounds them. Positions are
/// taken from the collision world's origin to the scene's, so the overlay
/// stays on the scene after either shifts.
///
/// ```dart
/// final overlay = CollisionOverlay(level.collision, dynamics: dynamics);
/// renderer.addDebugLines(overlay.draw);
/// ```
final class CollisionOverlay {
  /// An overlay over [world]; with [dynamics], its bodies' turns and sleep
  /// and its contacts as well.
  CollisionOverlay(
    this.world, {
    this.dynamics,
    this.colliders = true,
    this.contacts = true,
  });

  /// The colliders drawn; read, never written.
  final CollisionWorld world;

  /// What steps [world]'s bodies, for their orientation, whether they
  /// sleep, and the contacts of the last step; null draws every collider
  /// unturned and no contact.
  final RigidDynamics? dynamics;

  /// Whether the colliders are drawn.
  bool colliders;

  /// Whether the last step's contacts are drawn.
  bool contacts;

  /// Draws, into [lines], what [colliders] and [contacts] ask for.
  void draw(DebugDraw lines) {
    // Where the collision world's float32 zero is, in the scene's space.
    final shift = world.origin.relativeTo(lines.origin);
    final offset = Vector3(shift.x, shift.y, shift.z);
    if (colliders) {
      for (final collider in <Collider>[...world.statics, ...world.movers]) {
        _drawCollider(lines, collider, offset);
      }
    }
    final stepping = dynamics;
    if (contacts && stepping != null) {
      for (final contact in stepping.contacts) {
        if (contact.phase == ContactPhase.end) continue;
        lines.addContact(contact.point..add(offset), contact.normal);
      }
    }
  }

  void _drawCollider(DebugDraw lines, Collider collider, Vector3 offset) {
    final body = dynamics?.bodyOf(collider);
    final color = switch (collider.kind) {
      ColliderKind.trigger => ColliderColors.trigger,
      _ when body != null && body.isAsleep => ColliderColors.sleeping,
      ColliderKind.static when body == null => ColliderColors.solid,
      _ => ColliderColors.moving,
    };
    final center = collider.position.clone()..add(offset);
    final rotation = body != null && body.rotates ? body.orientation : null;
    switch (collider.shape) {
      case final CollisionBox box:
        lines.addOrientedBox(
          center,
          box.halfExtents,
          color,
          rotation: rotation,
        );
      case final CollisionSphere sphere:
        lines.addSphere(center, sphere.radius, color, segments: 16);
      case final CollisionCapsule capsule:
        lines.addCapsule(
          center,
          capsule.radius,
          capsule.halfHeight,
          color,
          rotation: rotation,
        );
      case final shape:
        lines.addOrientedBox(
          center,
          shape.boundsHalfExtents,
          color,
          rotation: rotation,
        );
    }
  }
}
