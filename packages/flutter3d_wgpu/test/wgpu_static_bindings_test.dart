/// Which blocks the wgpu drawing device binds at a fixed offset: none while
/// a pair's blocks fit in the device's dynamic limit, and the first ones
/// over it, the way the grass stages need on Metal.
library;

import 'package:flutter3d_wgpu/src/wgpu_static_bindings.dart';
import 'package:test/test.dart';

void main() {
  // The grass pair's shape: the vertex stage's group of four blocks and the
  // fragment stage's six, ten in all.
  const grass = <List<int>>[
    <int>[0, 1, 2, 3],
    <int>[0, 1, 2, 3, 4, 5],
  ];

  test('a pair within the limit keeps every block dynamic', () {
    expect(wgpuStaticBindings(grass, 10), <Set<int>>[<int>{}, <int>{}]);
    expect(wgpuStaticBindings(grass, 12), <Set<int>>[<int>{}, <int>{}]);
  });

  test('over the limit, the first blocks in group order are fixed', () {
    // Eight is wgpu's limit on Metal: two blocks over, both from the
    // vertex stage's group, so the fragment stage's group stays cached.
    expect(wgpuStaticBindings(grass, 8), <Set<int>>[
      <int>{0, 1},
      <int>{},
    ]);
    expect(wgpuStaticBindings(grass, 3), <Set<int>>[
      <int>{0, 1, 2, 3},
      <int>{0, 1, 2},
    ]);
  });

  test('a group without blocks has an empty set in its place', () {
    expect(
      wgpuStaticBindings(const <List<int>>[
        <int>[],
        <int>[4, 7],
      ], 1),
      <Set<int>>[
        <int>{},
        <int>{4},
      ],
    );
  });
}
