// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart';

final Vector4 warm = Vector4(1.0, 0.8, 0.6, 1.0);

Lamp porch() => Lamp(glow: Vector4(0.9, 0.42, 0.28, 1.0), beamDegrees: 45.0);

Lamp hall(double degrees) =>
    Lamp(glow: warm, beamDegrees: degrees + 15.0)..glow = warm;

Lamp cellar() => Lamp.tinted(Vector3(0.1, 0.2, 0.3));

void dim(Lamp lamp) {
  lamp.glow = warm * 0.5;
  print(lamp.glow.x);
}

Lamp relit(Lamp? old) => Lamp(glow: old?.glow ?? Vector4(0.5, 0.5, 0.5, 1.0));

Lamp mended() => Lamp.tinted(LinearColor(0.1, 0.2, 0.3).toVector3());

void shine(Vector3 colour) {}

void glowing(Lamp lamp) => shine(lamp.glow);

Vector3 seen(Lamp lamp) {
  final Vector3 c = lamp.glow;
  return c;
}

// A number written as such stays a constant; a value is converted where it
// is passed.
const Fader quick = Fader(fadeSeconds: 0.15);

Fader slow(double seconds) => Fader(fadeSeconds: seconds);

// A place in the world is a `WorldPosition` now: a vector passed for one is
// widened, and one read where the project's own code takes a vector is
// narrowed relative to the world origin.
Post gate() => Post(at: Vector3(1.0, 2.0, 3.0));

Post planted(Vector3 where) => Posts.plant(at: where);

void walk(Vector3 to) {}

void visit(Post post) => walk(post.at);

Vector3 placeOf(Post post) {
  final Vector3 p = post.at;
  return p;
}

Vector3 lifted(Post post) => post.at + Vector3(0.0, 1.0, 0.0);

Vector3 startOf(Post? post) => post?.at ?? Vector3(0.0, 0.0, 0.0);

Vector3 named(Post post) {
  return post.at;
}

List<(String, Vector3)> labelled(Post post) => <(String, Vector3)>[('gate', post.at)];

Vector3 begin(Vector3? given, Post? post) => given ?? post?.at ?? Vector3(0.0, 0.0, 0.0);
