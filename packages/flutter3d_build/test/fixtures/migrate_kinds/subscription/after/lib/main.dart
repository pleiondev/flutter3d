import 'package:flutter3d_kinds/flutter3d_kinds.dart';

void wire(Fuse fuse, void Function(int amps) log) {
  fuse.onBlow(log);
  fuse.onBlow((int amps) => print(amps));
}

Fuse cascaded(void Function(int amps) log) => Fuse()..onBlow(log);

void unwire(Fuse fuse) {
  // TODO(flutter3d-1.0): `Fuse.onBlow` is the method `onBlow` in 1.0.0-rc.1, which takes the handler and answers a `Registration`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Fuse-onBlow
  fuse.onBlow = null;
}

final class Panel {
  Panel(this.fuse);

  final Fuse fuse;

  void listen(void Function(int amps) log) {
    fuse.onBlow(log);
  }
}

// The project's own subclass, which lost the slot with the engine's type.
final class HouseBreaker extends Breaker {}

void trip(HouseBreaker breaker, void Function(int amps) log) {
  breaker.listen(log);
}

final class MainBreaker extends Breaker {}

final class Board {
  Board(this.breaker);

  final MainBreaker breaker;

  void wire(void Function(int amps) log) {
    breaker.listen(log);
  }
}

// A value that may be null, which cancelled where it was: the handler is
// the method's to take, and the null a person's to turn into a cancel.
void maybe(Fuse fuse, bool on, void Function(int amps) log) {
  // TODO(flutter3d-1.0): `Fuse.onBlow` is the method `onBlow` in 1.0.0-rc.1, which takes the handler and answers a `Registration`. See https://flutter3d.pleion.dev/reference/migrating-to-1.0/#kinds-Fuse-onBlow
  fuse.onBlow = on ? log : null;
}
