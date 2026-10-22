// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart';
import 'dart:math' show pi;
import 'package:flutter3d_kinds/world.dart';

final Vector4 warm = Vector4(1.0, 0.8, 0.6, 1.0);

Lamp porch() => Lamp(glow: LinearColor.fromSrgb(0.9, 0.42, 0.28, 1.0), beam: 45.0 * pi / 180);

Lamp hall(double degrees) =>
    Lamp(glow: LinearColor.fromSrgb(warm.x, warm.y, warm.z, warm.w), beam: (degrees + 15.0) * pi / 180)..glow = LinearColor.fromSrgb(warm.x, warm.y, warm.z, warm.w);

Lamp cellar() => Lamp.tinted(LinearColor(0.1, 0.2, 0.3));

void dim(Lamp lamp) {
  // TODO(flutter3d-1.0): `glow` is a `LinearColor` assigned whole: `Vector4(r, g, b, a)` is `LinearColor.fromSrgb(r, g, b, a)`, and `.x` is `.r`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Lamp-glow
  lamp.glow = warm * 0.5;
  print(lamp.glow.r);
}

Lamp relit(Lamp? old) => Lamp(glow: old?.glow ?? LinearColor.fromSrgb(0.5, 0.5, 0.5, 1.0));

Lamp mended() => Lamp.tinted(LinearColor(0.1, 0.2, 0.3));

void shine(Vector3 colour) {}

void glowing(Lamp lamp) => shine(lamp.glow.toVector3());

Vector3 seen(Lamp lamp) {
  final Vector3 c = lamp.glow.toVector3();
  return c;
}

// A number written as such stays a constant; a value is converted where it
// is passed.
const Fader quick = Fader(fade: Duration(microseconds: 150000));

Fader slow(double seconds) => Fader(fade: Duration(microseconds: (seconds * 1e6).round()));

// A place in the world is a `WorldPosition` now: a vector passed for one is
// widened, and one read where the project's own code takes a vector is
// narrowed relative to the world origin.
Post gate() => Post(at: Vector3(1.0, 2.0, 3.0).toWorldPosition());

Post planted(Vector3 where) => Posts.plant(at: where.toWorldPosition());

void walk(Vector3 to) {}

void visit(Post post) => walk(post.at.toVector3Relative(WorldPosition.origin));

Vector3 placeOf(Post post) {
  final Vector3 p = post.at.toVector3Relative(WorldPosition.origin);
  return p;
}

Vector3 lifted(Post post) => post.at.toVector3Relative(WorldPosition.origin) + Vector3(0.0, 1.0, 0.0);

Vector3 startOf(Post? post) => post?.at.toVector3Relative(WorldPosition.origin) ?? Vector3(0.0, 0.0, 0.0);

Vector3 named(Post post) {
  return post.at.toVector3Relative(WorldPosition.origin);
}

List<(String, Vector3)> labelled(Post post) => <(String, Vector3)>[('gate', post.at.toVector3Relative(WorldPosition.origin))];

Vector3 begin(Vector3? given, Post? post) => given ?? post?.at.toVector3Relative(WorldPosition.origin) ?? Vector3(0.0, 0.0, 0.0);
