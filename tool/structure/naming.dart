/// The naming conventions of the 1.0 API (§E.1–E.5 and E.10 of
/// `tasks/1.0-api-review.md`, items 28 and 29 of `1.0-scope-additions.md`),
/// read off the API snapshots: what the structure rules in `rules.dart` that
/// keep them hold, and the proof each detector fires.
///
/// **Snapshots, not source**, for the reason `interfaceClassesIn` gives: the
/// snapshot is the promise, and a name behind a `src/` path nobody exports is
/// nobody's to keep. The one convention a snapshot cannot see — that a
/// number's doc comment names its unit — reads the source instead
/// ([undocumentedUnitsIn]).
///
/// Plain Dart over text, like `api.dart`: the scan runs before `pub get`.
library;

import 'dart:convert';

import 'api.dart';

/// A declaration and what is wrong with its name.
typedef NamingProblem = ({String subject, String what});

/// The words that spell a British identifier, as a fragment of a camelCase
/// name, with the American spelling each becomes. Docs may stay British; an
/// identifier is spelled the way Flutter and Dart spell theirs.
const Map<String, String> britishSpellings = <String, String>{
  'colour': 'color',
  'centre': 'center',
  'metre': 'meter',
  'behaviour': 'behavior',
  'licence': 'license',
  'armour': 'armor',
  'neighbour': 'neighbor',
  'tyre': 'tire',
  'favour': 'favor',
  'honour': 'honor',
  'flavour': 'flavor',
  'grey': 'gray',
  'normalis': 'normaliz',
  'quantis': 'quantiz',
  'randomis': 'randomiz',
  'specialis': 'specializ',
  'recognis': 'recogniz',
  'initialis': 'initializ',
  'serialis': 'serializ',
  'optimis': 'optimiz',
  'organis': 'organiz',
  'visualis': 'visualiz',
  'synchronis': 'synchroniz',
  'minimis': 'minimiz',
  'maximis': 'maximiz',
  'summaris': 'summariz',
  'customis': 'customiz',
  'prioritis': 'prioritiz',
  'stabilis': 'stabiliz',
  'materialis': 'materializ',
  'equalis': 'equaliz',
  'localis': 'localiz',
  'analyse': 'analyze',
  'cancelled': 'canceled',
  'cancelling': 'canceling',
  'travelled': 'traveled',
  'travelling': 'traveling',
  'labelled': 'labeled',
  'modelled': 'modeled',
  'signalling': 'signaling',
  'bevelled': 'beveled',
  'journalled': 'journaled',
  'analogue': 'analog',
  'catalogue': 'catalog',
  'dialogue': 'dialog',
  'fibre': 'fiber',
  'litre': 'liter',
  'defence': 'defense',
};

/// The camelCase words of [identifier], lower-cased: `sunColourSrgb` is
/// `sun`, `colour`, `srgb`; `HDRColour` is `hdr`, `colour`.
List<String> camelWords(String identifier) => <String>[
  for (final m in RegExp(
    r'[A-Z]+(?![a-z])|[A-Z]?[a-z]+|\d+',
  ).allMatches(identifier.replaceAll(r'$', '')))
    m.group(0)!.toLowerCase(),
];

/// The British word in [identifier], or null.
///
/// Matched against whole camelCase words — a word's start for the verbs
/// (`normalis…`), anywhere in it for the longer nouns (`recentre`) — so
/// `EntityRegistry` is not a `tyre` and `materialIssues` is not a
/// `materialis…`.
String? britishWordIn(String identifier) {
  for (final word in camelWords(identifier)) {
    for (final british in britishSpellings.keys) {
      final verb = british.endsWith('is') || british.endsWith('ys');
      if (word == british ||
          word == '${british}s' ||
          (verb && word.startsWith(british) && word.length > british.length) ||
          (!verb && british.length >= 5 && word.contains(british))) {
        return british;
      }
    }
  }
  return null;
}

/// Every identifier a snapshot declares or names in a signature — types,
/// members, parameters — outside its string literals.
Set<String> identifiersIn(String snapshot) => <String>{
  for (final line in snapshot.split('\n'))
    if (!line.startsWith('#'))
      for (final m in RegExp(
        r'[A-Za-z_$][\w$]*',
      ).allMatches(line.replaceAll(RegExp(r"'(?:[^'\\]|\\.)*'"), "''")))
        m.group(0)!,
};

/// Each British-spelled identifier in [snapshot], with the word.
List<NamingProblem> britishIdentifiersIn(String snapshot) => <NamingProblem>[
  for (final id in identifiersIn(snapshot).toList()..sort())
    if (britishWordIn(id) case final word?)
      (
        subject: id,
        what:
            'spells `$word` the British way; an identifier is spelled '
            '`${britishSpellings[word]}`, as Flutter and Dart spell theirs',
      ),
];

/// Each British word an MCP snapshot ([mcp], an `api/<package>.mcp`) names
/// as a tool, an argument, a property of an argument's or an answer's
/// schema, or a value an enum argument takes, as `server/tool/word`.
///
/// **A tool's argument is an identifier an agent types**, and the snapshot
/// of the Dart API was the only one this read, so `paint.stroke` took a
/// `colour` while its Dart side took a `color`. An `alias` line is an old
/// name kept so that callers written before keep working, and is not read;
/// a British argument kept beside its American one for the same reason is
/// listed in `britishSpellingAllowed`.
List<NamingProblem> britishSchemaWordsIn(String mcp) {
  final out = <NamingProblem>[];
  var server = '';
  var tool = '';
  void word(String w) {
    if (britishWordIn(w) case final british?) {
      out.add((
        subject: '$server/$tool/$w',
        what:
            'spells `$british` the British way; a tool\'s argument is '
            'spelled `${britishSpellings[british]}`, as the Dart API is. Keep '
            'the old word beside the new one, so callers keep working',
      ));
    }
  }

  void walk(Object? schema) {
    if (schema is Map<String, Object?>) {
      if (schema['properties'] case final Map<String, Object?> properties) {
        for (final MapEntry(:key, :value) in properties.entries) {
          word(key);
          walk(value);
        }
      }
      if (schema['enum'] case final List<Object?> values) {
        for (final value in values.whereType<String>()) {
          word(value);
        }
      }
      walk(schema['items']);
      walk(schema['additionalProperties']);
    }
  }

  for (final line in mcp.split('\n')) {
    if (line.startsWith('server ')) {
      server = line.substring(7).trim();
      tool = '';
    } else if (line.startsWith('tool ')) {
      tool = line.substring(5).trim();
      word(tool.split('.').last);
    } else if (RegExp(r'^  (arg|out) ').firstMatch(line) case final m?) {
      final rest = line.substring(m.end);
      final brace = rest.indexOf('{');
      if (brace < 0) continue;
      if (m.group(1) == 'arg') word(rest.split(' ').first);
      try {
        walk(jsonDecode(rest.substring(brace)));
      } on FormatException {
        continue;
      }
    }
  }
  return out;
}

// ------------------------------------------------------------- collisions

/// The names each library of `tool/structure/sdk_names.txt` exports, by its
/// URI: a `[uri]` line opens a library, then one name a line; `#` starts a
/// comment.
Map<String, Set<String>> sdkNamesFrom(String text) {
  final out = <String, Set<String>>{};
  Set<String>? current;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      current = out[line.substring(1, line.length - 1)] = <String>{};
    } else {
      current?.add(line);
    }
  }
  return out;
}

/// The libraries of `sdk_names.txt` the collision rule does not read: a
/// game does not import them beside ours, so a name they share costs no
/// `hide`. The rule `a signature names only types a caller can import`
/// reads them, because a type from any of them is importable.
const Set<String> sdkLibrariesKnownOnly = <String>{
  'dart:isolate',
  'dart:ffi',
  'dart:developer',
  'dart:js_interop',
  'dart:collection',
  'dart:convert',
  'package:meta/meta.dart',
};

/// The names of [allowed] that a `package:flutter/` library or `dart:core`
/// in [sdk] exports: collisions the allowlist may not keep (A.8).
///
/// **A widget file imports Flutter beside the facade**, so a name
/// `widgets.dart`, `material.dart` or a library they are built from exports
/// is one that file reads as ambiguous, or silently as Flutter's. Only a
/// collision with a library a game imports to reach under Flutter
/// (`dart:ui`, `dart:io`) may be kept with a reason; `RenderView` and
/// `LicenseEntry` were kept against `rendering` and `foundation` until "a
/// game is seen importing both", which nothing could see.
List<String> flutterCollisionsAllowedIn(
  Iterable<String> allowed,
  Map<String, Set<String>> sdk,
) => <String>[
  for (final name in allowed)
    if (sdk.entries.any(
      (MapEntry<String, Set<String>> library) =>
          (library.key.startsWith('package:flutter/') ||
              library.key == 'dart:core') &&
          library.value.contains(name),
    ))
      name,
];

/// Each type [snapshot] declares under a name one of the [sdk] libraries
/// exports too (A.8): a game that imports both reads an ambiguous name, or
/// silently the other one, and needs a `hide` to say which.
///
/// **Types only**, the declarations a caller names in a signature or a
/// constructor call: a class, an enum, a mixin, an extension type or a
/// typedef. A member is reached through its type, and a top-level function
/// of the same name as Flutter's is rare enough to be read in review.
List<NamingProblem> nameCollisionsIn(
  String snapshot,
  Map<String, Set<String>> sdk,
) {
  final out = <NamingProblem>[];
  final seen = <String>{};
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final bare = splitAnnotations(block.header).rest;
      if (!RegExp(
        r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
        r'(class|enum|mixin|typedef|extension type)\s',
      ).hasMatch(bare)) {
        continue;
      }
      if (!seen.add(type)) continue;
      final where = <String>[
        for (final MapEntry(key: uri, value: names) in sdk.entries)
          if (names.contains(type)) uri,
      ];
      if (where.isEmpty) continue;
      out.add((
        subject: type,
        what:
            'is also a name ${where.map((String u) => '`$u`').join(' and ')} '
            'exports: a program that imports both has to `hide` one. Name '
            'it for what it is in this engine, with a rename migration',
      ));
    }
  }
  return out;
}

// ------------------------------------------------------------ exemptions

/// The words in an exemption's [reason] that promise a change instead of
/// saying why the name stands ("becomes a `create`", "will be renamed"), or
/// null when it promises none.
///
/// **A promise in an allowlist is a rename nobody owns.** Three verbs sat in
/// `verbAllowed` with "becomes a `read`" and "becomes a `create`" as their
/// reasons through a release, the same trap `_recordResultsPending` was: a
/// rule that passes on the strength of a sentence about the future. An
/// exemption says why a name is right as it is; a change that is due is
/// made, and its entry goes.
///
/// "Has no … yet" is the same promise turned around: `DemoFile.read`
/// answered null for a refused demo under "it has no sealed answer of its
/// own yet", and the sealed answer was a day's work.
String? promiseIn(String reason) => RegExp(
  r'\b(?:becomes?|will become|will be renamed|to be renamed|is to be|'
  r'until it is renamed|(?:has|have|is|are) (?:no|not)\b[^.;,]*\byet)\b',
  caseSensitive: false,
).firstMatch(reason)?.group(0);

// ------------------------------------------------------------------ verbs

/// The verbs that end an object's life. A type keeps one: `dispose`, or
/// `close` for a connection or a stream.
///
/// **`release` among them, as a synchronous `void release()` with nothing
/// to release but the object itself** — what a node holding GPU buffers
/// was given before it became `dispose`. A `release(texture)` hands back
/// something else, and a `Future<void> release()` lets go of a hold (a
/// pointer lock), and neither is counted.
const Set<String> teardownVerbs = <String>{
  'dispose',
  'close',
  'shutdown',
  'destroy',
  'teardown',
  'tearDown',
  'release',
};

/// Whether [line], a member named [short], ends its object's life by the
/// reading of [teardownVerbs]: every one of them does, and `release` only
/// as a synchronous method with no parameter.
bool _endsLife(String line, String short) {
  if (!teardownVerbs.contains(short)) return false;
  if (short != 'release') return true;
  final bare = splitAnnotations(line).rest;
  return RegExp(r'^(?:abstract\s+)?void\s+release\(\)\s*$').hasMatch(bare);
}

/// The two of [teardownVerbs] a type may keep.
///
/// **Which of the two is the reader's, and this checks only the verb.**
/// CONTRACTS ("One teardown verb per type"): `dispose()` ends an object's
/// life, and `close()` is for a connection or a stream (a socket, a feed, a
/// writer of rows, an HTTP client), answering a `Future` when IO must
/// finish before it returns. Whether a type is a connection is a meaning a
/// snapshot does not carry, so a `close` on a type that holds no
/// connection is a review finding, not one of this rule's.
const Set<String> standardTeardownVerbs = <String>{'dispose', 'close'};

/// The type-level problems with verbs in [snapshot]: a type with two
/// teardown verbs, or one that is not [standardTeardownVerbs] (a lone
/// `shutdown` was never flagged), a method named with `make`, `take` or
/// `get`, an asynchronous `create` (one that returns a `Future` and is not
/// the `…Async` variant of a synchronous one), and a synchronous `open`.
List<NamingProblem> verbProblemsIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final ending = <String>{};
      final lines = <String>[block.header, ...block.members];
      for (final line in lines) {
        final isHeader = identical(line, block.header);
        final bare = splitAnnotations(line).rest;
        if (!bare.contains('(')) continue;
        if (RegExp(r'(^|\s)(get|set)\s').hasMatch(bare.split('(').first)) {
          continue;
        }
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        final subject = isHeader ? short : '$type.$short';
        if (isHeader &&
            RegExp(
              r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
              r'(class|enum|mixin|extension|typedef)\b',
            ).hasMatch(bare)) {
          continue;
        }
        if (!isHeader && _endsLife(line, short)) ending.add(short);
        if (RegExp(r'^(make|take|get)([A-Z_]|$)').hasMatch(short)) {
          out.add((
            subject: subject,
            what:
                'is named with `${RegExp(r'^(make|take|get)').firstMatch(short)!.group(1)}`: '
                'create (synchronous), open (a device or a session), load (an '
                'asset), decode (bytes), parse (text), or drain for a read that '
                'empties what it reads',
          ));
        }
        final returns = bare.substring(0, bare.indexOf(short)).trim();
        if (RegExp(r'^open([A-Z0-9]|$)').hasMatch(short) &&
            parameterListOf(line) != null &&
            !RegExp(r'(^|\W)(Future|FutureOr|Stream)<').hasMatch(returns)) {
          out.add((
            subject: subject,
            what:
                'is a synchronous `open`: a device, a session or a file is '
                'opened, which waits; what is made at once is `create`d, and '
                'a permissive variant says so in its name',
          ));
        }
        // **A registry's verbs are `add` and `remove`.** Sixty-four
        // registries added and eight registered, so a reader of one asked
        // which word the next one used.
        if (!isHeader && (short == 'register' || short == 'unregister')) {
          out.add((
            subject: subject,
            what:
                'is a registry\'s `$short`: a registry\'s verbs are `add` '
                'and `remove`, answering a `Registration`',
          ));
        }
        // And what a registry's `add` answers is the `Registration`, never
        // what it was handed: `addContributor` gave back the contributor,
        // with a `removeContributor` beside it as a second way out.
        if (!isHeader &&
            RegExp(r'\bextends\s+\w*Registry\b').hasMatch(block.header) &&
            RegExp(r'^add([A-Z]|$)').hasMatch(short) &&
            returns.replaceFirst(RegExp(r'^abstract\s+'), '') !=
                'Registration') {
          out.add((
            subject: subject,
            what:
                'is a registry\'s `add` answering `$returns`: what it '
                'answers is the `Registration` that takes the entry back',
          ));
        }
        // **`dispose` is synchronous, as Flutter's is.** A caller writes
        // `x.dispose();` in a widget's own `dispose` and moves on; one that
        // returned a `Future` left that call unawaited and its errors with
        // nobody. An end that has to be waited for is `close()`.
        if (!isHeader &&
            short == 'dispose' &&
            RegExp(r'(^|\W)(Future|FutureOr)<').hasMatch(returns)) {
          out.add((
            subject: subject,
            what:
                'is a `dispose` that answers a `Future`: `dispose` is '
                'synchronous, and an end that has to be waited for is '
                '`Future<void> close()`',
          ));
        }
        if (RegExp(r'^create([A-Z]|$)').hasMatch(short) &&
            !short.endsWith('Async') &&
            RegExp(r'(^|\s)Future<').hasMatch(returns)) {
          out.add((
            subject: subject,
            what:
                'is an asynchronous `create`: `create` is synchronous, a '
                'device or a session is opened (`open…`), bytes are decoded',
          ));
        }
      }
      if (ending.length == 1 && !standardTeardownVerbs.contains(ending.first)) {
        out.add((
          subject: '$type.${ending.first}',
          what:
              'ends the object\'s life with `${ending.first}`: the verb is '
              '`dispose`, or `close` for a connection or a stream',
        ));
      }
      if (ending.length > 1) {
        out.add((
          subject: type,
          what:
              'has ${ending.length} teardown verbs (${(ending.toList()..sort()).join(', ')}): '
              'keep `dispose`, or `close` for a connection or a stream',
        ));
      }
    }
  }
  return out;
}

// ------------------------------------------------------- registrations

/// The public members and functions in [snapshot] that answer a
/// `Registration` asynchronously: `Future<Registration>`,
/// `FutureOr<Registration>`, or either nullable.
///
/// **A registration is synchronous.** A plugin's `install` is, and a
/// registration it cannot await raced the plugin being switched off, lost
/// its errors to nobody, and left a node in a frame whose plugin was gone.
/// What loads behind a registration is the registration's to follow: the
/// node is in the frame at once and pending until its load is done.
List<NamingProblem> asyncRegistrationsIn(String snapshot) {
  final returnsLater = RegExp(r'(^|[\s(])(Future|FutureOr)<Registration\??>\s');
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final isHeader = identical(line, block.header);
        final bare = splitAnnotations(line).rest;
        if (!bare.contains('(')) continue;
        if (isHeader &&
            RegExp(
              r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
              r'(class|enum|mixin|extension|typedef)\b',
            ).hasMatch(bare)) {
          continue;
        }
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        final at = bare.indexOf('$short(');
        if (at < 0) continue;
        if (!returnsLater.hasMatch('${bare.substring(0, at)} ')) continue;
        out.add((
          subject: isHeader ? short : '$type.$short',
          what:
              'answers its `Registration` later: a registration returns at '
              'once, and what it loads is followed by the registry — the '
              'thing registered stays pending until the load is done',
        ));
      }
    }
  }
  return out;
}

// --------------------------------------------------------------- spellings

/// One concept, one spelling: each refused spelling, as a declared name or
/// a parameter's, and the one the engine uses instead.
///
/// **A second word for the same thing is a second vocabulary.** The Dart
/// physics core said `orientation` and `angularVelocity`, the native core
/// and the elements `turn` and `spin`; the floating origin was shifted by
/// one type and moved by another; the ghost tools held the generic names a
/// reader looking for a replay found first. Each pair is decided once,
/// here, and the refused word fails wherever a snapshot declares it.
const Map<String, String> refusedSpellings = <String, String>{
  'turn': 'orientation, for a simulated body (rotation, for a scene node)',
  'spin': 'angularVelocity',
  'Recorder': 'GhostRecorder, beside InputTapeRecorder',
  'Tape': 'GhostTape, beside InputTape',
  'Playback': 'GhostPlayback, beside InputTapePlayback',
  'onRendererReady': 'onCreated, the one creation callback',
  'onSceneCreated': 'onCreated, the one creation callback',
  'onReady': 'onCreated, the one creation callback',
  'tuning': 'settings, for a value of a …Settings type',
  'config': 'settings, for a value of a …Settings type',
  'options': 'settings, for a value of a …Settings type',
  'fovY': 'fieldOfView',
  'yfov': 'fieldOfView',
  'fov': 'fieldOfView',
  'maxFov': 'maxFieldOfView',
  'half': 'halfExtents, or halfExtent for one number',
};

/// One verb per act, as [refusedSpellings] is one word per concept: each
/// refused method name and the one the engine uses instead.
///
/// **The floating origin had five verbs.** A scene and the loop shifted it,
/// both physics worlds moved it, and three things followed it by three
/// names; one took a delta of three doubles where the rest took a place.
///
/// **And `followOrigin` pointed both ways.** `particles.followOrigin(scene)`
/// had the receiver follow and `loop.followOrigin(world)` the argument; a
/// holder carries a thing with `carryWithOrigin`, and a thing follows a
/// holder with `followOrigin`, listed.
///
/// **And a clock had three.** `advance` moved frames, fixed steps and
/// playback alike, so a reader could not tell which clock a call was on;
/// it is playback's alone, each such type listed in `spellingAllowed`.
const Map<String, String> refusedVerbs = <String, String>{
  'moveOriginTo': 'shiftOrigin(WorldPosition to)',
  'shiftsPhysics': 'carryWithOrigin, answering a Registration',
  'shiftsWithOrigin': 'carryWithOrigin, answering a Registration',
  'followOrigin':
      'carryWithOrigin(thing) on the holder of the origin: followOrigin(holder) '
      'is said by the thing that follows, each such type listed in '
      'spellingAllowed',
  'raycast': 'rayCast',
  'raycastBounds': 'rayCastBounds',
  'raycastAll': 'rayCastAll',
  'advance':
      'update(dt) for a frame, step(dt) for a fixed step: advance is '
      'playback, an animation or a time source moved along its own timeline',
};

/// Every public default in [snapshot] that is `~0`, as `Type.member` or
/// `Type.member(parameter)`.
///
/// **A mask is 32 bits, and `~0` is not a width.** Render layers, light
/// channels and collision layers are 32-bit masks (docs/CONTRACTS.md,
/// "Names"). On the VM `~0` is all 64 bits and under dart2js all 32, so a
/// node on bit 40 was drawn by a default view on one platform and by none on
/// the other. A default that means "every layer" says `RenderLayers.all`,
/// `LightChannels.all` or `Layers.all`.
List<NamingProblem> fullWidthMasksIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        if (!RegExp(r'=\s*~0\b').hasMatch(line)) continue;
        final name = memberName(line);
        final subject = identical(line, block.header)
            ? name
            : '$type.${name.contains('.') ? name.split('.').last : name}';
        out.add((
          subject: subject,
          what:
              'defaults a mask to `~0`, 64 bits on the VM and 32 on the web: '
              'a mask is 32 bits, and every layer is `RenderLayers.all`',
        ));
      }
    }
  }
  return out;
}

/// Words refused inside a type's name, as [refusedSpellings] refuses whole
/// names: each part and the spelling used instead.
///
/// **`GamePadButton` stood beside `Gamepad`.** The game's pad types wrote
/// two words where `pad_input`, its section in the game UI and the W3C
/// Gamepad API write one.
const Map<String, String> refusedTypeParts = <String, String>{
  'GamePad': 'Gamepad',
};

/// Every declared name and parameter in [snapshot] spelled as
/// [refusedSpellings] refuses, as `Type`, `Type.member` or
/// `Type.member(parameter)`; every type whose name holds a part
/// [refusedTypeParts] refuses; and a named `RenderStep` parameter called
/// anything but `step`, which `addComputeStep` and `addFieldUpload` once
/// called `owner` beside `addNode`'s `step`. Mutation: name one `owner`
/// again, regenerate the snapshot, and this names it.
List<NamingProblem> refusedSpellingsIn(String snapshot) {
  final out = <NamingProblem>[];
  void check(String name, String subject) {
    final use = refusedSpellings[name];
    if (use == null) return;
    out.add((
      subject: subject,
      what: 'spells as `$name` a concept the engine spells `$use`',
    ));
  }

  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      check(type, type);
      for (final MapEntry(key: part, value: use) in refusedTypeParts.entries) {
        if (type.contains(part)) {
          out.add((
            subject: type,
            what:
                'spells as `$part` in its name a word the engine spells `$use`',
          ));
        }
      }
      // A type that steps itself through time is simulated, and its turn is
      // `orientation`: `rotation` stays a scene node's word.
      final simulated = block.members.any(
        (String m) => memberName(m) == 'step' && parameterListOf(m) != null,
      );
      for (final line in <String>[block.header, ...block.members]) {
        final isHeader = identical(line, block.header);
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        final subject = isHeader ? short : '$type.$short';
        // A field or a getter: a method named so is a verb (`turn(dx, dy)`
        // turns a camera), which is not the concept.
        if (!isHeader && parameterListOf(line) == null) check(short, subject);
        if (!isHeader &&
            type.endsWith('Hit') &&
            short == 'at' &&
            RegExp(
              r'\bdouble\??\s+(?:get\s+)?at$',
            ).hasMatch(splitAnnotations(line).rest)) {
          out.add((
            subject: subject,
            what:
                'holds a hit\'s number as `at`: a ray\'s is `distance`, a '
                'cast\'s `fraction`',
          ));
        }
        if (!isHeader &&
            simulated &&
            short == 'rotation' &&
            parameterListOf(line) == null) {
          out.add((
            subject: subject,
            what:
                'spells as `rotation` the turn of a type that steps itself: '
                'a simulated body says `orientation`',
          ));
        }
        if (!isHeader &&
            short == 'listen' &&
            parameterListOf(line) != null &&
            // An abstract `listen` a registry declares answers one too.
            !RegExp(
              r'^(?:static\s+|abstract\s+)?Registration\s',
            ).hasMatch(splitAnnotations(line).rest)) {
          out.add((
            subject: subject,
            what:
                'is a `listen` that answers no `Registration`: `listen` '
                'subscribes, and a lookup is `…For` (`impulsesFor`, '
                '`cuesFor`)',
          ));
        }
        // A device's bytes coming back to the host are a `readback`, as
        // `GraphicsDevice.readback` and `readbackFormats` spell it; a model
        // written and read again is another thing, and takes no bytes.
        if (!isHeader &&
            short.startsWith('readBack') &&
            line.contains('ByteData')) {
          out.add((
            subject: subject,
            what:
                'spells a device\'s bytes read back to the host as '
                '`$short`: the hardware layer spells it '
                '`readback${short.substring('readBack'.length)}`',
          ));
        }
        if (!isHeader && parameterListOf(line) != null) {
          if (refusedVerbs[short] case final String use) {
            out.add((
              subject: subject,
              what: 'does with `$short` what the engine does with `$use`',
            ));
          }
        }
        // A positional parameter's name is not API: a caller never writes
        // it, and it is free to change.
        for (final p in parametersOf(line)) {
          if (p.named) check(p.name, '$subject(${p.name})');
          // The render step that switches what is added is `step:` on
          // every registration, never `owner:`, which names a person.
          if (p.named &&
              p.name != 'step' &&
              RegExp(r'^RenderStep\??$').hasMatch(p.type)) {
            out.add((
              subject: '$subject(${p.name})',
              what:
                  'names the render step that switches what it adds '
                  '`${p.name}`: it is `step` on every registration',
            ));
          }
        }
      }
    }
  }
  return out;
}

// ------------------------------------------------------------- world names

/// A member or a named parameter whose name says world: bare `world`,
/// `world…`, a word before it (`readWorld…`, `inverseWorld…`, `isWorld…`)
/// or after it (`meshWorld`, `inverseInertiaWorld`, `poseToWorld`).
final RegExp _worldName = RegExp(r'^(?:world|[a-z]\w*World)(?:[A-Z0-9]|$)');

/// Every member and named parameter in [snapshot] named for the world
/// ([_worldName]) that neither takes nor answers one of the world's types
/// (`WorldPosition`, `WorldRay`, `WorldProperties` …) or a world object
/// (`EcsWorld`, `CollisionWorld`), as `Type.member` or
/// `Type.member(parameter)`.
///
/// **One word named two spaces on a scene node.** `worldPosition` answered
/// the world in doubles and `readWorldPosition` the scene's float32 space
/// relative to its origin, under one word; a reader who asked a node 5 km
/// out after an origin shift got a small number and believed the node had
/// moved. Scene space is `scene…`, a model's own `model…`, and `world` is
/// held to the doubles.
List<NamingProblem> worldNamesIn(String snapshot) {
  final out = <NamingProblem>[];
  final worldType = RegExp(r'\b(?:World[A-Z]\w*|[A-Z]\w*World)\b');
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      // A `this.world` parameter has the type of the field it sets.
      final fields = <String, String>{
        for (final line in block.members)
          if (RegExp(r'^(?:late\s+)?final\s').hasMatch(line))
            memberName(line): line,
      };
      // A top-level function is a declaration whose header is the
      // signature: its named parameters are API as a member's are.
      if (block.members.isEmpty) {
        for (final p in parametersOf(block.header)) {
          if (!p.named || !_worldName.hasMatch(p.name)) continue;
          if (worldType.hasMatch(p.type)) continue;
          out.add((
            subject: '$type(${p.name})',
            what:
                'takes a value named for the world that is no '
                '`WorldPosition`: a scene node\'s space is `scene…`',
          ));
        }
      }
      for (final line in block.members) {
        final bare = splitAnnotations(line).rest;
        // A re-export line names a type, not a member.
        if (RegExp(r'\sfrom\s+[\w$]+$').hasMatch(bare)) continue;
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        if (_worldName.hasMatch(short) && !worldType.hasMatch(bare)) {
          out.add((
            subject: '$type.$short',
            what:
                'is named for the world and neither takes nor answers a '
                '`WorldPosition`: a scene node\'s space is `scene…`, a '
                'model\'s `model…`',
          ));
        }
        // A positional parameter's name is not API: a caller never writes
        // it, so renaming it breaks nobody, and it is held by review (the
        // engine's own are `sceneMatrix`, `meshToScene`, `point`).
        for (final p in parametersOf(line)) {
          if (!p.named || !_worldName.hasMatch(p.name)) continue;
          final declared = p.type.isEmpty ? fields[p.name] ?? '' : p.type;
          if (worldType.hasMatch(declared)) continue;
          out.add((
            subject: '$type.$short(${p.name})',
            what:
                'takes a value named for the world that is no '
                '`WorldPosition`: a scene node\'s space is `scene…`',
          ));
        }
      }
    }
  }
  return out;
}

// ------------------------------------------------------------ light values

/// Names of a light's amount: a value spelled so is in a photometric unit
/// (lux, candela, nits) or is a linear exposure, and says which.
final RegExp _lightName = RegExp(
  r'^(?:light|glow|exposure|illuminance|luminance|zenith|horizon|sky|'
  r'sun(?:Color|Intensity|Illuminance|Light|Luminance))$',
);

/// Every public field, getter and named parameter in [snapshot] that holds
/// an amount of light (a `double`, a `LinearColor` or a `Vector3` named
/// `light`, `glow`, `exposure`, `illuminance`, `luminance` or `sun…`), as
/// `Type.member` or `Type.member(parameter)`.
///
/// **The renderer's own scale leaked out under these names.** The elements'
/// sun took "colour times intensity" in the scene's scale and a liquid's
/// glow was "linear, in the scene's light": neither lux nor nits, and a
/// game lighting its world in lux lit its water some five thousand times
/// too bright. Each such name outside the core's light and camera types is
/// listed with the unit it is in.
List<NamingProblem> lightValuesIn(String snapshot) {
  final out = <NamingProblem>[];
  bool lightType(String t) =>
      RegExp(r'^(?:double|LinearColor|Vector3)\??$').hasMatch(t.trim());
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final isHeader = identical(line, block.header);
        final bare = splitAnnotations(line).rest;
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        final subject = isHeader ? short : '$type.$short';
        if (!isHeader && parameterListOf(line) == null) {
          final field = RegExp(
            r'^(?:static\s+)?(?:final\s+|const\s+|late\s+)*([\w$<>?]+)\s+'
            r'(?:get\s+)?([\w$]+)(?:\s*=.*)?$',
          ).firstMatch(bare);
          if (field != null &&
              _lightName.hasMatch(field.group(2)!) &&
              lightType(field.group(1)!)) {
            out.add((subject: '$type.${field.group(2)}', what: _lightWhat));
          }
        }
        final setter = RegExp(
          r'^set\s+([\w$]+)\(\s*([\w$<>?]+)\s',
        ).firstMatch(bare);
        if (setter != null &&
            _lightName.hasMatch(setter.group(1)!) &&
            lightType(setter.group(2)!)) {
          out.add((subject: '$type.${setter.group(1)}=', what: _lightWhat));
        }
        for (final p in parametersOf(line)) {
          if (p.named && _lightName.hasMatch(p.name) && lightType(p.type)) {
            out.add((subject: '$subject(${p.name})', what: _lightWhat));
          }
        }
      }
    }
  }
  return out;
}

const String _lightWhat =
    'is an amount of light: say in `lightUnitsAllowed` which unit it is in '
    '(lux, candela, nits, or a linear exposure), and take that unit, never '
    'the renderer\'s own scale';

// ---------------------------------------------------------- world defaults

/// The world's constants a default may not be: what the world a game made
/// says instead (`WorldProperties`).
final RegExp _worldConstant = RegExp(
  r'=\s*(standard(?:Gravity|GravityVector|Air\w*|Atmosphere|Sea\w*|'
  r'RelativeHumidity|SpeedOfSound))\b',
);

/// Every parameter in [snapshot] whose default is one of the world's
/// standard constants (`= standardGravity`), as `Type.member(parameter)`
/// or `function(parameter)`.
///
/// **A default the world never reaches.** About a dozen world-living types
/// took gravity or air as a number defaulting to the standard one, so a
/// game whose world fell at 24 m/s² hung its cloth and swung its pendulums
/// at 9.81 unless its author found each default; the literal rule passed
/// them, since `standardGravity` is no literal. Such a type reads the
/// world, or takes the number as required. A formula of physics (a fall's
/// time under `g`) may default it, listed with why.
List<NamingProblem> worldDefaultsIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final isHeader = identical(line, block.header);
        final inner = parameterListOf(line);
        if (inner == null) continue;
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        final subject = isHeader ? short : '$type.$short';
        for (final part in inner.split(',')) {
          final m = _worldConstant.firstMatch(part);
          if (m == null) continue;
          final p = RegExp(
            r'([A-Za-z_$][\w$]*)\s*=',
          ).firstMatch(part.replaceFirst(RegExp(r'^[\s{\[]+'), ''));
          out.add((
            subject: '$subject(${p?.group(1) ?? '?'})',
            what:
                'defaults to `${m.group(1)}`, which a game\'s own world never '
                'reaches: read the world (`WorldProperties`), or make the '
                'number required',
          ));
        }
      }
    }
  }
  return out;
}

/// Every fallback to one of the world's standard constants in [source]'s
/// initializers and bodies (`gravity ?? world?.gravity ??
/// standardGravityVector`), as `line N: standardGravityVector`.
///
/// **The default the snapshot cannot print.** [worldDefaultsIn] reads a
/// parameter's `= standardGravity`; a nullable parameter that falls back in
/// an initializer list shows only `Vector3? gravity`, so the core's cloth,
/// debris, fluid and particles fell at 9.81 without a world and the rule
/// passed them. A type reads its world, or takes the number as required.
List<String> worldFallbacksIn(String source) {
  final pattern = RegExp(
    r'\?\?\s*(standard(?:Gravity|GravityVector|Air\w*|Atmosphere|Sea\w*|'
    r'RelativeHumidity|SpeedOfSound))\b',
  );
  final lines = source.split('\n');
  return <String>[
    for (var i = 0; i < lines.length; i++)
      if (!lines[i].trimLeft().startsWith('//'))
        for (final m in pattern.allMatches(lines[i]))
          'line ${i + 1}: ${m.group(1)}',
  ];
}

// ---------------------------------------------------------- hidden typedefs

/// Every typedef in [snapshot] that only renames a type, `typedef Alias =
/// Target`, whose target is one of [hidden]: a class the package declares
/// and does not export, so the snapshot holds its name and none of its
/// members.
///
/// **An alias over a hidden class is a class nobody can review.** The
/// core's cloth settings were `typedef CoreClothSettings = ClothSettings`
/// over a class its library hid; the snapshot printed the alias, a reader
/// resolved `ClothSettings` to the Dart solver's class of the same name,
/// and the native one's fallback to the standard gravity was invisible. A
/// type a package hands out is exported under its own name.
List<NamingProblem> hiddenTypedefTargetsIn(
  String snapshot,
  Set<String> hidden,
) => <NamingProblem>[
  for (final m in RegExp(
    r'^typedef ([\w$]+) = ([\w$]+);?$',
    multiLine: true,
  ).allMatches(snapshot))
    if (hidden.contains(m.group(2)))
      (
        subject: m.group(1)!,
        what:
            'renames `${m.group(2)}`, a class its package hides, so the '
            'snapshot prints none of its members: export the class under '
            'the name it is handed out by',
      ),
];

// --------------------------------------------------------------- callbacks

/// What a callback's [type] hands its caller, as the types of its
/// parameters by name, without their type arguments, library prefixes or
/// nullability: `VoidCallback` is `()`, `ValueChanged<T>` and `void
/// Function(T value)` are both `(T)`, and `void Function(engine.Frame?
/// f)` is `(Frame)`; null for a type that is not a function.
String? callbackShape(String type) {
  final t = type.trim().replaceFirst(RegExp(r'\?$'), '');
  if (t == 'VoidCallback') return '()';
  String bare(String parameter) {
    var text = parameter.trim().replaceAll(RegExp(r'^[\[{]|[\]}]$'), '');
    text = text.trim().replaceFirst(RegExp(r'^(?:required|covariant)\s+'), '');
    // `Type name`, or a bare `Type`.
    final typed = RegExp(r'^(.*\S)\s+[A-Za-z_$][\w$]*$').firstMatch(text);
    final of = (typed?.group(1) ?? text).trim();
    // A function-typed parameter is one shape whatever it is handed.
    if (of.contains('Function(')) return 'Function';
    return of
        .replaceAll(RegExp(r'<.*>'), '')
        .replaceAll('?', '')
        .split('.')
        .last
        .trim();
  }

  final value = RegExp(r'^ValueChanged<(.*)>$').firstMatch(t);
  if (value != null) return '(${bare(value.group(1)!)})';
  final m = RegExp(r'Function\((.*)\)$').firstMatch(t);
  if (m == null) return null;
  final inner = m.group(1)!.trim();
  if (inner.isEmpty) return '()';
  final parts = <String>[];
  var depth = 0;
  var current = StringBuffer();
  for (final c in inner.split('')) {
    if ('(<'.contains(c)) depth++;
    if (')>'.contains(c)) depth--;
    if (c == ',' && depth == 0) {
      parts.add(current.toString());
      current = StringBuffer();
    } else {
      current.write(c);
    }
  }
  parts.add(current.toString());
  return '(${parts.where((String p) => p.trim().isNotEmpty).map(bare).join(', ')})';
}

/// Each `on…` callback name the [snapshots] (package to text) declare, as a
/// field or as a named parameter of a member or a function, with more than
/// one shape ([callbackShape]) — handed nothing in one place and a value in
/// another, or two different values — as the name, with its shapes and
/// where each is declared.
///
/// **One name, one meaning.** `onBeforeFrame` was handed the engine's frame
/// on the views and nothing on the surfaces, `onTick` the step's seconds on
/// Flame and nothing on the stereo view, and `onFrame` an `EngineFrame` on
/// the view, a surface's `FrameInfo` on the surface and a JSON map on a
/// relay: a reader who learnt one guessed the other wrong, and a closure
/// written for one did not compile for the other. A name whose value is
/// what the widget holds (`onChanged`, `onCreated`) is excused by name,
/// with its reason, in the allowlist the rule reads.
List<NamingProblem> callbackShapeProblemsIn(Map<String, String> snapshots) {
  final shapes = <String, Map<String, Set<String>>>{};
  void add(String name, String type, String where) {
    final shape = callbackShape(type);
    if (shape == null) return;
    ((shapes[name] ??= <String, Set<String>>{})[shape] ??= <String>{}).add(
      where,
    );
  }

  for (final MapEntry(key: package, value: snapshot) in snapshots.entries) {
    for (final library in parseApi(snapshot).values) {
      for (final MapEntry(key: type, value: block)
          in library.declarations.entries) {
        // A top-level function is a declaration whose header is the
        // signature.
        for (final line in <String>[
          if (block.members.isEmpty) block.header,
          ...block.members,
        ]) {
          final bare = splitAnnotations(line).rest;
          final m = RegExp(
            r'^final\s+(.+)\s+(on[A-Z][\w$]*)$',
          ).firstMatch(bare);
          if (m != null) {
            add(m.group(2)!, m.group(1)!, '$package:$type');
            continue;
          }
          for (final p in parametersOf(line)) {
            // A `this.onX` parameter is the field, already counted.
            if (!p.named || p.type.isEmpty) continue;
            if (!RegExp(r'^on[A-Z]').hasMatch(p.name)) continue;
            add(p.name, p.type, '$package:$type');
          }
        }
      }
    }
  }
  return <NamingProblem>[
    for (final MapEntry(key: name, value: byShape) in shapes.entries)
      if (byShape.length > 1)
        (
          subject: name,
          what:
              'has ${byShape.length} shapes: ${[for (final MapEntry(key: shape, value: where) in byShape.entries) '$shape on ${(where.toList()..sort()).join(', ')}'].join('; ')}. One name is one callback: rename the one that '
              'means something else',
        ),
  ];
}

// --------------------------------------------------------------- listeners

/// What breaks the event style in [snapshot]: a public setter or mutable
/// field that holds a listener or any function (a slot), a function or
/// method answering a closure that cancels, a callback field of a
/// `…Listener` or `…Observer` class not named `on…`, and an
/// `add…Listener` method on a type that is no Flutter `Listenable` (the
/// add/remove pair `ElementTree` subscribed with).
///
/// **A slot holds one subscriber and silently replaces the last.** A
/// collider heard by a trigger and by the Flame component wrapping it, or
/// the fires heard by a game's sound and by its bus, lost one of the two to
/// whichever was set second, and turning a setter into a subscription after
/// 1.0 is a break. A subscription answers a `Registration`; a callback a
/// listener holds is spelled `on…`, as every widget's is.
///
/// **Whatever the slot's type is called.** The rule first read types ending
/// in `Listener`, and seven slots typed `void Function(…)?` passed it: a
/// renderer's debug lines, a breach's holes, a run's status. A strategy a
/// class consults (an occlusion test, an outline colour) holds no
/// subscriber, and is listed in `listenerSlotAllowed` with why.
///
/// **Nor whether it is written as a setter.** A `void` method whose one
/// parameter is a nullable function is a setter spelled as a method: "null
/// stops them" says it holds one. `GraphicsDevice.onGpuTimings` was one,
/// and the renderer's timings went to whichever caller set it last; its
/// backends override it, so once frozen it would have stayed. A one-shot
/// `onFrameComplete(void Function() whenDone)` takes no null and is not one.
List<NamingProblem> listenerProblemsIn(String snapshot) {
  final out = <NamingProblem>[];
  const functionType =
      r'(?:.*\bFunction\(.*\)\??|VoidCallback\??|Value(?:Changed|Setter)<.+>\??)';
  final closureAnswer = RegExp(
    r'^(?:static\s+)?(?:VoidCallback|void Function\(\))\??\s+([\w$]+)\(',
  );
  final functionSetter = RegExp(
    '^set\\s+([\\w\$]+)\\(\\s*$functionType\\s+[\\w\$]+\\)\$',
  );
  final functionField = RegExp(
    r'^(?!final\s|const\s|static\s|late\s+final\s|get\s)(?:late\s+)?'
    '$functionType\\s+([\\w\$]+)\$',
  );
  final slotMethod = RegExp(
    r'^void\s+([\w$]+)\(\s*(?:.*\bFunction\(.*\)|VoidCallback|'
    r'Value(?:Changed|Setter)<.+>|[\w$<>]+Listener)\?\s+[\w$]+\)$',
  );
  final addListenerPair = RegExp(r'^void\s+(add[\w$]*Listener)\(');
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      if (closureAnswer.hasMatch(splitAnnotations(block.header).rest)) {
        out.add((
          subject: type,
          what:
              'answers a closure that undoes it: answer a `Registration`, '
              'which every other subscription in the engine answers',
        ));
      }
      final holdsCallbacks = RegExp(r'(Listener|Observer)$').hasMatch(type);
      // Flutter's own shape, which a `Listenable` has to keep.
      final listenable = RegExp(
        r'\b(?:Listenable|ValueListenable|ChangeNotifier|ValueNotifier)\b',
      ).hasMatch(block.header);
      for (final member in block.members) {
        final bare = splitAnnotations(member).rest;
        if (listenable ? null : addListenerPair.firstMatch(bare)
            case final add?) {
          out.add((
            subject: '$type.${add.group(1)}',
            what:
                'subscribes with an add/remove pair, which only a Flutter '
                '`Listenable` keeps: answer a `Registration` from one '
                'method (`listen`), which every other subscription in the '
                'engine answers',
          ));
          continue;
        }
        if (closureAnswer.firstMatch(bare) case final answer?) {
          out.add((
            subject: '$type.${answer.group(1)}',
            what:
                'answers a closure that undoes it: answer a `Registration`, '
                'which every other subscription in the engine answers',
          ));
          continue;
        }
        if (slotMethod.firstMatch(bare) case final slot?) {
          out.add((
            subject: '$type.${slot.group(1)}',
            what:
                'is a setter written as a method, holding one function that '
                'the next call replaces and null clears: answer a `Stream` '
                'or a `Registration`',
          ));
          continue;
        }
        if (functionSetter.firstMatch(bare) ?? functionField.firstMatch(bare)
            case final slot?) {
          out.add((
            subject: '$type.${slot.group(1)}',
            what:
                'is a slot holding one function, which the next one set '
                'replaces: subscribe with a method answering a '
                '`Registration`, or take it as a final constructor argument '
                'where it has one owner',
          ));
          continue;
        }
        final setter = RegExp(
          r'^set\s+([\w$]+)\(\s*([\w$<>?]+)',
        ).firstMatch(bare);
        if (setter != null &&
            RegExp(r'Listener\??$').hasMatch(setter.group(2)!)) {
          out.add((
            subject: '$type.${setter.group(1)}',
            what:
                'is a slot holding one listener, which the next one set '
                'replaces: subscribe with a method answering a '
                '`Registration`',
          ));
          continue;
        }
        final field = RegExp(
          r'^(?!final\s|const\s|static\s|late\s+final\s)(?:late\s+)?'
          r'([\w$<>]+Listener\??)\s+([\w$]+)$',
        ).firstMatch(bare);
        if (field != null) {
          out.add((
            subject: '$type.${field.group(2)}',
            what:
                'is a mutable field holding one listener, which the next one '
                'set replaces: subscribe with a method answering a '
                '`Registration`',
          ));
          continue;
        }
        if (!holdsCallbacks) continue;
        final callback = RegExp(
          r'^final\s+void\s+Function\(.*\)\??\s+([\w$]+)$',
        ).firstMatch(bare);
        if (callback != null &&
            !RegExp(r'^on[A-Z]').hasMatch(callback.group(1)!)) {
          out.add((
            subject: '$type.${callback.group(1)}',
            what:
                'is an event callback not spelled `on…`: '
                '`on${callback.group(1)![0].toUpperCase()}'
                '${callback.group(1)!.substring(1)}`',
          ));
        }
      }
    }
  }
  return out;
}

// ------------------------------------------------------------------ units

/// The unit suffixes a public name may not carry: an angle is radians and a
/// time is seconds (docs/CONTRACTS.md), so a name that says otherwise is a
/// name whose number is in the wrong unit.
///
/// **Microseconds too.** A frame-time budget a caller sets is a `Duration`;
/// four budgets had become `int` microseconds while the rule read only
/// milliseconds. A measurement the engine reports may stay integral
/// microseconds (a pass's GPU time), and is listed in `unitSuffixAllowed`.
///
/// **And the multiples and miscounts beside them.** A heat release in
/// kilowatts, a spin in turns a second and a value named `rpm` that was a
/// fraction from nought to one all passed while the rule read angles and
/// times only: a name that says a unit not the contract's is a number in
/// the wrong unit, or a name that lies about its number.
final RegExp unitSuffix = RegExp(
  r'(?:[a-z0-9](?:Deg|Degrees|Millis|Ms|Msec|Millisecond|Milliseconds|Micros|'
  r'Microseconds|Kw|Kilowatt|Kilowatts|Kmh|Mph|Rpm|Turns|TurnsPerSecond|'
  r'Celsius|Fahrenheit|Grams|Cm|Mm|Meters|Metres|Percent)$)'
  r'|^(?:degrees|deg|millis|ms|msec|micros|microseconds|kw|kilowatts?|kmh|'
  r'mph|rpm|turns|turnsPerSecond|celsius|fahrenheit|grams|cm|mm|percent)$',
);

/// A contract unit's own word as a whole name (CONTRACTS, "Names"): the
/// unit is the contract's, and a name says what the number is —
/// `temperature`, `heat`, `mass` — not what it is measured in.
final RegExp unitWordName = RegExp(
  r'^(?:kelvin|joules|kilograms|newtons|pascals|watts|meters|metres)$',
);

/// Every declared name and parameter in [snapshot] with a unit suffix, or
/// named a contract unit's word.
List<NamingProblem> unitSuffixesIn(String snapshot) => <NamingProblem>[
  for (final id in _declaredNamesIn(snapshot).toList()..sort())
    if (unitSuffix.hasMatch(id))
      (
        subject: id,
        what:
            'names a unit the engine does not use: an angle is radians, a '
            'time is seconds, a power watts and a fraction a fraction '
            '(docs/CONTRACTS.md); convert where the number comes in, and '
            'drop the suffix',
      )
    else if (unitWordName.hasMatch(id))
      (
        subject: id,
        what:
            'is named for its unit, which the contract already fixes: name '
            'what the number is (`temperature`, `heat`, `mass`)',
      ),
];

/// Names [snapshot] declares: types, members, and every parameter of every
/// signature, without types or default values.
Set<String> _declaredNamesIn(String snapshot) {
  final out = <String>{};
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      out.add(type);
      for (final line in <String>[block.header, ...block.members]) {
        final name = memberName(line);
        out.add(name.contains('.') ? name.split('.').last : name);
        for (final p in parametersOf(line)) {
          out.add(p.name);
        }
      }
    }
  }
  return out..removeWhere((String s) => s.isEmpty);
}

/// One parameter of a signature.
typedef SignatureParameter = ({String name, String type, bool named});

/// The parameters of the signature on [line], or none for a field.
List<SignatureParameter> parametersOf(String line) {
  final inner = parameterListOf(line);
  if (inner == null) return const <SignatureParameter>[];
  final out = <SignatureParameter>[];
  var named = false;
  var depth = 0;
  var current = StringBuffer();
  void flush() {
    var text = current.toString().trim();
    current = StringBuffer();
    if (text.isEmpty) return;
    final assign = text.indexOf(RegExp(r'\s=\s|=(?!=)'));
    if (assign >= 0) text = text.substring(0, assign).trim();
    text = text.replaceFirst(RegExp(r'^(required|covariant|final)\s+'), '');
    final m = RegExp(
      r'^(.*?)(?:this\.|super\.)?([A-Za-z_$][\w$]*)$',
    ).firstMatch(text);
    if (m == null) return;
    out.add((name: m.group(2)!, type: m.group(1)!.trim(), named: named));
  }

  for (var i = 0; i < inner.length; i++) {
    final c = inner[i];
    if (depth == 0 && c == '{') {
      flush();
      named = true;
      continue;
    }
    if (depth == 0 && (c == '[' || c == ']' || c == '}')) {
      flush();
      continue;
    }
    if ('(<'.contains(c)) depth++;
    if (')>'.contains(c) && !(c == '>' && i > 0 && inner[i - 1] == '=')) {
      depth--;
    }
    if (depth == 0 && c == ',') {
      flush();
      continue;
    }
    current.write(c);
  }
  flush();
  return out;
}

/// Whether the signature on [line] has optional positional parameters
/// (`[…]` at the top of its parameter list).
bool hasOptionalPositional(String line) {
  final inner = parameterListOf(line);
  if (inner == null) return false;
  var depth = 0;
  for (var i = 0; i < inner.length; i++) {
    final c = inner[i];
    if (depth == 0 && c == '[') return true;
    if ('(<{'.contains(c)) depth++;
    if (')>}'.contains(c) && !(c == '>' && i > 0 && inner[i - 1] == '=')) {
      depth--;
    }
  }
  return false;
}

/// The text between the parentheses of the signature on [line], or null
/// for a field.
String? parameterListOf(String line) {
  final bare = splitAnnotations(
    line,
  ).rest.replaceAll(RegExp(r"'(?:[^'\\]|\\.)*'"), "''");
  // The parameter list is the outermost parentheses after the declared
  // name, so a record return type or a `Function(...)` type before it is
  // skipped.
  final name = memberName(line);
  final short = name.contains('.') ? name.split('.').last : name;
  var at = -1;
  for (final m in RegExp(
    '\\b${RegExp.escape(short)}\\s*(<[^()]*>)?\\(',
  ).allMatches(bare)) {
    at = m.end - 1;
  }
  if (at < 0) return null;
  var depth = 0;
  var end = -1;
  for (var i = at; i < bare.length; i++) {
    final c = bare[i];
    if ('([{<'.contains(c)) depth++;
    if (')]}>'.contains(c) && !(c == '>' && i > 0 && bare[i - 1] == '=')) {
      depth--;
    }
    if (depth == 0) {
      end = i;
      break;
    }
  }
  if (end < 0) return null;
  return bare.substring(at + 1, end);
}

// ------------------------------------------------- records in signatures

/// Whether [line], a member of a snapshot, names an inline record type
/// (`({Vector3 normal, double depth})?`, `List<(int, int)>`).
///
/// An inline record is a parenthesis that does not follow a name, so a
/// parameter list (`touch(`) and a function type (`Function(`) are not
/// read as one.
bool namesRecord(String line) {
  final bare = splitAnnotations(
    line,
  ).rest.replaceAll(RegExp(r"'(?:[^'\\]|\\.)*'"), "''");
  // A default value is the caller's business, not the type's.
  final code = bare.replaceAll(RegExp(r'=\s*[^,)}\]]*'), '');
  for (var i = 0; i < code.length; i++) {
    if (code[i] != '(') continue;
    var j = i - 1;
    while (j >= 0 && code[j] == ' ') {
      j--;
    }
    // `operator [](`, `operator []=(`: an operator's parameter list.
    if (RegExp(r'operator\s*\S+$').hasMatch(code.substring(0, j + 1))) {
      continue;
    }
    if (j >= 0 && RegExp(r'[\w$>?]').hasMatch(code[j])) {
      // A keyword before it (`abstract (int, int) get pair`) is no name.
      final word = RegExp(r'([\w$]+)\s*$').firstMatch(code.substring(0, i));
      if (!_recordKeywords.contains(word?.group(1))) continue;
    }
    return true;
  }
  return false;
}

/// Words a record type can follow in a declaration.
const Set<String> _recordKeywords = <String>{
  'abstract',
  'static',
  'final',
  'const',
  'external',
  'covariant',
  'required',
  'late',
  'factory',
};

/// Each record a public signature in [snapshot] names, as `Name` or
/// `Type.member`: a record typedef, and anything of a public declaration
/// whose type is or holds an inline record — a result, a parameter, a
/// field, a type argument (`List<(int, int)>`), a function type's
/// parameter or result (A.1, S11, decision 63).
///
/// **A record never gains a field.** A hit that later wants a material, a
/// seat that later wants a region, a motor that later wants a target, a
/// workgroup size that later wants a fourth number: each is a shape nobody
/// can add to, wherever it appears. Three rules once read part of this —
/// the types an outside author implements, what a caller reads, and what a
/// caller passes — and each kept a list, of maths tuples, of typedefs "that
/// never grow" and of pairs "whose halves are the whole of it", whose own
/// remedy was a major. Every one became a `final` class with named fields
/// and `==`, so this reads every position and lets none stand.
List<NamingProblem> recordsInSignaturesIn(String snapshot) {
  final out = <NamingProblem>[];
  final seen = <String>{};
  void add(String subject) {
    if (!seen.add(subject)) return;
    out.add((
      subject: subject,
      what:
          'names a record in a public signature: a record never gains a '
          'field, so whatever it carries is frozen for the life of the '
          'major. Make it a final class with named fields, `==` and '
          '`hashCode` (a recordToClass migration)',
    ));
  }

  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final header = splitAnnotations(block.header).rest;
      // A typedef's `=` is its definition, not a default value to skip.
      final read = header.startsWith('typedef ')
          ? header.substring(header.indexOf('=') + 1)
          : header;
      if (namesRecord(read)) add(type);
      for (final line in block.members) {
        if (!namesRecord(line)) continue;
        final name = memberName(line).replaceFirst(RegExp(r'=$'), '');
        add('$type.${name.contains('.') ? name.split('.').last : name}');
      }
    }
  }
  return out;
}

/// Each public plain `class` in [snapshot] (S5, decision 3): one with no
/// `final`, `base`, `sealed` or `interface`.
///
/// **A plain class is an interface by accident.** Code outside may
/// `implements` it, so under the classifier a member it gains in a minor is
/// a break, and a new option on a widget is a major release. A class says
/// what it is for: `final` where nobody outside should extend it (a widget,
/// a value), `base` where an outside author extends it (a Flame component a
/// game subclasses). The interface rule read only `interface class`.
List<NamingProblem> plainClassesIn(String snapshot) {
  final out = <NamingProblem>[];
  final seen = <String>{};
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final bare = splitAnnotations(block.header).rest;
      if (!RegExp(r'^(?:abstract\s+)?class\s').hasMatch(bare)) continue;
      if (!seen.add(type)) continue;
      out.add((
        subject: type,
        what:
            'is a plain class, which code outside may implement, so no member '
            'can be added in a minor: make it `final` (nobody outside extends '
            'it) or `base` (an outside author extends it), with a '
            'subclassModifier migration',
      ));
    }
  }
  return out;
}

/// Each open set in [snapshot] that lacks the shape `DeviceFeature` has: a
/// `final class` with two or more `static const` members of its own type,
/// each made with the string it is called by, must also carry `values` and
/// `byName`
/// (CONTRIBUTING, "The API is a snapshot"). A value type with presets and
/// no name (`LinearColor`, `Dimension`, `SamplerDescriptor`) is not a set.
///
/// **One shape, so a tool reads every set the same way.** A set that names
/// its lookup `named`, `fromWireName` or nothing at all makes every writer
/// of a settings file or a tool argument learn it set by set.
List<NamingProblem> openSetShapeIn(String snapshot) {
  final out = <NamingProblem>[];
  final seen = <String>{};
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final bare = splitAnnotations(block.header).rest;
      if (!RegExp(r'^final\s+class\s').hasMatch(bare)) continue;
      final constants = block.members.where(
        (String m) => RegExp(
          '^static\\s+const\\s+${RegExp.escape(type)}\\s',
        ).hasMatch(splitAnnotations(m).rest),
      );
      if (constants.length < 2) continue;
      // A set is its constants' names: each constant is made from the
      // string it is called by (`X._('box')`, `PadButton('back')`,
      // `TonemapCurve._('aces', 2.0)`, `PhotoFilter(name: 'warm')`): the
      // string is an argument of its own, not a key inside one
      // (`Dimension(<String, int>{'m': 1})`). Two presets of a value type
      // (`LinearColor.white`, `.black`) are not a set, and `byName` would
      // have nothing to read.
      final named = constants.where(
        (String m) => RegExp(
          '=\\s*${RegExp.escape(type)}(?:\\.[\\w\$]+)?'
          '\\((?:[^{\\[(]*,\\s*)?(?:[\\w\$]+:\\s*)?\'[^\']*\'.*\\)\$',
        ).hasMatch(m),
      );
      if (named.length < 2) continue;
      // A type whose values an operator composes (`Unit.meter /
      // Unit.second`) is a quantity's vocabulary: its constants are the
      // ones it names, every product of them is a value too, and no
      // `values` could list them.
      if (block.members.any(
        (String m) => RegExp(
          r'^[\w$<>?]+\s+operator\s*[-+*/]',
        ).hasMatch(splitAnnotations(m).rest),
      )) {
        continue;
      }
      final names = <String>{for (final m in block.members) memberName(m)};
      final missing = <String>[
        if (!names.contains('values')) '`values`',
        if (!names.contains('byName')) '`byName`',
      ];
      if (missing.isEmpty || !seen.add(type)) continue;
      out.add((
        subject: type,
        what:
            'is an open set with no ${missing.join(' and ')}: a set of '
            'constants carries `values`, `name` and `byName`, as '
            '`DeviceFeature` does',
      ));
    }
  }
  return out;
}

// ------------------------------------------------------- what a type names

/// The capitalized identifiers the declaration or member on [line] names as
/// types: its return type, its parameters' types, its supertypes and type
/// bounds, and the type of a constant a default value reads. Not its
/// annotations, its string literals, the rest of a default value or a
/// constant's value, which a caller never has to write.
Set<String> typesNamedIn(String line) {
  var bare = splitAnnotations(
    line,
  ).rest.replaceAll(RegExp(r"'(?:[^'\\]|\\.)*'"), "''");
  if (bare.startsWith('values:')) return <String>{};
  // A constant's value, and a top-level `=` of a typedef kept.
  if (!bare.startsWith('typedef ')) {
    final assign = RegExp(r'^[^(]*?[\w$>?)\]]\s+[\w$]+\s*=\s').firstMatch(bare);
    if (assign != null) bare = bare.substring(0, assign.end - 2);
  }
  // Default values inside a parameter list. A typedef's `=` is its body,
  // a function type, which can hold none: everything after it is a type
  // a caller writes. Of a default, only the type of a constant it reads
  // (`mask = CollisionLayers.world`) stays: that is the vocabulary a caller
  // writes to pass anything else.
  if (!bare.startsWith('typedef ')) {
    bare = bare.replaceAllMapped(
      RegExp(r'\s=\s*(?:const\s+)?[^,)}\]]*(?:\([^)]*\))?'),
      (Match m) => <String>[
        for (final c in RegExp(
          r'(?<![\w$.])([A-Z][\w$]*)\.[a-z_$]',
        ).allMatches(m.group(0)!))
          ' ${c.group(1)}',
      ].join(),
    );
  }
  return <String>{
    for (final m in RegExp(
      r'(?<![\w$])(?:[a-z_$][\w$]*\.)?([A-Z][\w$]*)',
    ).allMatches(bare))
      m.group(1)!,
  };
}

/// The type parameters [line] declares (`<T extends Object, E>`), which name
/// no type of anybody's: the list after the name a header declares
/// (`class Box<T>`, `typedef Handler<T> =`), and after a method's or a
/// generic function type's name (`read<E>(`, `Function<T>(`).
///
/// **Only those.** A generic argument (`Stream<ContactEvent>`, `List<E>`)
/// names a type, and reading every `<Name>` as a declaration hid the types
/// a facade's members name only as arguments.
Set<String> typeParametersIn(String line) {
  final text = splitAnnotations(line).rest;
  final out = <String>{};
  void declared(int open) {
    var depth = 0;
    var start = open + 1;
    final parts = <String>[];
    for (var i = open; i < text.length; i++) {
      final c = text[i];
      if (c == '<') depth++;
      if (c == '>') depth--;
      if (depth == 1 && c == ',') {
        parts.add(text.substring(start, i));
        start = i + 1;
      }
      if (depth == 0) {
        parts.add(text.substring(start, i));
        break;
      }
    }
    for (final part in parts) {
      final name = RegExp(r'^\s*([A-Z][\w$]*)').firstMatch(part)?.group(1);
      if (name != null) out.add(name);
    }
  }

  // The header's own: the first `<` after the name a declaration keyword
  // introduces.
  final header = RegExp(
    r'^(?:[a-z]+\s+)*?(?:class|mixin|typedef|enum|type|extension)\s+[\w$]+<',
  ).firstMatch(text);
  if (header != null) declared(header.end - 1);
  // A method's or a function type's own: a name, its list, then `(`.
  for (final m in RegExp(r'[\w$]+<').allMatches(text)) {
    final open = m.end - 1;
    var depth = 0;
    var close = -1;
    for (var i = open; i < text.length; i++) {
      if (text[i] == '<') depth++;
      if (text[i] == '>') depth--;
      if (depth == 0) {
        close = i;
        break;
      }
    }
    if (close > 0 && text.substring(close + 1).startsWith('(')) {
      declared(open);
    }
  }
  return out;
}

/// The names the main library of the facade [facade] lets a caller write,
/// read off its snapshot: its own declarations and every name its
/// re-exports admit.
Set<String> facadeNames(String snapshot, String facade) {
  final library = parseApi(snapshot)['package:$facade/$facade.dart'];
  if (library == null) return <String>{};
  return <String>{
    ...library.declarations.keys,
    for (final export in library.exports.values)
      for (final m in export.members)
        if (!m.startsWith('export ')) m.split(' ').first,
  };
}

/// The types of ours the API reachable through [facade] names and the
/// facade does not export (S1): from its own declarations and every type it
/// re-exports, through each signature, to the next type, until nothing new
/// is reached.
///
/// [declarations] is every published package's type declarations by name
/// (a name declared in two packages keeps both blocks). A subject is the
/// missing type; `what` names the first signature found to name it.
///
/// **A type nobody can name is a dependency nobody declared.** A facade
/// whose `add*` returns a `Registration` it does not export sends its user
/// to the package underneath, and that import becomes part of what they
/// wrote against the release.
///
/// [extensions], when given, are the extensions the facade could export: the
/// ones the libraries it re-exports from declare. An extension elsewhere (a
/// package the facade does not stand on) is that package's to export.
List<NamingProblem> facadeGapsIn({
  required String facade,
  required Set<String> exported,
  required Map<String, List<ApiBlock>> declarations,
  Set<String>? extensions,
  Map<String, Set<String>>? homes,
}) {
  final out = <NamingProblem>[];
  final reached = <String>{...exported};
  final queue = <String>[...exported];
  final reported = <String>{};
  final subtypes = subtypesIn(declarations);
  bool home(String a, String b) =>
      homes == null ||
      (homes[a] ?? const <String>{}).any(
        (String p) => homes[b]?.contains(p) ?? false,
      );
  while (queue.isNotEmpty) {
    final type = queue.removeLast();
    // Downward, from a type the facade exports: the variants of a sealed
    // base and the stock implementations its package gives a base are what
    // fills it, and a caller writes them (`SaveFound`, `SteadyLight`).
    if (exported.contains(type)) {
      for (final sub in subtypes[type] ?? const <String>[]) {
        if (!home(sub, type)) continue;
        if (!exported.contains(sub) && reported.add(sub)) {
          out.add((
            subject: sub,
            what:
                'is a subtype of `$type`, which `package:$facade` exports, '
                'declared in its package, and `package:$facade` does not '
                'export it: export it (or give `$type` a factory for it), or '
                'say in `facadeGapAllowed` why a caller never writes it',
          ));
        }
        if (reached.add(sub)) queue.add(sub);
      }
    }
    for (final block in declarations[type] ?? const <ApiBlock>[]) {
      final generics = typeParametersIn(block.header);
      for (final line in <String>[block.header, ...block.members]) {
        final own = <String>{...generics, ...typeParametersIn(line)};
        for (final named in typesNamedIn(line)) {
          if (own.contains(named) || !declarations.containsKey(named)) {
            continue;
          }
          if (!exported.contains(named) && reported.add(named)) {
            final member = identical(line, block.header)
                ? type
                : '$type.${memberName(line).split('.').last}';
            out.add((
              subject: named,
              what:
                  'is named by `$member`, which `package:$facade` exports, '
                  'and `package:$facade` does not export it: export it, or '
                  'say in `facadeGapAllowed` why a caller never writes it',
            ));
          }
          if (reached.add(named)) queue.add(named);
        }
      }
    }
  }
  // An extension on a type the facade exports is part of that type's API
  // to a caller, who calls its members as the type's own: without it the
  // members are not there at all.
  for (final MapEntry(key: name, value: blocks) in declarations.entries) {
    for (final block in blocks) {
      final on = RegExp(
        r'^extension\s+[\w$]+(?:<[^>]*>)?\s+on\s+([A-Z][\w$]*)',
      ).firstMatch(block.header)?.group(1);
      if (on == null || !exported.contains(on)) continue;
      if (extensions != null && !extensions.contains(name)) continue;
      if (exported.contains(name) || !reported.add(name)) continue;
      out.add((
        subject: name,
        what:
            'extends `$on`, which `package:$facade` exports, and '
            '`package:$facade` does not export it, so its members are '
            'missing from the type there: export it, or say in '
            '`facadeGapAllowed` why a caller never calls them',
      ));
    }
  }
  return out;
}

/// Each name the main library of a package in [underneath] lets a caller
/// write that the facade [facade] re-exports it with a `show` list leaving
/// that name out (S2): a public name of the library underneath that is not
/// the facade's.
///
/// [facadeSnapshot] is the facade's snapshot; [underneath] maps a package to
/// its snapshot. A library the facade does not re-export from, or
/// re-exports whole, has nothing to leave out.
///
/// **A name added underneath lands outside the facade unseen.**
/// `lowerMaterialCompute` was added to the core with the guide naming it
/// beside `parseMaterial`, and the facade's hand-kept list took the one and
/// not the other: nothing asked, and the closure cannot see a name that no
/// exported signature names.
List<NamingProblem> facadeLeftOutIn({
  required String facade,
  required String facadeSnapshot,
  required Map<String, String> underneath,
}) {
  final library = parseApi(facadeSnapshot)['package:$facade/$facade.dart'];
  if (library == null) return const <NamingProblem>[];
  // A name the library underneath re-exports from further down may reach
  // the facade through that package's own list.
  final admitted = facadeNames(facadeSnapshot, facade);
  final out = <NamingProblem>[];
  for (final MapEntry(key: package, value: snapshot) in underneath.entries) {
    final uri = 'package:$package/$package.dart';
    final export = library.exports[uri];
    if (export == null || !export.header.contains(' show ')) continue;
    for (final name in facadeNames(snapshot, package).toList()..sort()) {
      if (admitted.contains(name)) continue;
      out.add((
        subject: name,
        what:
            'is public in `$uri`, which `package:$facade` re-exports with a '
            '`show` list that leaves it out: add it to the list, or say in '
            '`facadeLeavesOut` why a caller of the facade never writes it',
      ));
    }
  }
  return out;
}

/// The direct subtypes of each type in [declarations], by the supertype's
/// name: every type whose header names it after `extends`, `implements` or
/// `with`.
Map<String, List<String>> subtypesIn(Map<String, List<ApiBlock>> declarations) {
  final out = <String, List<String>>{};
  for (final MapEntry(key: name, value: blocks) in declarations.entries) {
    for (final block in blocks) {
      final header = splitAnnotations(block.header).rest;
      final clause = RegExp(
        r'\s(?:extends|implements|with)\s+(.*)$',
      ).firstMatch(header);
      if (clause == null) continue;
      // A type argument (`extends Base<Kind>`) names no supertype.
      var supers = clause.group(1)!;
      while (supers.contains('<')) {
        supers = supers.replaceAll(RegExp(r'<[^<>]*>'), '');
      }
      for (final m in RegExp(r'(?<![\w$.])([A-Z][\w$]*)').allMatches(supers)) {
        final list = out[m.group(1)!] ??= <String>[];
        if (!list.contains(name)) list.add(name);
      }
    }
  }
  return out;
}

/// The packages whose main library declares each type, read off
/// [snapshots] by package.
///
/// **The main library only.** A package's other libraries are entry points
/// of their own for a reader of their own (`testing.dart`'s fakes,
/// `trace.dart`'s recording device), and a facade over the main library
/// does not owe them.
Map<String, Set<String>> typeHomesIn(Map<String, String> snapshots) {
  final homes = <String, Set<String>>{};
  for (final MapEntry(key: package, value: snapshot) in snapshots.entries) {
    for (final library in parseApi(snapshot).values) {
      if (library.uri != 'package:$package/$package.dart') continue;
      for (final name in library.declarations.keys) {
        (homes[name] ??= <String>{}).add(package);
      }
    }
  }
  return homes;
}

/// Every type a snapshot declares, by name: a class, an enum, a mixin, an
/// extension type, a typedef or a named extension, in every library it is
/// listed in.
Map<String, List<ApiBlock>> typeDeclarationsIn(Iterable<String> snapshots) {
  final out = <String, List<ApiBlock>>{};
  for (final snapshot in snapshots) {
    for (final library in parseApi(snapshot).values) {
      for (final MapEntry(key: name, value: block)
          in library.declarations.entries) {
        final bare = splitAnnotations(block.header).rest;
        if (!RegExp(
          r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
          r'(class|enum|mixin|typedef|extension type|extension)\s',
        ).hasMatch(bare)) {
          continue;
        }
        final blocks = out[name] ??= <ApiBlock>[];
        if (!blocks.any((ApiBlock b) => b.header == block.header)) {
          blocks.add(block);
        }
      }
    }
  }
  return out;
}

/// Each type [snapshot]'s signatures name that no published snapshot
/// declares and no library of [sdk] exports (A.5, S1, S13): a third-party
/// type in the contract, or one of the package's own types that no library
/// exports, so nobody can name it. [known] is every type the published
/// snapshots declare.
List<NamingProblem> unimportableTypesIn(
  String snapshot,
  Set<String> known,
  Map<String, Set<String>> sdk,
) {
  final everywhere = <String>{
    // The language's own, which no library declares.
    'Never',
    for (final names in sdk.values) ...names,
  };
  final out = <NamingProblem>[];
  final seen = <String>{};
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final generics = typeParametersIn(block.header);
      for (final line in <String>[block.header, ...block.members]) {
        final own = <String>{...generics, ...typeParametersIn(line)};
        for (final named in typesNamedIn(line)) {
          if (own.contains(named) ||
              known.contains(named) ||
              everywhere.contains(named) ||
              !seen.add(named)) {
            continue;
          }
          final member = identical(line, block.header)
              ? type
              : '$type.${memberName(line).split('.').last}';
          out.add((
            subject: named,
            what:
                'is named by `$member` and is neither ours to import nor the '
                'SDK\'s: a third-party type makes its major ours (wrap it, or '
                'list it in `thirdPartyTypeAllowed` with why it belongs in the '
                'contract), and a type of ours no library exports cannot be '
                'named at all (export it)',
          ));
        }
      }
    }
  }
  return out;
}

/// The types [source] throws by name (`throw FooException(…)`,
/// `throw const Foo.named(…)`, `Error.throwWithStackTrace(Foo(…), trace)`),
/// public ones only: a private type is caught by nobody outside, which is
/// its own decision.
///
/// **A thrown type is API whether or not a library exports it.** A caller
/// catches it by name (E.6), and `GpuDeviceException` was thrown, named as
/// the target of a rename, and exported by nobody.
Set<String> thrownTypesIn(String source) => <String>{
  for (final m in RegExp(
    r'(?:\bthrow\s+|\bError\.throwWithStackTrace\(\s*)'
    r'(?:const\s+)?(?:[a-z_]\w*\.)?([A-Z][\w$]*)\s*[(.<]',
  ).allMatches(source.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '')))
    m.group(1)!,
};

// -------------------------------------------------------- null as an error

/// The verbs that read or make something, whose failure is an error and
/// not an absence (E.7): a reader of a document, bytes or text, a loader,
/// an upload.
final RegExp readingVerb = RegExp(
  r'^(fromJson|from[A-Z]\w*|decode\w*|parse\w*|read\w*|load\w*|upload\w*)$',
);

/// Each static or top-level reader in [snapshot] that answers null, as
/// `Type.member` or `function` (E.7).
///
/// **Null cannot say why.** A reader that answers null for a malformed
/// document leaves its caller with "something went wrong" and nothing to
/// show a person, and a caller that forgot the check reads on with a null
/// it did not expect. One that throws the package's typed exception says
/// which field and where. A reader whose null means "not there" (an
/// absent key, a kind a newer build wrote that this one skips) says so in
/// its doc and in `nullAsErrorAllowed`; `try…` names are the Dart idiom for
/// that and are not read.
List<NamingProblem> nullAsErrorIn(String snapshot) {
  final out = <NamingProblem>[];
  final seen = <String>{};
  void check(String line, String? type) {
    final bare = splitAnnotations(line).rest;
    final m = RegExp(
      r'^(?:static\s+|abstract\s+)?(?:Future<|FutureOr<)?([\w$<>, ?]+?\?)>?\s+'
      r'([A-Za-z_$][\w$]*)(?:<[^(]*>)?\(',
    ).firstMatch(bare);
    if (m == null) return;
    final name = m.group(2)!;
    // An instance reader is read too when it waits for its document: a
    // file or a store read by `read…` or `load…` that answers null for a
    // document it could not read is the same silence as a static one.
    final waitsToRead =
        RegExp(r'^(?:abstract\s+)?Future<').hasMatch(bare) &&
        RegExp(r'^(read|load)\w*$').hasMatch(name);
    if (type != null && !bare.startsWith('static ') && !waitsToRead) return;
    if (!readingVerb.hasMatch(name)) return;
    final subject = type == null ? name : '$type.$name';
    if (!seen.add(subject)) return;
    out.add((
      subject: subject,
      what:
          'reads or makes something and answers null when it cannot, which '
          'says nothing about why: throw the package\'s typed exception '
          '(a `nullToThrow` migration), or, where null means absent, say so '
          'in its doc and in `nullAsErrorAllowed`',
    ));
  }

  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final header = splitAnnotations(block.header).rest;
      if (RegExp(
        r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
        r'(class|enum|mixin|extension|extension type)\s',
      ).hasMatch(header)) {
        for (final member in block.members) {
          check(member, type);
        }
      } else {
        check(block.header, null);
      }
    }
  }
  return out;
}

// ---------------------------------------------------- growing constructors

/// Each constructor in [snapshot] that takes optional positional
/// parameters (`Type(a, [b])`), as `Type.Type` or `Type.named` (E.5).
///
/// **A positional list cannot grow by name.** A minor that wants one more
/// argument after `[b]` can only add a third position, which a caller then
/// passes by counting, and an optional positional and a named parameter
/// cannot sit in one list: the constructor is frozen at the shape it has.
/// A named parameter is added with a default and breaks nobody.
///
/// **Methods and functions too.** A method's positional list freezes the same
/// way (`play([int? index])` beside `playLayer(int, {wrap, speed, …})`), and
/// the first version of this rule read constructors only. The one idiom a
/// method keeps is the output parameter of the vector maths it wraps
/// (`readPosition([Vector3? out])`): a list whose every optional parameter is
/// one of [outputParameterNames] is not read.
List<NamingProblem> optionalPositionalsIn(String snapshot) {
  final out = <NamingProblem>[];
  final seen = <String>{};
  void check(String line, String? type, bool isHeader) {
    if (!hasOptionalPositional(line)) return;
    final bare = splitAnnotations(line).rest;
    final optional = optionalPositionalNamesOf(line);
    if (optional.isNotEmpty && optional.every(outputParameterNames.contains)) {
      return;
    }
    final name = memberName(line);
    final short = name.contains('.') ? name.split('.').last : name;
    final constructor =
        type != null &&
        RegExp(
          '^(?:const\\s+)?(?:factory\\s+)?${RegExp.escape(type)}'
          r'(?:\.[A-Za-z_$][\w$]*)?\(',
        ).hasMatch(bare);
    final subject = type == null || isHeader
        ? short
        : '$type.${constructor && short == type ? type : short}';
    if (!seen.add(subject)) return;
    out.add((
      subject: subject,
      what:
          'takes optional positional parameters, which a minor can never '
          'add a named one beside: make them named, with a parameters '
          'migration',
    ));
  }

  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final header = splitAnnotations(block.header).rest;
      if (RegExp(
        r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
        r'(class|enum|mixin|extension|extension type)\s',
      ).hasMatch(header)) {
        for (final line in block.members) {
          check(line, type, false);
        }
      } else if (!header.startsWith('typedef ')) {
        check(block.header, null, true);
      }
    }
  }
  return out;
}

/// The names an optional positional parameter may have and still be read as
/// the maths idiom it is: where to write a result, so a hot loop allocates
/// nothing.
const Set<String> outputParameterNames = <String>{'out', 'into'};

/// The names of the optional positional parameters of the signature on
/// [line].
List<String> optionalPositionalNamesOf(String line) {
  final inner = parameterListOf(line);
  if (inner == null) return const <String>[];
  final open = inner.indexOf('[');
  if (open < 0) return const <String>[];
  return <String>[
    for (final p in parametersOf('f(${inner.substring(open + 1)})')) p.name,
  ];
}

// --------------------------------------------------------------- booleans

/// The words a boolean getter may start with: it reads as a question, as
/// Effective Dart asks. A third-person verb (`castsShadow`, `affects…`)
/// reads as one too, and is matched by its `s`.
final RegExp booleanPrefix = RegExp(
  r'^(is|has|can|uses|supports|should|does|did|was|were|will|must|needs|'
  r'debug)([A-Z0-9_]|$)',
);

bool _readsAsQuestion(String name) {
  if (booleanPrefix.hasMatch(name)) return true;
  final first = camelWords(name).firstOrNull ?? '';
  return first.length > 2 && first.endsWith('s') && !first.endsWith('ss');
}

/// The state words a mutable `bool` field may not be called bare: one
/// convention for each (`isAlive`, `isPaused`, `isVisible`, `isDisposed`).
const Set<String> boolStateWords = <String>{
  'alive',
  'dead',
  'paused',
  'visible',
  'hidden',
  'disposed',
  'playing',
  'connected',
  'running',
  'finished',
  'busy',
  'active',
};

/// The boolean problems in [snapshot]: a `bool` getter that does not read
/// as a question, a mutable `bool` field named with a bare state word, and
/// a positional `bool` parameter. A settings field stays bare (`enabled`),
/// which is why a `final bool` field is not read here.
List<NamingProblem> booleanProblemsIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final isHeader = identical(line, block.header);
        final bare = splitAnnotations(
          line,
        ).rest.replaceFirst(RegExp(r'^(abstract|static|external)\s+'), '');
        // A settings type's switches stay bare (`enabled`), as its fields do.
        final settingsLike = RegExp(
          r'(Settings|Theme|Descriptor)$',
        ).hasMatch(type);
        final getter = RegExp(r'^bool\??\s+get\s+([\w$]+)$').firstMatch(bare);
        if (getter != null &&
            !settingsLike &&
            !_readsAsQuestion(getter.group(1)!)) {
          out.add((
            subject: '$type.${getter.group(1)}',
            what:
                'is a `bool` getter that does not read as a question: start it '
                'with is, has, can, uses, supports, did or was',
          ));
        }
        final field = RegExp(
          r'^(?:late\s+)?bool\??\s+([\w$]+)$',
        ).firstMatch(bare);
        if (field != null &&
            !settingsLike &&
            boolStateWords.contains(field.group(1))) {
          out.add((
            subject: '$type.${field.group(1)}',
            what:
                'is a mutable `bool` named with a bare state word: '
                '`is${field.group(1)![0].toUpperCase()}${field.group(1)!.substring(1)}`, '
                'read-only where only the type itself sets it',
          ));
        }
        if (RegExp(r'(^|\s)set\s').hasMatch(bare.split('(').first)) continue;
        if (RegExp(r'Function\s*\(').hasMatch(bare.split('(').first)) continue;
        for (final p in parametersOf(line)) {
          if (p.named) continue;
          if (!RegExp(r'^bool\??$').hasMatch(p.type)) continue;
          final name = memberName(line);
          out.add((
            subject: isHeader ? name : '$type.${name.split('.').last}',
            what:
                'takes `${p.name}` as a positional `bool`: name it, so a call '
                'says what `true` means',
          ));
        }
      }
    }
  }
  return out;
}

// -------------------------------------------------------------- constants

/// Every public constant in [snapshot] named with a `k` prefix.
List<NamingProblem> kConstantsIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final bare = splitAnnotations(line).rest;
        if (!RegExp(r'^(static\s+)?(const|final)\s').hasMatch(bare)) continue;
        final name = memberName(line);
        if (!RegExp(r'^k[A-Z]').hasMatch(name)) continue;
        out.add((
          subject: identical(line, block.header) ? name : '$type.$name',
          what:
              'is a constant named with `k`: lowerCamelCase, as Effective '
              'Dart asks (`${name[1].toLowerCase()}${name.substring(2)}`)',
        ));
      }
    }
  }
  return out;
}

// --------------------------------------------------------------- settings

/// The suffixes a settings-like type may not use: one suffix, `Settings`,
/// and `Descriptor` only in the HAL.
final RegExp settingsSuffix = RegExp(r'(Options|Config|Tuning|Params|Spec)$');

/// The settings problems in [snapshot] of [package]: a type with another
/// suffix, a `Descriptor` outside the HAL, and a `…Settings` class that is
/// not `final`, has no `const` constructor, or has a `copyWith` that misses
/// a field its constructor sets or a `clear…` flag for a nullable one; and a
/// `…Settings` or `…Rect` class without `==` and `hashCode` (item 70).
List<NamingProblem> settingsProblemsIn(String snapshot, String package) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      final bare = splitAnnotations(block.header).rest;
      final isClass = RegExp(
        r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*class\s',
      ).hasMatch(bare);
      final isTypeLike =
          isClass || RegExp(r'^(extension type|typedef|enum)\s').hasMatch(bare);
      if (!isTypeLike) continue;
      if (settingsSuffix.hasMatch(type)) {
        out.add((
          subject: type,
          what:
              'uses the suffix `${settingsSuffix.firstMatch(type)!.group(1)}`: a '
              'settings type is `…Settings` (a HAL type `…Descriptor`)',
        ));
      }
      if (type.endsWith('Descriptor') && package != 'flutter3d_hardware') {
        out.add((
          subject: type,
          what: 'is a `…Descriptor` outside the HAL: call it `…Settings`',
        ));
      }
      if (!isClass) continue;
      // A settings class, or a rectangle (`ViewportRect`), is a value: a
      // widget's `didUpdateWidget` compares the old one with the new, and
      // without `==` it can only compare identity, so an equal value
      // rebuilt every frame reads as a change every frame. Adding `==`
      // later changes what a `Set` or a `Map` keyed on one holds.
      if (type.endsWith('Settings') || type.endsWith('Rect')) {
        final names = <String>{
          for (final m in block.members) splitAnnotations(m).rest,
        };
        if (!names.contains('bool operator ==(Object other)') ||
            !names.contains('int get hashCode')) {
          out.add((
            subject: type,
            what:
                'has no `==` and `hashCode`: a settings class or a rectangle '
                'is a value, compared field by field',
          ));
        }
      }
      if (!type.endsWith('Settings')) {
        // Any other class with a `copyWith` is held to the half that is
        // about values: a nullable field it copies takes a `clear…` flag.
        final unclearable = _unclearableIn(type, block);
        if (unclearable.isNotEmpty) {
          out.add((
            subject: '$type.copyWith',
            what:
                'cannot reset ${unclearable.map((String f) => '`$f`').join(', ')} '
                'to null: a nullable field takes a `clear…` flag '
                '(docs/CONTRACTS.md, "Names")',
          ));
        }
        continue;
      }
      final modifiers = bare.substring(0, bare.indexOf('class ')).trim();
      if (!RegExp(r'\b(final|base|sealed)\b').hasMatch(modifiers)) {
        out.add((
          subject: type,
          what: 'is not `final`: a settings class is a value, not a base',
        ));
      }
      final constructor = block.members.where(
        (String m) =>
            RegExp('^(const\\s+)?$type\\(').hasMatch(splitAnnotations(m).rest),
      );
      if (constructor.isEmpty) continue;
      final ctor = constructor.first;
      if (!splitAnnotations(ctor).rest.startsWith('const ')) {
        out.add((subject: type, what: 'has no `const` constructor'));
      }
      final fieldTypes = <String, String>{
        for (final m in block.members)
          if (RegExp(
                r'^final\s+(.+)\s+([\w$]+)$',
              ).firstMatch(splitAnnotations(m).rest)
              case final f?)
            f.group(2)!: f.group(1)!,
      };
      final sets = <String>[
        for (final p in parametersOf(ctor))
          if (p.named && fieldTypes.containsKey(p.name)) p.name,
      ];
      final copy = block.members.where(
        (String m) => memberName(m) == 'copyWith',
      );
      if (copy.isEmpty) {
        out.add((subject: type, what: 'has no `copyWith`'));
        continue;
      }
      final takes = <String>{for (final p in parametersOf(copy.first)) p.name};
      final missing = <String>[
        for (final f in sets)
          if (!takes.contains(f)) f,
      ];
      if (missing.isNotEmpty) {
        out.add((
          subject: '$type.copyWith',
          what: 'cannot set ${missing.map((String f) => '`$f`').join(', ')}',
        ));
      }
      final unclearable = <String>[
        for (final f in sets)
          if (fieldTypes[f]!.endsWith('?') &&
              !takes.contains('clear${f[0].toUpperCase()}${f.substring(1)}'))
            f,
      ];
      if (unclearable.isNotEmpty) {
        out.add((
          subject: '$type.copyWith',
          what:
              'cannot reset ${unclearable.map((String f) => '`$f`').join(', ')} '
              'to null: a nullable field takes a `clear…` flag '
              '(docs/CONTRACTS.md, "Names")',
        ));
      }
    }
  }
  return out;
}

/// The nullable fields [type]'s constructor sets by name and its
/// `copyWith` takes, but with no `clear…` flag to set back to null; empty
/// for a class without a `copyWith` or a constructor.
List<String> _unclearableIn(String type, ApiBlock block) {
  final constructor = block.members.where(
    (String m) =>
        RegExp('^(const\\s+)?$type\\(').hasMatch(splitAnnotations(m).rest),
  );
  final copy = block.members.where((String m) => memberName(m) == 'copyWith');
  if (constructor.isEmpty || copy.isEmpty) return const <String>[];
  final fieldTypes = <String, String>{
    for (final m in block.members)
      if (RegExp(
            r'^(?:late\s+)?final\s+(.+)\s+([\w$]+)$',
          ).firstMatch(splitAnnotations(m).rest)
          case final f?)
        f.group(2)!: f.group(1)!,
  };
  // A parameter typed `Object?` with a sentinel default (`PassState.blend`)
  // already tells null from absent, so it needs no flag.
  final takes = <String>{
    for (final p in parametersOf(copy.first))
      if (p.type != 'Object?') p.name,
  };
  final sentinels = <String>{
    for (final p in parametersOf(copy.first))
      if (p.type == 'Object?') p.name,
  };
  return <String>[
    for (final p in parametersOf(constructor.first))
      if (p.named &&
          (fieldTypes[p.name]?.endsWith('?') ?? false) &&
          takes.contains(p.name) &&
          !sentinels.contains(p.name) &&
          !takes.contains(
            'clear${p.name[0].toUpperCase()}${p.name.substring(1)}',
          ))
        p.name,
  ];
}

// ----------------------------------------------------------- units in docs

/// The words that name a unit in a doc comment, or say the number has none.
final RegExp unitWords = RegExp(
  r'\b(metres?|meters?|m/s|m²|m³|kilomet|centimet|millimet|seconds?|'
  r'per second|a second|milliseconds?|microseconds?|radians?|degrees?|°|'
  r'lux|candela|lumens?|EV|kilograms?|kg|newtons?|pascals?|joules?|watts?|'
  // SI symbols a doc writes in its own unit: `Pa`, `Pa·s`, `K`, `1/K`,
  // `J/kg`, `W/(m·K)`, `N/m`, `Ω·m`, rayl.
  r'Pa|K|J|W|N|kelvins?|ohms?|rayls?|'
  r'hertz|Hz|decibels?|dB|pixels?|texels?|frames?|steps?|samples?|bytes?|'
  r'bits?|cells?|tiles?|fraction|ratio|share|factor|multiplier|scale|'
  r'percent|%|nought to one|zero to one|0 to 1|0\.\.1|unitless|'
  r'dimensionless|no unit|weight|count|times|exponent|power|gain|linear|'
  r'sRGB|world units?|units?|NDC|clip space|UV|of the|out of)\b',
  caseSensitive: false,
);

/// The public `double` fields and getters of a library's source whose doc
/// comment names no unit, by name. Item 29: every number a caller passes or
/// reads says what it is measured in.
///
/// Source rather than snapshot, because a snapshot carries no docs. A field
/// with no doc at all counts too: it says nothing about its unit either.
List<String> undocumentedUnitsIn(String source) {
  final out = <String>[];
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final m = RegExp(
      r'^  (?:final |late final |late |static const |static final )?'
      r'double\??\s+(?:get\s+)?([a-z][\w$]*)\s*(?:;|=>|=|\{)',
    ).firstMatch(lines[i]);
    if (m == null) continue;
    final doc = StringBuffer();
    for (var j = i - 1; j >= 0; j--) {
      final t = lines[j].trimLeft();
      if (t.startsWith('///')) {
        doc.write(' ${t.substring(3)}');
      } else if (t.startsWith('@') || t.startsWith("'") || t.startsWith(')')) {
        // An annotation, and the lines a long one's arguments wrap onto.
        continue;
      } else {
        break;
      }
    }
    if (!unitWords.hasMatch(doc.toString())) out.add(m.group(1)!);
  }
  return out;
}

// ------------------------------------------------------------ late finals

/// The public `late final` fields and top-level variables of a library's
/// source that have no initialiser, by name (item 71).
///
/// **A one-shot setter nobody meant to publish.** `late final x;` gives a
/// public setter that works once and throws `LateInitializationError` the
/// second time, so `loop.plugins = …` compiles and then fails at run time;
/// removing the setter later is a break. The shape is a private
/// `late final _x` with a public getter. A `late final x = …;` has no
/// setter and is not this, and neither is a field of a private class, which
/// nobody outside the library can name.
List<String> publicLateFinalsIn(String source) {
  final out = <String>[];
  var privateType = false;
  for (final line in source.split('\n')) {
    final type = RegExp(
      r'^(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*'
      r'(?:class|mixin|enum|extension(?:\s+type)?)\s+([\w$]+)',
    ).firstMatch(line);
    if (type != null) privateType = type.group(1)!.startsWith('_');
    final field = RegExp(
      r'^(  )?(?:static\s+)?late\s+final\s+[\w$<>?,\s.]*?\b([a-z][\w$]*)\s*;',
    ).firstMatch(line);
    if (field == null) continue;
    if (field.group(1) != null && privateType) continue;
    out.add(field.group(2)!);
  }
  return out;
}

// ---------------------------------------------------------------- time

/// The words that name a span or a moment of time, as the last word of a
/// name: `duration`, `coyoteTime`, `attackCooldown`, and a fade's length,
/// `fadeIn` (a `fade` alone may be how dark a screen is).
final RegExp _timeWord = RegExp(
  r'^(?:duration|time|delay|interval|timeout|period|elapsed|cooldown|'
  r'fadeIn|fadeOut|'
  r'lifetime|age|[a-z][\w$]*(?:Duration|Time|Delay|Interval|Timeout|Period|'
  r'Elapsed|Cooldown|Lifetime|Age))$',
);

/// What breaks the time vocabulary in [snapshot] (item 77): a member called
/// `tick`, and a `double` field, getter or named parameter that holds a time
/// without `Seconds` at the end of its name.
///
/// **One verb per clock, one unit per number.** `step(dt)` is the fixed
/// simulation step, `update(dt)` the variable frame, `advance` playback; a
/// fourth verb for the same thing makes a reader ask which clock it is on.
/// A time held in a `double` is seconds, and its name says so
/// (`coyoteSeconds`), except `dt`, which every loop in the engine names;
/// a time a widget or a setting takes may be a `Duration`, which needs no
/// suffix. Positional parameters are not checked: their names are not API.
List<NamingProblem> timeVocabularyIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final bare = splitAnnotations(line).rest;
        final name = memberName(line);
        final subject = identical(line, block.header) ? name : '$type.$name';
        if (name == 'tick' && bare.contains('(')) {
          out.add((
            subject: subject,
            what:
                'advances time with `tick`: `step(dt)` is the fixed step, '
                '`update(dt)` the frame and `advance` playback',
          ));
        }
        final field = RegExp(
          r'^(?:static\s+|abstract\s+)?(?:final\s+|const\s+)?double\??\s+'
          r'(?:get\s+)?([\w$]+)$',
        ).firstMatch(bare.replaceFirst(RegExp(r'\s*=.*$'), ''));
        if (field != null && _timeWord.hasMatch(field.group(1)!)) {
          final named = field.group(1)!;
          out.add((
            subject: identical(line, block.header) ? named : '$type.$named',
            what:
                'is a time in a `double` and its name does not say seconds: '
                '`${named}Seconds`, or a `Duration`',
          ));
        }
        for (final p in parametersOf(line)) {
          if (!p.named || p.name == 'dt') continue;
          if (!RegExp(r'^double\??$').hasMatch(p.type)) continue;
          if (!_timeWord.hasMatch(p.name)) continue;
          out.add((
            subject: '$subject(${p.name})',
            what:
                'takes a time in a `double` named without seconds: '
                '`${p.name}Seconds`, or a `Duration`',
          ));
        }
        // A number called `step` is a count of steps: a span is `dt`, an
        // increment has a name of its own.
        if (!identical(line, block.header) &&
            memberName(line) == 'step' &&
            parameterListOf(line) == null) {
          final t = _fieldTypes(<String>[line])['step'];
          if (t != null && !_countOrOwn(t, type)) {
            out.add((subject: '$type.step', what: _stepWhat));
          }
        }
        for (final p in parametersOf(line)) {
          if (!p.named || p.name != 'step') continue;
          final t = p.type.isEmpty
              ? _fieldTypes(block.members)['step']
              : p.type;
          if (t == null || _countOrOwn(t, type)) continue;
          out.add((subject: '$subject(step)', what: _stepWhat));
        }
      }
    }
  }
  return out;
}

/// The declared type of each field and getter in [members], by name.
Map<String, String> _fieldTypes(List<String> members) => <String, String>{
  for (final m in members)
    if (RegExp(
          r'^(?:static\s+)?(?:final\s+|const\s+|late\s+)*([\w$<>?]+)\s+'
          r'(?:get\s+)?([\w$]+)$',
        ).firstMatch(
          splitAnnotations(m).rest.replaceFirst(RegExp(r'\s*=.*$'), ''),
        )
        case final RegExpMatch f)
      f.group(2)!: f.group(1)!,
};

/// Whether [t] is no fractional number: a count (`int`), or anything else
/// a `step` names (a stage of a pipeline, an open set's constant), which is
/// another noun.
bool _countOrOwn(String t, String type) =>
    !RegExp(r'^(?:double|num)\??$').hasMatch(t);

const String _stepWhat =
    'is a fractional number named `step`: a number of steps is an `int`, '
    'a step\'s length is `dt`, and an increment has a name of its own '
    '(`growth`)';

/// The public `double` fields and getters of [source]'s public classes
/// whose doc says they hold seconds ("in seconds", "seconds of travel"),
/// named without `Seconds` and other than `dt`, `seconds` or `timeSeconds`,
/// as `Type.member`: the time [timeVocabularyIn] cannot see by name
/// (`window`, `patience`, `life`, `crossFade`, `clock`). A rate ("per
/// second") is no time.
List<String> timeDocsIn(String source) {
  final out = <String>[];
  String? type;
  final doc = StringBuffer();
  for (final line in source.split('\n')) {
    final header = RegExp(
      r'^(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*'
      r'(?:class|mixin)\s+([\w$]+)',
    ).firstMatch(line);
    if (header != null) {
      type = header.group(1)!.startsWith('_') ? null : header.group(1);
      doc.clear();
      continue;
    }
    if (line.startsWith('}')) type = null;
    final t = line.trimLeft();
    if (t.startsWith('///')) {
      doc.write(' ${t.substring(3)}');
      continue;
    }
    if (type != null && !t.startsWith('@')) {
      final field = RegExp(
        r'^  (?:final\s+|late\s+final\s+)?double\??\s+(?:get\s+)?'
        r'([a-z][\w$]*)\s*(?:[;=]|=>)',
      ).firstMatch(line);
      final name = field?.group(1);
      if (name != null &&
          !name.endsWith('Seconds') &&
          !name.endsWith('Dt') &&
          !const <String>{'dt', 'seconds', 'timeSeconds'}.contains(name) &&
          RegExp(
            r'\b(?:in|of) seconds\b(?! per)|\bseconds of\b',
            caseSensitive: false,
          ).hasMatch(doc.toString())) {
        out.add('$type.$name');
      }
    }
    if (!t.startsWith('@')) doc.clear();
  }
  return out;
}

// ------------------------------------------------------------- issues

/// Every named parameter in [snapshot] that hands a caller's non-fatal
/// warnings back as bare strings — a `List<String>? warnings` the callee
/// fills, or a `void Function(String)` called `report`, `log` or `warn` —
/// as `Type.member(parameter)` or `function(parameter)`.
///
/// **One channel for a warning, and it can grow.** A user loading a model
/// and its materials met three: a list filled in, an `IssueSink`, and a
/// function of a string. A list of strings cannot gain a severity, a code
/// or a source; an `Issue` can, so `onIssue` is the one channel.
List<NamingProblem> stringWarningsIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final isHeader = identical(line, block.header);
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        final subject = isHeader ? short : '$type.$short';
        for (final p in parametersOf(line)) {
          if (!p.named) continue;
          final list =
              p.name == 'warnings' &&
              RegExp(r'^List<String>\??$').hasMatch(p.type);
          final callback =
              const <String>{'report', 'log', 'warn'}.contains(p.name) &&
              RegExp(r'^void Function\(String(?: \w+)?\)\??$').hasMatch(p.type);
          if (!list && !callback) continue;
          out.add((
            subject: '$subject(${p.name})',
            what:
                'hands warnings back as bare strings: a non-fatal warning '
                'reaches a caller through `IssueSink? onIssue`',
          ));
        }
      }
    }
  }
  return out;
}

// -------------------------------------------------------- engine-only

/// The public members of [source]'s public classes whose doc says the
/// engine calls them and a game does not ("Called by the renderer", "not by
/// a game"), as `Type.member`.
///
/// **A step of the engine on the type a game holds freezes the step.**
/// `RigidBody.integrateOrientation` was the integrator's own step, public,
/// and a frozen integrator step is a frozen integrator; `CameraView.markDrawn`
/// let a game tell the renderer a picture was drawn that was not. Such a
/// member lives in an extension the package's library hides
/// (`CameraViewInternals`), or in a `backend.dart` beside it for the author
/// of a step.
List<String> engineOnlyDocsIn(String source) {
  final out = <String>[];
  String? type;
  final doc = StringBuffer();
  for (final line in source.split('\n')) {
    final header = RegExp(
      r'^(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*'
      r'(?:class|mixin)\s+([\w$]+)',
    ).firstMatch(line);
    if (header != null) {
      type = header.group(1)!.startsWith('_') ? null : header.group(1);
      doc.clear();
      continue;
    }
    if (line.startsWith('}')) type = null;
    final t = line.trimLeft();
    if (t.startsWith('///')) {
      doc.write(' ${t.substring(3)}');
      continue;
    }
    if (type != null && !t.startsWith('@')) {
      final member = RegExp(
        r'^  (?!static\b)[\w$<>?, ]*?\b([a-z][\w$]*)\s*\(',
      ).firstMatch(line);
      final name = member?.group(1);
      if (name != null &&
          RegExp(
            r'\bcalled by the (?:renderer|dynamics|world|engine)\b|'
            r'\bnot by a game\b',
            caseSensitive: false,
          ).hasMatch(doc.toString())) {
        out.add('$type.$name');
      }
    }
    if (!t.startsWith('@')) doc.clear();
  }
  return out;
}

// ---------------------------------------------------------------- sound

/// The public `double` fields and getters of [source]'s public classes whose
/// doc says they hold decibels ("in decibels") and whose name does not
/// end in `Decibels`,
/// as `Type.member`.
///
/// **A gain is linear, and a level in decibels says so.** `gain: 0.5` is
/// half the amplitude, about -6 dB, everywhere in the engine
/// (docs/CONTRACTS.md, "Sound"); a reader cannot tell that from the
/// number, so the one exception is spelled in the name, as
/// `DuckRule.depthDecibels` is.
List<String> decibelDocsIn(String source) {
  final out = <String>[];
  String? type;
  final doc = StringBuffer();
  for (final line in source.split('\n')) {
    final header = RegExp(
      r'^(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*'
      r'(?:class|mixin)\s+([\w$]+)',
    ).firstMatch(line);
    if (header != null) {
      type = header.group(1)!.startsWith('_') ? null : header.group(1);
      doc.clear();
      continue;
    }
    if (line.startsWith('}')) type = null;
    final t = line.trimLeft();
    if (t.startsWith('///')) {
      doc.write(' ${t.substring(3)}');
      continue;
    }
    if (type != null && !t.startsWith('@')) {
      final field = RegExp(
        r'^  (?:final\s+|late\s+final\s+)?double\??\s+(?:get\s+)?'
        r'([a-z][\w$]*)\s*(?:[;=]|=>)',
      ).firstMatch(line);
      final name = field?.group(1);
      if (name != null &&
          !name.endsWith('Decibels') &&
          name != 'decibels' &&
          RegExp(r'\b(?:in|of) decibels\b').hasMatch(doc.toString())) {
        out.add('$type.$name');
      }
    }
    if (!t.startsWith('@')) doc.clear();
  }
  return out;
}

/// Every name in [snapshot] that spells decibels `Db`, as `Type.member` or
/// `Type.member(parameter)`: the engine writes `Decibels`.
List<NamingProblem> decibelSpellingsIn(String snapshot) {
  final out = <NamingProblem>[];
  // `Db` or `DB` at the end: `gainDb`. Not `dB`, which ends `idB`, the
  // id of body B.
  final db = RegExp(r'^(?:db|[\w$]*(?:Db|DB))$');
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      for (final line in <String>[block.header, ...block.members]) {
        final isHeader = identical(line, block.header);
        final name = memberName(line);
        final short = name.contains('.') ? name.split('.').last : name;
        final subject = isHeader ? short : '$type.$short';
        if (!isHeader && db.hasMatch(short)) {
          out.add((
            subject: subject,
            what: 'spells decibels `Db`: a level in decibels is `…Decibels`',
          ));
        }
        for (final p in parametersOf(line)) {
          if (!p.named || !db.hasMatch(p.name)) continue;
          out.add((
            subject: '$subject(${p.name})',
            what: 'spells decibels `Db`: a level in decibels is `…Decibels`',
          ));
        }
      }
    }
  }
  return out;
}

// --------------------------------------------------------- settings time

/// A declaration a caller fills in to configure something: a `…Settings`
/// class, or a widget (its header extends a `…Widget`).
bool _setByCaller(String type, String header) =>
    !type.startsWith('_') &&
    RegExp(r'\bclass\s').hasMatch(header) &&
    (type.endsWith('Settings') ||
        RegExp(r'\bextends\s+(?:[\w$]+\.)?[\w$]*Widget\b').hasMatch(header));

/// Whether [name] says it holds a time: `…Seconds`, or a time word.
bool _namesTime(String name) =>
    name.endsWith('Seconds') || _timeWord.hasMatch(name);

/// What holds a time in a `double` where a caller sets it, in [snapshot]: a
/// field, a getter or a named parameter of a `…Settings` class or a widget
/// whose name says time (`coyoteSeconds`, `fadeTime`).
///
/// **A setting's time is a `Duration`.** Seconds in a `double` are the
/// step's unit: `dt` is one, every timer the step counts down is one, and
/// the arithmetic stays there. A setting is written once by a person, and a
/// `Duration` says its unit in the type, cannot be mistaken for frames or
/// milliseconds, and needs no suffix: `coyote: Duration(milliseconds: 120)`.
/// The class that reads it converts once, where the setting enters the
/// step. What a document or a tape writes stays as it is; its reader
/// converts.
List<NamingProblem> settingsTimeIn(String snapshot) {
  final out = <NamingProblem>[];
  for (final library in parseApi(snapshot).values) {
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries) {
      if (!_setByCaller(type, splitAnnotations(block.header).rest)) continue;
      for (final line in block.members) {
        final bare = splitAnnotations(line).rest;
        final field = RegExp(
          r'^(?:final\s+)?double\??\s+(?:get\s+)?([a-z][\w$]*)$',
        ).firstMatch(bare.replaceFirst(RegExp(r'\s*=.*$'), ''));
        if (field != null && _namesTime(field.group(1)!)) {
          out.add((
            subject: '$type.${field.group(1)}',
            what:
                'holds a time in a `double`: a setting or a widget takes '
                'time as a `Duration`, named without `Seconds`',
          ));
        }
        for (final p in parametersOf(line)) {
          if (!p.named || p.name == 'dt') continue;
          if (!RegExp(r'^double\??$').hasMatch(p.type)) continue;
          if (!_namesTime(p.name)) continue;
          out.add((
            subject: '$type.${memberName(line)}(${p.name})',
            what:
                'takes a time in a `double`: a setting or a widget takes '
                'time as a `Duration`, named without `Seconds`',
          ));
        }
      }
    }
  }
  return out;
}

/// The public `double` fields of [source]'s `…Settings` classes and
/// widgets whose doc says they hold seconds ("in seconds", "seconds of
/// travel"), as `Type.field`: the time [settingsTimeIn] cannot see by name
/// (`glideAfter`, `lookAhead`). A rate ("per second") is no time.
List<String> settingsTimeDocsIn(String source) {
  final out = <String>[];
  String? type;
  final doc = StringBuffer();
  for (final line in source.split('\n')) {
    final header = RegExp(
      r'^(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*class\s+'
      r'([\w$]+)',
    ).firstMatch(line);
    if (header != null) {
      type = _setByCaller(header.group(1)!, line) ? header.group(1) : null;
      doc.clear();
      continue;
    }
    if (line.startsWith('}')) type = null;
    final t = line.trimLeft();
    if (t.startsWith('///')) {
      doc.write(' ${t.substring(3)}');
      continue;
    }
    if (type != null && !t.startsWith('@')) {
      final field = RegExp(
        r'^  (?:final\s+)?double\??\s+([a-z][\w$]*)\s*[;=]',
      ).firstMatch(line);
      if (field != null &&
          RegExp(
            r'\b(?:in|of) seconds\b|\bseconds of\b',
            caseSensitive: false,
          ).hasMatch(doc.toString())) {
        out.add('$type.${field.group(1)}');
      }
    }
    if (!t.startsWith('@')) doc.clear();
  }
  return out;
}

// ------------------------------------------------------------ singletons

/// The process-wide singletons in [snapshot]: a static `instance` getter or
/// field, as `Type.instance` (item 82).
///
/// **Global state the engine cannot own.** `Gamepad.instance` and
/// `PointerLock.instance` are a platform plugin's channel, one per process;
/// `HotSwap.instance` follows hot reload, which is process-wide. Each is
/// named in `processWideSingletons` with why, and its doc says
/// "process-wide"; a new one is a finding until somebody says why the
/// engine cannot hold it instead.
List<String> singletonsIn(String snapshot) => <String>[
  for (final library in parseApi(snapshot).values)
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries)
      for (final m in block.members)
        if (RegExp(
          r'^static\s+(?:final\s+)?[\w$<>?]+\s+(?:get\s+)?instance$',
        ).hasMatch(
          splitAnnotations(m).rest.replaceFirst(RegExp(r'\s*=.*$'), ''),
        ))
          '$type.instance',
];

// ------------------------------------------------------------- backends

/// The members in [snapshot] that name a device's backend as a bare
/// `String` where `BackendId` is the type (item 72): a `backendId` getter.
///
/// **One spelling for five names.** A backend's id is compared in plugin
/// manifests, shader sections and conformance reports; as a `String`, a
/// typo is a backend nobody has, found at run time. `BackendId` is an
/// extension type over the string, so a `BackendId` passes wherever a
/// `String` is taken and the constants are the spellings.
List<NamingProblem> backendIdProblemsIn(String snapshot) => <NamingProblem>[
  for (final library in parseApi(snapshot).values)
    for (final MapEntry(key: type, value: block)
        in library.declarations.entries)
      for (final m in block.members)
        if (RegExp(
          r'^String\s+get\s+backendId$',
        ).hasMatch(splitAnnotations(m).rest))
          (
            subject: '$type.backendId',
            what:
                'is a `String`: a backend is named by a `BackendId`, whose '
                'constants are the spellings',
          ),
];

// ------------------------------------------------------- value equality

/// The `…Settings` and `…Rect` classes in a library's [source] whose `==`
/// or `hashCode` leaves out an instance field the class holds (item 70), as
/// the class, the member (`==` or `hashCode`) and the fields left out.
///
/// A field counts as compared when its name appears in the member's body.
/// A class with no `==` at all is not here: the snapshot rule asks for one.
List<({String type, String member, List<String> fields})> equalityGapsIn(
  String source,
) {
  final out = <({String type, String member, List<String> fields})>[];
  for (final m in RegExp(
    r'^(?:final |base |sealed )*class (\w+(?:Settings|Rect))\b[^{]*\{',
    multiLine: true,
  ).allMatches(source)) {
    final body = source.substring(m.end, _closing(source, m.end - 1));
    final fields = <String>[
      for (final f in RegExp(
        r'^  final [^=;(]+?\s([a-z][\w$]*);',
        multiLine: true,
      ).allMatches(body))
        f.group(1)!,
    ];
    for (final (member, head) in <(String, String)>[
      ('==', 'bool operator ==('),
      ('hashCode', 'int get hashCode'),
    ]) {
      final at = body.indexOf(head);
      if (at < 0) continue;
      final text = _memberText(body, at);
      final missing = <String>[
        for (final f in fields)
          if (!RegExp('\\b${RegExp.escape(f)}\\b').hasMatch(text)) f,
      ];
      if (missing.isNotEmpty) {
        out.add((type: m.group(1)!, member: member, fields: missing));
      }
    }
  }
  return out;
}

/// The offset of the brace that closes the one at [open] in [source].
int _closing(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}' && --depth == 0) return i;
  }
  return source.length;
}

/// The text of the member starting at [at] in [body]: up to the `;` that
/// ends an expression body, or the brace that closes a block body.
String _memberText(String body, int at) {
  final arrow = body.indexOf('=>', at);
  final brace = body.indexOf('{', at);
  if (brace >= 0 && (arrow < 0 || brace < arrow)) {
    return body.substring(at, _closing(body, brace) + 1);
  }
  var depth = 0;
  for (var i = at; i < body.length; i++) {
    final c = body[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') depth--;
    if (c == ';' && depth == 0) return body.substring(at, i + 1);
  }
  return body.substring(at);
}

// --------------------------------------------------------------- proofs

/// Proves every detector above fires, and stays quiet on what only looks
/// alike — each case a mutation of what the rule keeps.
List<(String, String)> proveNamingDetectorsWork() {
  final broken = <(String, String)>[];
  void fires(String what, bool ok, String on) {
    if (!ok) broken.add((what, 'did not fire on: $on'));
  }

  void quiet(String what, bool ok, String on, String why) {
    if (!ok) broken.add((what, 'fired on $on — $why'));
  }

  const lib = 'library package:p/p.dart\n\n';

  // Collisions an allowlist may keep. Mutation: read only `material.dart`,
  // and a name `rendering` exports (`RenderView`) is kept again.
  final keptAgainstFlutter = flutterCollisionsAllowedIn(
    <String>['RenderView', 'LicenseEntry', 'Scene', 'Link'],
    <String, Set<String>>{
      'package:flutter/material.dart': <String>{'Scaffold'},
      'package:flutter/rendering.dart': <String>{'RenderView'},
      'package:flutter/foundation.dart': <String>{'LicenseEntry'},
      'dart:ui': <String>{'Scene'},
      'dart:io': <String>{'Link'},
    },
  );
  fires(
    'collisions kept against Flutter',
    keptAgainstFlutter.contains('RenderView') &&
        keptAgainstFlutter.contains('LicenseEntry'),
    'a name `rendering` and one `foundation` exports, kept with a reason',
  );
  quiet(
    'collisions kept against Flutter',
    keptAgainstFlutter.length == 2,
    'names only `dart:ui` and `dart:io` export',
    'a game reaches those through a prefix, and the reason may stand',
  );

  // Spelling, in the shader ABI as in the Dart snapshot: a stage, a member
  // and a sampler named with underscores are read word by word.
  final abiBritish = britishIdentifiersIn(
    '# a comment about colour is not a name\n'
    'entry SceneColourCopy fragment\n'
    'stage Pbr block LayerInfo member scene_colour 272 16 1 Vector4\n'
    'stage Pbr sampler scene_colour_texture\n'
    'stage Pbr sampler scene_color_texture\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'British spelling in the shader ABI',
    abiBritish.containsAll(<String>{
      'SceneColourCopy',
      'scene_colour',
      'scene_colour_texture',
    }),
    'an entry, a member and a sampler spelled British',
  );
  quiet(
    'British spelling in the shader ABI',
    abiBritish.length == 3,
    'a comment and an American sampler',
    'a comment is prose, and `color` is the American word',
  );

  // Spelling.
  final british = britishIdentifiersIn(
    "${lib}final class SkyColour\n  final Vector3 sunColour\n"
    "  void recentreAbove(double centre)\n  static const String s = 'colour'\n"
    '  bool get isCancelled\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'British spelling',
    british.containsAll(<String>{
      'SkyColour',
      'sunColour',
      'recentreAbove',
      'centre',
      'isCancelled',
    }),
    'a type, a field, a method, a parameter and a getter spelled British',
  );
  quiet(
    'British spelling',
    !british.contains('colour') &&
        britishWordIn('EntityRegistry') == null &&
        britishWordIn('materialIssues') == null &&
        britishWordIn('checkerboard') == null,
    "a word in a string, `EntityRegistry`, `materialIssues`, `checkerboard`",
    'a wire word is not an identifier, and a word inside another is not one',
  );

  // Spelling in a tool's schema.
  final schema = britishSchemaWordsIn(
    'server s\n  alias paintColour -> paint.color\n\ntool paint.recolour\n'
    '  says Paint a colour.\n'
    '  arg colour required {"type":"array"}\n'
    '  arg samples {"items":{"properties":{"centre":{"type":"array"}},'
    '"type":"object"},"type":"array"}\n'
    '  arg to {"enum":["boundsCentre","worldOrigin"],"type":"string"}\n'
    '  arg color {"type":"array"}\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'British spelling in a tool schema',
    schema.containsAll(<String>{
      's/paint.recolour/recolour',
      's/paint.recolour/colour',
      's/paint.recolour/centre',
      's/paint.recolour/boundsCentre',
    }),
    'a tool, an argument, a nested property and an enum value spelled British',
  );
  quiet(
    'British spelling in a tool schema',
    schema.length == 4,
    'an alias, a description, `color` and `worldOrigin`',
    'an alias keeps an old name on purpose, and a sentence is not a name',
  );

  // Collisions with the SDK.
  final sdk = sdkNamesFrom(
    '# names\n[package:flutter/material.dart]\nKey\nMaterialType\n\n'
    '[dart:core]\nMatch\n',
  );
  final collisions = nameCollisionsIn(
    '${lib}final class Key\n  final double time\n\n'
    'typedef MaterialType = ExpressionType;\n\n'
    'final class Keyframe\n  final Key key\n\nabstract final class Match\n',
    sdk,
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'name collisions',
    collisions.containsAll(<String>{'Key', 'MaterialType', 'Match'}),
    'a class, a typedef and an abstract class named as Flutter and Dart '
        'name theirs',
  );
  quiet(
    'name collisions',
    collisions.length == 3,
    '`Keyframe`, and a member whose type is `Key`',
    'only a declared type is a name a caller imports',
  );

  // Null as an error.
  final nulls = nullAsErrorIn(
    '${lib}final class Blackboard\n'
    '  static Blackboard? fromJson(Object? data)\n'
    '  static Blackboard? tryParse(String text)\n'
    '  Blackboard? read(int at)\n'
    '  static int? byName(String name)\n\n'
    'final class SaveFile\n'
    '  Future<SaveRecord?> readRecord()\n'
    '  abstract Future<String?> loadText(String name)\n'
    '  Future<int?> count()\n'
    '  Future<SaveRead> read()\n\n'
    'Future<TextureHandle?> uploadEncodedImage(Uint8List bytes)\n\n'
    'TextureHandle uploadRgba8(Rgba8Image image)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'null as an error',
    nulls.containsAll(<String>{
      'Blackboard.fromJson',
      'uploadEncodedImage',
      'SaveFile.readRecord',
      'SaveFile.loadText',
    }),
    'a static fromJson, a top-level upload, and an instance read and load '
        'that wait and answer null',
  );
  quiet(
    'null as an error',
    nulls.length == 4,
    'a tryParse, an instance read that does not wait, a byName, an upload '
        'that throws, a wait that reads nothing and a read that answers a '
        'sealed result',
    'a try name and a lookup answer null by their idiom, a synchronous '
        'instance member is its object\'s business, and a sealed answer '
        'says why',
  );

  // Constructors that cannot grow.
  final positional = optionalPositionalsIn(
    '${lib}final class ToolName\n'
    '  const ToolName(this.name, [this.hints = const <String>{}])\n'
    '  factory ToolName.parse(String text, [int at = 0])\n'
    '  void rename(String to, [bool loud = false])\n'
    '  Vector3 readPosition([Vector3? out])\n'
    '  Matrix4 worldMatrixOf(int index, [Matrix4? into])\n'
    '  static const VertexLayout plain = VertexLayout([position])\n\n'
    'final class Pair\n  const Pair(this.a, this.b, {this.c = const [1]})\n\n'
    'void lockLandscape([Playing? playing])\n\n'
    'typedef Hook = void Function([int at]);\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'optional positionals',
    positional.containsAll(<String>{
      'ToolName.ToolName',
      'ToolName.parse',
      'ToolName.rename',
      'lockLandscape',
    }),
    'a constructor, a factory, a method and a function with an optional '
        'positional list',
  );
  quiet(
    'optional positionals',
    positional.length == 4,
    'an `out` and an `into`, a constant\'s list literal, a list literal inside '
        'a named default',
    'a result written into the caller\'s vector is the maths idiom, and a '
        'value is not a signature',
  );

  // Verbs.
  final verbs = verbProblemsIn(
    '${lib}final class Lock\n  Future<void> close()\n  void dispose()\n'
    '  Offset takeDelta()\n  static Future<Lock> create()\n'
    '  Future<Pipe> createPipelineAsync()\n  int get getter\n\n'
    'final class Server\n  Future<void> shutdown()\n'
    '  static Server openLocal(int port)\n'
    '  static Future<Server> open(int port)\n'
    '  Stream<int> openEvents()\n\n'
    'final class Sink\n  void close()\n\n'
    'final class GlowNode extends RenderNode\n  void release()\n\n'
    'final class Upload extends RenderNode\n  void dispose()\n'
    '  void release()\n\n'
    'final class Pool\n  void release(TextureHandle texture)\n\n'
    'final class PointerLock\n  Future<void> release()\n\n'
    'final class Game\n  void open3d(GraphicsDevice device)\n'
    '  factory Game.open()\n\n'
    'final class Speakers\n  Future<void> dispose()\n\n'
    'final class Models\n  Registration register(Model model)\n\n'
    'final class Steps extends RenderStepRegistry\n'
    '  T addContributor<T extends PassContributor>(T contributor)\n'
    '  Registration addNode(RenderNode node)\n\n'
    'Registry openRegistryFor(Object rules)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'verbs',
    verbs.containsAll(<String>{
      'Lock',
      'Lock.takeDelta',
      'Lock.create',
      'Server.shutdown',
      'Server.openLocal',
      'openRegistryFor',
      'Game.open3d',
      'Game.open',
      'Speakers.dispose',
      'Models.register',
      'Steps.addContributor',
      'GlowNode.release',
      'Upload',
    }),
    'two teardown verbs, a lone shutdown, a take-prefixed method, an '
        'asynchronous create, a synchronous open on a type and at the top, '
        'one with a digit after open and a synchronous factory open, '
        'a dispose that answers a Future, '
        'a registry that registers, a registry\'s add answering what it '
        'was handed, '
        'a node that ends its life with `release`, and `release` beside '
        '`dispose`',
  );
  quiet(
    'verbs',
    !verbs.contains('Lock.createPipelineAsync') &&
        !verbs.contains('Lock.getter') &&
        !verbs.contains('Server.open') &&
        !verbs.contains('Server.openEvents') &&
        !verbs.contains('Steps.addNode') &&
        !verbs.any((String v) => v.startsWith('Sink')) &&
        !verbs.any((String v) => v.startsWith('Pool')) &&
        !verbs.any((String v) => v.startsWith('PointerLock')),
    'createPipelineAsync, a getter whose name starts with get, an open that '
        'waits, an open stream, a lone close, a release of something else, '
        'a release that waits',
    'the …Async variant of a synchronous create is the HAL\'s, a getter is no '
        'verb, `close` is a standard teardown, and a `release` that hands '
        'back another object or lets go of a hold ends nothing\'s life',
  );

  // Amounts of light.
  final lights = lightValuesIn(
    '${lib}final class LiquidLook\n'
    '  void sun({required Vector3 along, required LinearColor light})\n'
    '  set glow(LinearColor value)\n'
    '  final double sunIntensity\n'
    '  static Vector3 get sunDirection\n'
    '  final double exposureCompensationSteps\n'
    '  void light(LightNode node)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'light values',
    lights.containsAll(<String>{
      'LiquidLook.sun(light)',
      'LiquidLook.glow=',
      'LiquidLook.sunIntensity',
    }),
    'a light in a named parameter, a glow setter and a sun\'s intensity',
  );
  quiet(
    'light values',
    lights.length == 3,
    'a direction, a longer name and a method named light',
    'a direction is no amount of light, and a method is a verb',
  );

  // World constants as defaults.
  final worldDefaults = worldDefaultsIn(
    '${lib}final class ClothSettings\n'
    '  const ClothSettings({this.gravity = standardGravity, this.substeps = 8})\n'
    '  factory NativeLiquidHeat.water({double temperature = '
    'standardAirTemperature})\n'
    '  const WorldTiming({this.stepRate = standardStepRate})\n'
    '  ClothSettings inWorld(WorldProperties world)\n\n'
    'double fallTime(double height, {double g = standardGravity})\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'world defaults',
    worldDefaults.containsAll(<String>{
      'ClothSettings.ClothSettings(gravity)',
      'ClothSettings.water(temperature)',
      'fallTime(g)',
    }),
    'a settings field, a factory and a top-level formula defaulting to the '
        'standard world',
  );
  quiet(
    'world defaults',
    worldDefaults.length == 3,
    'a step rate, a count and a world handed in',
    'a step rate is no property of a world, and reading the world is the '
        'rule kept',
  );
  final fallbacks = worldFallbacksIn(
    '  }) : gravity = gravity ?? world?.gravity ?? standardGravityVector,\n'
    '       air = air ?? standardAirDensity;\n'
    '  // gravity ?? standardGravity, in a comment\n'
    '  final g = world?.gravity ?? fallbackGravity;\n',
  );
  fires(
    'world fallbacks',
    fallbacks.length == 2 && fallbacks.first == 'line 1: standardGravityVector',
    'two initializers falling back to the standard gravity and air',
  );
  quiet(
    'world fallbacks',
    !fallbacks.any(
      (String f) => f.startsWith('line 3') || f.startsWith('line 4'),
    ),
    'a comment and a fallback to a value of the world\'s',
    'a comment is no code, and a name that is not a standard constant is '
        'the caller\'s',
  );

  // Aliases over hidden classes.
  final aliases = hiddenTypedefTargetsIn(
    '${lib}typedef CoreClothSettings = ClothSettings;\n'
    'typedef VoiceId = Object;\n'
    'typedef PoseSource = Matrix4 Function();\n',
    <String>{'ClothSettings', 'Matrix4'},
  ).map((NamingProblem p) => p.subject).toList();
  fires(
    'hidden typedef targets',
    aliases.contains('CoreClothSettings'),
    'an alias over a class the package hides',
  );
  quiet(
    'hidden typedef targets',
    aliases.length == 1,
    'an alias over a visible type and a function type',
    'only a bare rename of a hidden class hides members',
  );

  // One shape per callback name.
  final shapes = callbackShapeProblemsIn(<String, String>{
    'flutter3d_app':
        '${lib}final class Flutter3dView extends StatefulWidget\n'
        '  final void Function(EngineFrame frame)? onBeforeFrame\n'
        '  final void Function(Flutter3dEngine engine)? onCreated\n\n'
        'final class SceneSurface extends StatefulWidget\n'
        '  final VoidCallback onBeforeFrame\n'
        '  final void Function(engine.FrameInfo? frame)? onFrame\n'
        '  final ValueChanged<double>? onSlide\n'
        '  final void Function(Settled<int> step)? onSettled\n',
    'flutter3d_stereo':
        '${lib}final class Slider extends StatelessWidget\n'
        '  final void Function(double value) onSlide\n'
        '  final int onCount\n'
        '  Slider({void Function(EngineFrame frame)? onFrame, '
        'void Function(Settled<S> step)? onSettled})\n\n'
        'void simplify(Mesh mesh, {void Function(int done, int total)? '
        'onSlide})\n',
  }).map((NamingProblem p) => p.subject).toSet();
  fires(
    'callback shapes',
    shapes.containsAll(<String>{'onBeforeFrame', 'onFrame', 'onSlide'}),
    'one name handed a frame on a view and nothing on a surface, one '
        'handed two kinds of frame (a field and a named parameter), and a '
        'top-level function\'s two numbers against one',
  );
  quiet(
    'callback shapes',
    shapes.length == 3,
    'a value callback written two ways, a field that is no function, and '
        'one generic type with two arguments',
    'the shape is the types handed, by name, whatever the spelling',
  );

  // Listener slots and callbacks without on.
  final slots = listenerProblemsIn(
    '${lib}final class Collider\n'
    '  CollisionListener? get listener\n'
    '  set listener(CollisionListener? value)\n'
    '  Registration onContact(CollisionListener listener)\n\n'
    'final class Renderer\n  RenderListener? listener\n'
    '  final RenderListener quiet\n\n'
    'final class ElementsListener\n'
    '  final void Function(ElementCaught event)? caught\n'
    '  final void Function(ElementOut event)? onOut\n'
    '  final Duration? frameBudget\n\n'
    'final class Rollback\n  final void Function(S state) restore\n\n'
    'final class Breach\n  void Function(Aabb3 hole)? onHole\n'
    '  set onMend(void Function() value)\n'
    '  VoidCallback watch(void Function() heard)\n'
    '  void Function()? get redraw\n'
    '  Registration onCrack(void Function(Aabb3 hole) heard)\n'
    '  final bool Function(Brush brush) breakable\n'
    '  void onSpill(void Function(Aabb3 hole)? heard)\n'
    '  void onSealed(void Function() whenDone)\n\n'
    'final class Tree\n'
    '  void addListener(void Function() listener)\n'
    '  void removeListener(void Function() listener)\n\n'
    'final class Selection extends ChangeNotifier\n'
    '  void addListener(void Function() listener)\n\n'
    'VoidCallback replayAfterSwap(Timeline timeline)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'listener slots',
    slots.containsAll(<String>{
      'Collider.listener',
      'Renderer.listener',
      'ElementsListener.caught',
      'Breach.onHole',
      'Breach.onMend',
      'Breach.watch',
      'Breach.onSpill',
      'Tree.addListener',
      'replayAfterSwap',
    }),
    'a setter, a mutable field and a listener\'s callback without on; a '
        'mutable function field, a function setter, a method that takes a '
        'nullable function as a setter would, an add/remove pair on a type '
        'that is no Listenable, and a method and a function answering a '
        'closure that undoes them',
  );
  quiet(
    'listener slots',
    slots.length == 9,
    'a getter, a subscription, a final field, a callback spelled on, a '
        'duration and a strategy hook outside a listener; a getter of a '
        'function type, a method taking a handler and answering a '
        'Registration, a final function field, a one-shot callback that '
        'takes no null, and a ChangeNotifier\'s own addListener',
    'none of them holds or replaces a subscriber, and a hook a strategy '
        'calls is not an event',
  );

  // One concept, one spelling.
  final spellings = refusedSpellingsIn(
    '${lib}final class Recorder\n  Recorder({double hz = 15.0})\n\n'
    'final class Part\n'
    '  Part(this.shape, {Quaternion? turn, Vector3? spin})\n'
    '  final Quaternion turn\n'
    '  void turn(double dx, double dy)\n'
    '  final Quaternion orientation\n'
    '  void place(Matrix3 turn, Vector3 at)\n'
    '  void moveOriginTo(WorldPosition to)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'one spelling',
    spellings.containsAll(<String>{
      'Recorder',
      'Part.Part(turn)',
      'Part.Part(spin)',
      'Part.turn',
      'Part.moveOriginTo',
    }),
    'a ghost tool under the generic name, two named parameters and a field '
        'under the refused words, and a refused verb',
  );
  // Mutation: drop the check, and `parseMtl(warnings:)` beside an
  // `IssueSink` is a third channel again.
  final channels = stringWarningsIn(
    '${lib}Map<String, Mtl> parseMtl(String text, {List<String>? warnings})\n'
    'Future<Texture> upload(Uint8List bytes, {void Function(String message)? report})\n'
    'Future<Model> load(String path, {IssueSink? onIssue})\n',
  ).map((NamingProblem p) => p.subject).toList();
  fires(
    'a warning reaches a caller through an IssueSink',
    channels.length == 2 &&
        channels.contains('parseMtl(warnings)') &&
        channels.contains('upload(report)'),
    'a list filled in and a function of a string',
  );
  // Mutation: drop the check, and the integrator's step stays on the body
  // a game holds.
  final engineOnly = engineOnlyDocsIn(
    'final class Body {\n'
    '  /// Called by the dynamics at the start of a step, not by a game.\n'
    '  bool drainForces(double dt) => true;\n'
    '  /// Pushes the body; a game calls it.\n'
    '  void applyForce(Vector3 force) {}\n'
    '}\n'
    'extension BodyInternals on Body {\n'
    '  /// Called by the world, not by a game.\n'
    '  void updateSleep(double dt) {}\n'
    '}\n',
  );
  fires(
    'a member the engine calls is not on a user\'s type',
    engineOnly.length == 1 && engineOnly.single == 'Body.drainForces',
    'a method documented as the dynamics\' own',
  );
  // Mutation: drop the doc check, and a duck depth documented in decibels
  // reads as a linear gain by its name.
  final levels = decibelDocsIn(
    'final class Duck {\n'
    '  /// How far the bus is taken down, in decibels.\n'
    '  final double depth;\n'
    '  /// The same, named for it, in decibels.\n'
    '  final double depthDecibels;\n'
    '  /// A linear gain, one unchanged.\n'
    '  final double gain;\n'
    '}\n',
  );
  fires(
    'a level in decibels says Decibels',
    levels.length == 1 && levels.single == 'Duck.depth',
    'a field documented in decibels and named as a gain',
  );
  quiet(
    'a level in decibels says Decibels',
    decibelSpellingsIn(
      '${lib}final class Bus\n  final double gainDecibels\n'
      '  void fade({double toDecibels = 0.0})\n',
    ).isEmpty,
    'a field and a parameter spelled `Decibels`',
    'the one spelling of a level',
  );
  fires(
    'a level in decibels says Decibels',
    decibelSpellingsIn(
          '${lib}final class Bus\n  final double gainDb\n'
          '  void fade({double toDb = 0.0})\n',
        ).length ==
        2,
    'a field and a parameter spelled `Db`',
  );
  // Mutation: drop the check, and a view defaulting to `~0` draws bit 40 on
  // the VM and not on the web.
  final masks = fullWidthMasksIn(
    '${lib}final class View\n'
    '  View({this.layerMask = ~0, this.channels = 0xFFFFFFFF})\n'
    '  Hit? cast({int mask = ~0})\n',
  ).map((NamingProblem p) => p.subject).toList();
  fires(
    'a mask is 32 bits',
    masks.length == 2,
    'a constructor and a method defaulting a mask to ~0',
  );
  quiet(
    'a mask is 32 bits',
    fullWidthMasksIn(
      '${lib}final class View\n  View({int mask = 0xFFFFFFFF})\n',
    ).isEmpty,
    'a mask defaulting to its 32 bits',
    'the width is written',
  );
  // Mutation: check only whole names, and `GamePadButton` passes beside
  // `Gamepad`.
  final pads = refusedSpellingsIn(
    '${lib}enum GamePadButton\n  faceSouth\n\n'
    'final class Gamepad\n  bool pressed(GamepadButton button)\n',
  ).map((NamingProblem p) => p.subject).toList();
  fires(
    'one spelling',
    pads.contains('GamePadButton'),
    'a type named with the refused part',
  );
  quiet(
    'one spelling',
    pads.length == 1,
    'a type named with the one-word spelling',
    'only the refused part fails',
  );
  final stepped = refusedSpellingsIn(
    '${lib}final class Vessel\n'
    '  final Matrix3 rotation\n'
    '  int step(double dt)\n\n'
    'final class Node\n'
    '  final Quaternion rotation\n',
  ).map((NamingProblem p) => p.subject).toList();
  final listens = refusedSpellingsIn(
    '${lib}final class CueSheet\n'
    '  List<Heard> listen(Iterable<BusEvent> events)\n\n'
    'final class Elements\n'
    '  Registration listen(ElementsListener listener)\n',
  ).map((NamingProblem p) => p.subject).toList();
  fires(
    'one spelling',
    listens.contains('CueSheet.listen'),
    'a listen that answers a list',
  );
  quiet(
    'one spelling',
    listens.length == 1,
    'a listen that answers a Registration',
    'a subscription is what `listen` names',
  );
  final reads = refusedSpellingsIn(
    '${lib}final class Workload\n'
    '  bool readBack(String buffer, void Function(ByteData bytes) done)\n'
    '  bool readBackRange(String b, int o, void Function(ByteData) done)\n\n'
    'final class Writer\n'
    '  Future<ModelDocument> readBack(ModelWrite written)\n',
  ).map((NamingProblem p) => p.subject).toList();
  fires(
    'one spelling',
    reads.contains('Workload.readBack') &&
        reads.contains('Workload.readBackRange'),
    'a device\'s bytes read back under readBack',
  );
  quiet(
    'one spelling',
    reads.length == 2,
    'a written model read again',
    'a model read back is no device readback',
  );
  final hits = refusedSpellingsIn(
    '${lib}final class NativeHit\n'
    '  final double at\n\n'
    'final class GizmoHit\n'
    '  final Vector3 at\n',
  ).map((NamingProblem p) => p.subject).toList();
  fires(
    'one spelling',
    hits.contains('NativeHit.at'),
    'a hit whose number is called at',
  );
  quiet(
    'one spelling',
    hits.length == 1,
    'a hit whose point is called at',
    'a point is where the hit is, as a placed thing\'s `at`',
  );
  fires(
    'one spelling',
    stepped.contains('Vessel.rotation'),
    'a stepped type holding its turn as rotation',
  );
  quiet(
    'one spelling',
    !stepped.contains('Node.rotation'),
    'a scene node\'s rotation',
    'rotation is a scene node\'s word',
  );
  quiet(
    'one spelling',
    spellings.length == 5,
    'a method named turn, the decided spelling, and a positional turn',
    'a method is a verb, and a positional name is not API',
  );

  // World names. Mutation: drop the type test, and `worldPosition` and
  // `setWorldPosition` fire; drop the parameter loop, and `place(worldAt)`
  // does not.
  final world = worldNamesIn(
    '${lib}base class SceneNode\n'
    '  Matrix4 get worldMatrix\n'
    '  Vector3 readWorldPosition([Vector3? out])\n'
    '  WorldPosition get worldPosition\n'
    '  void setWorldPosition(WorldPosition position)\n'
    '  Matrix4 get sceneMatrix\n'
    '  void place({Vector3? worldAt, WorldPosition? worldTo})\n'
    '  final Vector3 world\n'
    '  final Matrix3 inverseInertiaWorld\n'
    '  void pose({Matrix4? meshWorld})\n'
    '  void walk(Vector3 world)\n\n'
    'Rig buildRig(Bounds bounds, {Matrix4? meshWorld})\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'world names',
    world.containsAll(<String>{
      'SceneNode.worldMatrix',
      'SceneNode.readWorldPosition',
      'SceneNode.place(worldAt)',
      'SceneNode.world',
      'SceneNode.inverseInertiaWorld',
      'SceneNode.pose(meshWorld)',
      'buildRig(meshWorld)',
    }),
    'a scene matrix, a scene position, a float32 parameter named world, a '
        'bare world field, a …World suffix and a named meshWorld, on a '
        'member and on a top-level function',
  );
  quiet(
    'world names',
    world.length == 7,
    'worldPosition, setWorldPosition, sceneMatrix and a WorldPosition '
        'parameter',
    'world names the doubles, and scene space is said',
  );

  // Exemptions that promise a change.
  fires(
    'promises in exemptions',
    promiseIn('builds a level at once; becomes a `create`') == 'becomes' &&
        promiseIn('a Duration with the next change; it will become one') !=
            null &&
        promiseIn('kept until it is renamed in a minor') != null &&
        promiseIn('it has no sealed answer of its own yet') != null,
    '"becomes", "will become", "until it is renamed" and "has no … yet"',
  );
  quiet(
    'promises in exemptions',
    promiseIn('a session made at once over a world in memory') == null &&
        promiseIn('a measurement the engine reports') == null &&
        promiseIn('absent: no device class remembered yet') == null,
    'three reasons that say why a name stands',
    'a reason about the present promises nothing',
  );

  // Registrations that answer later.
  final later = asyncRegistrationsIn(
    '${lib}final class Steps extends RenderStepRegistry\n'
    '  Future<Registration> addComputeStep(ComputeStep step, {RenderAnchor? at})\n'
    '  FutureOr<Registration?> placeHook(SkinningHook hook)\n'
    '  Registration addNode(RenderNode node)\n'
    '  Future<void> whenPlaced()\n'
    '  Future<Registrations> loadAll()\n\n'
    'Future<Registration> registerLater(String name)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'asynchronous registrations',
    later.containsAll(<String>{
      'Steps.addComputeStep',
      'Steps.placeHook',
      'registerLater',
    }),
    'a member answering Future<Registration>, one answering a nullable '
        'FutureOr, and a top-level function',
  );
  quiet(
    'asynchronous registrations',
    later.length == 3,
    'a synchronous registration, a wait that answers nothing, and a type '
        'whose name only starts with Registration',
    'a registration returned at once is the rule kept, and waiting for '
        'what loads behind one is what a registry offers beside it',
  );

  // Units.
  final units = unitSuffixesIn(
    '${lib}final class Cone\n  const Cone({this.halfAngleDegrees = 25.0})\n'
    '  final double sunElevationDeg\n  void observe(int step, double ms)\n'
    '  final double fovY\n  final double reloadSeconds\n'
    '  final int budgetMicros\n'
    '  static double depth(double kw, double base)\n'
    '  double get rpm\n'
    '  void setTemperature(int body, double kelvin)\n'
    '  final double turnsPerSecond\n'
    '  void addHeat(int body, double heat)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'unit suffixes',
    units.containsAll(<String>{
      'halfAngleDegrees',
      'sunElevationDeg',
      'ms',
      'budgetMicros',
      'kw',
      'rpm',
      'kelvin',
      'turnsPerSecond',
    }),
    'a parameter in degrees, a field in degrees, a parameter in milliseconds, '
        'a budget in microseconds, a power in kilowatts, a fraction named '
        'rpm, a temperature named kelvin and a spin in turns',
  );
  quiet(
    'unit suffixes',
    !units.contains('fovY') &&
        !units.contains('reloadSeconds') &&
        !units.contains('heat'),
    '`fovY`, `reloadSeconds` and a heat named for what it is',
    'radians and seconds are the engine\'s units and may be named',
  );

  // Booleans.
  final bools = booleanProblemsIn(
    '${lib}final class Node\n  bool get visible\n  bool get isGrounded\n'
    '  bool get castsShadow\n  bool alive\n  final bool doubleSided\n'
    '  void setDepthWrite(bool enabled)\n  void flag({bool orElse = false})\n'
    '  set visible(bool value)\n'
    '  final bool Function(int) test\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'booleans',
    bools.containsAll(<String>{
      'Node.visible',
      'Node.alive',
      'Node.setDepthWrite',
    }),
    'a bare getter, a bare mutable state field, a positional bool',
  );
  quiet(
    'booleans',
    !bools.contains('Node.isGrounded') &&
        !bools.contains('Node.castsShadow') &&
        !bools.contains('Node.doubleSided') &&
        !bools.contains('Node.flag') &&
        !bools.contains('Node.test') &&
        bools.length == 3,
    'isGrounded, castsShadow, a final settings field, a named bool, a setter',
    'those read as questions, configure, or cannot be named',
  );

  // Constants.
  final ks = kConstantsIn(
    "${lib}const int kF3dVersion = 2\nconst String paletteLight = 'light'\n"
    'final class Lightmap\n  static const double kScale = 8.0\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'k constants',
    ks.contains('kF3dVersion') && ks.contains('Lightmap.kScale'),
    'a top-level and a static k constant',
  );
  quiet(
    'k constants',
    !ks.contains('paletteLight') && ks.length == 2,
    'a lowerCamelCase constant',
    'only the prefix is the problem',
  );

  // Settings.
  final settings = settingsProblemsIn(
    '${lib}final class FogSettings\n'
        '  FogSettings copyWith({double? density})\n'
        '  const FogSettings({this.density = 0.1, this.color, this.near = 1.0})\n'
        '  final LinearColor? color\n  final double density\n  final double near\n\n'
        'class LooseSettings\n  LooseSettings({this.a = 1})\n  final int a\n\n'
        'final class GoodSettings\n'
        '  GoodSettings copyWith({LinearColor? tint, bool clearTint = false})\n'
        '  bool operator ==(Object other)\n'
        '  const GoodSettings({this.tint})\n  final LinearColor? tint\n'
        '  int get hashCode\n\n'
        'final class ViewportRect\n'
        '  const ViewportRect(this.x, this.y)\n  final double x\n'
        '  final double y\n\n'
        'final class AiTuning\n\nfinal class BufferDescriptor\n\n'
        'final class Credit\n'
        '  Credit copyWith({String? author, String? title, Object? mark = _unset, '
        'bool clearTitle = false})\n'
        '  const Credit({this.author, this.title, this.mark})\n'
        '  final Object? mark\n  final String? author\n  final String? title\n',
    'p',
  ).map((NamingProblem p) => '${p.subject}: ${p.what}').toList();
  bool says(String subject, String words) => settings.any(
    (String s) => s.startsWith('$subject:') && s.contains(words),
  );
  fires(
    'settings',
    says('FogSettings.copyWith', '`color`, `near`') &&
        says('LooseSettings', 'not `final`') &&
        says('LooseSettings', 'no `const`') &&
        says('LooseSettings', 'no `copyWith`') &&
        says('AiTuning', 'suffix') &&
        says('BufferDescriptor', 'outside the HAL') &&
        says('FogSettings', '`==` and `hashCode`') &&
        says('ViewportRect', '`==` and `hashCode`') &&
        says('Credit.copyWith', '`author` to null'),
    'a copyWith missing fields, a loose class, a Tuning, a Descriptor outside '
        'the HAL, a settings class and a rectangle without equality',
  );
  quiet(
    'settings',
    !settings.any((String s) => s.startsWith('GoodSettings')) &&
        !settings.any((String s) => s.contains('`title`')) &&
        !settings.any((String s) => s.contains('`mark`')),
    'a final const class whose copyWith clears its nullable field, and a '
        'copyWith that clears one field by flag and one by a sentinel',
    'it is what the rule asks for',
  );

  // Records in signatures. Mutation: read only results and `Native.take`,
  // `Native.pair`, `World.World` and `place` go quiet; drop the header test
  // and `OnPair` and `cellOf` do; take every parenthesis for a record and
  // the parameter lists, the operators, the default that calls and the
  // function types fire.
  final records = recordsInSignaturesIn(
    '${lib}typedef PartySeat = ({String host, int seat});\n\n'
    'typedef Hook = void Function(int at);\n\n'
    'typedef OnPair = void Function((int, int) pair);\n\n'
    'final class Native\n'
    '  ({Vector3 point, double depth})? hit(Vector3 from)\n'
    '  (int, int) get cell\n'
    '  final List<(String, int)> pairs\n'
    '  void take(({int a, int b}) pair)\n'
    '  final void Function(int) onStep\n'
    '  set pair((int, int) value)\n'
    '  Native operator +(Native other)\n'
    '  Map<String, int> counts<T>(T key)\n'
    '  void hold(Joint joint, {JointDrive? drive, int depth = Hidden(), '
    'void Function(int at)? onStep})\n\n'
    'abstract base class Sink\n'
    '  abstract ({Vector3 normal, double depth})? touch(Vector3 at)\n'
    '  abstract double operator [](int index)\n'
    '  abstract void deliver(List<(int, int)> pairs)\n\n'
    'final class World\n'
    '  World({({int layer, int mask})? collides})\n'
    '  void run((int, int, int) group, {required (int, int) cell})\n\n'
    '(int, int) cellOf(Vector3 at)\n\n'
    'void place(({double x, double y}) at)\n\n'
    'Native native()\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'records in signatures',
    records.containsAll(<String>{
      'PartySeat',
      'OnPair',
      'Native.hit',
      'Native.cell',
      'Native.pairs',
      'Native.take',
      'Native.pair',
      'Sink.touch',
      'Sink.deliver',
      'World.World',
      'World.run',
      'cellOf',
      'place',
    }),
    'a record typedef, a function type taking one, an inline record a '
        'method returns, a getter, a field, a parameter, a setter, an '
        'abstract member, a type argument, a constructor\'s named record, a '
        'positional and a required tuple, and functions',
  );
  quiet(
    'records in signatures',
    records.length == 13,
    'a function typedef, a callback field, operators, a generic method, a '
        'default value that calls and a class result',
    'a parameter list, a type parameter list, a call and a function type '
        'are not records',
  );

  // What a facade's API names and the facade does not export.
  const core =
      'library package:core/core.dart\n\n'
      'final class Engine\n'
      '  Registration addStep(RenderNode node, {int limit = Layers.most, '
      'Fallback fallback = const Fallback(), int depth = Hidden()})\n'
      '  @Deprecated(\'Use Hidden\') void old()\n'
      '  static const Engine none = Engine._(Hidden())\n\n'
      'abstract base class RenderNode\n'
      '  RenderAnchor get defaultAnchor\n'
      '  void setup<T extends Shape>(FrameGraphBuilder builder, T shape)\n\n'
      'final class Registration\n\nfinal class RenderAnchor\n\n'
      'final class FrameGraphBuilder\n  void declare(ResourceDesc desc)\n\n'
      'final class ResourceDesc\n\nfinal class Fallback\n\n'
      'final class Hidden\n\nfinal class Shape\n\n'
      'typedef Handler<T extends Shape> = void Function(Delivered<T> event)\n\n'
      'final class Delivered<T>\n\n'
      'final class Bus\n'
      '  Stream<Contact> get contacts\n'
      '  Map<String, List<Phase>> phases<E extends Shape>(E of)\n\n'
      'final class Contact\n\nfinal class Phase\n\n'
      'extension EngineLooks on Engine\n  int get looks\n\n'
      'extension HiddenLooks on Hidden\n\n'
      'final class Layers\n\n'
      'sealed class Answer\n\n'
      'final class Yes extends Answer\n\n'
      'final class Glow extends RenderNode implements Comparable<Answer>\n';
  const outside =
      'library package:other/other.dart\n\n'
      'final class Theirs extends RenderNode\n';
  const facadeApi =
      'library package:face/face.dart\n\n'
      'export package:core/core.dart show Answer, Bus, Engine, Handler, '
      'RenderNode\n'
      '  Answer\n  Bus\n  Engine\n  Handler\n  RenderNode\n';
  final gaps = facadeGapsIn(
    facade: 'face',
    exported: facadeNames(facadeApi, 'face'),
    declarations: typeDeclarationsIn(<String>[core, outside, facadeApi]),
    homes: typeHomesIn(<String, String>{
      'core': core,
      'other': outside,
      'face': facadeApi,
    }),
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'facade closure',
    gaps.containsAll(<String>{
      'Registration',
      'RenderAnchor',
      'FrameGraphBuilder',
      'ResourceDesc',
      'Shape',
      'Fallback',
    }),
    'a return type, a getter\'s type, a parameter, a bound, and a type named '
        'only by a type the facade does not export',
  );
  // Mutation: read a typedef's `=` as a default value, as before, and
  // `Delivered` goes quiet; read every `<Name>` as a type parameter, and
  // `Contact` and `Phase` do.
  fires(
    'facade closure',
    gaps.containsAll(<String>{'Delivered', 'Contact', 'Phase', 'EngineLooks'}),
    'a type a typedef\'s function type names, a type named only as a '
        'generic argument (`Stream<Contact>`, `List<Phase>`), and an '
        'extension on an exported type',
  );
  // Mutation: drop the downward step, and `Yes` and `Glow` go quiet; drop
  // what a default reads, and `Layers` does.
  fires(
    'facade closure',
    gaps.containsAll(<String>{'Yes', 'Glow', 'Layers'}),
    'a variant of an exported sealed base, a stock implementation its '
        'package gives an exported base, and the type of a constant a '
        'default value reads (`limit = Layers.most`)',
  );
  quiet(
    'facade closure',
    gaps.length == 13,
    'an annotation, a constant\'s value, a default value that only '
        'constructs, a type parameter, a method\'s own (`<E extends Shape>`) '
        'included, a type argument of a supertype, and a subtype another '
        'package declares',
    'a caller never writes those, or the facade never stood on them',
  );

  // A facade's show list against the library under it.
  final leftOut = facadeLeftOutIn(
    facade: 'face',
    facadeSnapshot:
        'library package:face/face.dart\n\n'
        'export package:core/core.dart show Engine, parseThing\n'
        '  Engine\n  parseThing\n'
        'export package:whole/whole.dart (whole library)\n'
        '  Whole\n',
    underneath: <String, String>{
      'core':
          'library package:core/core.dart\n\n'
          'final class Engine\n\nfinal class Kernel\n\n'
          'Thing parseThing(String source)\n\n'
          'Kernel lowerThing(Thing thing)\n\n'
          'export package:deep/deep.dart show Whole\n  Whole from deep\n\n'
          'library package:core/other.dart\n\nfinal class Elsewhere\n',
      'whole': 'library package:whole/whole.dart\n\nfinal class Whole\n',
    },
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'facade show list',
    leftOut.containsAll(<String>{'Kernel', 'lowerThing'}),
    'a class and a function the library under the facade declares',
  );
  quiet(
    'facade show list',
    leftOut.length == 2,
    'a name on the list, one admitted through another export, one in '
        'another library of the package, and a library re-exported whole',
    'the facade admits those, or never stood on them',
  );

  // Types nobody can import.
  final unimportable = unimportableTypesIn(
    'library package:p/p.dart\n\n'
    'final class SoLoudBackend\n'
    '  SoLoudBackend({SoLoud? soloud, Duration fade = const Duration()})\n'
    '  void sign(pc.RSAPrivateKey key, List<Widget> children)\n'
    '  Future<Map<String, E>> read<E>(Engine engine)\n',
    <String>{'SoLoudBackend', 'Engine'},
    <String, Set<String>>{
      'dart:core': <String>{'Duration', 'List', 'Map', 'String'},
      'dart:async': <String>{'Future'},
      'package:flutter/material.dart': <String>{'Widget'},
    },
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'unimportable types',
    unimportable.containsAll(<String>{'SoLoud', 'RSAPrivateKey'}),
    'a third-party type, and one behind an import prefix',
  );
  quiet(
    'unimportable types',
    unimportable.length == 2,
    'the SDK\'s, ours, and a type parameter',
    'a caller imports those from where they live',
  );

  // Thrown types.
  final thrown = thrownTypesIn(
    '  if (x) throw GpuDeviceException(what, message);\n'
    '  throw const FormatException.named(\'bad\');\n'
    '  throw StateError(\'no\');\n'
    '  /// throw DocException(1)\n'
    '  // throw CommentException(1)\n'
    '  throw _Private();\n'
    '  throw error;\n'
    '  throw p.PrefixedException(1);\n',
  );
  fires(
    'thrown types',
    thrown.containsAll(<String>{
      'GpuDeviceException',
      'FormatException',
      'StateError',
      'PrefixedException',
    }),
    'a throw, a const throw of a named constructor, and one through a prefix',
  );
  quiet(
    'thrown types',
    thrown.length == 4,
    'a doc comment, a comment, a private type, a rethrown variable',
    'none of those is a type a caller catches by a public name',
  );

  // Plain classes.
  final plain = plainClassesIn(
    '${lib}class HudPanel extends StatelessWidget\n\n'
    'abstract class Shape\n\n'
    'final class Value\n\nbase class Component3d\n\n'
    'abstract base class Hook\n\nsealed class Result\n\n'
    'abstract interface class Marker\n\nmixin class Listener\n\n'
    'abstract final class Kinds\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'plain classes',
    plain.containsAll(<String>{'HudPanel', 'Shape'}),
    'a plain class and a plain abstract class',
  );
  quiet(
    'plain classes',
    plain.length == 2,
    'final, base, abstract base, sealed, interface, mixin and abstract final '
        'classes',
    'each says how it may be extended',
  );

  // The shape of an open set.
  final sets = openSetShapeIn(
    '${lib}final class TonemapCurve\n'
    '  static const TonemapCurve aces = TonemapCurve._(\'aces\')\n'
    '  static const TonemapCurve neutral = TonemapCurve._(\'neutral\')\n'
    '  final String name\n\n'
    'final class DeviceFeature\n'
    '  static DeviceFeature byName(String name)\n'
    '  static const DeviceFeature compute = DeviceFeature._(\'compute\')\n'
    '  static const DeviceFeature wireframe = DeviceFeature._(\'wireframe\')\n'
    '  static const List<DeviceFeature> values = <DeviceFeature>[]\n\n'
    'final class Palette\n'
    '  static const Palette light = Palette()\n\n'
    'final class RenderAnchor\n'
    '  static RenderAnchor named(String name)\n'
    '  static const RenderAnchor opaque = RenderAnchor._(\'opaque\')\n'
    '  static const RenderAnchor post = RenderAnchor._(\'post\')\n'
    '  static const List<RenderAnchor> values = <RenderAnchor>[]\n\n'
    'final class LinearColor\n'
    '  static const LinearColor black = LinearColor(0, 0, 0)\n'
    '  static const LinearColor white = LinearColor(1, 1, 1)\n'
    '  final double r\n\n'
    'final class Dimension\n'
    "  static const Dimension length = Dimension(<String, int>{'m': 1})\n"
    "  static const Dimension mass = Dimension(<String, int>{'kg': 1})\n\n"
    'final class Unit\n'
    '  Unit operator *(Unit other)\n'
    '  static const Unit meter = Unit(\'m\', Dimension.length)\n'
    '  static const Unit second = Unit(\'s\', Dimension.time)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'open set shape',
    sets.containsAll(<String>{'TonemapCurve', 'RenderAnchor'}),
    'a set with neither `values` nor `byName`, and one whose lookup is '
        '`named`',
  );
  quiet(
    'open set shape',
    sets.length == 2,
    '`DeviceFeature`, a class with one constant, a colour with presets and '
        'a unit that multiplies',
    'the first is the shape, one preset is not a set, a value type with no '
        'name has nothing to look up, and values an operator composes are '
        'more than any list of them',
  );

  // Units in docs.
  final undocumented = undocumentedUnitsIn(
    '  /// How far, in metres.\n  final double reach;\n\n'
    '  /// How hard it pulls.\n  final double strength;\n\n'
    '  final double bare;\n\n  /// Seconds between shots.\n'
    '  double get cooldown => 1.0;\n  final double _private;\n',
  );
  fires(
    'units in docs',
    undocumented.contains('strength') && undocumented.contains('bare'),
    'a doc with no unit and no doc at all',
  );
  quiet(
    'units in docs',
    !undocumented.contains('reach') &&
        !undocumented.contains('cooldown') &&
        undocumented.length == 2,
    'metres and seconds named, and a private field',
    'a doc that names its unit is what the rule asks for',
  );

  // Public late finals.
  final lates = publicLateFinalsIn(
    '  late final PluginManager plugins;\n'
    '  late final Map<String, int> table;\n'
    '  late final _device;\n'
    '  late final int counted = 3;\n'
    '  late final GraphicsDevice _device2;\n'
    '  static late final Clock clock;\n'
    'final class _Decoder {\n  late final int raw;\n}\n',
  );
  fires(
    'public late finals',
    lates.contains('plugins') &&
        lates.contains('table') &&
        lates.contains('clock'),
    'a field, a generic field and a static, none initialised',
  );
  quiet(
    'public late finals',
    lates.length == 3,
    'a private late final, one with an initialiser and a private class\'s',
    'neither has a public setter',
  );

  // The time vocabulary.
  final times = timeVocabularyIn(
    '${lib}final class Racer\n'
    '  void tick(double dt)\n'
    '  final double lapTime\n'
    '  double get elapsed\n'
    '  void hold({double delay = 0.0, double dt = 0.0})\n'
    '  void blend({double fadeIn = 0.15})\n'
    '  void step(double dt)\n'
    '  final double lapSeconds\n'
    '  final Duration fade\n'
    '  final double threshold\n'
    '  void play(double time)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'time vocabulary',
    times.containsAll(<String>{
      'Racer.tick',
      'Racer.lapTime',
      'Racer.elapsed',
      'Racer.hold(delay)',
      // Mutation: drop the fade words, and `playLayer(fadeIn: 0.15)` passes.
      'Racer.blend(fadeIn)',
    }),
    'a tick, a double time field, a getter and named parameters',
  );
  quiet(
    'time vocabulary',
    times.length == 5,
    '`step(dt)`, a field in seconds, a Duration, a threshold and a '
        'positional time',
    'the first three say their clock or unit, a threshold is no time, and '
        'a positional name is not API',
  );

  final steps = timeVocabularyIn(
    '${lib}final class Context\n'
    '  final double step\n'
    '  void aim({double step = 1.0 / 60.0})\n'
    '  final int stepCount\n\n'
    'final class Frame\n'
    '  final int step\n'
    '  void seek({int step = 0})\n'
    '  void step(double dt)\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'step is a count',
    steps.containsAll(<String>{'Context.step', 'Context.aim(step)'}),
    'a field and a named parameter called step that hold seconds',
  );
  quiet(
    'step is a count',
    steps.length == 2,
    'an int field and parameter called step, and a step method',
    'a count of steps is the name\'s meaning, and `step(dt)` is the verb',
  );
  final timeDocs = timeDocsIn(
    'final class Hunter {\n'
    '  /// How long it waits before it gives up, in seconds.\n'
    '  final double patience;\n\n'
    '  /// How long a particle lives, in seconds.\n'
    '  double get life => _life;\n\n'
    '  /// How fast it turns, in radians per second.\n'
    '  final double turnRate;\n\n'
    '  /// How long the run has been going, in seconds.\n'
    '  final double timeSeconds;\n\n'
    '  /// The step\'s length, in seconds.\n'
    '  final double dt;\n}\n\n'
    'final class _Hidden {\n'
    '  /// How long, in seconds.\n'
    '  final double wait;\n}\n',
  );
  fires(
    'time docs',
    timeDocs.contains('Hunter.patience') && timeDocs.contains('Hunter.life'),
    'a field and a getter whose doc says seconds and whose name does not',
  );
  quiet(
    'time docs',
    timeDocs.length == 2,
    'a rate, a name ending in Seconds, dt, and a private class\'s field',
    'a rate is no time, the two names say seconds, and a private class is '
        'no API',
  );

  // A setting's time is a Duration.
  final settingsTimes = settingsTimeIn(
    '${lib}final class RunnerSettings\n'
    '  const RunnerSettings({this.coyoteSeconds = 0.12, '
    'this.fade = Duration.zero, this.jumpSpeed = 9.5})\n'
    '  RunnerSettings copyWith({double? coyoteSeconds, Duration? fade})\n'
    '  final double coyoteSeconds\n'
    '  final Duration fade\n'
    '  final double jumpSpeed\n\n'
    'final class Toast extends StatelessWidget\n'
    '  const Toast({double fadeTime = 0.3})\n\n'
    'final class Runner\n'
    '  final double dashCooldownSeconds\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'settings time',
    settingsTimes.containsAll(<String>{
      'RunnerSettings.coyoteSeconds',
      'RunnerSettings.copyWith(coyoteSeconds)',
      'Toast.Toast(fadeTime)',
    }),
    'a settings field and its parameter in seconds, and a widget\'s time '
        'parameter in a double',
  );
  quiet(
    'settings time',
    settingsTimes.length == 3,
    'a Duration, a speed, and a state\'s timer on a class that is neither',
    'a Duration is the shape asked for, a speed is no time, and a running '
        'timer is the step\'s, in seconds',
  );
  final settingsTimeDocs = settingsTimeDocsIn(
    'final class FollowSettings extends RigSettings {\n'
    '  /// How far ahead it aims, in seconds of travel.\n'
    '  final double lookAhead;\n\n'
    '  /// How fast it turns, in radians per second.\n'
    '  final double recenter;\n\n'
    '  /// How long it waits.\n  final Duration wait;\n}\n\n'
    'final class Runner {\n'
    '  /// How long the dash has left, in seconds.\n'
    '  double dashLeft = 0.0;\n}\n',
  );
  fires(
    'settings time',
    settingsTimeDocs.contains('FollowSettings.lookAhead'),
    'a settings field whose doc says seconds and whose name does not',
  );
  quiet(
    'settings time',
    settingsTimeDocs.length == 1,
    'a rate per second, a Duration and a timer outside a settings class',
    'a rate is no time, a Duration is the shape, and a timer is the step\'s',
  );

  // Singletons.
  final singletons = singletonsIn(
    '${lib}final class Gamepad\n  static Gamepad get instance\n\n'
    'final class HotSwap\n  static final HotSwap instance\n\n'
    'final class Pool\n  static Pool get shared\n  final int instance\n',
  ).toSet();
  fires(
    'singletons',
    singletons.containsAll(<String>{'Gamepad.instance', 'HotSwap.instance'}),
    'a static getter and a static field named instance',
  );
  quiet(
    'singletons',
    singletons.length == 2,
    'a static under another name and an instance field called instance',
    'the rule is about the one spelling a singleton has here',
  );

  // Backend ids.
  final backends = backendIdProblemsIn(
    '${lib}final class CpuDevice\n  String get backendId\n'
    '  String get backendName\n\n'
    'final class WebGlDevice\n  BackendId get backendId\n',
  ).map((NamingProblem p) => p.subject).toSet();
  fires(
    'backend ids',
    backends.contains('CpuDevice.backendId'),
    'a device whose id is a String',
  );
  quiet(
    'backend ids',
    backends.length == 1,
    'a BackendId and a display name',
    'the first is the type, and a name shown to a person is free text',
  );

  // Value equality.
  final equalityGaps = equalityGapsIn(
    'final class FogSettings {\n'
    '  const FogSettings({this.density = 0.1, this.near = 1.0});\n'
    '  final double density;\n'
    '  final double near;\n'
    '  static const double far = 10.0;\n'
    '  @override\n'
    '  bool operator ==(Object other) =>\n'
    '      other is FogSettings && other.density == density;\n'
    '  @override\n'
    '  int get hashCode => Object.hash(density, near);\n'
    '}\n'
    'final class ViewportRect {\n'
    '  const ViewportRect(this.x, this.y);\n'
    '  final double x;\n'
    '  final double y;\n'
    '  @override\n'
    '  bool operator ==(Object other) {\n'
    '    return other is ViewportRect && other.x == x && other.y == y;\n'
    '  }\n'
    '  @override\n'
    '  int get hashCode => Object.hash(x, y);\n'
    '}\n',
  );
  fires(
    'value equality',
    equalityGaps.length == 1 &&
        equalityGaps.single.type == 'FogSettings' &&
        equalityGaps.single.member == '==' &&
        equalityGaps.single.fields.join() == 'near',
    'an `==` that forgets a field its hashCode has',
  );
  quiet(
    'value equality',
    !equalityGaps.any(
      (g) => g.type == 'ViewportRect' || g.fields.contains('far'),
    ),
    'a block-bodied `==` over every field, and a static constant',
    'a static is not an instance field',
  );
  return broken;
}
