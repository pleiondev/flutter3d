/// What the running flutter_gpu has past the floor, asked by name: the
/// compute pass of flutter/flutter#193805 and the texture arrays of
/// flutter/flutter#190036, reported as features and in the refusal's words.
///
/// `FlutterGpuReach.probe` takes the context as an object, so these run on
/// the VM against stand-ins for a floor context and a newer one.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/src/gpu_upstream.dart';
import 'package:flutter_test/flutter_test.dart';

/// A context as the supported Flutter stable has it: neither getter.
final class _FloorContext {}

/// A context as a Flutter that carries both changes has it.
final class _NewerContext {
  _NewerContext({this.compute = true, this.arrays = true});

  final bool compute;
  final bool arrays;

  bool get supportsCompute => compute;
  bool get doesSupportTextureArrays => arrays;
}

const List<String> _floorTypes = <String>[
  'texture2D',
  'texture2DMultisample',
  'textureCube',
  'textureExternalOES',
];

void main() {
  test('the floor has neither, and its refusal says when each lights up', () {
    // Mutation: report compute without asking, and a floor app lists a
    // feature no call on it can deliver.
    final reach = FlutterGpuReach.probe(
      _FloorContext(),
      textureTypes: _floorTypes,
    );
    expect(reach, FlutterGpuReach.floor);
    expect(reach.features, isEmpty);
    expect(reach.computeRefusal, contains('flutter/flutter#193805'));
    expect(reach.computeRefusal, contains('not yet on the supported Flutter'));
    expect(reach.computeRefusal, isNot(contains('188480')));
    expect(reach.textureArraysRefusal, contains('flutter/flutter#190036'));
  });

  test('a newer flutter_gpu is found by its own getters and enum value', () {
    final reach = FlutterGpuReach.probe(
      _NewerContext(),
      textureTypes: <String>[..._floorTypes, 'texture2DArray'],
    );
    expect(reach.features, <DeviceFeature>{
      DeviceFeature.compute,
      DeviceFeature.textureArrays,
    });
    expect(reach.computeRefusal, contains('this Flutter\'s flutter_gpu has'));
    expect(reach.textureArraysRefusal, contains('they light up when'));
  });

  test(
    'a context that answers no, or an SDK without the enum value, is no',
    () {
      expect(
        FlutterGpuReach.probe(
          _NewerContext(compute: false, arrays: true),
          textureTypes: _floorTypes,
        ).features,
        isEmpty,
      );
      expect(
        FlutterGpuReach.probe(
          _NewerContext(compute: true, arrays: false),
          textureTypes: <String>[..._floorTypes, 'texture2DArray'],
        ).features,
        <DeviceFeature>{DeviceFeature.compute},
      );
    },
  );
}
