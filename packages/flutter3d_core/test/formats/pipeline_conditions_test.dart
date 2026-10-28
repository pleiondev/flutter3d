/// `when:` in an `f3d.pipeline`: one file read as the phone frame, the
/// desktop frame, a mirror's and each eye of a headset's, and a view naming
/// the pipeline it draws with.
///
///     dart test test/formats/pipeline_conditions_test.dart
///
/// Mutation: let `PipelineCondition.holdsFor` ignore `unknown` and a later
/// minor's narrower node runs everywhere; drop the `_WhenNode` wrap in
/// `RendererSteps.fromDocument` and the phone frame keeps the desktop's
/// pass; read no `CameraViewSettings.pipeline` in `RendererSteps._framed`
/// and the mirror keeps its bloom; skip the per-view check in
/// `_WhenNode.execute` and the right eye draws the left eye's pass.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show BackendId, DocumentFormatException, FormatDocument, FormatSpec;
import 'package:test/test.dart';

/// Reads and writes the scene's light in place, counting the views it ran
/// for.
final class _Pass extends RenderNode {
  _Pass(this.name);

  @override
  final String name;

  final List<int> ranFor = <int>[];

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    ranFor.add(frame.viewIndex);
    frame.resources.provide(
      FrameResourceIds.hdrColor,
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
  }
}

/// Makes a [_Pass] per node, keeping each so a test can ask what it ran.
final class _PassKind extends PipelineNodeKind {
  final Map<String, _Pass> made = <String, _Pass>{};

  @override
  String get name => 'acme.pass';

  @override
  RenderNode create(PipelineNodeContext context) =>
      made[context.node.name] = _Pass(context.node.name);
}

/// The one file: SSAO off on a phone's tiers, a desktop-only pass, a pass
/// for the mirror alone, and one for the left eye.
final PipelineDocument _file = PipelineDocument.fromJson(<String, Object?>{
  'format': 'f3d.pipeline',
  'version': 2,
  'nodes': <Object?>[
    <String, Object?>{
      'name': 'acme.desktop_only',
      'kind': 'acme.pass',
      'anchor': 'f3d.after_scene',
      'when': <String, Object?>{
        'tier': <Object?>[0, 1],
      },
    },
    <String, Object?>{
      'name': 'acme.mirror_only',
      'kind': 'acme.pass',
      'anchor': 'f3d.after_scene',
      'when': <String, Object?>{'view': 'mirror'},
    },
    <String, Object?>{
      'name': 'acme.left_eye',
      'kind': 'acme.pass',
      'anchor': 'f3d.after_scene',
      'when': <String, Object?>{
        'eye': <Object?>['left'],
      },
    },
    <String, Object?>{
      'name': 'acme.always',
      'kind': 'acme.pass',
      'anchor': 'f3d.after_scene',
    },
  ],
  'offWhen': <Object?>[
    <String, Object?>{
      'when': <String, Object?>{
        'tier': <Object?>[2, 3],
      },
      'off': <Object?>['f3d.ambient_occlusion'],
    },
  ],
});

const RenderSettings _withSsao = RenderSettings(
  ambientOcclusion: AmbientOcclusionSettings(enabled: true),
);

/// A renderer with [_file] applied, a scene to draw and a camera.
final class _Stage {
  _Stage() {
    renderer.pipelineNodeKinds.add(kind);
    renderer.renderSteps.fromDocument(_file);
    scene
      ..add(
        MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(),
        ),
      )
      ..add(camera);
  }

  final FakeBackend device = FakeBackend();
  late final Renderer renderer = Renderer.create(device: device);
  final _PassKind kind = _PassKind();
  final Scene scene = Scene();
  final CameraNode camera = CameraNode()..setPosition(0.0, 0.0, 3.0);

  /// The names of the passes a frame through [views] runs.
  Set<String> runs(List<CameraView> views, {RenderSettings? settings}) =>
      <String>{
        for (final node
            in renderer
                .planFrame(
                  scene: scene,
                  views: views,
                  settings: settings ?? const RenderSettings(),
                )
                .order)
          node.name,
      };

  FrameResult draw(List<CameraView> views) =>
      renderer.render(width: 32, height: 24, scene: scene, views: views);
}

void main() {
  group('the condition', () {
    test('holds where every key it has matches, and a key matches one of its '
        'values', () {
      final condition = PipelineCondition.fromJson(<String, Object?>{
        'tier': <Object?>[2, 3],
        'backend': 'webgl',
      }, 'a node');
      expect(
        condition.holdsFor(
          const PipelineFacts(tier: 2, backend: BackendId.webgl),
        ),
        isTrue,
      );
      expect(
        condition.holdsFor(
          const PipelineFacts(tier: 0, backend: BackendId.webgl),
        ),
        isFalse,
      );
      expect(
        condition.holdsFor(
          const PipelineFacts(tier: 3, backend: BackendId.webgpu),
        ),
        isFalse,
      );
      // Nobody knows the backend: a condition on it does not hold.
      expect(condition.holdsFor(const PipelineFacts(tier: 3)), isFalse);
      expect(const PipelineCondition().holdsFor(const PipelineFacts()), isTrue);
    });

    test('a view condition matches any one of the view\'s tags, an eye '
        'condition the eye', () {
      final mirror = PipelineCondition.fromJson(<String, Object?>{
        'view': <Object?>['mirror', 'portal'],
      }, 'a node');
      expect(
        mirror.holdsFor(const PipelineFacts(tags: <String>{'hud', 'portal'})),
        isTrue,
      );
      expect(mirror.holdsFor(const PipelineFacts()), isFalse);
      final left = PipelineCondition.fromJson(<String, Object?>{
        'eye': 'left',
      }, 'a node');
      expect(left.holdsFor(const PipelineFacts(eye: 'left')), isTrue);
      expect(left.holdsFor(const PipelineFacts(eye: 'right')), isFalse);
      expect(left.holdsFor(const PipelineFacts()), isFalse);
    });

    test('a key a later minor adds makes it not hold, and is kept', () {
      final later = PipelineCondition.fromJson(<String, Object?>{
        'tier': 0,
        'platform': <Object?>['web'],
      }, 'a node');
      expect(later.holdsFor(const PipelineFacts()), isFalse);
      expect(later.toJson(), <String, Object?>{
        'tier': <Object?>[0],
        'platform': <Object?>['web'],
      });
    });

    test('a value of the wrong type is refused, naming where', () {
      expect(
        () => PipelineCondition.fromJson(<String, Object?>{
          'tier': 'phone',
        }, 'node "acme.x"'),
        throwsA(
          isA<DocumentFormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('acme.x'), contains('when.tier')),
          ),
        ),
      );
    });
  });

  group('the document', () {
    test('writes its conditions back as it read them', () {
      final again = PipelineDocument.fromJson(_file.toJson());
      expect(again.encode(), _file.encode());
      expect(again.nodes.first.when!.tiers, <int>{0, 1});
      expect(again.stepsOffWhen.single.steps, <String>[
        'f3d.ambient_occlusion',
      ]);
    });

    test('is resolved for a phone frame and for a desktop frame', () {
      final phone = _file.resolvedFor(const PipelineFacts(tier: 2));
      expect(phone.stepsOff, <String>['f3d.ambient_occlusion']);
      expect(phone.stepsOffWhen, isEmpty);
      expect(phone.nodes.map((n) => n.name), <String>['acme.always']);
      expect(phone.nodes.every((n) => n.when == null), isTrue);

      final desktop = _file.resolvedFor(const PipelineFacts());
      expect(desktop.stepsOff, isEmpty);
      expect(desktop.nodes.map((n) => n.name), <String>[
        'acme.desktop_only',
        'acme.always',
      ]);

      final mirror = _file.resolvedFor(
        const PipelineFacts(tags: <String>{'mirror'}),
      );
      expect(mirror.nodes.map((n) => n.name), contains('acme.mirror_only'));
    });

    test('a reader from before `when` keeps both keys as unknown and writes '
        'them back', () {
      // What an rc.2 reader does with them: the keys it does not know, on
      // the node and on the document.
      final json = _file.toJson();
      final node = (json['nodes']! as List<Object?>).first! as Map;
      expect(PipelineNode.keys, contains('when'));
      expect(node['when'], isNotNull);
      expect(
        FormatDocument.nestedUnknownIn(
          node.cast<String, Object?>(),
          known: PipelineNode.keys.difference(<String>{'when'}),
        ),
        <String, Object?>{'when': node['when']},
      );
      expect(json.containsKey('offWhen'), isTrue);
    });

    // Mutation: leave the requirement out of `PipelineDocument.requires`,
    // and an rc.2 reader opens the file and runs `acme.desktop_only` on the
    // phone; leave it out of the spec's `understands`, and this build
    // refuses its own pipelines.
    test('a pipeline with a condition requires f3d.pipeline.when, so a '
        'reader from before refuses it', () {
      final json = _file.toJson();
      expect(json['requires'], <String>[pipelineConditionsRequirement]);
      expect(() => PipelineDocument.fromJson(json), returnsNormally);
      const older = FormatSpec(id: 'f3d.pipeline', version: pipelineVersion);
      expect(
        () => older.read(json, refuse: DocumentFormatException.new),
        throwsA(
          isA<DocumentFormatException>().having(
            (DocumentFormatException e) => e.message,
            'message',
            contains('f3d.pipeline.when'),
          ),
        ),
      );
      expect(PipelineDocument(name: 'plain').toJson()['requires'], isEmpty);
    });
  });

  group('the renderer', () {
    test('one file draws a phone frame without SSAO and a desktop frame with '
        'it', () {
      final it = _Stage();
      final steps = it.renderer.renderSteps;
      final ssao = RenderStep.ambientOcclusion;

      final desktop = steps.settingsFor(_file, _withSsao);
      expect(ssao.isOn(RenderStepContext(settings: desktop)), isTrue);
      expect(
        it.runs(<CameraView>[CameraView(camera: it.camera)]),
        containsAll(<String>['acme.desktop_only', 'acme.always']),
      );

      it.renderer.quality = const QualitySetting(renderScale: 1.0, tier: 2);
      expect(steps.pipelineFacts().tier, 2);
      final phone = steps.settingsFor(_file, _withSsao);
      expect(ssao.isOn(RenderStepContext(settings: phone)), isFalse);
      final ran = it.runs(<CameraView>[CameraView(camera: it.camera)]);
      expect(ran, contains('acme.always'));
      expect(ran, isNot(contains('acme.desktop_only')));
    });

    test('a node for the mirror runs in the mirror\'s frames alone', () {
      final it = _Stage();
      final screen = CameraView(camera: it.camera);
      final mirror = CameraView(
        camera: it.camera,
        settings: const CameraViewSettings(tags: <String>{'mirror'}),
      );
      expect(
        it.runs(<CameraView>[screen]),
        isNot(contains('acme.mirror_only')),
      );
      expect(it.runs(<CameraView>[mirror]), contains('acme.mirror_only'));
    });

    test('a view naming its pipeline draws without what it switches off', () {
      // A rear-view mirror of its own: the same scene, its post dropped.
      final it = _Stage();
      final noPost = PipelineDocument(
        name: 'mirror',
        stepsOff: <String>[RenderStep.bloom.name, RenderStep.tonemap.name],
      );
      final mirror = CameraView(
        camera: it.camera,
        settings: CameraViewSettings(pipeline: noPost),
      );
      const bloom = RenderSettings(bloom: BloomSettings(enabled: true));
      expect(
        it.runs(<CameraView>[CameraView(camera: it.camera)], settings: bloom),
        contains('bloom'),
      );
      expect(
        it.runs(<CameraView>[mirror], settings: bloom),
        isNot(contains('bloom')),
      );
      final frame = it.draw(<CameraView>[mirror]);
      expect(
        frame.skipped
            .where((s) => s.reason == PassSkip.switchedOff)
            .map((s) => s.name),
        containsAll(<String>['bloom', RenderStep.tonemap.name]),
      );
    });

    test('a view\'s offWhen is asked about that view', () {
      final it = _Stage();
      final document = PipelineDocument(
        stepsOffWhen: <PipelineStepsOff>[
          PipelineStepsOff(
            when: const PipelineCondition(viewTags: <String>{'minimap'}),
            steps: <String>[RenderStep.ambientOcclusion.name],
          ),
        ],
      );
      final minimap = CameraView(
        camera: it.camera,
        settings: CameraViewSettings(
          pipeline: document,
          tags: const <String>{'minimap'},
        ),
      );
      final plain = CameraView(
        camera: it.camera,
        settings: CameraViewSettings(pipeline: document),
      );
      final ssao = it.renderer.renderSteps.settingsFor(
        document,
        _withSsao,
        facts: it.renderer.renderSteps.pipelineFacts(view: minimap),
      );
      expect(
        RenderStep.ambientOcclusion.isOn(RenderStepContext(settings: ssao)),
        isFalse,
      );
      expect(
        it.runs(<CameraView>[plain], settings: _withSsao),
        containsAll(<String>['ssao']),
      );
      expect(
        it.runs(<CameraView>[minimap], settings: _withSsao),
        isNot(contains('ssao')),
      );
    });

    test('a pass for the left eye draws for the left eye of a stereo frame '
        'and not the right', () {
      final it = _Stage();
      final left = CameraView(
        camera: it.camera,
        viewportFraction: const ViewportRect(0.0, 0.0, 0.5, 1.0),
        settings: const CameraViewSettings(eye: 'left'),
      );
      final right = CameraView(
        camera: it.camera,
        viewportFraction: const ViewportRect(0.5, 0.0, 0.5, 1.0),
        settings: const CameraViewSettings(eye: 'right'),
      );
      it.draw(<CameraView>[left, right]);
      expect(it.kind.made['acme.always']!.ranFor, <int>[0, 1]);
      expect(it.kind.made['acme.left_eye']!.ranFor, <int>[0]);

      // A frame with no left eye leaves it out.
      final ran = it.runs(<CameraView>[right]);
      expect(ran, isNot(contains('acme.left_eye')));
    });

    test('the frame described again carries each node\'s condition', () {
      final it = _Stage();
      final described = it.renderer.describePipeline(
        scene: it.scene,
        views: <CameraView>[CameraView(camera: it.camera)],
      );
      final mirror = described.nodes.singleWhere(
        (n) => n.name == 'acme.mirror_only',
      );
      expect(mirror.when!.viewTags, <String>{'mirror'});
      expect(
        described.nodes.singleWhere((n) => n.name == 'acme.always').when,
        isNull,
      );
    });
  });
}
