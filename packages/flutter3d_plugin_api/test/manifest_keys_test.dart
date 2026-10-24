/// The manifest's keys beyond what 1.0.0-rc.2 read: `optionalDependsOn`,
/// `conflicts`, `requires`, `permissionReasons` and `nativeApis`, read from
/// a document and kept by the host.
///
///     dart test test/manifest_keys_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:test/test.dart';

/// A plugin that registers one system named after itself.
final class _Plugin extends Flutter3dPlugin {
  _Plugin(
    this.id, {
    this.version = PluginVersion.none,
    this.optionalDependsOn = const <String>[],
    this.conflicts = const <String>[],
    this.requires = const <PluginRequirement>[],
    this.nativeApis = const <String>{},
    this.backends = const <BackendId>{},
  });

  final String id;
  final PluginVersion version;
  final List<String> optionalDependsOn;
  final List<String> conflicts;
  final List<PluginRequirement> requires;
  final Set<String> nativeApis;
  final Set<BackendId> backends;

  @override
  PluginManifest get manifest => PluginManifest(
    id: id,
    apiVersion: PluginApiVersion.current,
    version: version,
    optionalDependsOn: optionalDependsOn,
    conflicts: conflicts,
    requires: requires,
    nativeApis: nativeApis,
    backends: backends,
  );

  @override
  void install(PluginHost host) {
    host.loop.addSystem('$id.system', LoopPhase.rules, (_) {});
  }
}

PluginManager _manager({String? backend, PluginDevice? device}) =>
    PluginManager(
      loop: TestLoop(),
      events: TestEvents(),
      backend: backend,
      device: device,
    );

Map<String, Object?> _json(Map<String, Object?> keys) => <String, Object?>{
  'id': 'acme_ink',
  'apiVersion': PluginApiVersion.current.toString(),
  ...keys,
};

PluginStatus _status(PluginManager manager, String id) =>
    manager.statuses.firstWhere((PluginStatus s) => s.id == id);

void main() {
  group('reading', () {
    test('the five keys are read, not refused, and written back', () {
      // Mutation: leave one of them in `reservedKeys` — fromJson refuses
      // the document.
      final manifest = PluginManifest.fromJson(
        _json(<String, Object?>{
          'optionalDependsOn': <String>['acme_paper ^1.0.0'],
          'conflicts': <String>['rival_ink'],
          'requires': <String>['compute', 'maxColorAttachments>=4'],
          'permissions': <String>['network'],
          'permissionReasons': <String, Object?>{
            'network': 'to fetch the palette of the day',
          },
          'nativeApis': <String>['Vulkan', 'metal'],
        }),
      );
      expect(manifest.optionalDependsOn, <String>['acme_paper ^1.0.0']);
      expect(manifest.optionalDependencyIds, <String>['acme_paper']);
      expect(manifest.conflicts, <String>['rival_ink']);
      expect(manifest.requires, <PluginRequirement>[
        PluginRequirement.compute,
        PluginRequirement.colorAttachments(4),
      ]);
      expect(manifest.permissionReasons, <String, String>{
        'network': 'to fetch the palette of the day',
      });
      expect(manifest.nativeApis, <String>{'vulkan', 'metal'});
      expect(manifest.extra, isEmpty);
      for (final key in <String>[
        'optionalDependsOn',
        'conflicts',
        'requires',
        'permissionReasons',
        'nativeApis',
      ]) {
        expect(PluginManifest.reservedKeys, isNot(contains(key)));
      }

      // Mutation: drop a key from `toJson` — the copy loses it.
      final again = PluginManifest.fromJson(manifest.toJson());
      expect(again.optionalDependsOn, manifest.optionalDependsOn);
      expect(again.conflicts, manifest.conflicts);
      expect(again.requires, manifest.requires);
      expect(again.permissionReasons, manifest.permissionReasons);
      expect(again.nativeApis, manifest.nativeApis);
    });

    test('a manifest without them writes none of them', () {
      // Mutation: write the empty lists — a manifest written by this build
      // stops reading in 1.0.0-rc.2, which refuses the keys.
      final json = PluginManifest.fromJson(
        _json(const <String, Object?>{}),
      ).toJson();
      for (final key in <String>[
        'optionalDependsOn',
        'conflicts',
        'requires',
        'permissionReasons',
        'nativeApis',
      ]) {
        expect(json.containsKey(key), isFalse, reason: key);
      }
    });

    test('a reason for a permission not asked for is refused', () {
      // Mutation: accept any key under `permissionReasons` — a person
      // installing reads a reason for something the plugin never asks.
      expect(
        () => PluginManifest.fromJson(
          _json(<String, Object?>{
            'permissionReasons': <String, Object?>{'files': 'to save'},
          }),
        ),
        throwsA(
          isA<PluginFormatException>().having(
            (PluginFormatException e) => e.message,
            'message',
            allOf(contains('"permissionReasons"'), contains('files')),
          ),
        ),
      );
      expect(
        () => PluginManifest.fromJson(
          _json(<String, Object?>{
            'permissions': <String>['files'],
            'permissionReasons': <String, Object?>{'files': 3},
          }),
        ),
        throwsA(isA<PluginFormatException>()),
      );
    });

    test('a requirement that is not one is refused with the key', () {
      // Mutation: read `maxColorAttachments>=four` as a feature name.
      for (final bad in <Object?>[
        <String>['maxColorAttachments>=four'],
        <String>[''],
        'compute',
      ]) {
        expect(
          () => PluginManifest.fromJson(
            _json(<String, Object?>{'requires': bad}),
          ),
          throwsA(
            isA<PluginFormatException>().having(
              (PluginFormatException e) => e.message,
              'message',
              contains('"requires"'),
            ),
          ),
          reason: '$bad',
        );
      }
    });

    test('a conflict or an optional dependency is read as dependsOn is', () {
      // Mutation: skip the parse of `conflicts` — a range that is not one is
      // kept, and the host throws at install instead of the reader here.
      for (final key in <String>['conflicts', 'optionalDependsOn']) {
        expect(
          () => PluginManifest.fromJson(
            _json(<String, Object?>{
              key: <String>['rival_ink ^banana'],
            }),
          ),
          throwsA(isA<PluginFormatException>()),
          reason: key,
        );
      }
    });
  });

  group('optional dependencies', () {
    test('a plugin whose optional dependency is missing installs', () {
      // Mutation: read `optionalDependsOn` into the dependency order as
      // `dependsOn` is — the set is refused, the dependency not among it.
      final manager = _manager()
        ..installAll(<Flutter3dPlugin>[
          _Plugin('acme_ink', optionalDependsOn: <String>['acme_paper']),
        ]);
      expect(manager.isEnabled('acme_ink'), isTrue);
    });

    test('one that is there installs first, and may be switched off', () {
      // Mutation: leave optional dependencies out of the order — acme_ink,
      // given first, installs before the paper it reads.
      final manager = _manager()
        ..installAll(<Flutter3dPlugin>[
          _Plugin('acme_ink', optionalDependsOn: <String>['acme_paper']),
          _Plugin('acme_paper'),
        ]);
      expect(manager.order, <String>['acme_paper', 'acme_ink']);
      expect(manager.isEnabled('acme_ink'), isTrue);
      // Mutation: count optional dependents in `disable` — this throws.
      manager
        ..disable('acme_paper')
        ..applyPending(1);
      expect(manager.isEnabled('acme_paper'), isFalse);
      expect(manager.isEnabled('acme_ink'), isTrue);
    });

    test('one there outside its range refuses the set, both numbers named', () {
      // Mutation: skip the range check for optional dependencies.
      expect(
        () => _manager().installAll(<Flutter3dPlugin>[
          _Plugin('acme_ink', optionalDependsOn: <String>['acme_paper ^2.0.0']),
          _Plugin('acme_paper', version: PluginVersion.parse('1.4.0')),
        ]),
        throwsA(
          isA<PluginException>().having(
            (PluginException e) => e.message,
            'message',
            allOf(contains('1.4.0'), contains('2.0.0')),
          ),
        ),
      );
    });
  });

  group('conflicts', () {
    test('the plugin naming the conflict is refused with the key', () {
      // Mutation: ignore `conflicts` — both install.
      final manager = _manager()
        ..installAll(<Flutter3dPlugin>[
          _Plugin('rival_ink'),
          _Plugin('acme_ink', conflicts: <String>['rival_ink']),
        ]);
      expect(manager.isEnabled('rival_ink'), isTrue);
      expect(manager.isEnabled('acme_ink'), isFalse);
      final status = _status(manager, 'acme_ink');
      expect(status.refusedBy, 'conflicts');
      expect(status.reason, allOf(contains('"conflicts"'), contains('rival')));
    });

    test('given first, the declarer is still the one refused', () {
      // Mutation: check conflicts against the plugins already on, in
      // install order — rival_ink, given second, is refused instead.
      final manager = _manager()
        ..installAll(<Flutter3dPlugin>[
          _Plugin('acme_ink', conflicts: <String>['rival_ink']),
          _Plugin('rival_ink'),
        ]);
      expect(manager.isEnabled('rival_ink'), isTrue);
      expect(manager.isEnabled('acme_ink'), isFalse);
    });

    test('a conflict outside its range is no conflict', () {
      // Mutation: compare ids only.
      final manager = _manager()
        ..installAll(<Flutter3dPlugin>[
          _Plugin('rival_ink', version: PluginVersion.parse('2.0.0')),
          _Plugin('acme_ink', conflicts: <String>['rival_ink <2.0.0']),
        ]);
      expect(manager.isEnabled('acme_ink'), isTrue);
    });

    test('enabling into a conflict throws, naming the key, either way', () {
      // Mutation: check only the enabled plugin's own `conflicts`.
      final manager = _manager()
        ..installAll(<Flutter3dPlugin>[
          _Plugin('rival_ink'),
          _Plugin('acme_ink', conflicts: <String>['rival_ink']),
        ]);
      expect(
        () => manager.enable('acme_ink'),
        throwsA(
          isA<PluginException>().having(
            (PluginException e) => e.message,
            'message',
            contains('"conflicts"'),
          ),
        ),
      );
      manager
        ..disable('rival_ink')
        ..applyPending(1)
        ..enable('acme_ink')
        ..applyPending(2);
      expect(manager.isEnabled('acme_ink'), isTrue);
      expect(
        () => manager.enable('rival_ink'),
        throwsA(
          isA<PluginException>().having(
            (PluginException e) => e.message,
            'message',
            allOf(contains('"conflicts"'), contains('acme_ink')),
          ),
        ),
      );
    });
  });

  group('the device', () {
    const phone = PluginDevice(
      features: <String>{'3d-textures'},
      limits: <String, int>{'maxColorAttachments': 4},
      nativeApi: 'metal',
    );

    test('a feature the device lacks leaves the plugin off, named', () {
      // Mutation: skip the requirements in `installAll`.
      final manager = _manager(device: phone)
        ..installAll(<Flutter3dPlugin>[
          _Plugin(
            'acme_fog',
            requires: const <PluginRequirement>[
              PluginRequirement.texture3D,
              PluginRequirement.compute,
            ],
          ),
          _Plugin(
            'acme_gbuffer',
            requires: <PluginRequirement>[
              PluginRequirement.colorAttachments(4),
            ],
          ),
          _Plugin(
            'acme_wide',
            requires: <PluginRequirement>[
              PluginRequirement.colorAttachments(8),
            ],
          ),
        ]);
      final fog = _status(manager, 'acme_fog');
      expect(fog.enabled, isFalse);
      expect(fog.refusedBy, 'requires');
      expect(fog.reason, allOf(contains('"requires"'), contains('compute')));
      expect(manager.isEnabled('acme_gbuffer'), isTrue);
      final wide = _status(manager, 'acme_wide');
      expect(wide.refusedBy, 'requires');
      expect(
        wide.reason,
        allOf(contains('maxColorAttachments'), contains('4')),
      );
      expect(
        () => manager.enable('acme_fog'),
        throwsA(
          isA<PluginException>().having(
            (PluginException e) => e.message,
            'message',
            contains('"requires"'),
          ),
        ),
      );
    });

    test('a host that names no device installs whatever is required', () {
      // A server, a test: nothing to hold a requirement to.
      final manager = _manager()
        ..installAll(<Flutter3dPlugin>[
          _Plugin(
            'acme_fog',
            requires: const <PluginRequirement>[PluginRequirement.compute],
            nativeApis: const <String>{'vulkan'},
          ),
        ]);
      expect(manager.isEnabled('acme_fog'), isTrue);
    });

    test('a native API it does not name leaves it off, named', () {
      // Mutation: skip `nativeApis` in `installAll`.
      final manager = _manager(device: phone)
        ..installAll(<Flutter3dPlugin>[
          _Plugin('acme_vk', nativeApis: const <String>{'vulkan', 'dx12'}),
          _Plugin('acme_mtl', nativeApis: const <String>{'Metal'}),
        ]);
      final vk = _status(manager, 'acme_vk');
      expect(vk.refusedBy, 'nativeApis');
      expect(vk.reason, allOf(contains('"nativeApis"'), contains('metal')));
      expect(manager.isEnabled('acme_mtl'), isTrue);
    });

    test('a backend it does not run on is named as the key', () {
      // Mutation: leave `refusedBy` null for a backend.
      final manager = _manager(backend: 'cpu')
        ..installAll(<Flutter3dPlugin>[
          _Plugin('acme_gpu', backends: const <BackendId>{BackendId.webgpu}),
        ]);
      expect(_status(manager, 'acme_gpu').refusedBy, 'backends');
    });
  });
}
