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
