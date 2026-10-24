/// The C surface of `native/src/lib.rs`, one `@Native` per function, found
/// in the code asset the build hook gives this library. Every pointer is
/// the caller's; nothing here keeps one past the call.
///
/// Each binds the function of the same name in `native/src/lib.rs`, where
/// its arguments and its answer are documented once.
// ignore_for_file: public_member_api_docs
library;

import 'dart:ffi';

/// An opaque Rapier world.
final class RapierWorldRef extends Opaque {}

@Native<Int32 Function()>(symbol: 'f3dr_version', isLeaf: true)
external int f3drVersion();

@Native<Pointer<RapierWorldRef> Function()>(symbol: 'f3dr_world_new')
external Pointer<RapierWorldRef> f3drWorldNew();

@Native<Void Function(Pointer<RapierWorldRef>)>(symbol: 'f3dr_world_free')
external void f3drWorldFree(Pointer<RapierWorldRef> w);

@Native<Void Function(Pointer<RapierWorldRef>, Double, Double, Double)>(
  symbol: 'f3dr_world_set_gravity',
  isLeaf: true,
)
external void f3drWorldSetGravity(
  Pointer<RapierWorldRef> w,
  double x,
  double y,
  double z,
);

@Native<Void Function(Pointer<RapierWorldRef>, Int32)>(
  symbol: 'f3dr_world_set_iterations',
  isLeaf: true,
)
external void f3drWorldSetIterations(Pointer<RapierWorldRef> w, int n);

@Native<Void Function(Pointer<RapierWorldRef>, Double)>(
  symbol: 'f3dr_world_step',
)
external void f3drWorldStep(Pointer<RapierWorldRef> w, double dt);

@Native<
  Int32 Function(
    Pointer<RapierWorldRef>,
    Int32,
    Int32,
    Double,
    Double,
    Double,
    Pointer<Double>,
    Int32,
    Pointer<Double>,
    Pointer<Double>,
    Double,
    Pointer<Double>,
    Int32,
    Uint32,
    Uint32,
  )
>(symbol: 'f3dr_body_add')
external int f3drBodyAdd(
  Pointer<RapierWorldRef> w,
  int kind,
  int shape,
  double a,
  double b,
  double c,
  Pointer<Double> points,
  int count,
  Pointer<Double> p,
  Pointer<Double> q,
  double mass,
  Pointer<Double> inertia,
  int rotates,
  int layer,
  int mask,
);

@Native<Void Function(Pointer<RapierWorldRef>, Int32)>(
  symbol: 'f3dr_body_remove',
)
external void f3drBodyRemove(Pointer<RapierWorldRef> w, int id);

@Native<Int32 Function(Pointer<RapierWorldRef>, Int32, Int32)>(
  symbol: 'f3dr_body_set_type',
  isLeaf: true,
)
external int f3drBodySetType(Pointer<RapierWorldRef> w, int id, int kind);

@Native<
  Void Function(
    Pointer<RapierWorldRef>,
    Int32,
    Double,
    Double,
    Int32,
    Int32,
    Int32,
  )
>(symbol: 'f3dr_body_set_surface', isLeaf: true)
external void f3drBodySetSurface(
  Pointer<RapierWorldRef> w,
  int id,
  double friction,
  double restitution,
  int frictionRule,
  int restitutionRule,
  int kind,
);

@Native<Void Function(Pointer<RapierWorldRef>, Int32, Uint32, Uint32)>(
  symbol: 'f3dr_body_set_filter',
  isLeaf: true,
)
external void f3drBodySetFilter(
  Pointer<RapierWorldRef> w,
  int id,
  int layer,
  int mask,
);

@Native<Void Function(Pointer<RapierWorldRef>, Int32, Double, Double)>(
  symbol: 'f3dr_body_set_damping',
  isLeaf: true,
)
external void f3drBodySetDamping(
  Pointer<RapierWorldRef> w,
  int id,
  double linear,
  double angular,
);

@Native<
  Void Function(
    Pointer<RapierWorldRef>,
    Int32,
    Pointer<Double>,
    Pointer<Double>,
  )
>(symbol: 'f3dr_body_set_pose', isLeaf: true)
external void f3drBodySetPose(
  Pointer<RapierWorldRef> w,
  int id,
  Pointer<Double> p,
  Pointer<Double> q,
);

@Native<
  Void Function(
    Pointer<RapierWorldRef>,
    Int32,
    Pointer<Double>,
    Pointer<Double>,
  )
>(symbol: 'f3dr_body_move', isLeaf: true)
external void f3drBodyMove(
  Pointer<RapierWorldRef> w,
  int id,
  Pointer<Double> from,
  Pointer<Double> to,
);

@Native<Void Function(Pointer<RapierWorldRef>, Int32, Pointer<Double>)>(
  symbol: 'f3dr_body_set_velocity',
  isLeaf: true,
)
external void f3drBodySetVelocity(
  Pointer<RapierWorldRef> w,
  int id,
  Pointer<Double> v,
);

@Native<Int32 Function(Pointer<RapierWorldRef>, Int32, Pointer<Double>)>(
  symbol: 'f3dr_body_get',
  isLeaf: true,
)
external int f3drBodyGet(
  Pointer<RapierWorldRef> w,
  int id,
  Pointer<Double> out,
);

@Native<Void Function(Pointer<RapierWorldRef>, Int32)>(
  symbol: 'f3dr_body_wake',
  isLeaf: true,
)
external void f3drBodyWake(Pointer<RapierWorldRef> w, int id);

@Native<Void Function(Pointer<RapierWorldRef>, Int32)>(
  symbol: 'f3dr_body_sleep',
  isLeaf: true,
)
external void f3drBodySleep(Pointer<RapierWorldRef> w, int id);

@Native<
  Int32 Function(
    Pointer<RapierWorldRef>,
    Pointer<Double>,
    Pointer<Double>,
    Double,
    Uint32,
    Int32,
    Pointer<Double>,
  )
>(symbol: 'f3dr_ray_cast')
external int f3drRayCast(
  Pointer<RapierWorldRef> w,
  Pointer<Double> origin,
  Pointer<Double> direction,
  double max,
  int mask,
  int ignore,
  Pointer<Double> out,
);

@Native<
  Int32 Function(
    Pointer<RapierWorldRef>,
    Pointer<Double>,
    Pointer<Double>,
    Pointer<Double>,
    Uint32,
    Int32,
    Pointer<Double>,
  )
>(symbol: 'f3dr_box_cast')
external int f3drBoxCast(
  Pointer<RapierWorldRef> w,
  Pointer<Double> half,
  Pointer<Double> origin,
  Pointer<Double> delta,
  int mask,
  int ignore,
  Pointer<Double> out,
);

@Native<
  Int32 Function(
    Pointer<RapierWorldRef>,
    Int32,
    Int32,
    Int32,
    Pointer<Double>,
    Pointer<Double>,
    Int32,
    Double,
    Double,
  )
>(symbol: 'f3dr_joint_add')
external int f3drJointAdd(
  Pointer<RapierWorldRef> w,
  int kind,
  int a,
  int b,
  Pointer<Double> anchor,
  Pointer<Double> axis,
  int motor,
  double speed,
  double maxForce,
);

@Native<Void Function(Pointer<RapierWorldRef>, Int32)>(
  symbol: 'f3dr_joint_remove',
)
external void f3drJointRemove(Pointer<RapierWorldRef> w, int joint);

@Native<Int32 Function(Pointer<RapierWorldRef>, Int32, Int32, Double, Double)>(
  symbol: 'f3dr_joint_set_motor',
  isLeaf: true,
)
external int f3drJointSetMotor(
  Pointer<RapierWorldRef> w,
  int joint,
  int on,
  double speed,
  double maxForce,
);

@Native<Int32 Function(Pointer<RapierWorldRef>)>(
  symbol: 'f3dr_contact_count',
  isLeaf: true,
)
external int f3drContactCount(Pointer<RapierWorldRef> w);

@Native<Void Function(Pointer<RapierWorldRef>, Pointer<Double>)>(
  symbol: 'f3dr_contacts',
  isLeaf: true,
)
external void f3drContacts(Pointer<RapierWorldRef> w, Pointer<Double> out);

@Native<Int32 Function(Pointer<RapierWorldRef>)>(symbol: 'f3dr_snapshot_take')
external int f3drSnapshotTake(Pointer<RapierWorldRef> w);

@Native<Void Function(Pointer<Uint8>)>(
  symbol: 'f3dr_snapshot_copy',
  isLeaf: true,
)
external void f3drSnapshotCopy(Pointer<Uint8> out);

@Native<Int32 Function(Pointer<RapierWorldRef>, Pointer<Uint8>, Int32)>(
  symbol: 'f3dr_snapshot_restore',
)
external int f3drSnapshotRestore(
  Pointer<RapierWorldRef> w,
  Pointer<Uint8> bytes,
  int count,
);
