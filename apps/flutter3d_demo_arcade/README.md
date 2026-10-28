# Meteor Yard

A top-down ship over a 3D yard. It uses every bridge in
`packages/flame_flutter3d` at once, so the demo exercises the package rather
than importing it and doing nothing with it.

```
flutter run -d macos
```

WASD or the arrow keys fly the ship. Three bots patrol the yard; three hits
end the run, and the elapsed survival time is the score. Clearing every bot
wins.

## Drawbridges

```
flutter run -d macos --dart-define=ARCADE_DRAWBRIDGES=true
```

Two drawbridges stand across the bots' lanes. Each is a leaf on a hinge
along the ground, and the hinge's motor (`JointRequest(motor:)`) raises it
into a wall for four seconds and lowers it flat for four, the two out of
step. A raised leaf stops the ship and the bots alike, and a ship leaning
on one pushes against the motor's torque. They need a physics backend that
drives a hinge, which the core does and the reference does not.

A yard with drawbridges is a simulation of its own (`arcade` version 2), so
its runs play back only in such a yard and the plain yard's runs are
untouched. `test/tapes/drawbridges.f3drun` is one, recorded by
`flutter test tool/record_drawbridges.dart` and replayed by
`test/drawbridges_tape_test.dart`.

## Which bridge does what

- Transform: `ShipComponent` (a `FlameRigidBody`) keeps the ship's
  flutter3d collider and its Flame position in step, on one `BridgePlane`.
- ECS: three bots are `flutter3d_sim` `Actor`s wrapped in `ActorComponent`.
  They patrol under a `PatrolBrain` that an `ActorSystem` actually steps (via
  `ActorSystemComponent`); nothing animates them by hand.
- Physics: the ship's `RigidBody` and every bot's `CharacterController`
  share one `CollisionWorld`. A `CollisionBridge` on the ship's collider
  relays a contact into Flame, which flashes the ship and clears the bot.
- Input: `FlameInputBridge` translates Flame's keyboard events into the same
  `Bindings`/`InputState` pair that `flutter3d_game`'s `DesktopInput` would
  write into.
- Camera: `CameraSyncController` keeps an orthographic flutter3d camera
  framed on wherever Flame's `Viewfinder` follows the ship to.

The doc comments in `lib/main.dart` and `lib/src/arcade_game.dart` explain the
non-obvious design calls, in particular why a bot is an `ActorComponent` and
never a `FlameRigidBody`.
