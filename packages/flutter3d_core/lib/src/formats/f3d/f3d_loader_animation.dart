/// Reads `.f3d`'s animation clips and skins.
///
/// **A part of `f3d_loader.dart`, not a file of its own.** Every reader here
/// calls the private byte-view helpers (`_section`, `_recordOffset`, `_string`,
/// `_floats`, `_int32s`, ...) declared on `F3dDocument` in `f3d_loader.dart`.
/// A `part` keeps the phase in its own file without making those helpers
/// public.
part of 'f3d_loader.dart';

extension _F3dAnimation on F3dDocument {
  // --------------------------------------------------------------- animations

  List<AnimationClip> _readAnimations() {
    final table = _table(F3dSection.animations, F3dRecord.animation);
    final pointerTracks = _readPointerTracks();
    return <AnimationClip>[
      for (var i = 0; i < table.count; i++)
        () {
          final o = _recordOffset(
            F3dSection.animations,
            i,
            F3dRecord.animation,
          );
          final firstTrack = _view.getUint32(o + 8, Endian.little);
          final trackCount = _view.getUint32(o + 12, Endian.little);

          return AnimationClip(
            name: _string(
              _view.getUint32(o, Endian.little),
              _view.getUint32(o + 4, Endian.little),
            ),
            tracks: _interleave(<AnimationTrack>[
              for (var t = 0; t < trackCount; t++) _readTrack(firstTrack + t),
            ], pointerTracks[i] ?? const <_PositionedTrack>[]),
            extras: _extrasOf(F3dExtrasOwner.animation, i),
          );
        }(),
    ];
  }

  /// [nodeTracks] with each of [pointerTracks] put back at the position it
  /// was written from, in ascending position order.
  static List<AnimationTrack> _interleave(
    List<AnimationTrack> nodeTracks,
    List<_PositionedTrack> pointerTracks,
  ) {
    if (pointerTracks.isEmpty) return nodeTracks;
    final ordered = [...pointerTracks]
      ..sort((a, b) => a.position.compareTo(b.position));
    final tracks = [...nodeTracks];
    for (final _PositionedTrack(:position, :track) in ordered) {
      tracks.insert(position.clamp(0, tracks.length), track);
    }
    return tracks;
  }

  /// Section 24's tracks by clip, each with its position in that clip.
  ///
  /// A pointer this build cannot resolve — a property added by a later one —
  /// is dropped here, the same as a glTF channel naming it would be.
  Map<int, List<_PositionedTrack>> _readPointerTracks() {
    final table = _table(F3dSection.pointerTracks, F3dRecord.pointerTrack);
    final byClip = <int, List<_PositionedTrack>>{};
    for (var i = 0; i < table.count; i++) {
      final o = _at(F3dSection.pointerTracks, i, F3dRecord.pointerTrack);
      int word(int at) => _view.getUint32(o + at, Endian.little);

      final interpolationWord = word(8);
      final interpolation = interpolationOf(interpolationWord);
      if (interpolation == null) {
        throw F3dFormatException(
          'pointerTracks[$i] names interpolation $interpolationWord, which '
          'this build does not have.',
        );
      }
      final text = _string(word(32), word(36));
      final pointer = text == null ? null : AnimationPointer.tryParse(text);
      if (pointer == null) {
        // Not dropped in silence: the track is gone from what this build
        // reads, and from any file it writes from this document, so the
        // document says so where a converter's own notes go.
        _skippedPointers.add(
          'clip ${word(0)}: a pointer track to "${text ?? ''}", which this '
          'build does not animate, was skipped',
        );
        continue;
      }

      (byClip[word(0)] ??= <_PositionedTrack>[]).add(
        _PositionedTrack(
          word(4),
          _built(
            'pointer track $i',
            () => AnimationTrack(
              nodeIndex: -1,
              path: AnimationPath.pointer,
              interpolation: interpolation,
              componentCount: word(12),
              times: _floats(word(16), word(20)),
              values: _floats(word(24), word(28)),
              pointer: pointer,
            ),
          ),
        ),
      );
    }
    return byClip;
  }

  AnimationTrack _readTrack(int index) {
    final o = _recordOffset(F3dSection.tracks, index, F3dRecord.track);
    final pathWord = _view.getUint32(o + 4, Endian.little);
    final interpolationWord = _view.getUint32(o + 8, Endian.little);
    final path = animationPathOf(pathWord);
    final interpolation = interpolationOf(interpolationWord);

    if (path == null || interpolation == null) {
      throw F3dFormatException(
        'tracks[$index] names path $pathWord and interpolation '
        '$interpolationWord, which this build does not have.',
      );
    }

    final times = _floats(
      _view.getUint32(o + 16, Endian.little),
      _view.getUint32(o + 20, Endian.little),
    );
    final values = _floats(
      _view.getUint32(o + 24, Endian.little),
      _view.getUint32(o + 28, Endian.little),
    );
    return _built(
      'tracks[$index]',
      () => AnimationTrack(
        nodeIndex: _view.getUint32(o, Endian.little),
        path: path,
        interpolation: interpolation,
        componentCount: _view.getUint32(o + 12, Endian.little),
        times: times,
        values: values,
      ),
    );
  }

  // -------------------------------------------------------------------- skins

  List<ModelSkin> _readSkins() {
    final table = _table(F3dSection.skins, F3dRecord.skin);
    return <ModelSkin>[
      for (var i = 0; i < table.count; i++)
        () {
          final o = _recordOffset(F3dSection.skins, i, F3dRecord.skin);
          final jointCount = _view.getUint32(o + 12, Endian.little);
          final matrices = _floats(
            _view.getUint32(o + 16, Endian.little),
            jointCount * 16,
          );
          final root = _view.getInt32(o + 20, Endian.little);

          return ModelSkin(
            name: _string(
              _view.getUint32(o, Endian.little),
              _view.getUint32(o + 4, Endian.little),
            ),
            joints: _int32s(
              _view.getUint32(o + 8, Endian.little),
              jointCount,
            ).toList(),
            inverseBindMatrices: <Matrix4>[
              for (var j = 0; j < jointCount; j++)
                Matrix4.fromFloat32List(
                  Float32List.sublistView(matrices, j * 16, j * 16 + 16),
                ),
            ],
            skeletonRoot: root < 0 ? null : root,
            extras: _extrasOf(F3dExtrasOwner.skin, i),
          );
        }(),
    ];
  }
}
