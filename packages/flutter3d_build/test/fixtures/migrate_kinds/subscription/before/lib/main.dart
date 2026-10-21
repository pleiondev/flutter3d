import 'package:flutter3d_kinds/flutter3d_kinds.dart';

void wire(Fuse fuse, void Function(int amps) log) {
  fuse.onBlow = log;
  fuse.onBlow = (int amps) => print(amps);
}

Fuse cascaded(void Function(int amps) log) => Fuse()..onBlow = log;

void unwire(Fuse fuse) {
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
  breaker.onTrip = log;
}

final class MainBreaker extends Breaker {}

final class Board {
  Board(this.breaker);

  final MainBreaker breaker;

  void wire(void Function(int amps) log) {
    breaker.onTrip = log;
  }
}
