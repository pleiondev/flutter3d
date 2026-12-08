/// That a shader is keyed the way the manifest spells it, whatever the host
/// uses to separate path segments.
///
/// `loadShaders` fills `sources` from `File.path` and then answers the
/// manifest's `shaders/lighting/unlit.frag` out of that map, throwing
/// `StateError('$name names $file, which is not in shaders/')` when a name is
/// missing. On Windows `File.path` is `...\shaders\lighting\unlit.frag`, so a
/// key taken from it verbatim is `lighting\unlit.frag` and never matches: every
/// shader reads as missing and nothing builds, which is `#92`.
///
/// The test is on the name alone rather than on a `loadShaders` run, because a
/// Windows path cannot be produced on the host that runs it — the separator is
/// the whole of the difference, and it is the whole of what this holds.
library;

import 'package:flutter3d_shaders/src/source_package.dart';
import 'package:test/test.dart';

void main() {
  test('a Windows path keys a shader the way the manifest spells it', () {
    // Mutation: drop the `replaceAll(r'\', '/')` from `shaderName`, which is
    // what the key was — fails here and in the test below, and nowhere else,
    // because no other host produces a backslash.
    expect(
      shaderName(r'C:\app\shaders', r'C:\app\shaders\lighting\unlit.frag'),
      'lighting/unlit.frag',
    );
  });

  test('a POSIX path is unchanged', () {
    // Mutation: none, deliberately. This is the half the fix must not move: a
    // normalisation that also rewrote a POSIX path would pass the test above
    // and break every host that was already working.
    expect(
      shaderName('/app/shaders', '/app/shaders/lighting/unlit.frag'),
      'lighting/unlit.frag',
    );
  });

  test('the key is the one the manifest asks for', () {
    // Mutation: the same one as above, and it fails as `false` here rather
    // than as a mismatched string — the shape the lookup in `loadShaders` has,
    // where a wrong key is a shader reported missing rather than an error at
    // the point the name was made.
    final sources = <String, String>{
      shaderName(r'C:\app\shaders', r'C:\app\shaders\lighting\unlit.frag'): '',
    };
    expect(
      sources.containsKey(
        'shaders/lighting/unlit.frag'.replaceFirst('shaders/', ''),
      ),
      isTrue,
    );
  });
}
