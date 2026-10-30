/// `_ModelerScreenState`'s own view-only screen: what a build compiled with
/// `--dart-define=FLUTTER3D_MODELER_MODE=viewer` shows instead of the
/// editor's three shells — see `app_config.dart`'s own [kViewerOnly] — and
/// so what the share page on models.pleion.dev frames.
///
/// **The same document, drawn by the product viewer.** The model opens
/// through the ordinary path and is shown by a `ModelViewer3D`
/// (`ui/document_viewer.dart`), framed when it arrives and turned within
/// the viewer's limits, so a shared model looks as it would on a product
/// page built with the widget. The shading modes and the project's lighting
/// reach it as its settings; the editor's own viewport stays the editor's.
/// What is left out is every tool, panel, key and menu that edits, the
/// autosave and the save-back. A preview picture is still captured for the
/// owner, once the viewer has the document in its scene: `screen/files.dart`
/// owes it, [_documentLoaded] pays it.
// ignore_for_file: invalid_use_of_protected_member
part of 'modeler_screen.dart';

extension _ViewerParts on _ModelerScreenState {
  Widget _viewerScreen(ModelerReady state) {
    final ModelerStage stage = state.stage;
    final AppLocalizations l = AppLocalizations.of(context);
    final RenderSettings lit = (stage.lighting ?? LightingSync()).apply(
      const RenderSettings(),
      state.project.lighting,
    );
    return DocumentWindowTitle(
      name: state.documentName,
      isDirty: false,
      child: Scaffold(
        body: Column(
          children: <Widget>[
            ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      state.documentName,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    SegmentedButton<ShadingMode>(
                      showSelectedIcon: false,
                      segments: <ButtonSegment<ShadingMode>>[
                        ButtonSegment<ShadingMode>(
                          value: ShadingMode.material,
                          label: Text(l.propMaterial),
                        ),
                        ButtonSegment<ShadingMode>(
                          value: ShadingMode.normals,
                          label: Text(l.propNormals),
                        ),
                        ButtonSegment<ShadingMode>(
                          value: ShadingMode.wireframe,
                          label: Text(l.propWire),
                        ),
                      ],
                      selected: <ShadingMode>{_shading},
                      onSelectionChanged: (Set<ShadingMode> picked) =>
                          setState(() => _shading = picked.first),
                    ),
                    IconButton(
                      tooltip: 'Frame the model',
                      icon: const Icon(Icons.center_focus_strong_outlined),
                      onPressed: () {
                        if (_documentViewer.isAttached) _documentViewer.frame();
                      },
                    ),
                    Text(
                      '${state.project.triangleCount} triangles · '
                      '${state.project.materials.length} materials',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: DocumentViewer(
                      project: state.project,
                      name: state.documentName,
                      controller: _documentViewer,
                      settings: settingsFor(_shading, lit, edgesDrawn: false),
                      // The screen's own device, borrowed: one canvas on
                      // the page, the one the preview capture finds.
                      device: DeviceSettings(device: _device),
                      onLoaded: (_) => _documentLoaded(),
                      onError: (Model3DFailure failure) =>
                          _cubit.say('could not show the model: $failure'),
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: ListenableBuilder(
                      listenable: _documentViewer.orbit,
                      builder: (BuildContext context, Widget? _) {
                        final orbit = _documentViewer.orbit;
                        return OrientationDial(
                          yaw: orbit.isAttached ? orbit.yaw : 0.0,
                          pitch: orbit.isAttached ? orbit.pitch : 0.0,
                          onPressed: (ViewAxis axis) {
                            if (!orbit.isAttached) return;
                            final view = const OrientationGizmo().viewAlong(
                              axis,
                              fromYaw: orbit.yaw,
                            );
                            orbit.flyTo(yaw: view.yaw, pitch: view.pitch);
                          },
                        );
                      },
                    ),
                  ),
                  if (_report case final String said)
                    MeasurementReportOverlay(said: said),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The viewer has the document in its scene: the preview picture
  /// `screen/files.dart` owes the owner is taken now, two frames on, once
  /// the framed model has reached the canvas.
  void _documentLoaded() {
    final owed = _previewOwed;
    if (owed == null) return;
    _previewOwed = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(
          _sendPreviewCapture(
            modelId: owed.modelId,
            sourceSha: owed.sourceSha,
            csrf: owed.csrf,
          ),
        );
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }
}
