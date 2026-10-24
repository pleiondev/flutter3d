/// A module's ABI hash: what a toolchain stamps into it, and what the loader
/// refuses when this engine does not reproduce it.
///
///     dart test test/wasm_abi_hash_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_plugin_runtime/src/wasm/wasm.dart';
import 'package:test/test.dart';

import 'wasm/assemble.dart';

Matcher _refused(String saying) => throwsA(
  isA<WasmException>().having((r) => r.message, 'message', contains(saying)),
);

Uint8List _reading(List<String> imports) {
  final m = ModuleBuilder();
  for (final name in imports) {
    m.import(name, name == 'field_len' ? 1 : 2, 1);
  }
  m.abi();
  return m.build();
}

/// A custom section named [name] holding [payload].
List<int> _custom(String name, List<int> payload) {
  final n = utf8.encode(name);
  return <int>[...u32(n.length), ...n, ...payload];
}

void main() {
  test('the hash covers the imports a module makes, and only those', () {
    // Mutation: hash the host's whole vocabulary, and a minor that adds an
    // import changes every module's hash; leave the signature out, and a
    // changed one passes.
    final a = wasmAbiHash(const <String>['field_get', 'field_len']);
    expect(a, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(wasmAbiHash(const <String>['field_len', 'field_get']), a);
    expect(wasmAbiHash(const <String>['field_len']), isNot(a));
    expect(
      wasmAbiHash(const <String>['field_get', 'field_len']),
      isNot(
        wasmAbiHash(const <String>[
          'field_get',
          'field_len',
        ], kind: WasmModuleKind.render),
      ),
    );
  });

  test('a stamped module decodes and says the hash it carries', () {
    // Mutation: skip the custom section as before, and the stamp is never
    // read back.
    final stamped = withWasmAbiHash(_reading(const <String>['field_get']));
    final module = WasmModule.decode(stamped);
    expect(module.declaredAbiHash, module.abiHash);
    expect(module.abiHash, wasmAbiHash(const <String>['field_get']));
    expect(
      WasmModule.decode(_reading(const <String>[])).declaredAbiHash,
      isNull,
    );
    expect(() => withWasmAbiHash(stamped), _refused('already carries'));
  });

  test('a hash this engine does not reproduce is refused, naming both', () {
    // Mutation: drop the comparison, and a module built against an engine
    // that links its imports differently loads here.
    final foreign = wasmAbiHash(const <String>['field_get', 'publish']);
    final m = ModuleBuilder()
      ..import('field_get', 2, 1)
      ..abi()
      ..section(0, _custom(wasmAbiHashSection, ascii.encode(foreign)));
    expect(
      () => WasmModule.decode(m.build()),
      _refused('${foreign.substring(0, 12)}…'),
    );
  });

  test('a section that is not a hash is refused', () {
    // Mutation: accept any payload, and a truncated stamp passes unchecked.
    final m = ModuleBuilder()
      ..abi()
      ..section(0, _custom(wasmAbiHashSection, ascii.encode('abc')));
    expect(
      () => WasmModule.decode(m.build()),
      _refused('not 64 lowercase hexadecimal digits'),
    );
    final other = ModuleBuilder()
      ..abi()
      ..section(0, _custom('producers', const <int>[1, 2, 3]));
    expect(() => WasmModule.decode(other.build()), returnsNormally);
  });
}
