## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.

## 1.0.0-rc.3

- **A pad can rumble.** `Gamepad.rumble(PadRumble(strong:, weak:,
  duration:))` runs the controller's two motors, or stops them for
  `PadRumble.stop`, and answers whether the platform took it: Android
  (each motor on 12 and later), macOS and iOS through Core Haptics, and
  the browser's `vibrationActuator`. Windows, Linux and a pad without
  motors answer false. A backend overrides `GamepadPlatform.rumble`,
  which is handed a `PadRumbleContext` and answers false by default, so
  one written against rc.2 compiles. `ScriptedGamepad.rumbles` lists what
  a test's pads were asked. The Android plugin now asks for the `VIBRATE`
  permission, which is granted at install.

## 1.0.0-rc.2

- **The stand-in lives in `testing.dart`.** `ScriptedGamepad`, new since the
  2026-10-14 upload, is exported by the new `package:pad_input/testing.dart`,
  not the main library, so an app does not carry its tests' fake.
- **Breaking: a pad ends with `close()`.** `Gamepad.close`,
  `GamepadPlatform.close` and `Gamepad.closeInstance` are what `dispose`
  and `disposeInstance` were: an awaited teardown is `close` across the
  engine, and `dispose` is the synchronous one. A platform written for
  rc.1 overrides `close`; `dart fix` renames each call and override.
- **`ScriptedGamepad`, a platform a test holds the controllers of.** A pad
  is plugged into a slot, set, and pulled out, zeroed before the news, as a
  backend owes; it installs as `GamepadPlatform.instance`, which a fake
  written with `implements` cannot.
* **The package carries the engine's number.** It moves from 0.5.1 to
  `1.0.0-rc.1`, the version every package of flutter3d is at, though it
  names none of them: it is released with the engine, so its number says
  which engine it goes with, and the engine asks for it with the same
  `'>=1.0.0-rc.1 <1.1.0'` it asks of every sibling.
  An application that pinned `^0.5.0` moves the pin, which `migrate` does.

## 0.5.1

* **A platform without the native side reads as no controller.** The event
  channel's subscription handles the `MissingPluginException` and the
  `PlatformException` a native side can raise, so an error never reaches
  the zone of whoever read a pad first, and every pad reads disconnected.
* **The channel and its message words are held against the four native
  sides.** `test/native_sources_test.dart` reads the Kotlin, Swift, Windows
  and Linux sources and checks each opens `dev.flutter3d/gamepad/events`
  and writes the keys (`event`, `device`, `slot`, `axes`, `code`, `down`)
  and the event words its Dart mirror reads. A key spelled differently on
  one side used to read as absent there, with nothing to say so.

## 0.5.0

* **Breaking: `GamepadPlatform.readPad` takes a `PadReadContext`** (new),
  the slot and the snapshot to fill, which a `Gamepad` reuses for every
  read. A backend written outside keeps compiling when a minor hands it
  more.
* **Breaking: `PadAxis` is an open set**, a class with constants rather than
  an enum: pads report more axes than these six (a gyro, a touchpad). The
  constants, `values` and `name` are as they were. `PadConnection` stays an
  enum, closed for good.
* **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `PadSnapshot.connected` is `isConnected`. `dart fix` carries the renames.
* **Controllers on Windows and Linux.** Windows asks XInput's four slots
  about a hundred and twenty times a second; Linux reads the kernel's
  joystick devices, `/dev/input/js0` to `js3`. Both plugins send the
  platform's own numbers untouched, and `XInputPadState` and
  `JoystickPadState` read them in Dart, where a test can see that XInput's
  stick y is up-positive and Linux's is not, which number the `xpad` driver
  gives which button, and that a trigger at rest on Linux reads −32767.
  Neither plugin could be built where this was written; the desktop jobs
  in CI build them.

## 0.4.3+1

**Resolves on Flutter 3.44 and Dart 3.12.0.** The constraints asked for Dart
`^3.12.2` and Flutter 3.47.0, which were what this repository is built with rather than
what the package needs. A workspace that supports Flutter 3.44, Flame's among
them, could not depend on it. Nothing else changed.

## 0.4.3

* **A second player holds a second controller.** `Gamepad(index: 1)` reads
  the controller in the second slot, the second to connect, up to
  `GamepadPlatform.maxPads`; `GamepadPlatform.readPad` reads any slot, and a
  backend that tells no controllers apart reports every slot past the first
  as disconnected rather than the first pad twice. On macOS and iOS every
  controller `GameController` reports is read, each in a slot that is also
  its `playerIndex`, so its light says which player holds it. In a browser
  the slots are the standard pads in the order it lists them. On Android
  every controller is reported by device, and its buttons are forwarded
  with their device from the window, since through Flutter's keyboard two
  controllers pressing A were one A; a d-pad that sends keys is now the
  pad's d-pad rather than a keyboard's arrows. A slot a controller leaves
  is the next one's, and the others keep theirs.

## 0.4.2

* **An iOS build no longer fails on the buttons the plugin reads.** The Swift
  package declared iOS 12.0 and macOS 10.14 as its floor, and Swift Package
  Manager compiles the target against that floor, so the stick clicks (12.1),
  menu and options (13.0) and the home button (14.0) in `GamepadPlugin.swift`
  failed the build. The floor is now iOS 14.0 and macOS 11.0, what the sources
  have always needed.
* **The package ships a skill** under `skills/` for an agent that has to read a
  gamepad through it, and the README says where it is.

## 0.4.1

* **The page pub.dev serves stops pointing at a directory nobody visiting it
  can see.** The README's closing line sent a reader to
  `apps/flutter3d_template_app`, a relative path inside the repository that
  renders on a package page as a link to nothing; it now names the editor's
  scaffold and the guide that explains it. Documentation only — not one byte of
  `lib/`, of the Android or Darwin plugin, or of the pubspec's dependencies
  changed.
* **A patch on this package's own line, and not the engine's 0.6.0.** This is a
  plugin the engine happens to vendor: it names no sibling in its pubspec,
  nothing here was built against the engine release, and every dependent asks
  for `^0.4.0`, which this satisfies. Joining the set's numbering would claim a
  share in a release that contains none of its code, and would retire a 0.5 line
  it never had.

## 0.4.0

* The Android plugin performs the stream's own teardown when detached from an
  engine — input-device listener unregistered, motion listener detached —
  instead of leaving the system `InputManager` holding the plugin with a live
  listener across an engine restart. Idempotent with `onCancel`, which is not
  guaranteed to have run.

## 0.3.0

* No changes of its own. The workspace is released as a set, in the order
  `ARCHITECTURE.md` §16 gives, so this package's version moves with the rest
  and its constraints on its siblings move with it.

## 0.2.0

* A gamepad read as a snapshot once per frame, with a dead zone applied and no
  opinion about what any button means.
* Buttons are named by physical position, because the string ends up in a
  player's config and is read years later on another pad.
* Web, Android, macOS and iOS, with the native half deciding nothing: every
  decision is in Dart and under test, because that is where the difficulty is.