/// The Wasm plugin ABI's vocabulary file is what the host reads.
///
///     dart test test/wasm_vocabulary_test.dart
library;

import 'dart:io';

import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart'
    show wasmPluginAbiMax;
import 'package:test/test.dart';

import '../tool/wasm_vocabulary.dart';

void main() {
  test('api/wasm_abi.vocabulary is what the host reads', () {
    // Mutation: add an import to `wasmImportSince` without running
    // tool/wasm_vocabulary.dart, and the file is stale.
    expect(
      File(wasmVocabularyPath).readAsStringSync(),
      wasmVocabularySnapshot(),
      reason: 'run dart run tool/wasm_vocabulary.dart',
    );
  });

  test('every import and export carries the signature the host links', () {
    // Mutation: give `field_get` a third parameter in module.dart, and its
    // line changes, which the vocabulary rule reads as a dropped line.
    final lines = wasmVocabularySnapshot().split('\n');
    expect(lines, contains('wasm import f3d field_get (i32,i32)->i32 1'));
    expect(lines, contains('wasm render import f3d param (i32,i32,f32)->() 3'));
    expect(lines, contains('wasm render import f3d time ()->f32 3'));
    expect(lines, contains('wasm export f3d_abi ()->i32 1'));
    expect(lines, contains('wasm export f3d_render_node (i32,i32)->() 3'));
    for (final line in lines.where(
      (String l) => l.contains(' import ') || l.contains(' export '),
    )) {
      expect(
        line,
        matches(RegExp(r' \([if32,]*\)->(\(\)|i32|f32) \d+$')),
        reason: line,
      );
    }
  });

  test('every import and export arrived in an ABI this host runs', () {
    final lines = wasmVocabularySnapshot()
        .split('\n')
        .where((String line) => line.isNotEmpty && !line.startsWith('#'));
    expect(lines, contains('wasm import f3d field_frac (i32)->i32 2'));
    expect(lines, contains('wasm minimum 1'));
    for (final line in lines) {
      expect(
        int.parse(line.split(' ').last),
        inInclusiveRange(1, wasmPluginAbiMax),
        reason: line,
      );
    }
  });
}
