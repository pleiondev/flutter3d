/// `FramePacing` compares by value, so a view's settings holding one built
/// at run time are equal to the same settings built again.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';

final class _Never extends PacingPolicy {
  const _Never();

  @override
  bool? hold(PacingContext context) => false;
}

void main() {
  test('two pacings with the same fields are equal, and hash alike', () {
    // Mutation: leave `stallThreshold` out of `==`, and two pacings that
    // report different builds compare equal.
    FramePacing made(int frames) => FramePacing(framesInFlight: frames);
    expect(made(2), made(2));
    expect(made(2).hashCode, made(2).hashCode);
    expect(made(2), isNot(made(3)));
    expect(
      const FramePacing(holdWhenBehind: false),
      isNot(const FramePacing()),
    );
    expect(
      const FramePacing(stallThreshold: Duration(milliseconds: 4)),
      isNot(const FramePacing()),
    );
    expect(
      const FramePacing().copyWith(framesInFlight: 2),
      const FramePacing(framesInFlight: 2),
    );
  });

  test('a policy is the same policy only when it is the same object', () {
    const never = _Never();
    final policy = _Never();
    expect(const FramePacing(policy: never), const FramePacing(policy: never));
    expect(FramePacing(policy: policy), isNot(const FramePacing(policy: never)));
    expect(
      FramePacing(policy: policy).copyWith(clearPolicy: true),
      const FramePacing(),
    );
  });
}
