// Runs in the headless engine the visionOS app starts: no view, no
// package:flutter, only dart:ffi into symbols the Swift app exports.
// It tells the renderer how to draw, which is all a scene on wgpu would
// do as well, through f3d_wgpu instead of these two calls.
import 'dart:async';
import 'dart:ffi';

@Native<Void Function(Float, Float, Float)>(symbol: 'f3d_immersive_set_clear')
external void _setClear(double r, double g, double b);

@Native<Void Function(Float)>(symbol: 'f3d_immersive_set_spin')
external void _setSpin(double radiansPerSecond);

@pragma('vm:entry-point')
void main() {
  _setClear(0.02, 0.12, 0.06);
  _setSpin(1.5);
  var tick = 0;
  Timer.periodic(const Duration(seconds: 2), (_) {
    tick++;
    _setSpin(tick.isEven ? 1.5 : -1.5);
  });
  print('f3d: dart scene running');
}
