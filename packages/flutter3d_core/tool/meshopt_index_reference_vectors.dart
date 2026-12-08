// A tool, not a fixed step: nothing it computes is part of a run a
// replay repeats.
// ignore_for_file: flutter3d_lints/step_prefixes_dart_math

// ignore_for_file: avoid_print — a command-line tool whose whole output is
// stdout, meant to be piped into a file.

/// `fmt-30n`'s own one-time ground-truth check for the index codec — see
/// `meshopt_reference_vectors.dart`'s own top comment; this is the same
/// idea, for `meshopt_index_codec.dart` instead.
///
///     dart run tool/meshopt_index_reference_vectors.dart > /tmp/meshopt_index_vectors.json
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter3d_core/src/formats/meshopt/meshopt_index_codec.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> _grid(int rows, int cols) => <int>[
  for (var row = 0; row < rows; row++)
    for (var col = 0; col < cols; col++) ...<int>[
      row * (cols + 1) + col,
      row * (cols + 1) + col + 1,
      (row + 1) * (cols + 1) + col,
      (row + 1) * (cols + 1) + col,
      row * (cols + 1) + col + 1,
      (row + 1) * (cols + 1) + col + 1,
    ],
];

/// One vector to encode: a label and the index list.
final class _IndexCase {
  const _IndexCase(this.label, this.indices);

  final String label;
  final List<int> indices;
}

void main() {
  final random = Random(9);
  final cases = <Map<String, Object?>>[
    for (final entry in <_IndexCase>[
      _IndexCase('single triangle', <int>[0, 1, 2]),
      _IndexCase('quad, shared edge', <int>[0, 1, 2, 0, 2, 3]),
      _IndexCase('a 20x20 grid', _grid(20, 20)),
      _IndexCase('a 40x40 grid', _grid(40, 40)),
      _IndexCase('random indices', <int>[
        for (var i = 0; i < 300; i++) random.nextInt(1 << 20),
      ]),
      _IndexCase('degenerate, all zero', <int>[for (var i = 0; i < 30; i++) 0]),
      _IndexCase('empty', <int>[]),
    ])
      {
        'label': entry.label,
        'count': entry.indices.length,
        'indices': entry.indices,
        'encodedHex': _hex(encodeMeshoptIndexBuffer(entry.indices)),
      },
  ];

  print(jsonEncode(cases));
}
