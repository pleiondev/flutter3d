/// A kernel source written for each version of the language reads, and
/// runs, as it did when that version was current.
///
///     dart test test/kernel_version_fixtures_test.dart
///
/// `test/fixtures/kernel/v<N>/` holds sources of version N; a version
/// without a directory is a version nobody can show still reads. The
/// results are recorded here, by hand, from the version they were written
/// in, and never regenerated.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_shaders/kernel.dart';
import 'package:test/test.dart';

/// Each fixture, by its path under `test/fixtures/kernel/`: the version it
/// reads as, and the `values` buffer (handed `1 … 8`) and `count` buffer
/// (where it has one) after one dispatch of two workgroups.
const Map<String, ({int version, List<int> values, List<int>? count})>
_recorded = <String, ({int version, List<int> values, List<int>? count})>{
  'v1/scale.kernel': (
    version: 1,
    values: <int>[2, 5, 8, 11, 14, 17, 20, 23],
    count: null,
  ),
  'v1/unversioned.kernel': (
    version: 1,
    values: <int>[3, 6, 9, 12, 1, 2, 3, 4],
    count: null,
  ),
  'v2/count.kernel': (
    version: 2,
    values: <int>[2, 3, 4, 5, 6, 7, 8, 9],
    count: <int>[4, 4],
  ),
  'v3/reverse.kernel': (
    version: 3,
    values: <int>[4, 3, 2, 1, 8, 7, 6, 5],
    count: <int>[10, 26],
  ),
};

ByteData _u32(List<int> values) {
  final data = ByteData(values.length * 4);
  for (var i = 0; i < values.length; i++) {
    data.setUint32(i * 4, values[i], Endian.little);
  }
  return data;
}

List<int> _read(ByteData data) => <int>[
  for (var i = 0; i < data.lengthInBytes ~/ 4; i++)
    data.getUint32(i * 4, Endian.little),
];

void main() {
  const root = 'test/fixtures/kernel';

  test('every version this build reads has its fixtures', () {
    // Mutation: raise `kernelLanguageVersion` without adding v3/, and the
    // new version has nothing showing it reads.
    for (
      var version = kernelLanguageFirstVersion;
      version <= kernelLanguageVersion;
      version++
    ) {
      final dir = Directory('$root/v$version');
      expect(dir.existsSync(), isTrue, reason: '$root/v$version');
      expect(
        dir.listSync().whereType<File>().where(
          (File f) => f.path.endsWith('.kernel'),
        ),
        isNotEmpty,
        reason: '$root/v$version holds no source',
      );
    }
    final onDisk = <String>{
      for (final file in Directory(root).listSync(recursive: true))
        if (file is File && file.path.endsWith('.kernel'))
          file.path.substring(root.length + 1),
    };
    expect(onDisk, _recorded.keys.toSet(), reason: 'each fixture is recorded');
  });

  for (final MapEntry(key: path, value: recorded) in _recorded.entries) {
    test('$path reads as version ${recorded.version}, as before', () {
      // Mutation: read a source without a `kernel` line as the current
      // version, and v1/unversioned.kernel says version 2.
      final kernel = ComputeKernel.parse(
        File('$root/$path').readAsStringSync(),
      );
      expect(kernel.languageVersion, recorded.version);
      final values = _u32(<int>[1, 2, 3, 4, 5, 6, 7, 8]);
      final count = ByteData(8);
      kernel.toDartKernel().dispatch(
        KernelInputs(
          buffers: <String, ByteData>{
            'values': values,
            if (recorded.count != null) 'count': count,
          },
        ),
        2,
      );
      expect(_read(values), recorded.values);
      if (recorded.count case final expected?) {
        expect(_read(count), expected);
      }
    });
  }
}
