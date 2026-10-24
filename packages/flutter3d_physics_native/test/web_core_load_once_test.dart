// The core in the browser, asked for twice before it has arrived: one
// module, whichever call a world is made after.
//
//     dart test -p chrome test/web_core_load_once_test.dart
//     dart test -p chrome --dart2js-args=-O4 test/web_core_load_once_test.dart
//
// A file of its own, because the core is loaded once per page and every
// other browser test loads it in `setUpAll`: here nothing may have loaded
// it before the two calls race.
@TestOn('browser')
library;

import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test(
    'a world made after the first of two loads outlives the second',
    () async {
      // **What the platformer did on the site.** Its first level's build and
      // its drawn water each awaited the core, the two calls overlapped, and
      // each fetched and instantiated a module of its own: the second one
      // replaced the first, so a world made between the two went on calling
      // into a fresh memory where its address was the next world's too. The
      // run's world and the drawn copy of its water were then one world, and
      // copying the water into the drawing overwrote the run, monsters and
      // all ("not in this world"). Natively there is nothing to load.
      //
      // Mutation: drop the in-flight load `loadPhysicsCore` hands to a second
      // caller. The world made after the first load loses its body to the
      // second module.
      expect(physicsCoreLoaded, isFalse, reason: 'nothing loaded it before');
      const url = '../web/f3d_physics.wasm';
      final first = loadPhysicsCore(url: url);
      final second = loadPhysicsCore(url: url);

      // Whichever arrives first, a world is made on it at once.
      await Future.any(<Future<void>>[first, second]);
      final early = NativeWorld();
      addTearDown(early.dispose);
      final body = early.addBody(position: Vector3(1.0, 2.0, 3.0));

      await Future.wait(<Future<void>>[first, second]);
      final late = NativeWorld();
      addTearDown(late.dispose);
      late
        ..addBody(position: Vector3.zero())
        ..addBody(position: Vector3.zero());

      expect(early.contains(body), isTrue);
      expect(early.bodyCount, 1);
      expect(late.bodyCount, 2);
      expect(early.localPositionOf(body), Vector3(1.0, 2.0, 3.0));
    },
  );
}
