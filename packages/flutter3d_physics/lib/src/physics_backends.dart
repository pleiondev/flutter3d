import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Registration;

import 'physics_backend.dart';

/// What a [PhysicsBackendEntry]'s hooks are handed: the name the run asked
/// for and how it wants the backend started.
///
/// **One object, so a minor can hand an entry more** (a memory budget, a
/// solver's iterations) without breaking an entry written against 1.0.
final class PhysicsBackendRequest {
  /// A start of the backend [asked] for, on [threads] threads.
  const PhysicsBackendRequest({required this.asked, this.threads = 1});

  /// The name the run asked for: the entry's own name or one of its
  /// [PhysicsBackendEntry.aliases].
  final String asked;

  /// How many threads a world may step on, a count; one unless the run
  /// asked for more. A backend that steps on one thread ignores it.
  final int threads;
}

/// One physics backend a build (`FLUTTER3D_PHYSICS`) or a recording
/// (`Demo.physics`) can name, as [PhysicsBackends] holds it.
///
/// **Names are namespaced.** A bare name (`dart`, `native`, `rapier`) is
/// the engine's, from [PhysicsBackends.engineNames]; a backend from outside
/// is `<package>.<name>`, so a 1.x engine backend never takes a name a game
/// already uses.
final class PhysicsBackendEntry {
  /// The backend called [name] (and [aliases]), made by [create] once
  /// [load] has loaded what it needs.
  const PhysicsBackendEntry({
    required this.name,
    required this.create,
    this.load,
    this.isLoaded = _loaded,
    this.aliases = const <String>{},
  });

  /// What a recording calls the backend: [PhysicsBackend.name] of what
  /// [create] answers.
  final String name;

  /// Other names a build may ask for it by. A recording always writes
  /// [name].
  final Set<String> aliases;

  /// Makes the backend and proves it runs here, synchronously: the first
  /// call that would find a missing library throws, with why, and the run
  /// falls back.
  final PhysicsBackend Function(PhysicsBackendRequest start) create;

  /// Loads what the backend needs before [create] can answer (in the browser,
  /// a WebAssembly module), or null when there is nothing to load.
  final Future<void> Function(PhysicsBackendRequest start)? load;

  /// Whether [create] can answer now, without [load]: true natively, false in
  /// the browser until the module is in.
  final bool Function(PhysicsBackendRequest start) isLoaded;

  static bool _loaded(PhysicsBackendRequest start) => true;

  @override
  String toString() => 'PhysicsBackendEntry($name)';
}

/// The physics backends a run can be asked for by name: the table
/// `FLUTTER3D_PHYSICS` and a recording's `Demo.physics` are looked up in.
///
/// Holds the reference ([dart]) from the start; `flutter3d_physics_native`
/// adds the core, and a game adds Rapier (`RapierPhysics.entry`) or a
/// backend of its own with [add]. A name nobody registered is not an
/// error here: [lookup] answers null, and the caller falls back and says
/// why.
final class PhysicsBackends {
  /// A table holding the reference alone.
  PhysicsBackends() {
    _add(dart);
  }

  /// The bare names the engine keeps for its own backends, registered or
  /// not: a backend from outside is `<package>.<name>`.
  static const Set<String> engineNames = <String>{
    'dart',
    'native',
    'core',
    'rapier',
  };

  /// The reference, `dart`: everything in Dart, on every platform.
  static const PhysicsBackendEntry dart = PhysicsBackendEntry(
    name: 'dart',
    create: _makeDart,
  );

  static PhysicsBackend _makeDart(PhysicsBackendRequest start) =>
      const DartPhysics();

  static final RegExp _shape = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$');

  final Map<String, PhysicsBackendEntry> _byName =
      <String, PhysicsBackendEntry>{};

  /// Adds [entry] under its name and aliases until the answer is
  /// cancelled.
  ///
  /// Throws an [ArgumentError] for a name that is not lower-case words
  /// joined by dots, for a bare name the engine does not keep
  /// ([engineNames]), or for a name another entry has already.
  Registration add(PhysicsBackendEntry entry) {
    final names = <String>{entry.name, ...entry.aliases};
    for (final name in names) {
      if (!_shape.hasMatch(name)) {
        throw ArgumentError.value(
          name,
          'entry',
          'a physics backend is named in lower-case words joined by dots',
        );
      }
      if (!name.contains('.') && !engineNames.contains(name)) {
        throw ArgumentError.value(
          name,
          'entry',
          'bare names are the engine\'s; a backend of a package is named '
              '<package>.<name>',
        );
      }
      if (_byName[name] case final taken?) {
        throw ArgumentError.value(
          name,
          'entry',
          'is the name of ${taken.name} already',
        );
      }
    }
    _add(entry);
    return Registration(() {
      for (final name in names) {
        if (identical(_byName[name], entry)) _byName.remove(name);
      }
    });
  }

  void _add(PhysicsBackendEntry entry) {
    for (final name in <String>{entry.name, ...entry.aliases}) {
      _byName[name] = entry;
    }
  }

  /// The entry named or aliased [name], or null when none is.
  PhysicsBackendEntry? lookup(String name) => _byName[name];

  /// The names recordings write, one per entry, sorted.
  List<String> get names =>
      <String>{for (final entry in _byName.values) entry.name}.toList()..sort();

  /// Whether [a] and [b] name the same backend: the same name, or an
  /// entry's name and one of its aliases.
  bool same(String a, String b) {
    if (a == b) return true;
    final entry = _byName[a];
    return entry != null && identical(entry, _byName[b]);
  }

  /// Why [name] cannot be had from this table, in a sentence: what is
  /// registered, and for an engine name nobody registered, where it is.
  String unknown(String name) {
    final hint = switch (name) {
      'rapier' =>
        '; Rapier is registered with RapierPhysics.entry from '
            'flutter3d_physics_rapier',
      'native' ||
      'core' => '; the core is registered by flutter3d_physics_native',
      _ => '',
    };
    return 'no physics backend is named "$name" (registered: '
        '${names.join(', ')})$hint';
  }
}
