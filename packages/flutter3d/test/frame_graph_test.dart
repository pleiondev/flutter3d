import 'package:flutter3d_core/src/engine/render/frame_graph.dart';
import 'package:flutter_test/flutter_test.dart';

/// A node that does nothing but declare what it touches.
///
/// The graph never executes anything — it decides *what* to execute and in
/// what order — so a node with no body is the honest test subject. A real pass
/// here would let a test pass for reasons that have nothing to do with
/// scheduling.
final class TestNode extends FrameGraphNode {
  const TestNode(
    this.name, {
    this.reads = const <ResourceId>[],
    this.optionalReads = const <ResourceId>[],
    this.writes = const <ResourceId>[],
    this.keeps = const <ResourceId>[],
    this.isActive = true,
  });

  @override
  final String name;
  @override
  final List<ResourceId> reads;
  @override
  final List<ResourceId> optionalReads;
  @override
  final List<ResourceId> writes;
  @override
  final List<ResourceId> keeps;
  @override
  final bool isActive;
}

const ResourceId color = ResourceId('colour');
const ResourceId depth = ResourceId('depth');
const ResourceId bloom = ResourceId('bloom');
const ResourceId final_ = ResourceId('final');

List<String> names(List<FrameGraphNode> nodes) =>
    nodes.map((n) => n.name).toList();

void main() {
  group('a link whose producer is off', () {
    test('starves rather than reading its own output', () {
      // The occlusion's history is a read-modify-write of `ao`. With the
      // occlusion inactive nothing produced the version it reads, and the
      // forward-reference rule bound that read to the last version of the
      // name — which was the history's own write. It counted as fed, ran,
      // and blended a history of an effect nobody drew.
      // Mutation: dropping `&& writes[reader][name] != last` from
      // `resolveForwardReferences` runs 'history' and this fails.
      const ao = ResourceId('ao');
      final compiled =
          (FrameGraph()
                ..addNode(const TestNode('scene', writes: <ResourceId>[color]))
                ..addNode(
                  const TestNode(
                    'ssao',
                    writes: <ResourceId>[ao],
                    isActive: false,
                  ),
                )
                ..addNode(
                  const TestNode(
                    'history',
                    reads: <ResourceId>[ao],
                    writes: <ResourceId>[ao],
                  ),
                )
                ..addNode(
                  const TestNode(
                    'composite',
                    reads: <ResourceId>[color],
                    optionalReads: <ResourceId>[ao],
                    writes: <ResourceId>[final_],
                  ),
                ))
              .compile(outputs: const <ResourceId>[final_]);

      expect(names(compiled.order), <String>['scene', 'composite']);
      expect(compiled.skipReason('history'), PassSkip.starved);
      expect(compiled.skipReason('ssao'), PassSkip.settings);
    });

    test('a forward read of another node\'s write still binds forward', () {
      // The rule the fix narrows, kept: a reader registered before its
      // producer reads what the producer leaves.
      // Mutation: skipping the forward binding altogether starves
      // 'composite' here.
      final compiled =
          (FrameGraph()
                ..addNode(
                  const TestNode(
                    'composite',
                    reads: <ResourceId>[color],
                    writes: <ResourceId>[final_],
                  ),
                )
                ..addNode(const TestNode('scene', writes: <ResourceId>[color])))
              .compile(outputs: const <ResourceId>[final_]);

      expect(names(compiled.order), <String>['scene', 'composite']);
    });
  });

  group('switched off by a step', () {
    test('an inactive pass named in switchedOff says so', () {
      // Mutation: dropping the `switchedOff` arm from the compile's reasons
      // reports 'bloom' as `settings`.
      final compiled =
          (FrameGraph()
                ..addNode(const TestNode('scene', writes: <ResourceId>[color]))
                ..addNode(
                  const TestNode(
                    'bloom',
                    reads: <ResourceId>[color],
                    writes: <ResourceId>[bloom],
                    isActive: false,
                  ),
                )
                ..addNode(
                  const TestNode(
                    'composite',
                    reads: <ResourceId>[color],
                    optionalReads: <ResourceId>[bloom],
                    writes: <ResourceId>[final_],
                  ),
                ))
              .compile(
                outputs: const <ResourceId>[final_],
                switchedOff: const <String>{'bloom', 'composite'},
              );

      expect(compiled.skipReason('bloom'), PassSkip.switchedOff);
      // Named but active: it runs, and nothing reports it.
      expect(names(compiled.order), contains('composite'));
      expect(compiled.skipReason('composite'), isNull);
    });
  });

  group('ordering', () {
    test(
      'a reader runs after its writer, whatever order they registered in',
      () {
        final graph = FrameGraph()
          ..addNode(
            const TestNode(
              'composite',
              reads: <ResourceId>[bloom],
              writes: <ResourceId>[final_],
            ),
          )
          ..addNode(const TestNode('bloom', writes: <ResourceId>[bloom]));

        final compiled = graph.compile(outputs: <ResourceId>[final_]);

        expect(names(compiled.order), <String>['bloom', 'composite']);
      },
    );

    test('independent nodes keep registration order', () {
      // Reproducibility is the point: two passes with no dependency between
      // them must come out the same way every frame, or the goldens flicker.
      final graph = FrameGraph()
        ..addExternal(color)
        ..addNode(
          const TestNode(
            'a',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(
          const TestNode(
            'b',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        names(graph.compile(outputs: <ResourceId>[final_]).order),
        <String>['a', 'b'],
      );
    });

    test('a chain of three resolves end to end', () {
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'third',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(
          const TestNode(
            'second',
            reads: <ResourceId>[color],
            writes: <ResourceId>[bloom],
          ),
        )
        ..addNode(const TestNode('first', writes: <ResourceId>[color]));

      expect(
        names(graph.compile(outputs: <ResourceId>[final_]).order),
        <String>['first', 'second', 'third'],
      );
    });

    test(
      'a node reading and writing one resource does not depend on itself',
      () {
        // Read-modify-write is how anything accumulates into a target, and a
        // self-edge would report it as a cycle.
        final graph = FrameGraph()
          ..addExternal(color)
          ..addNode(
            const TestNode(
              'accumulate',
              reads: <ResourceId>[color],
              writes: <ResourceId>[color],
            ),
          );

        expect(
          names(graph.compile(outputs: <ResourceId>[color]).order),
          <String>['accumulate'],
        );
      },
    );

    test('two writers of one resource run in registration order', () {
      // There is no dependency to derive between them, so something has to
      // decide, and the only thing an application controls is the order it
      // registered them in.
      final graph = FrameGraph()
        ..addNode(const TestNode('under', writes: <ResourceId>[color]))
        ..addNode(const TestNode('over', writes: <ResourceId>[color]));

      expect(names(graph.compile(outputs: <ResourceId>[color]).order), <String>[
        'under',
        'over',
      ]);
    });
  });

  group('culling', () {
    test('a node nothing wants does not run', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('wanted', writes: <ResourceId>[final_]))
        ..addNode(const TestNode('ignored', writes: <ResourceId>[bloom]));

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['wanted']);
      expect(names(compiled.culled), <String>['ignored']);
    });

    test('culling is transitive', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('wanted', writes: <ResourceId>[final_]))
        ..addNode(
          const TestNode(
            'feeds nobody',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[depth],
          ),
        )
        ..addNode(const TestNode('feeds that', writes: <ResourceId>[bloom]));

      expect(
        names(graph.compile(outputs: <ResourceId>[final_]).order),
        <String>['wanted'],
      );
    });

    test('an inactive node takes its consumers with it, and does not throw', () {
      // Switching bloom off must remove the passes that only fed it. Reporting
      // an error instead would make every optional feature a special case in
      // the caller, which is the wiring this exists to delete.
      final graph = FrameGraph()
        ..addExternal(color)
        ..addNode(
          const TestNode(
            'bloom',
            reads: <ResourceId>[color],
            writes: <ResourceId>[bloom],
            isActive: false,
          ),
        )
        ..addNode(
          const TestNode(
            'bloom composite',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(
          const TestNode(
            'plain composite',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['plain composite']);
      expect(
        names(compiled.culled),
        containsAll(<String>['bloom', 'bloom composite']),
      );
    });

    test('everything runs when everything is wanted', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('a', writes: <ResourceId>[color]))
        ..addNode(const TestNode('b', writes: <ResourceId>[depth]));

      expect(
        names(graph.compile(outputs: <ResourceId>[color, depth]).order),
        <String>['a', 'b'],
      );
    });
  });

  group('diagnostics', () {
    test(
      'a resource nobody writes is rejected, and the message names both',
      () {
        final graph = FrameGraph()
          ..addNode(
            const TestNode(
              'composite',
              reads: <ResourceId>[bloom],
              writes: <ResourceId>[final_],
            ),
          );

        expect(
          () => graph.compile(outputs: <ResourceId>[final_]),
          throwsA(
            isA<FrameGraphException>().having(
              (e) => e.message,
              'message',
              allOf(contains('composite'), contains('bloom')),
            ),
          ),
        );
      },
    );

    test('an external resource satisfies a read', () {
      final graph = FrameGraph()
        ..addExternal(depth)
        ..addNode(
          const TestNode(
            'reads depth',
            reads: <ResourceId>[depth],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        names(graph.compile(outputs: <ResourceId>[final_]).order),
        <String>['reads depth'],
      );
    });

    test('a cycle is reported with the passes in it', () {
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'a',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[color],
          ),
        )
        ..addNode(
          const TestNode(
            'b',
            reads: <ResourceId>[color],
            writes: <ResourceId>[bloom],
          ),
        )
        ..addNode(
          const TestNode(
            'sink',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        () => graph.compile(outputs: <ResourceId>[final_]),
        throwsA(
          isA<FrameGraphException>().having(
            (e) => e.message,
            'message',
            allOf(contains('loop'), contains('a'), contains('b')),
          ),
        ),
      );
    });

    test('an output nobody produces is rejected', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('a', writes: <ResourceId>[color]));

      expect(
        () => graph.compile(outputs: <ResourceId>[final_]),
        throwsA(isA<FrameGraphException>()),
      );
    });

    test('two nodes of one name are rejected at registration', () {
      final graph = FrameGraph()..addNode(const TestNode('bloom'));

      expect(
        () => graph.addNode(const TestNode('bloom')),
        throwsA(isA<FrameGraphException>()),
      );
    });
  });

  group('resource lifetime', () {
    test('a resource is last used by the last node that touches it', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('write', writes: <ResourceId>[bloom]))
        ..addNode(
          const TestNode(
            'read',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.lastUseOf(bloom), 1);
      expect(compiled.lastUseOf(final_), 1);
    });

    test('a resource nothing touches has no lifetime', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('a', writes: <ResourceId>[final_]));

      expect(
        graph.compile(outputs: <ResourceId>[final_]).lastUseOf(bloom),
        isNull,
      );
    });

    test('a culled node does not extend a lifetime', () {
      // The point of computing this at all: a texture handed back as early as
      // it can be is a texture the next pass can reuse. A pass that does not
      // run must not hold one open.
      final graph = FrameGraph()
        ..addNode(const TestNode('write', writes: <ResourceId>[bloom]))
        ..addNode(
          const TestNode(
            'wanted',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(
          const TestNode(
            'ignored',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[depth],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['write', 'wanted']);
      expect(compiled.lastUseOf(bloom), 1);
      expect(compiled.resources, isNot(contains(depth)));
    });

    test('the resource list is what the frame actually touches', () {
      final graph = FrameGraph()
        ..addExternal(color)
        ..addNode(
          const TestNode(
            'a',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        graph.compile(outputs: <ResourceId>[final_]).resources,
        unorderedEquals(<ResourceId>[color, final_]),
      );
    });
  });

  group('the release schedule', () {
    test('releasedAfter names what that step was the last to touch', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('write', writes: <ResourceId>[bloom]))
        ..addNode(
          const TestNode(
            'read',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.releasedAfter(0), isEmpty);
      expect(
        compiled.releasedAfter(1),
        unorderedEquals(<ResourceId>[bloom, final_]),
      );
    });

    test('an intermediate is released before the frame ends', () {
      // The saving this exists for: the bloom target goes back to the pool
      // after the composite reads it, not at the end of the frame, so the next
      // pass can be handed the same texture.
      final graph = FrameGraph()
        ..addNode(const TestNode('bloom', writes: <ResourceId>[bloom]))
        ..addNode(
          const TestNode(
            'composite',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[color],
          ),
        )
        ..addNode(
          const TestNode(
            'present',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.releasedAfter(1), <ResourceId>[bloom]);
      expect(
        compiled.releasedAfter(2),
        unorderedEquals(<ResourceId>[color, final_]),
      );
    });

    test('every resource is released exactly once', () {
      final graph = FrameGraph()
        ..addExternal(depth)
        ..addNode(
          const TestNode(
            'a',
            reads: <ResourceId>[depth],
            writes: <ResourceId>[bloom],
          ),
        )
        ..addNode(
          const TestNode(
            'b',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);
      final released = <ResourceId>[
        for (var i = 0; i < compiled.order.length; i++)
          ...compiled.releasedAfter(i),
      ];

      expect(released, unorderedEquals(compiled.resources.toList()));
      expect(released.toSet().length, released.length);
    });
  });

  group('optional reads', () {
    test('an optional read keeps its producer alive', () {
      // Without this the shadow passes are culled: nothing declares a hard
      // read on a shadow map, so nothing wants what they produce.
      final graph = FrameGraph()
        ..addNode(const TestNode('shadows', writes: <ResourceId>[depth]))
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[depth],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        names(graph.compile(outputs: <ResourceId>[final_]).order),
        <String>['shadows', 'scene'],
      );
    });

    test('an absent optional read does not starve the node', () {
      // And with this the scene survives shadows being switched off, which a
      // hard read would not allow: it would take the world with it.
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'shadows',
            writes: <ResourceId>[depth],
            isActive: false,
          ),
        )
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[depth],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        names(graph.compile(outputs: <ResourceId>[final_]).order),
        <String>['scene'],
      );
    });

    test('an optional read of a name nothing writes is still an error', () {
      // Optional is about this frame, not about spelling.
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        () => graph.compile(outputs: <ResourceId>[final_]),
        throwsA(isA<FrameGraphException>()),
      );
    });

    test('an optional read counts as a read for isRead and for lifetime', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('shadows', writes: <ResourceId>[depth]))
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[depth],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.isRead(depth), isTrue);
      expect(compiled.lastUseOf(depth), 1);
    });
  });

  group('versions', () {
    test(
      'each write makes a new version and a read binds to the current one',
      () {
        final graph = FrameGraph()
          ..addExternal(color)
          ..addNode(
            const TestNode(
              'first',
              reads: <ResourceId>[color],
              writes: <ResourceId>[color],
            ),
          )
          ..addNode(
            const TestNode(
              'second',
              reads: <ResourceId>[color],
              writes: <ResourceId>[color],
            ),
          );

        final compiled = graph.compile(outputs: <ResourceId>[color]);

        // Zero is what the engine handed in; each pass consumes one version and
        // produces the next, which is what "read-modify-write" means.
        expect(compiled.readVersionOf(0, color), 0);
        expect(compiled.writeVersionOf(0, color), 1);
        expect(compiled.readVersionOf(1, color), 1);
        expect(compiled.writeVersionOf(1, color), 2);
        expect(compiled.currentVersionOf(color), 2);
      },
    );

    test('a resource nobody writes stays at the version it arrived with', () {
      final graph = FrameGraph()
        ..addExternal(depth)
        ..addNode(
          const TestNode(
            'reads it',
            reads: <ResourceId>[depth],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.currentVersionOf(depth), 0);
      expect(compiled.readVersionOf(0, depth), 0);
      expect(compiled.writeVersionOf(0, depth), isNull);
    });

    test('an old version goes back while the new one is still live', () {
      // The whole point of the exercise. Reflections read the lit scene and
      // write a second texture; the first can go to the pool as soon as they
      // are done with it, even though the name is very much still in use.
      final graph = FrameGraph()
        ..addExternal(color)
        ..addNode(
          const TestNode(
            'reflections',
            reads: <ResourceId>[color],
            writes: <ResourceId>[color],
          ),
        )
        ..addNode(
          const TestNode(
            'bloom',
            reads: <ResourceId>[color],
            writes: <ResourceId>[bloom],
          ),
        )
        ..addNode(
          const TestNode(
            'composite',
            reads: <ResourceId>[color, bloom],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>[
        'reflections',
        'bloom',
        'composite',
      ]);
      expect(compiled.retiredAfter(0), <ResourceVersion>[
        ResourceVersion(color, 0),
      ]);
      expect(compiled.retiredAfter(2), contains(ResourceVersion(color, 1)));
    });

    test('a reader between two writers is bound to the earlier version', () {
      // Unversioned this was a cycle, and not an obvious one: "depend on every
      // writer" made the pass in the middle depend on the second writer, which
      // already depended on it. The name is one resource; the two textures
      // behind it are not.
      final graph = FrameGraph()
        ..addNode(const TestNode('first', writes: <ResourceId>[color]))
        ..addNode(
          const TestNode(
            'between',
            reads: <ResourceId>[color],
            writes: <ResourceId>[bloom],
          ),
        )
        ..addNode(
          const TestNode(
            'second',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[color],
          ),
        )
        ..addNode(
          const TestNode(
            'present',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>[
        'first',
        'between',
        'second',
        'present',
      ]);
      expect(compiled.readVersionOf(1, color), 1);
      expect(compiled.readVersionOf(3, color), 2);
    });

    test('a consumer registered before its producer reads the last version', () {
      // Registration order decides versions; it does not decide run order, and
      // a consumer declared first is the ordinary case. It means "the resource
      // as the frame finally leaves it".
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'composite',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(const TestNode('first', writes: <ResourceId>[color]))
        ..addNode(
          const TestNode(
            'second',
            reads: <ResourceId>[color],
            writes: <ResourceId>[color],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['first', 'second', 'composite']);
      expect(compiled.readVersionOf(2, color), 2);
    });

    test('a pass that is switched off does not consume a version', () {
      // If it did, every pass after it in a chain would be bound to a version
      // nobody produces — and switching one optional effect off would cull the
      // whole rest of the chain.
      final graph = FrameGraph()
        ..addExternal(color)
        ..addNode(
          const TestNode(
            'off',
            reads: <ResourceId>[color],
            writes: <ResourceId>[color],
            isActive: false,
          ),
        )
        ..addNode(
          const TestNode(
            'after',
            reads: <ResourceId>[color],
            writes: <ResourceId>[color],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[color]);

      expect(names(compiled.order), <String>['after']);
      expect(compiled.readVersionOf(0, color), 0);
      expect(compiled.writeVersionOf(0, color), 1);
    });

    test('the output is the newest version anybody actually produced', () {
      // The last writer starves, so the frame's output is what the writer
      // before it left — not nothing at all.
      final graph = FrameGraph()
        ..addExternal(color)
        ..addNode(
          const TestNode(
            'kept',
            reads: <ResourceId>[color],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(
          const TestNode(
            'starved',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(
          const TestNode('bloom', writes: <ResourceId>[bloom], isActive: false),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['kept']);
      expect(names(compiled.culled), containsAll(<String>['starved', 'bloom']));
    });

    test('releasedAfter names a resource once however many versions died', () {
      // Both versions of the colour die with the one pass that touched it, and
      // the unversioned view is what a caller counting names wants.
      final graph = FrameGraph()
        ..addExternal(color)
        ..addNode(
          const TestNode(
            'overlay',
            reads: <ResourceId>[color],
            writes: <ResourceId>[color],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[color]);

      expect(
        compiled.retiredAfter(0),
        unorderedEquals(<ResourceVersion>[
          ResourceVersion(color, 0),
          ResourceVersion(color, 1),
        ]),
      );
      expect(compiled.releasedAfter(0), <ResourceId>[color]);
      expect(compiled.lastUseOf(color), 0);
    });
  });

  test('a chain of read-modify-write nodes is not a loop', () {
    // Two overlays compositing onto one colour each read it and write it back.
    // "Depend on every writer" makes them depend on each other; the order is
    // the registration order the write rule already imposes.
    final graph = FrameGraph()
      ..addExternal(color)
      ..addNode(
        const TestNode(
          'first',
          reads: <ResourceId>[color],
          writes: <ResourceId>[color],
        ),
      )
      ..addNode(
        const TestNode(
          'second',
          reads: <ResourceId>[color],
          writes: <ResourceId>[color],
        ),
      );

    expect(names(graph.compile(outputs: <ResourceId>[color]).order), <String>[
      'first',
      'second',
    ]);
  });

  group('write after read', () {
    const ResourceId x = ResourceId('x');
    const ResourceId y = ResourceId('y');
    const ResourceId out = ResourceId('out');

    test('a reader of the old version runs before the in-place writer', () {
      // "overlay" draws into the texture "blur" samples. Nothing the outputs
      // need orders the two, and the walk from "final" reaches "overlay" first,
      // so only the anti-dependency keeps "blur" from seeing the overlay.
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'final',
            reads: <ResourceId>[x],
            writes: <ResourceId>[out],
          ),
        )
        ..addNode(const TestNode('scene', writes: <ResourceId>[x]))
        ..addNode(
          const TestNode(
            'blur',
            reads: <ResourceId>[x],
            writes: <ResourceId>[y],
          ),
        )
        ..addNode(
          const TestNode(
            'overlay',
            reads: <ResourceId>[x],
            writes: <ResourceId>[x],
          ),
        )
        ..addNode(
          const TestNode(
            'mix',
            reads: <ResourceId>[y, out],
            writes: <ResourceId>[out],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[out]);
      final order = names(compiled.order);

      expect(order.indexOf('blur'), lessThan(order.indexOf('overlay')));
      expect(compiled.readVersionOf(order.indexOf('blur'), x), 1);
      expect(compiled.readVersionOf(order.indexOf('final'), x), 2);
    });

    test('a registration that needs the old version after it is gone '
        'is a loop, not a wrong read', () {
      // "late" must follow "early" (both write out) and must read x before
      // "overlay" draws over it, while "early" needs what "overlay" left.
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'early',
            reads: <ResourceId>[x],
            writes: <ResourceId>[out],
          ),
        )
        ..addNode(const TestNode('scene', writes: <ResourceId>[x]))
        ..addNode(
          const TestNode(
            'late',
            reads: <ResourceId>[x],
            writes: <ResourceId>[out],
          ),
        )
        ..addNode(
          const TestNode(
            'overlay',
            reads: <ResourceId>[x],
            writes: <ResourceId>[x],
          ),
        );

      expect(
        () => graph.compile(outputs: <ResourceId>[out]),
        throwsA(isA<FrameGraphException>()),
      );
    });

    test('a reader nobody needs is not kept alive by the ordering edge', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('scene', writes: <ResourceId>[x]))
        ..addNode(
          const TestNode(
            'unused',
            reads: <ResourceId>[x],
            writes: <ResourceId>[y],
          ),
        )
        ..addNode(
          const TestNode(
            'overlay',
            reads: <ResourceId>[x],
            writes: <ResourceId>[x],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[x]);

      expect(names(compiled.order), <String>['scene', 'overlay']);
      expect(names(compiled.culled), <String>['unused']);
    });
  });

  test('an empty graph asking for an external resource is not an error', () {
    // The frame that draws nothing but the clear.
    final graph = FrameGraph()..addExternal(color);

    expect(graph.compile(outputs: <ResourceId>[color]).order, isEmpty);
  });

  // A resource whose content survives the frame that produced it. The point
  // light atlas is the real one: it is loaded rather than cleared, most frames
  // it draws nothing, and the pixels an earlier frame left are what the next
  // scene samples. Declared as a write that was a half-truth on every frame the
  // pass skipped.
  group('resources kept across frames', () {
    const atlas = ResourceId('atlas');

    test('a keep orders its readers exactly as a write would', () {
      // The scheduling half is deliberately unchanged: a keep produces the next
      // version of the name, so the reader binds to it and is ordered after the
      // node that maintains it. Anything else would have made "maintained"
      // mean "unordered".
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[atlas],
            writes: <ResourceId>[final_],
          ),
        )
        ..addNode(const TestNode('atlas', keeps: <ResourceId>[atlas]));

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['atlas', 'scene']);
      expect(compiled.readVersionOf(1, atlas), 1);
      expect(compiled.writeVersionOf(0, atlas), 1);
    });

    test('what is kept and what is written are told apart by version', () {
      // The whole point. Both nodes bind a texture; only one of them is
      // claiming the pixels are this frame's.
      final graph = FrameGraph()
        ..addNode(const TestNode('atlas', keeps: <ResourceId>[atlas]))
        ..addNode(const TestNode('map', writes: <ResourceId>[depth]))
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[atlas, depth],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.isKeptVersion(const ResourceVersion(atlas, 1)), isTrue);
      expect(compiled.isKeptVersion(const ResourceVersion(depth, 1)), isFalse);
      expect(compiled.keptBy(0), <ResourceId>[atlas]);
      expect(compiled.keptBy(1), isEmpty);
    });

    test('a kept resource is a written one everywhere else', () {
      // Lifetime, release and the in-place aliasing all key on "this node
      // produced a version of this name", and a keep has to be one of those or
      // the texture would never be handed anything.
      final graph = FrameGraph()
        ..addNode(const TestNode('atlas', keeps: <ResourceId>[atlas]))
        ..addNode(
          const TestNode(
            'scene',
            reads: <ResourceId>[atlas],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.writtenBy(0), <ResourceId>[atlas]);
      expect(compiled.isRead(atlas), isTrue);
      expect(compiled.lastUseOf(atlas), 1);
    });

    test('a keeper nobody wants is culled like any other producer', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('atlas', keeps: <ResourceId>[atlas]))
        ..addNode(const TestNode('scene', writes: <ResourceId>[final_]));

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['scene']);
      expect(names(compiled.culled), <String>['atlas']);
    });

    test('nothing is kept by a node that is switched off', () {
      // Shadows off is the case. An atlas nobody is maintaining is an atlas
      // nobody may sample, however many pixels the texture still holds — which
      // is why an inactive keeper produces no version rather than offering the
      // last frame's.
      final graph = FrameGraph()
        ..addNode(
          const TestNode('atlas', keeps: <ResourceId>[atlas], isActive: false),
        )
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[atlas],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(names(compiled.order), <String>['scene']);
      expect(compiled.isKeptVersion(const ResourceVersion(atlas, 1)), isFalse);
      expect(compiled.keptBy(0), isEmpty);
    });

    test('a hard reader of an unmaintained resource is starved', () {
      final graph = FrameGraph()
        ..addNode(
          const TestNode('atlas', keeps: <ResourceId>[atlas], isActive: false),
        )
        ..addNode(
          const TestNode(
            'scene',
            reads: <ResourceId>[atlas],
            writes: <ResourceId>[final_],
          ),
        );

      expect(graph.compile(outputs: <ResourceId>[final_]).order, isEmpty);
    });

    test('one name cannot be both written and kept', () {
      // Two opposite promises about the same pixels. The reader that would
      // suffer is in another package, and a texture that is sometimes this
      // frame's and sometimes not is the kind of symptom that gets blamed on a
      // driver.
      final graph = FrameGraph()
        ..addNode(
          const TestNode(
            'confused',
            writes: <ResourceId>[atlas],
            keeps: <ResourceId>[atlas],
          ),
        );

      expect(
        () => graph.compile(outputs: <ResourceId>[atlas]),
        throwsA(isA<FrameGraphException>()),
      );
    });

    test('a keep makes the name known, so a read of it compiles', () {
      // The same rule writes have: a name nothing produces is a build error,
      // and a resource that is only ever maintained must still satisfy it.
      final graph = FrameGraph()
        ..addNode(const TestNode('atlas', keeps: <ResourceId>[atlas]))
        ..addNode(
          const TestNode(
            'scene',
            optionalReads: <ResourceId>[atlas],
            writes: <ResourceId>[final_],
          ),
        );

      expect(
        () => graph.compile(outputs: <ResourceId>[final_]),
        returnsNormally,
      );
    });
  });

  group('switched off by name — gfx-37n', () {
    // The toggle is one clause added to the `where` that already filters on
    // `isActive`, so the tests that matter are the ones proving it lands on
    // the *same* machinery rather than beside it.

    FrameGraph chain() => FrameGraph()
      ..addExternal(color)
      ..addNode(
        const TestNode(
          'middle',
          reads: <ResourceId>[color],
          writes: <ResourceId>[color],
        ),
      )
      ..addNode(
        const TestNode(
          'composite',
          reads: <ResourceId>[color],
          writes: <ResourceId>[final_],
        ),
      );

    test('a disabled link in a chain leaves the version before it', () {
      // The hard half of "skip step N and keep everything after it", and the
      // whole reason the toggle goes through the active filter: an inactive
      // node consumes no version, so the next pass binds what came before.
      // Identical in shape to 'a pass that is switched off does not consume a
      // version' above, which is the point — one mechanism, two ways in.
      final compiled = chain().compile(
        outputs: <ResourceId>[final_],
        disabled: <String>{'middle'},
      );

      expect(names(compiled.order), <String>['composite']);
      expect(compiled.readVersionOf(0, color), 0);
    });

    test('by name and by isActive give the same compiled frame', () {
      final byName = chain().compile(
        outputs: <ResourceId>[final_],
        disabled: <String>{'middle'},
      );
      final byFlag =
          (FrameGraph()
                ..addExternal(color)
                ..addNode(
                  const TestNode(
                    'middle',
                    reads: <ResourceId>[color],
                    writes: <ResourceId>[color],
                    isActive: false,
                  ),
                )
                ..addNode(
                  const TestNode(
                    'composite',
                    reads: <ResourceId>[color],
                    writes: <ResourceId>[final_],
                  ),
                ))
              .compile(outputs: <ResourceId>[final_]);

      expect(names(byName.order), names(byFlag.order));
      expect(names(byName.culled), names(byFlag.culled));
      expect(byName.readVersionOf(0, color), byFlag.readVersionOf(0, color));
    });

    test('a disabled producer takes its hard consumers with it, silently', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('bloom', writes: <ResourceId>[bloom]))
        ..addNode(
          const TestNode(
            'glow',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        );

      // Not an error: the frame did what it was told, and a caller who
      // switched the producer off asked for the consumer to stop too.
      final compiled = graph.compile(
        outputs: <ResourceId>[final_],
        disabled: <String>{'bloom'},
      );

      expect(compiled.order, isEmpty);
      expect(names(compiled.culled), containsAll(<String>['bloom', 'glow']));
    });

    test('an optional read of a disabled node is not a starvation', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('bloom', writes: <ResourceId>[bloom]))
        ..addNode(
          const TestNode(
            'composite',
            optionalReads: <ResourceId>[bloom],
            writes: <ResourceId>[final_],
          ),
        );

      final compiled = graph.compile(
        outputs: <ResourceId>[final_],
        disabled: <String>{'bloom'},
      );

      expect(names(compiled.order), <String>['composite']);
    });

    test('a name no node carries is rejected, and the message names it', () {
      // The failure this exists to prevent: 'fxaa' for the node called
      // 'antialias' would otherwise hand back exactly the frame the caller
      // asked to change, and they would conclude the switch does nothing.
      expect(
        () => chain().compile(
          outputs: <ResourceId>[final_],
          disabled: <String>{'middel'},
        ),
        throwsA(
          isA<FrameGraphException>().having(
            (e) => e.message,
            'message',
            allOf(contains('"middel"'), contains('middle')),
          ),
        ),
      );
    });

    test('nothing is disabled by default', () {
      final compiled = chain().compile(outputs: <ResourceId>[final_]);
      expect(names(compiled.order), <String>['middle', 'composite']);
      expect(compiled.skipped, isEmpty);
    });
  });

  group('why a pass did not run — gfx-39n', () {
    test('off by its own setting reads as settings, not as unconsumed', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('scene', writes: <ResourceId>[final_]))
        ..addNode(
          const TestNode('bloom', writes: <ResourceId>[bloom], isActive: false),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.skipReason('bloom'), PassSkip.settings);
    });

    test(
      'named by a caller reads as disabled, even though isActive agreed',
      () {
        // The two are indistinguishable in `culled` and must not be here: one
        // says the frame did what the settings said, the other says somebody
        // reached in by name.
        final graph = FrameGraph()
          ..addNode(const TestNode('scene', writes: <ResourceId>[final_]))
          ..addNode(const TestNode('bloom', writes: <ResourceId>[bloom]));

        final compiled = graph.compile(
          outputs: <ResourceId>[final_],
          disabled: <String>{'bloom'},
        );

        expect(compiled.skipReason('bloom'), PassSkip.disabled);
      },
    );

    test('runnable but wanted by nobody reads as unconsumed', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('scene', writes: <ResourceId>[final_]))
        ..addNode(const TestNode('bloom', writes: <ResourceId>[bloom]));

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.skipReason('bloom'), PassSkip.unconsumed);
    });

    test('a missing input reads as starved, and the cause reads as its own '
        'reason', () {
      // The distinction that sends somebody to the right pass. 'glow' did not
      // run because 'bloom' did not, and reporting both as culled makes the
      // consequence look like a second cause.
      final graph = FrameGraph()
        ..addNode(const TestNode('scene', writes: <ResourceId>[final_]))
        ..addNode(
          const TestNode('bloom', writes: <ResourceId>[bloom], isActive: false),
        )
        ..addNode(
          const TestNode(
            'glow',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[color],
          ),
        );

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.skipReason('bloom'), PassSkip.settings);
      expect(compiled.skipReason('glow'), PassSkip.starved);
    });

    test('every culled node has a reason, and nothing that ran has one', () {
      // The invariant, rather than four separate cases: the two lists are the
      // same nodes, so a reason that goes missing is a reason that is wrong.
      final graph = FrameGraph()
        ..addNode(const TestNode('scene', writes: <ResourceId>[final_]))
        ..addNode(
          const TestNode('bloom', writes: <ResourceId>[bloom], isActive: false),
        )
        ..addNode(
          const TestNode(
            'glow',
            reads: <ResourceId>[bloom],
            writes: <ResourceId>[color],
          ),
        )
        ..addNode(const TestNode('ignored', writes: <ResourceId>[depth]));

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(
        compiled.skipped.map((s) => s.name).toList(),
        names(compiled.culled),
      );
      for (final node in compiled.order) {
        expect(compiled.skipReason(node.name), isNull);
      }
    });

    test('a pass the graph never heard of has no reason, rather than a '
        'wrong one', () {
      final graph = FrameGraph()
        ..addNode(const TestNode('scene', writes: <ResourceId>[final_]));

      final compiled = graph.compile(outputs: <ResourceId>[final_]);

      expect(compiled.skipReason('nothing of the sort'), isNull);
    });
  });

  group('the passes that cannot be switched off — gfx-37n', () {
    test('the frame refuses to be compiled without its own picture', () {
      // Suppressing the composite leaves no version of the frame, and the
      // renderer's fallback would hand back a texture holding whatever was in
      // it last — a stale picture and no error, which is worse than a refusal.
      for (final name in FrameGraph.undisableable) {
        final graph = FrameGraph()
          ..addNode(TestNode(name, writes: const <ResourceId>[final_]));

        expect(
          () => graph.compile(
            outputs: <ResourceId>[final_],
            disabled: <String>{name},
          ),
          throwsA(
            isA<FrameGraphException>().having(
              (e) => e.message,
              'message',
              allOf(contains('"$name"'), contains('forMeasurement')),
            ),
          ),
          reason:
              '"$name" must refuse rather than produce a frame with a '
              'hole where the picture was',
        );
      }
    });

    test('the refusal names exactly three passes, and says why each', () {
      // Pinned so a fourth name cannot be added without an argument: every
      // other node in the engine degrades correctly when suppressed, and the
      // list is the set that does not.
      expect(FrameGraph.undisableable, <String>{
        'scene',
        'composite',
        'object ids',
      });
    });
  });
}
