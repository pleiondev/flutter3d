## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

- **Rapier can be asked for by name.** `RapierPhysics.entry`, registered
  in a `PhysicsBackends` table, is what `FLUTTER3D_PHYSICS=rapier` and a
  recording made on Rapier start; where the library is missing, making it
  throws why and the run falls back.
- **Rapier is a flutter3d physics backend.** `RapierPhysics` steps a
  world's bodies in rapier3d through `dart:ffi`, casts its rays and sweeps
  there (through `attach` for a world of no bodies, as a racing game's
  cars sweep) and solves its four standard joints, the hinge and the slider
  driven by a `JointMotor`. Bodies switch between dynamic and kinematic,
  friction and restitution combine by flutter3d's `CombineRule`, contacts
  come with their phases, and a rewind restores Rapier's whole world to the
  bits. It passes every physics-backend conformance check.
- **The library comes prebuilt or from cargo.** The build hook fetches the
  pinned release's binary for the target and checks its sha256, or builds
  `native/` with cargo where Rust is installed; with neither it builds
  nothing and `RapierPhysics.isAvailable` is false. macOS, iOS (device
  and Apple-silicon simulator) and Android on arm64, armv7 and x86-64 are
  prebuilt; Linux and Windows come from a release workflow whose sums are
  added when it has run. A target with no prebuilt
  file, a failed download or a checksum that differs is named in the
  build's output before cargo runs.
- **Rapier runs in the browser.** The crate as a WebAssembly module
  (`web/f3d_rapier.wasm`, rebuilt by `tool/build_wasm.dart`), loaded once
  by `RapierPhysics.load()` through `dart:js_interop`, under dart2js and
  dart2wasm. It passes every conformance check there and steps a shared
  scene to the native library's bits.
- **`applyForce` and `applyTorque` push a body on Rapier.** The pushes
  gathered since the last step go into the velocity Rapier is handed, as
  the reference takes them; the push checks hold it.
- **A save loads into a world staged afresh.** `saveState` names each
  body by its place among the bodies, shape and mass, and each standing
  collider by its shape and where it stands, so `restoreState` matches
  them to Rapier's slots in dynamics just made, whatever slots those gave
  out, and a rewind goes on stepping to the saved run's bits.