/// The Rapier library's calls natively: `rapier_bindings.dart` through
/// `dart:ffi`, an address an `int` the way the browser's are, so
/// `rapier_dynamics.dart` is one file for both (`calls.dart`).
// ignore_for_file: public_member_api_docs
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'rapier_bindings.dart' as b;

/// Whether the library is there to call: natively, whether the hook
/// bundled one and it answers.
bool get rapierLoaded => _loaded ??= _probe();
bool? _loaded;

bool _probe() {
  try {
    b.f3drVersion();
    return true;
  } on ArgumentError {
    return false;
  } on UnsupportedError {
    return false;
  }
}

/// Nothing to load natively: the library is bundled with the app.
Future<void> loadRapierLibrary({Uint8List? bytes, String? url}) =>
    Future<void>.value();

/// A Rapier world, freed when nobody holds it any more or at [free].
final class RapierWorldHandle implements Finalizable {
  RapierWorldHandle._(this._w) {
    _finalizer.attach(this, _w.cast(), detach: this);
  }

  final Pointer<b.RapierWorldRef> _w;
  bool _freed = false;

  /// Lets the world go now; the handle is not to be used after.
  void free() {
    if (_freed) return;
    _freed = true;
    _finalizer.detach(this);
    b.f3drWorldFree(_w);
  }
}

final NativeFinalizer _finalizer = NativeFinalizer(
  Native.addressOf<NativeFunction<Void Function(Pointer<b.RapierWorldRef>)>>(
    b.f3drWorldFree,
  ).cast(),
);

Pointer<Double> _d(int address) => Pointer<Double>.fromAddress(address);

/// [bytes] of zeroed memory the calls can read and write, at its address.
int rapierAlloc(int bytes) => calloc<Uint8>(bytes < 8 ? 8 : bytes).address;

/// Gives back what [rapierAlloc] gave.
void rapierFree(int address, int bytes) =>
    calloc.free(Pointer<Uint8>.fromAddress(address));

/// The [index]th double at [address].
double getF64(int address, int index) => _d(address)[index];

/// Writes [value] as the [index]th double at [address].
void setF64(int address, int index, double value) => _d(address)[index] = value;

/// [values] written as doubles from [address] on.
void writeF64s(int address, List<double> values) =>
    _d(address).asTypedList(values.length).setAll(0, values);

/// A copy of the [count] doubles at [address].
Float64List readF64s(int address, int count) =>
    Float64List.fromList(_d(address).asTypedList(count));

/// [bytes] written from [address] on.
void writeBytes(int address, Uint8List bytes) =>
    Pointer<Uint8>.fromAddress(address)
        .asTypedList(bytes.length)
        .setAll(0, bytes);

/// A copy of the [count] bytes at [address].
Uint8List readBytes(int address, int count) =>
    Uint8List.fromList(Pointer<Uint8>.fromAddress(address).asTypedList(count));

int f3drVersion() => b.f3drVersion();

RapierWorldHandle f3drWorldNew() => RapierWorldHandle._(b.f3drWorldNew());

void f3drWorldSetGravity(RapierWorldHandle w, double x, double y, double z) =>
    b.f3drWorldSetGravity(w._w, x, y, z);

void f3drWorldSetIterations(RapierWorldHandle w, int n) =>
    b.f3drWorldSetIterations(w._w, n);

void f3drWorldStep(RapierWorldHandle w, double dt) => b.f3drWorldStep(w._w, dt);

int f3drBodyAdd(
  RapierWorldHandle w,
  int kind,
  int shape,
  double a,
  double c1,
  double c2,
  int points,
  int count,
  int p,
  int q,
  double mass,
  int inertia,
  int rotates,
  int layer,
  int mask,
) => b.f3drBodyAdd(
  w._w,
  kind,
  shape,
  a,
  c1,
  c2,
  _d(points),
  count,
  _d(p),
  _d(q),
  mass,
  _d(inertia),
  rotates,
  layer,
  mask,
);

void f3drBodyRemove(RapierWorldHandle w, int id) => b.f3drBodyRemove(w._w, id);

int f3drBodySetType(RapierWorldHandle w, int id, int kind) =>
    b.f3drBodySetType(w._w, id, kind);

void f3drBodySetSurface(
  RapierWorldHandle w,
  int id,
  double friction,
  double restitution,
  int frictionRule,
  int restitutionRule,
  int kind,
) => b.f3drBodySetSurface(
  w._w,
  id,
  friction,
  restitution,
  frictionRule,
  restitutionRule,
  kind,
);

void f3drBodySetFilter(RapierWorldHandle w, int id, int layer, int mask) =>
    b.f3drBodySetFilter(w._w, id, layer, mask);

void f3drBodySetDamping(
  RapierWorldHandle w,
  int id,
  double linear,
  double angular,
) => b.f3drBodySetDamping(w._w, id, linear, angular);

void f3drBodySetPose(RapierWorldHandle w, int id, int p, int q) =>
    b.f3drBodySetPose(w._w, id, _d(p), _d(q));

void f3drBodyMove(RapierWorldHandle w, int id, int from, int to) =>
    b.f3drBodyMove(w._w, id, _d(from), _d(to));

void f3drBodySetVelocity(RapierWorldHandle w, int id, int v) =>
    b.f3drBodySetVelocity(w._w, id, _d(v));

int f3drBodyGet(RapierWorldHandle w, int id, int out) =>
    b.f3drBodyGet(w._w, id, _d(out));

void f3drBodyWake(RapierWorldHandle w, int id) => b.f3drBodyWake(w._w, id);

void f3drBodySleep(RapierWorldHandle w, int id) => b.f3drBodySleep(w._w, id);

int f3drRayCast(
  RapierWorldHandle w,
  int origin,
  int direction,
  double max,
  int mask,
  int ignore,
  int out,
) => b.f3drRayCast(w._w, _d(origin), _d(direction), max, mask, ignore, _d(out));

int f3drBoxCast(
  RapierWorldHandle w,
  int half,
  int origin,
  int delta,
  int mask,
  int ignore,
  int out,
) =>
    b.f3drBoxCast(w._w, _d(half), _d(origin), _d(delta), mask, ignore, _d(out));

int f3drJointAdd(
  RapierWorldHandle w,
  int kind,
  int a,
  int c,
  int anchor,
  int axis,
  int motor,
  double speed,
  double maxForce,
) => b.f3drJointAdd(
  w._w,
  kind,
  a,
  c,
  _d(anchor),
  _d(axis),
  motor,
  speed,
  maxForce,
);

void f3drJointRemove(RapierWorldHandle w, int joint) =>
    b.f3drJointRemove(w._w, joint);

int f3drJointSetMotor(
  RapierWorldHandle w,
  int joint,
  int on,
  double speed,
  double maxForce,
) => b.f3drJointSetMotor(w._w, joint, on, speed, maxForce);

int f3drContactCount(RapierWorldHandle w) => b.f3drContactCount(w._w);

void f3drContacts(RapierWorldHandle w, int out) =>
    b.f3drContacts(w._w, _d(out));

int f3drSnapshotTake(RapierWorldHandle w) => b.f3drSnapshotTake(w._w);

void f3drSnapshotCopy(int out) =>
    b.f3drSnapshotCopy(Pointer<Uint8>.fromAddress(out));

int f3drSnapshotRestore(RapierWorldHandle w, int bytes, int count) =>
    b.f3drSnapshotRestore(w._w, Pointer<Uint8>.fromAddress(bytes), count);
