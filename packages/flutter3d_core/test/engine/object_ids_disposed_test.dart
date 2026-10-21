// A question about the next frame, asked of a renderer that is disposed
// before any frame answers it.
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

void main() {
  test('a frame of ids never drawn fails with where it was let go', () async {
    // Mutation: complete the question with the error alone, and the caller
    // awaiting it gets an empty stack trace with nothing to follow.
    final renderer = Renderer.create(device: FakeBackend());
    final ids = renderer.captureObjectIds();
    renderer.dispose();
    final _Outcome(:error, :stack) = await ids.then<_Outcome>(
      (_) => const _Outcome(null, null),
      onError: (Object error, StackTrace stack) => _Outcome(error, stack),
    );
    expect(error, isA<StateError>());
    expect(stack.toString(), contains('dispose'));
  });
}

/// How the question ended: the error and its stack, or neither.
final class _Outcome {
  const _Outcome(this.error, this.stack);

  final Object? error;
  final StackTrace? stack;
}
