// dart format off
// What the migration writes, compared byte for byte: not reformatted.
import 'package:flutter3d_kinds/flutter3d_kinds.dart';

const Gauge plain = Gauge(2.0);
const Gauge scaled = Gauge(2.0, 0.5);
final Sieve both = Sieve(8, 2);
final Sieve one = Sieve(8);
final Sieve none = Sieve();
final Sieve named = Sieve(fine: 3);
final Gauge twice = Gauge(2.0, 0.5, scale: 1);
const Tap tap = Tap(centre: 2);
const Tap slow = Tap(
  center: 1,
  speed: 4, // the old speed
);
final Kettle tea = Kettle.water();
final Kettle hot = Kettle.water(temperature: 350.0);
