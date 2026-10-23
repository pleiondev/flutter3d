/// The relay the network tests race through: `flutter3d_net`'s
/// `bin/relay.dart`, started as a process of its own from a kernel each test
/// file compiles once, in `setUpAll(compileRelay)`.
library;

import 'package:flutter_test/flutter_test.dart';

import '../../../../packages/flutter3d_net/test/relay_process.dart' as relay;

export '../../../../packages/flutter3d_net/test/relay_process.dart'
    show compileRelay;

/// Starts the relay on a free port and answers the port. The relay is killed
/// when the test that started it ends, however it ends.
Future<int> startRelay() async {
  final started = await relay.startRelay();
  addTearDown(started.process.kill);
  return started.port;
}
