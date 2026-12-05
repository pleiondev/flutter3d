/// The range `bindUniformBuffer` binds on Impeller, held to the contract
/// before flutter_gpu sees it.
///
/// flutter_gpu's `bindUniform` takes any `BufferView` and checks none of
/// what `PassEncoder.bindUniformBuffer` promises, so `impellerUniformRange`
/// is what refuses a buffer of the wrong usage, a range outside the buffer
/// and an offset off the device's alignment. It runs on the VM; the draw
/// through a bound buffer is `checkUniformBufferReachesTheStage` in the
/// conformance list, on the device.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/src/gpu_uniform_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

int _range({
  BufferUsage usage = BufferUsage.uniform,
  int length = 512,
  int offset = 0,
  int? size,
}) => impellerUniformRange(
  usage: usage,
  bufferLength: length,
  offsetInBytes: offset,
  sizeInBytes: size,
  alignment: 256,
);

void main() {
  test('a null size is the rest of the buffer', () {
    expect(_range(), 512);
    expect(_range(offset: 256), 256);
    expect(_range(offset: 256, size: 64), 64);
  });

  test('a buffer not made for uniforms is refused', () {
    // Mutation: drop the usage check, and a vertex buffer binds as a block
    // here and is refused by name on WebGL2 and WebGPU.
    expect(
      () => _range(usage: BufferUsage.vertex),
      throwsA(
        isA<ArgumentError>().having(
          (ArgumentError e) => '${e.message}',
          'message',
          contains('BufferUsage.uniform'),
        ),
      ),
    );
  });

  test('an offset off the alignment is refused', () {
    // Mutation: drop the alignment check, and Metal reads the block from
    // wherever the driver rounds the offset to.
    expect(
      () => _range(offset: 16),
      throwsA(
        isA<ArgumentError>().having(
          (ArgumentError e) => '${e.message}',
          'message',
          contains('minUniformBufferOffsetAlignment (256)'),
        ),
      ),
    );
  });

  test('a range outside the buffer is refused', () {
    expect(() => _range(offset: 256, size: 512), throwsRangeError);
    expect(() => _range(offset: -256), throwsRangeError);
    expect(() => _range(offset: 768), throwsRangeError);
  });
}
