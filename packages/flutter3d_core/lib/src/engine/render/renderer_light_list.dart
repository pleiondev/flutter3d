/// The light list: every scene light in one texture, and which rows a draw
/// reads — `gfx-74n`.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// **What the cap actually was.** Eight is the cap on one *draw*, not on a
/// scene: `gfx-12n` already picks the eight lights that reach each object, so a
/// night map may carry two hundred torches with every object lit by its own
/// eight. What that cannot do is light one object with more than eight, and the
/// place it shows is a surface large enough to touch many at once — a ground
/// plane whose bounding sphere reaches every torch scores them all at distance
/// zero and keeps the eight brightest.
///
/// **A texture rather than a wider uniform block.** The four `vec4` arrays in
/// `FragInfo` are uploaded on every draw, so widening them to thirty-two lights
/// would be a two-kilobyte upload per draw in every scene, including every
/// scene with one light. The light *data* is the same for every draw in the
/// frame, so it belongs in something built once a frame; what differs per draw
/// is which of them reach it, and that is a list of row numbers.
///
/// **Built once a frame, and only when a scene overflows.** A scene inside the
/// eight slots never makes a texture, binds a one-by-one stand-in, and runs the
/// loop it has always run over the arrays it has always read. That is why not
/// one of the forty-four recorded frames moves: the path they take is
/// untouched, rather than compared against afterwards.
part of 'renderer.dart';

/// Floats one light's row holds: four texels of four.
const int _kLightRowFloats = 16;

/// The tallest light list the cells may make: the height WebGL 2 promises,
/// twice over, which every backend here exceeds.
const int _kMaxListRows = 4096;

extension _LightList on Renderer {
  /// Builds this frame's light texture from [lights]' candidates.
  ///
  /// Returns null when the scene fits in the slots, which is the case that must
  /// cost nothing: no allocation, no upload, no texture.
  ///
  /// Rows are candidates in scene order, so a draw's tail — which
  /// `LightBuffer.extraIndices` gives as candidate indices — is a list of row
  /// numbers with no mapping in between.
  /// Whether [lights]' rows and the view's cells fit one list texture — the
  /// cells reach the draws only when they do.
  bool _clusterRowsFit(LightBuffer lights) =>
      lights.candidates.length +
          LightClusters.headerRows +
          _lightClusters.entryRows <=
      _kMaxListRows;

  TextureHandle? _buildLightList(LightBuffer lights) {
    final count = lights.candidates.length;
    if (count <= LightBuffer.maxLights) return null;

    // **Compared, not keyed on `sceneChangeEpoch`.** The epoch covers a
    // light that moved, appeared or vanished, and nothing else: colour,
    // intensity, range and the cone are plain fields on `LightNode` that
    // advance no counter, so a torch flickering in place kept the row it was
    // first uploaded with for as long as nothing else in the scene moved.
    // Writing the rows costs sixteen floats a light, far less than the upload
    // it decides about, and the comparison is what makes skipping it honest.
    // `L6`: the view's cells after the light rows, headers then entries, in
    // the one texture a lit stage already samples. A view so crowded that
    // they would outgrow a texture every backend can make reads the draws'
    // own tails instead.
    //
    // Decided where the cells are built (`_clusterRowsFit`), not here: this
    // runs at the first draw that binds the list, after that draw has chosen
    // its lights, and a draw that chose believing the cells were on chose
    // with no fade. Kept as a guard for a caller that reaches it first.
    if (_clustersActive && !_clusterRowsFit(lights)) {
      _clustersActive = false;
    }

    // **Once a view, not once a draw.** Every lit draw asks, and the rows
    // are the view's, not the draw's: the same table, the same cells. With
    // the cells in, writing and comparing them is thousands of rows, and
    // done per draw it was most of a frame of 270 lit draws.
    // [_lightListEpoch] advances wherever the rows can change between two
    // asks — see the field.
    if (_lightListTexture != null &&
        identical(lights, _lightListBuiltFrom) &&
        _clustersActive == _lightListBuiltClustered &&
        _lightListEpoch == _lightListBuiltEpoch) {
      return _lightListTexture;
    }
    // Forgotten until the list is in place: a device that refuses the
    // upload leaves the old texture, and the next draw asks again.
    _lightListBuiltFrom = null;

    final rowCount = _clustersActive
        ? count + LightClusters.headerRows + _lightClusters.entryRows
        : count;
    final length = rowCount * _kLightRowFloats;
    if (_lightListScratch.length < length) {
      _lightListScratch = Float32List(length);
    }
    final rows = Float32List.sublistView(_lightListScratch, 0, length);
    _lightListBuilds++;
    for (var i = 0; i < count; i++) {
      lights.writeCandidateRow(i, rows, i * _kLightRowFloats);
      _writeShadowRow(lights.candidates[i], rows, i * _kLightRowFloats);
    }
    if (_clustersActive) {
      _lightClusters.write(rows, count * _kLightRowFloats);
      _clusterHeaderRow = count;
      _clusterEntryRow = count + LightClusters.headerRows;
    }
    if (_lightListTexture != null && _sameRows(rows, _lightListUploaded)) {
      return _builtFrom(lights);
    }

    final previous = _lightListTexture;
    _lightListTexture = device.createTextureFromPixels(
      width: 4,
      height: rowCount,
      format: TextureFormat.r32g32b32a32Float,
      pixels: ByteData.sublistView(rows),
    );
    _lightListUploaded = Float32List.fromList(rows);
    _lightListRows = rowCount;
    // After the new one is made rather than before: a device that refuses the
    // upload leaves the frame with the texture it had rather than with none.
    if (previous != null) _destroyAfterFrame(previous);
    return _builtFrom(lights);
  }

  /// Notes what the list now in place was built from, and returns it.
  TextureHandle? _builtFrom(LightBuffer lights) {
    _lightListBuiltFrom = lights;
    _lightListBuiltClustered = _clustersActive;
    _lightListBuiltEpoch = _lightListEpoch;
    return _lightListTexture;
  }

  /// Writes which atlas row [light] owns into the two lanes its row leaves
  /// free, for the fog — `S4`.
  ///
  /// The cone texel's z and w, which a point's or a spot's row never uses: z
  /// is the atlas row plus one, nought when the light holds none, and w its
  /// shape as [_writeShadowSlots] gives it, one for a spot's single tile. A
  /// draw learns its lights' rows from its own slot table; the air has no
  /// draw, only the cell's list of rows, so the row carries it. A rectangle's
  /// row keeps them, because its cone texel holds an edge: a rectangle that
  /// holds an atlas row shadows the surfaces its draws light, through their
  /// slot tables, and lights the air unshadowed.
  void _writeShadowRow(LightNode light, Float32List rows, int at) {
    if (light.type.base == LightType.area) return;
    final row = _shadowRowOf[light];
    rows[at + 14] = row == null ? 0.0 : row + 1.0;
    rows[at + 15] = row == null ? 0.0 : _shadowRowShape[row];
  }

  static bool _sameRows(Float32List a, Float32List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Binds the list a draw reads, and the stand-in when it reads none.
  ///
  /// **Always, for both halves.** A declared sampler nobody binds is a native
  /// crash on Metal rather than a black texture, and a declared block nobody
  /// writes is the other way this repository has already drawn a wrong picture
  /// with no error anywhere. A draw with no tail binds a count of nought and a
  /// one-by-one texture it never reads.
  void _bindLightList(
    PassEncoder pass,
    ShaderHandle stage,
    LightBuffer drawLights,
    TextureHandle? texture,
  ) {
    // `L6`: a draw in a clustered view reads its tail from the cell, and
    // hands the shader the rows its slots hold so a cell's copy is skipped.
    final clustered = _clustersActive && texture != null;
    final count = texture == null || clustered
        ? 0
        : math.min(drawLights.extraCount, LightBuffer.maxExtraLights);

    _lightListParams[0] = count.toDouble();
    _lightListParams[1] = count == 0 && !clustered ? 0.0 : 0.25;
    _lightListParams[2] = count == 0 && !clustered ? 0.0 : 1.0 / _lightListRows;
    _lightListParams[3] = 0.0;
    _lightListInfo.clusterViewProjection.setAll(
      0,
      _lightClusters.viewProjection.storage,
    );
    _lightListInfo.clusterGrid
      ..[0] = LightClusters.tilesX.toDouble()
      ..[1] = LightClusters.tilesY.toDouble()
      ..[2] = LightClusters.slices.toDouble()
      ..[3] = clustered ? 1.0 : 0.0;
    _lightListInfo.clusterDepth
      ..[0] = _lightClusters.near
      ..[1] = _lightClusters.sliceScale
      ..[2] = _clusterHeaderRow.toDouble()
      ..[3] = _clusterEntryRow.toDouble();
    for (var i = 0; i < LightBuffer.maxLights; i++) {
      _lightListInfo.slotRows[i] = i < drawLights.count
          ? drawLights.slotCandidates[i].toDouble()
          : -1.0;
    }
    for (var i = 0; i < LightBuffer.maxExtraLights; i++) {
      _lightListIndices[i] = i < count
          ? drawLights.extraIndices[i].toDouble()
          : 0.0;
      _lightListScales[i] = i < count ? drawLights.extraScales[i] : 0.0;
    }

    pass
      ..bindBlock(stage, _lightListInfo)
      ..bindTexture(
        stage,
        'light_list_texture',
        texture ?? fallbackBlack,
        // Nearest and clamped: a row holds a light's numbers, and a filtered
        // read halfway between two rows would invent a light that is the
        // average of two.
        sampler: SamplerDescriptor.nearestClamp,
      );
  }
}
