/// The Rapier library's calls in the browser: the same crate built for
/// `wasm32-unknown-unknown` (`web/f3d_rapier.wasm`), loaded once by
/// [loadRapierLibrary] through `dart:js_interop`, an address an offset into
/// the module's memory.
///
/// The module imports nothing: no WASI, no JavaScript glue, so any page can
/// instantiate it. Its memory is read and written through a `DataView`
/// kept while the memory's buffer is the one it was made on; a call that
/// grows the memory hands over a new buffer, and the next read makes a new
/// view.
// ignore_for_file: public_member_api_docs
library;

import 'dart:js_interop';
import 'dart:typed_data';

@JS('WebAssembly.instantiate')
external JSPromise<_Instantiated> _instantiate(
  JSArrayBuffer bytes,
  JSObject imports,
);

extension type _Instantiated(JSObject _) implements JSObject {
  external _Instance get instance;
}

extension type _Instance(JSObject _) implements JSObject {
  external _Exports get exports;
}

extension type _Memory(JSObject _) implements JSObject {
  external JSArrayBuffer get buffer;
}

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url);

extension type _Response(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

@JS('DataView')
extension type _DataView._(JSObject _) implements JSObject {
  external factory _DataView(JSArrayBuffer buffer);
  external double getFloat64(int at, bool little);
  external void setFloat64(int at, double value, bool little);
}

@JS('Uint8Array')
extension type _Uint8Array._(JSUint8Array _) implements JSUint8Array {
  external factory _Uint8Array(JSArrayBuffer buffer, int at, int length);
  external void set(JSUint8Array values);
}

/// The module's exports: its memory and the `f3dr_*` calls of
/// `native/src/lib.rs`, where each is documented once.
extension type _Exports(JSObject _) implements JSObject {
  external _Memory get memory;
  @JS('f3dr_version')
  external int version();
  @JS('f3dr_alloc')
  external int alloc(int bytes);
  @JS('f3dr_free')
  external void free(int at, int bytes);
  @JS('f3dr_world_new')
  external int worldNew();
  @JS('f3dr_world_free')
  external void worldFree(int w);
  @JS('f3dr_world_set_gravity')
  external void worldSetGravity(int w, double x, double y, double z);
  @JS('f3dr_world_set_iterations')
  external void worldSetIterations(int w, int n);
  @JS('f3dr_world_step')
  external void worldStep(int w, double dt);
  @JS('f3dr_body_add')
  external int bodyAdd(
    int w,
    int kind,
    int shape,
    double a,
    double b,
    double c,
    int points,
    int count,
    int p,
    int q,
    double mass,
    int inertia,
    int rotates,
    int layer,
    int mask,
  );
  @JS('f3dr_body_remove')
  external void bodyRemove(int w, int id);
  @JS('f3dr_body_set_type')
  external int bodySetType(int w, int id, int kind);
  @JS('f3dr_body_set_surface')
  external void bodySetSurface(
    int w,
    int id,
    double friction,
    double restitution,
    int frictionRule,
    int restitutionRule,
    int kind,
  );
  @JS('f3dr_body_set_filter')
  external void bodySetFilter(int w, int id, int layer, int mask);
  @JS('f3dr_body_set_damping')
  external void bodySetDamping(int w, int id, double linear, double angular);
  @JS('f3dr_body_set_pose')
  external void bodySetPose(int w, int id, int p, int q);
  @JS('f3dr_body_move')
  external void bodyMove(int w, int id, int from, int to);
  @JS('f3dr_body_set_velocity')
  external void bodySetVelocity(int w, int id, int v);
  @JS('f3dr_body_get')
  external int bodyGet(int w, int id, int out);
  @JS('f3dr_body_wake')
  external void bodyWake(int w, int id);
  @JS('f3dr_body_sleep')
  external void bodySleep(int w, int id);
  @JS('f3dr_ray_cast')
  external int rayCast(
    int w,
    int origin,
    int direction,
    double max,
    int mask,
    int ignore,
    int out,
  );
  @JS('f3dr_box_cast')
  external int boxCast(
    int w,
    int half,
    int origin,
    int delta,
    int mask,
    int ignore,
    int out,
  );
  @JS('f3dr_joint_add')
  external int jointAdd(
    int w,
    int kind,
    int a,
    int b,
    int anchor,
    int axis,
    int motor,
    double speed,
    double maxForce,
  );
  @JS('f3dr_joint_remove')
  external void jointRemove(int w, int joint);
  @JS('f3dr_joint_set_motor')
  external int jointSetMotor(
    int w,
    int joint,
    int on,
    double speed,
    double maxForce,
  );
  @JS('f3dr_contact_count')
  external int contactCount(int w);
  @JS('f3dr_contacts')
  external void contacts(int w, int out);
  @JS('f3dr_snapshot_take')
  external int snapshotTake(int w);
  @JS('f3dr_snapshot_copy')
  external void snapshotCopy(int out);
  @JS('f3dr_snapshot_restore')
  external int snapshotRestore(int w, int bytes, int count);
}

_Exports? _module;
Future<void>? _loading;

/// Where [loadRapierLibrary] fetches the module from when given nothing:
/// as a Flutter web app serves this package's assets.
const String defaultRapierUrl =
    'assets/packages/flutter3d_physics_rapier/web/f3d_rapier.wasm';

/// Whether the module is loaded.
bool get rapierLoaded => _module != null;

/// Loads the module, from [bytes] when given, else fetched from [url].
/// Done once: later calls return at once, a call made while the first is
/// still loading waits for that one, and a load that fails is forgotten so
/// the next call tries again.
Future<void> loadRapierLibrary({Uint8List? bytes, String? url}) {
  if (_module != null) return Future<void>.value();
  return _loading ??= _load(
    bytes,
    url ?? defaultRapierUrl,
  ).whenComplete(() => _loading = null);
}

Future<void> _load(Uint8List? bytes, String url) async {
  final JSArrayBuffer buffer;
  if (bytes != null) {
    buffer = Uint8List.fromList(bytes).buffer.toJS;
  } else {
    final response = await _fetch(url.toJS).toDart;
    if (!response.ok) {
      throw StateError('fetching $url: HTTP ${response.status}');
    }
    buffer = await response.arrayBuffer().toDart;
  }
  final made = await _instantiate(buffer, JSObject()).toDart;
  _module = made.instance.exports;
}

_Exports get _m {
  final module = _module;
  if (module == null) {
    throw StateError(
      'the Rapier module is not loaded: await loadRapier() first',
    );
  }
  return module;
}

_DataView? _view;
JSArrayBuffer? _viewed;

/// A view of the memory as it is now.
_DataView get _bytes {
  final buffer = _m.memory.buffer;
  final view = _view;
  if (view != null && identical(_viewed, buffer)) return view;
  _viewed = buffer;
  return _view = _DataView(buffer);
}

/// A Rapier world in the module, freed when nobody holds it any more or at
/// [free].
final class RapierWorldHandle {
  RapierWorldHandle._(this._w) {
    _finalizer.attach(this, _w, detach: this);
  }

  final int _w;
  bool _freed = false;

  void free() {
    if (_freed) return;
    _freed = true;
    _finalizer.detach(this);
    _m.worldFree(_w);
  }
}

final Finalizer<int> _finalizer = Finalizer<int>((w) => _module?.worldFree(w));

int rapierAlloc(int bytes) {
  final at = _m.alloc(bytes < 8 ? 8 : bytes);
  if (at == 0) throw StateError('the Rapier module has no memory to give');
  return at;
}

void rapierFree(int address, int bytes) =>
    _m.free(address, bytes < 8 ? 8 : bytes);

double getF64(int address, int index) =>
    _bytes.getFloat64(address + index * 8, true);

void setF64(int address, int index, double value) =>
    _bytes.setFloat64(address + index * 8, value, true);

void writeF64s(int address, List<double> values) {
  final view = _bytes;
  for (var i = 0; i < values.length; i++) {
    view.setFloat64(address + i * 8, values[i], true);
  }
}

Float64List readF64s(int address, int count) {
  final out = Float64List(count);
  final view = _bytes;
  for (var i = 0; i < count; i++) {
    out[i] = view.getFloat64(address + i * 8, true);
  }
  return out;
}

void writeBytes(int address, Uint8List bytes) {
  _bytes;
  _Uint8Array(_viewed!, address, bytes.length).set(bytes.toJS);
}

Uint8List readBytes(int address, int count) {
  _bytes;
  return Uint8List.fromList(_Uint8Array(_viewed!, address, count).toDart);
}

int f3drVersion() => _m.version();

RapierWorldHandle f3drWorldNew() => RapierWorldHandle._(_m.worldNew());

void f3drWorldSetGravity(RapierWorldHandle w, double x, double y, double z) =>
    _m.worldSetGravity(w._w, x, y, z);

void f3drWorldSetIterations(RapierWorldHandle w, int n) =>
    _m.worldSetIterations(w._w, n);

void f3drWorldStep(RapierWorldHandle w, double dt) => _m.worldStep(w._w, dt);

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
) => _m.bodyAdd(
  w._w,
  kind,
  shape,
  a,
  c1,
  c2,
  points,
  count,
  p,
  q,
  mass,
  inertia,
  rotates,
  layer,
  mask,
);

void f3drBodyRemove(RapierWorldHandle w, int id) => _m.bodyRemove(w._w, id);

int f3drBodySetType(RapierWorldHandle w, int id, int kind) =>
    _m.bodySetType(w._w, id, kind);

void f3drBodySetSurface(
  RapierWorldHandle w,
  int id,
  double friction,
  double restitution,
  int frictionRule,
  int restitutionRule,
  int kind,
) => _m.bodySetSurface(
  w._w,
  id,
  friction,
  restitution,
  frictionRule,
  restitutionRule,
  kind,
);

void f3drBodySetFilter(RapierWorldHandle w, int id, int layer, int mask) =>
    _m.bodySetFilter(w._w, id, layer, mask);

void f3drBodySetDamping(
  RapierWorldHandle w,
  int id,
  double linear,
  double angular,
) => _m.bodySetDamping(w._w, id, linear, angular);

void f3drBodySetPose(RapierWorldHandle w, int id, int p, int q) =>
    _m.bodySetPose(w._w, id, p, q);

void f3drBodyMove(RapierWorldHandle w, int id, int from, int to) =>
    _m.bodyMove(w._w, id, from, to);

void f3drBodySetVelocity(RapierWorldHandle w, int id, int v) =>
    _m.bodySetVelocity(w._w, id, v);

int f3drBodyGet(RapierWorldHandle w, int id, int out) =>
    _m.bodyGet(w._w, id, out);

void f3drBodyWake(RapierWorldHandle w, int id) => _m.bodyWake(w._w, id);

void f3drBodySleep(RapierWorldHandle w, int id) => _m.bodySleep(w._w, id);

int f3drRayCast(
  RapierWorldHandle w,
  int origin,
  int direction,
  double max,
  int mask,
  int ignore,
  int out,
) => _m.rayCast(w._w, origin, direction, max, mask, ignore, out);

int f3drBoxCast(
  RapierWorldHandle w,
  int half,
  int origin,
  int delta,
  int mask,
  int ignore,
  int out,
) => _m.boxCast(w._w, half, origin, delta, mask, ignore, out);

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
) => _m.jointAdd(w._w, kind, a, c, anchor, axis, motor, speed, maxForce);

void f3drJointRemove(RapierWorldHandle w, int joint) =>
    _m.jointRemove(w._w, joint);

int f3drJointSetMotor(
  RapierWorldHandle w,
  int joint,
  int on,
  double speed,
  double maxForce,
) => _m.jointSetMotor(w._w, joint, on, speed, maxForce);

int f3drContactCount(RapierWorldHandle w) => _m.contactCount(w._w);

void f3drContacts(RapierWorldHandle w, int out) => _m.contacts(w._w, out);

int f3drSnapshotTake(RapierWorldHandle w) => _m.snapshotTake(w._w);

void f3drSnapshotCopy(int out) => _m.snapshotCopy(out);

int f3drSnapshotRestore(RapierWorldHandle w, int bytes, int count) =>
    _m.snapshotRestore(w._w, bytes, count);
