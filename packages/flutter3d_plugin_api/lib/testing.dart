/// A plugin host for tests: [PluginTestHost], over a loop, a bus and a
/// component registry that write down what a plugin registers.
///
/// **The registries are the engine's to implement.** A class outside the
/// engine that extends `LoopRegistry`, `EventRegistry` or
/// `ComponentRegistry` is not covered by the plugin API's versioning: their
/// calls grow by optional named parameters in a minor, which every caller
/// leaves out and every override must add. These fakes are kept compiling
/// by the engine instead, and `flutter3d_testing` exports them.
library;

export 'src/testing/plugin_test_host.dart';
