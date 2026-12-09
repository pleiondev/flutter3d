import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import 'migration_rule.dart';

/// One replacement in a file's text.
final class MigrationEdit {
  /// Replaces [length] characters at [offset] with [replacement].
  const MigrationEdit(this.offset, this.length, this.replacement);

  /// Where the replaced text starts, in UTF-16 code units from the start of
  /// the file.
  final int offset;

  /// How much text is replaced, in UTF-16 code units; nought for an
  /// insertion.
  final int length;

  /// The text written in its place; empty for a deletion.
  final String replacement;

  @override
  String toString() => 'at $offset replace $length with "$replacement"';
}

/// One use of the code that a [MigrationRule] matches.
final class MigrationFinding {
  /// A use of [rule]'s code, with what the scan can do about it.
  const MigrationFinding({
    required this.rule,
    required this.offset,
    required this.length,
    required this.edits,
    required this.todo,
  });

  /// The table entry the use matches.
  final MigrationRule rule;

  /// Where the use is: what the diagnostic underlines, in UTF-16 code units
  /// from the start of the file.
  final int offset;

  /// How long the underlined use is, in UTF-16 code units.
  final int length;

  /// What carries the migration out, in this file; empty for a rule a
  /// person has to carry out, or a rewrite this scan will not risk.
  final List<MigrationEdit> edits;

  /// The `// TODO(flutter3d-1.0)` line the batch migrator inserts above the
  /// use when [edits] is empty: an insertion at the start of its line.
  final MigrationEdit todo;

  /// Whether the migration is done by [edits] alone.
  bool get automatic => edits.isNotEmpty;

  @override
  String toString() =>
      '${rule.id} at $offset${automatic ? ' (automatic)' : ''}';
}

/// The packages a rule's name may come from: this repository's.
bool ownedPackage(String package) =>
    package == 'flutter3d' ||
    package.startsWith('flutter3d_') ||
    package.startsWith('flame_flutter3d') ||
    package.startsWith('flame_multiplayer') ||
    package == 'pad_input' ||
    package == 'pointer_lock';

String? _packageOf(Element? element) {
  final uri = element?.library?.uri;
  if (uri == null || uri.scheme != 'package') return null;
  return uri.pathSegments.first;
}

/// Every use in [unit] — resolved, with its text [source] — that one of
/// [rules] matches.
///
/// **What the resolver buys.** `device.supportsWireframe` is a deprecated
/// capability getter only when `device` is a `GraphicsDevice`; a class of
/// the project's own that happens to have a `supportsWireframe` is left
/// alone. A name the resolver could not find — something 1.0 removed — is
/// matched by its spelling, because that is all that is left of it.
List<MigrationFinding> scanForMigrations(
  CompilationUnit unit,
  String source,
  List<MigrationRule> rules,
) {
  final scan = _Scan(unit, source, rules);
  unit.accept(scan);
  scan.finishInternal();
  return List<MigrationFinding>.unmodifiable(scan.found);
}

final class _Scan extends RecursiveAstVisitor<void> {
  _Scan(this.unit, this.source, List<MigrationRule> rules) {
    void into(
      Map<String, List<MigrationRule>> map,
      String key,
      MigrationRule r,
    ) => (map[key] ??= <MigrationRule>[]).add(r);
    for (final r in rules) {
      switch (r.kind) {
        case MigrationKind.internal:
          if (r.library) {
            internalByUri[r.type] = r;
            // The names it listed are gone with it: each use gets its TODO.
            for (final m in r.members) {
              into(goneLibraryNames, m, r);
            }
          } else {
            into(internalByName, r.type, r);
          }
          continue;
        case MigrationKind.regroup:
          into(regroups, r.member ?? r.type, r);
          continue;
        case MigrationKind.subclassModifier:
          into(subclassModifiers, r.type, r);
          if (r.renamedTo case final renamed?) {
            into(subclassModifiers, renamed, r);
          }
          continue;
        case MigrationKind.enumToClass:
          into(openedSwitches, r.switchOver ?? r.type, r);
          if (r.renamedTo case final renamed?) {
            into(openedSwitches, renamed, r);
          }
          continue;
        case MigrationKind.recordToClass:
          into(records, r.type, r);
          recordFields.addAll(r.fields.keys);
          continue;
        case MigrationKind.nullToThrow:
          into(throwers, r.member ?? r.type, r);
          continue;
        case MigrationKind.argument:
          for (final m in r.members) {
            into(arguments, m, r);
          }
          continue;
        case MigrationKind.rename:
          if (r.member case final member?) {
            into(memberRenames, member, r);
          } else {
            into(classRenames, r.type, r);
          }
          continue;
        case MigrationKind.moved:
          into(movedNames, r.type, r);
          continue;
        case MigrationKind.parameters:
          into(toNamedCreations, r.type, r);
          into(toNamedCalls, r.member ?? r.type, r);
          // The class renamed too: `dart fix`, or the pass before it, may
          // have written its new name already.
          if (r.renamedTo case final renamed?) {
            into(toNamedCreations, renamed, r);
            if (r.member == null) into(toNamedCalls, renamed, r);
          }
          continue;
        case MigrationKind.hookContext:
          if (r.member case final member?) into(hooks, member, r);
          continue;
        case MigrationKind.rewrite when r.member == null && r.receiver != null:
          into(valueConversions, r.receiver!, r);
          continue;
        case MigrationKind.manual when r.type.contains(':'):
          for (final m in r.members) {
            into(goneLibraryNames, m, r);
          }
        case MigrationKind.rewrite ||
            MigrationKind.implementsToWith ||
            MigrationKind.manual ||
            MigrationKind.subscription:
          break;
      }
      if (r.member != null) {
        into(byMember, r.member!, r);
      } else {
        into(byType, r.type, r);
        if (r.renamedTo case final renamed?
            when r.kind == MigrationKind.manual) {
          into(byType, renamed, r);
        }
      }
      if (r.switchOver case final over?) into(bySwitch, over, r);
      for (final m in r.members) {
        into(byListedMember, m, r);
      }
    }
  }

  final CompilationUnit unit;
  final String source;
  final Map<String, List<MigrationRule>> byMember =
      <String, List<MigrationRule>>{};
  final Map<String, List<MigrationRule>> byType =
      <String, List<MigrationRule>>{};
  final Map<String, List<MigrationRule>> bySwitch =
      <String, List<MigrationRule>>{};
  final Map<String, List<MigrationRule>> byListedMember =
      <String, List<MigrationRule>>{};

  /// `internal` rules by the name they stand for, and by library URI.
  final Map<String, List<MigrationRule>> internalByName =
      <String, List<MigrationRule>>{};
  final Map<String, MigrationRule> internalByUri = <String, MigrationRule>{};

  /// `manual` and `internal` rules about a library gone whole, by each name
  /// it exported that the rule lists: a use of one the resolver cannot
  /// find.
  final Map<String, List<MigrationRule>> goneLibraryNames =
      <String, List<MigrationRule>>{};

  /// `regroup` rules by the name of what is called: a function, a method,
  /// or the class of a constructor.
  final Map<String, List<MigrationRule>> regroups =
      <String, List<MigrationRule>>{};

  /// `subclassModifier` rules by the class that became `base` or `final`.
  final Map<String, List<MigrationRule>> subclassModifiers =
      <String, List<MigrationRule>>{};

  /// `enumToClass` rules by the type switched over.
  final Map<String, List<MigrationRule>> openedSwitches =
      <String, List<MigrationRule>>{};

  /// `recordToClass` rules by the class, and every record field they map.
  final Map<String, List<MigrationRule>> records =
      <String, List<MigrationRule>>{};
  final Set<String> recordFields = <String>{};

  /// `nullToThrow` rules by the name of what is called.
  final Map<String, List<MigrationRule>> throwers =
      <String, List<MigrationRule>>{};

  /// `argument` rules by each parameter or field they rewrite.
  final Map<String, List<MigrationRule>> arguments =
      <String, List<MigrationRule>>{};

  /// `rename` rules of a class, by its old name.
  final Map<String, List<MigrationRule>> classRenames =
      <String, List<MigrationRule>>{};

  /// `rewrite` rules that turn a value of a type the engine hands out now
  /// into the one a project's own parameter still takes, by that type.
  final Map<String, List<MigrationRule>> valueConversions =
      <String, List<MigrationRule>>{};

  /// `moved` rules by the name that moved.
  final Map<String, List<MigrationRule>> movedNames =
      <String, List<MigrationRule>>{};

  /// `rename` rules of a member, by its old name: what `dart fix` leaves
  /// where the file does not import the library its entry names (the class
  /// reached through the project's own code).
  final Map<String, List<MigrationRule>> memberRenames =
      <String, List<MigrationRule>>{};

  /// `parameters` rules by the class whose constructor they are about, and
  /// by the name of what is called (the class for its unnamed constructor).
  final Map<String, List<MigrationRule>> toNamedCreations =
      <String, List<MigrationRule>>{};
  final Map<String, List<MigrationRule>> toNamedCalls =
      <String, List<MigrationRule>>{};

  /// The internal names this unit uses, by package, in the order met, and
  /// the node of the first use of each package.
  final Map<String, Map<String, MigrationRule>> _internalUses =
      <String, Map<String, MigrationRule>>{};
  final Map<String, AstNode> _firstInternalUse = <String, AstNode>{};

  final List<MigrationFinding> found = <MigrationFinding>[];
  final Set<(String, int)> _seen = <(String, int)>{};

  // ------------------------------------------------------------- findings

  void _add(
    MigrationRule rule,
    AstNode at, {
    List<MigrationEdit> edits = const <MigrationEdit>[],
  }) {
    if (!_seen.add((rule.id, at.offset))) return;
    found.add(
      MigrationFinding(
        rule: rule,
        offset: at.offset,
        length: at.length,
        edits: edits,
        todo: _todoFor(rule, at),
      ),
    );
  }

  MigrationEdit _todoFor(MigrationRule rule, AstNode at) {
    // Above the statement, member or directive the use is in, so the
    // comment does not split an expression.
    AstNode anchor = at;
    for (AstNode? n = at; n != null; n = n.parent) {
      if (n is Statement ||
          n is ClassMember ||
          n is Directive ||
          n is CompilationUnitMember) {
        anchor = n;
        if (n is! Block) break;
      }
    }
    // Above a declaration's doc comment, not inside it: a `//` line between
    // `///` and the declaration would part the comment from what it
    // documents.
    var start = anchor.offset;
    // A use further down a statement that spans lines gets its TODO on the
    // line above its own, where the reader of the error finds it: a line
    // comment may stand between any two tokens, so long as the line starts
    // with a token rather than inside a string. A use on the declaration's
    // own first line keeps the TODO above its doc comment.
    final code = anchor is AnnotatedNode
        ? anchor.firstTokenAfterCommentAndMetadata
        : anchor.beginToken;
    if (_lineStart(at.offset) != _lineStart(code.offset)) {
      final line = _lineStart(at.offset);
      final first = line + _indentOf(at.offset).length;
      for (
        Token? t = code;
        t != null && t.offset <= at.offset && !t.isEof;
        t = t.next
      ) {
        if (t.offset == first) {
          start = first;
          break;
        }
      }
    }
    final lineStart = _lineStart(start);
    final indent = RegExp(r'^[ \t]*')
        .stringMatch(source.substring(lineStart, start))!;
    return MigrationEdit(
      lineStart,
      0,
      '$indent// TODO(flutter3d-1.0): ${rule.message} See ${rule.link}\n',
    );
  }

  // -------------------------------------------------------------- members

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final name = node.name;
    if (!node.inDeclarationContext()) {
      if (internalByName[name] case final rules?
          when node.element == null && !_isQualifiedMember(node)) {
        _useInternal(rules.first, name, node);
      }
      if (goneLibraryNames[name] case final rules?
          when node.element == null && !_isQualifiedMember(node)) {
        _add(rules.first, node);
      }
      if (recordFields.contains(name)) _recordField(node);
      for (final rule in throwers[name] ?? const <MigrationRule>[]) {
        if (_callMatches(node, rule)) _nullToThrow(node, rule);
      }
      if (node.parent
          case MethodInvocation(:final methodName, :final argumentList)
          when methodName == node) {
        for (final rule in regroups[name] ?? const <MigrationRule>[]) {
          if (_callMatches(node, rule)) _regroup(argumentList, rule);
        }
        for (final rule in toNamedCalls[name] ?? const <MigrationRule>[]) {
          if (_callMatches(node, rule)) _toNamed(argumentList, rule);
        }
        for (final rule in hooks[name] ?? const <MigrationRule>[]) {
          if (_callsHook(node, rule)) _hookCall(argumentList, rule);
        }
      }
      // `Old()` with no `new` or `const`, where `Old` is no name at all.
      if (node.parent case MethodInvocation(:final methodName, target: null)
          when methodName == node && node.element == null) {
        _renameClass(node.token, node);
      }
      // `engine.Old()`, the same under an import prefix.
      if (node.parent
          case MethodInvocation(
            :final methodName,
            target: SimpleIdentifier(element: final PrefixElement prefix),
          )
          when methodName == node && node.element == null) {
        _renameClass(node.token, node, prefix: prefix.name);
      }
      if (arguments[name] case final rules?) _readOfOldType(node, rules);
      if (memberRenames[name] case final rules?) {
        if (node.element == null) {
          _renameMember(node, rules);
        } else {
          _renameOverridingUse(node, rules);
        }
      }
      if (movedNames[name] case final rules?
          when node.element == null && !_isQualifiedMember(node)) {
        _moved(node.token, node, rules.first);
      }
    }
    final rules = <MigrationRule>[...?byMember[name], ...?byListedMember[name]];
    if (rules.isNotEmpty && !node.inDeclarationContext()) {
      for (final rule in rules) {
        if (_isMemberOf(node, rule)) _member(node, rule);
      }
    }
    // A type used as a value or a receiver: `GameLoop.x`, a tear-off.
    final typeRules = byType[name];
    if (typeRules != null &&
        !node.inDeclarationContext() &&
        node.parent is! NamedType) {
      final element = node.element;
      for (final rule in typeRules) {
        if (rule.kind == MigrationKind.rewrite) {
          if (_isTopLevelCall(node, rule)) _member(node, rule);
          continue;
        }
        if (rule.kind != MigrationKind.manual ||
            rule.match != MigrationMatch.uses ||
            rule.members.isNotEmpty) {
          continue;
        }
        if (element is InterfaceElement || element is TypeAliasElement) {
          if (_ownedAs(element, rule)) _add(rule, node);
        } else if (element is TopLevelFunctionElement) {
          // A function still there whose answer or parameters changed
          // (`replayAfterHotSwap` answers a `Registration`): its call, and
          // each read of what it answered that the new type does not fit.
          // Not a name in an import's `show` or `hide`, which is no use.
          if (_ownedAs(element, rule) && node.parent is! Combinator) {
            _add(rule, node);
            _readsOfHeldAnswer(node, rule);
          }
        } else if (element == null && !_isQualifiedMember(node)) {
          // Gone: a function or a class nothing declares any more, named
          // where a value is.
          _add(rule, node);
        }
      }
    }
    super.visitSimpleIdentifier(node);
  }

  /// Whether [node] is the name of a call of the top-level function [rule]
  /// is about: the engine's, or one nothing declares any more.
  bool _isTopLevelCall(SimpleIdentifier node, MigrationRule rule) {
    if (rule.member != null) return false;
    final parent = node.parent;
    if (parent is! MethodInvocation || parent.methodName != node) return false;
    final target = parent.target;
    if (target != null &&
        !(target is SimpleIdentifier && target.element is PrefixElement)) {
      return false;
    }
    final element = node.element;
    return element == null ||
        (element.enclosingElement is LibraryElement && _ownedAs(element, rule));
  }

  bool _ownedAs(Element? element, MigrationRule? rule) {
    final package = _packageOf(element);
    return package != null &&
        package != _scannedPackage &&
        ownedPackage(package);
  }

  /// The package of the library being migrated. **Its own classes are never
  /// the engine's**, whatever it is called: a project named
  /// `flutter3d_demo_arcade` or `flame_flutter3d_example` has a name
  /// [ownedPackage] takes for the engine's, and without this its own
  /// subclasses were never given the `base` their engine supertype asks for.
  late final String? _scannedPackage = _packageOf(
    unit.declaredFragment?.element,
  );

  /// Whether [node] names member [MigrationRule.member] (or one of
  /// [MigrationRule.members]) of [MigrationRule.type].
  bool _isMemberOf(SimpleIdentifier node, MigrationRule rule) {
    final element = node.element;
    final receiver = _receiverType(node);
    // An extension's member that is gone: matched on what it extended.
    if (rule.receiver case final on?) {
      return element == null && receiver != null && _isOrExtends(receiver, on);
    }
    if (element != null) {
      if (!_ownedAs(element, rule)) return false;
      final enclosing = element.enclosingElement;
      if (enclosing is InterfaceElement &&
          _isOfRule(enclosing.thisType, rule)) {
        return true;
      }
      if (element is ConstructorElement &&
          _named(element.enclosingElement.name, rule) &&
          _named(node.name, rule)) {
        return true;
      }
      return receiver != null && _isOfRule(receiver, rule);
    }
    // Gone: a member nothing declares any more, on a receiver that still
    // resolves to the type, or a static one named through the class. The
    // receiver may be the project's own subclass (`PlatformerRun extends
    // RunSession`): what has to be the engine's is the type the rule names,
    // wherever it sits among the receiver's supertypes.
    final on = _classNamed(node) ?? receiver;
    return on != null && _ruleTypeIsEngines(on, rule);
  }

  /// Whether [type] is, or extends, [rule]'s class as the engine declares
  /// it: the class by either of its names, owned by an engine package.
  bool _ruleTypeIsEngines(InterfaceType type, MigrationRule rule) =>
      <InterfaceType>[type, ...type.allSupertypes].any(
        (InterfaceType t) =>
            _named(t.element.name, rule) && _ownedAs(t.element, rule),
      );

  /// The class [node] is named through as a static member:
  /// `DesktopInput` in `DesktopInput.defaultBindings()`.
  static InterfaceType? _classNamed(SimpleIdentifier node) {
    final target = switch (node.parent) {
      PrefixedIdentifier(:final prefix, :final identifier)
          when identifier == node =>
        prefix,
      PropertyAccess(:final target?, :final propertyName)
          when propertyName == node =>
        target,
      MethodInvocation(:final target?, :final methodName)
          when methodName == node =>
        target,
      _ => null,
    };
    final element = switch (target) {
      SimpleIdentifier(:final element) ||
      PrefixedIdentifier(:final element) => element,
      _ => null,
    };
    return element is InterfaceElement ? element.thisType : null;
  }

  InterfaceType? _receiverType(SimpleIdentifier node) {
    final parent = node.parent;
    final DartType? type = switch (parent) {
      PrefixedIdentifier(:final prefix, :final identifier)
          when identifier == node =>
        prefix.staticType,
      PropertyAccess(:final realTarget, :final propertyName)
          when propertyName == node =>
        realTarget.staticType,
      MethodInvocation(:final realTarget?, :final methodName)
          when methodName == node =>
        realTarget.staticType,
      _ => _enclosingThis(node),
    };
    return type is InterfaceType ? type : null;
  }

  DartType? _enclosingThis(AstNode node) {
    for (AstNode? n = node; n != null; n = n.parent) {
      if (n is ClassDeclaration) {
        return n.declaredFragment?.element.thisType;
      }
      if (n is MixinDeclaration) return n.declaredFragment?.element.thisType;
      if (n is EnumDeclaration) return n.declaredFragment?.element.thisType;
    }
    return null;
  }

  /// Whether [type] is [rule]'s class, by its name at either release.
  static bool _isOfRule(InterfaceType type, MigrationRule rule) =>
      _isOrExtends(type, rule.type) ||
      (rule.renamedTo != null && _isOrExtends(type, rule.renamedTo!));

  /// Whether [name] is [rule]'s class, by its name at either release.
  static bool _named(String? name, MigrationRule rule) =>
      name != null && (name == rule.type || name == rule.renamedTo);

  static bool _isOrExtends(InterfaceType type, String name) =>
      type.element.name == name ||
      type.allSupertypes.any((InterfaceType s) => s.element.name == name);

  void _member(SimpleIdentifier node, MigrationRule rule) {
    if (rule.kind == MigrationKind.subscription) {
      _subscribed(node, rule);
      return;
    }
    if (rule.kind != MigrationKind.rewrite) {
      if (rule.kind == MigrationKind.manual &&
          rule.match == MigrationMatch.uses) {
        // A call that answered a value and answers nothing now (a write
        // that said whether it took), kept in a variable, awaited or not:
        // its value is a person's to drop, there and where it is read.
        final keptNothing = rule.awaits && _keptNothing(node);
        switch (rule.awaits ? _awaited(node) : null) {
          case (true, _, _):
            if (keptNothing) _addTodo(rule, node);
          case (false, final List<MigrationEdit> edits, final bool todo):
            _add(rule, node, edits: edits);
            if (todo || keptNothing) _addTodo(rule, node);
          case null:
            _add(rule, node);
            if (rule.awaits) {
              _readsOfHeldFuture(node, rule);
            } else {
              _readsOfHeldAnswer(node, rule);
            }
        }
        if (keptNothing) _readsOfHeldFuture(node, rule);
      }
      return;
    }
    // A static that is an instance's member now: a use through an instance
    // is 1.0 code already.
    if (rule.throughClass && _classNamed(node) == null) return;
    final parent = node.parent;
    // An assignment is to a setter the rewrite does not describe.
    if (parent is AssignmentExpression ||
        (parent is PrefixedIdentifier &&
            parent.parent is AssignmentExpression &&
            (parent.parent! as AssignmentExpression).leftHandSide == parent) ||
        (parent is PropertyAccess &&
            parent.parent is AssignmentExpression &&
            (parent.parent! as AssignmentExpression).leftHandSide == parent)) {
      _add(rule, node);
      return;
    }
    final (
      AstNode whole,
      Expression? target,
      bool nullAware,
      List<AstNode> args,
      ArgumentList? argumentList,
      TypeArgumentList? typeArguments,
    ) = switch (parent) {
      // A field of a function type called (`tool.run(a, b)`): the call is
      // what the rewrite replaces, and its arguments are the template's.
      PrefixedIdentifier(
        :final prefix,
        :final identifier,
        parent: final FunctionExpressionInvocation call,
      )
          when identifier == node && call.function == parent =>
        (
          call,
          prefix.element is PrefixElement ? null : prefix,
          false,
          <AstNode>[...call.argumentList.arguments],
          call.argumentList,
          call.typeArguments,
        ),
      PropertyAccess(
        :final target?,
        :final propertyName,
        :final operator,
        parent: final FunctionExpressionInvocation call,
      )
          when propertyName == node && call.function == parent =>
        (
          call,
          target,
          operator.type == TokenType.QUESTION_PERIOD,
          <AstNode>[...call.argumentList.arguments],
          call.argumentList,
          call.typeArguments,
        ),
      PrefixedIdentifier(:final prefix, :final identifier)
          when identifier == node =>
        (
          parent,
          prefix.element is PrefixElement ? null : prefix,
          false,
          const <AstNode>[],
          null,
          null,
        ),
      PropertyAccess(:final target, :final propertyName, :final operator)
          when propertyName == node && target != null =>
        (
          parent,
          target,
          operator.type == TokenType.QUESTION_PERIOD,
          const <AstNode>[],
          null,
          null,
        ),
      MethodInvocation(
        :final target,
        :final methodName,
        :final argumentList,
        :final operator,
        :final typeArguments,
      )
          when methodName == node =>
        (
          parent,
          target is SimpleIdentifier && target.element is PrefixElement
              ? null
              : target,
          operator?.type == TokenType.QUESTION_PERIOD,
          <AstNode>[...argumentList.arguments],
          argumentList,
          typeArguments,
        ),
      _ => (node, null, false, const <AstNode>[], null, null),
    };
    // A call whose parameter changed type is rewritten only where it still
    // passes the old one: the rewritten call passes the new one, and a
    // later pass must leave it alone.
    if (rule.types.isNotEmpty) {
      final first = args
          .whereType<Argument>()
          .where((Argument a) => a is! NamedArgument)
          .firstOrNull;
      if (first == null || !_typeFits(first.argumentExpression, rule)) {
        return;
      }
    }
    // A template that calls the member it rewrites (`{target}.toMatrix(
    // ProjectionRequest(aspect: {0}))`) matches its own result on the next
    // pass: a call of it that already fits the member's 1.0 parameters is
    // that result, or 1.0 code, and is left as it is.
    if (argumentList != null &&
        rule.template!.contains('.${node.name}(') &&
        _fitsItsParameters(argumentList)) {
      return;
    }
    var text = rule.template!;
    // A call with fewer arguments than the template reads is not the old
    // call: `tool.run(call)` is 1.0's one-object call where the rewrite is
    // of `tool.run(session, arguments)`, and is left as it is.
    final reads = RegExp(r'\{(\d+)\}')
        .allMatches(text)
        .map((Match m) => int.parse(m.group(1)!));
    if (argumentList != null &&
        reads.isNotEmpty &&
        args.length <= reads.reduce((int a, int b) => a > b ? a : b)) {
      return;
    }
    // A cascade's receiver is not written where the rewrite needs it, and
    // a null-aware access changes the type the rewrite would produce.
    // `{0}` names an argument by its place, which a named one has not.
    if (nullAware ||
        (whole is PropertyAccess && whole.isCascaded) ||
        (whole is MethodInvocation && whole.isCascaded) ||
        (RegExp(r'\{\d+\}').hasMatch(text) &&
            args.any((AstNode a) => a is NamedArgument)) ||
        (text.contains('{typeArguments}') && typeArguments == null)) {
      _add(rule, node);
      return;
    }
    if (argumentList != null) {
      text = text.replaceAll(
        '{arguments}',
        source.substring(
          argumentList.leftParenthesis.end,
          argumentList.rightParenthesis.offset,
        ),
      );
    }
    if (typeArguments != null) {
      text = text.replaceAll(
        '{typeArguments}',
        source.substring(
          typeArguments.leftBracket.end,
          typeArguments.rightBracket.offset,
        ),
      );
    }
    if (target == null) {
      text = text.replaceAll('{target}.', '').replaceAll('{target}', 'this');
    } else {
      text = text.replaceAll('{target}', _operand(target));
    }
    for (var i = 0; i < args.length; i++) {
      // An argument written more than once is evaluated more than once:
      // only a name or a chain of field reads may be.
      if ('{$i}'.allMatches(text).length > 1 &&
          !(args[i] is Expression && _isPath(args[i] as Expression))) {
        _add(rule, node);
        return;
      }
      text = text.replaceAll('{$i}', _text(args[i]));
    }
    if (RegExp(r'\{(\d+|arguments|typeArguments)\}').hasMatch(text)) {
      _add(rule, node);
      return;
    }
    _add(
      rule,
      node,
      edits: <MigrationEdit>[
        MigrationEdit(whole.offset, whole.length, text),
        ..._importsFor(rule),
      ],
    );
  }

  /// A call named by [node] of a member that answers a `Future` now: (true,
  /// no edits) where it is awaited already, (false, the edits) that await
  /// it inside an `async` body, null where that is not this scan's to write
  /// (a body that is not `async`, a cascade).
  (bool, List<MigrationEdit>, bool)? _awaited(SimpleIdentifier node) {
    final call = node.parent;
    if (call is! MethodInvocation || call.methodName != node) return null;
    final type = call.staticType;
    if (type is! InterfaceType || !type.isDartAsyncFuture) return null;
    if (call.parent is AwaitExpression) {
      return (true, const <MigrationEdit>[], false);
    }
    if (call.isCascaded) return null;
    final body = call.thisOrAncestorOfType<FunctionBody>();
    if (body == null) return null;
    // A test's own callback may become `async`: the runner awaits what it
    // returns.
    // A function that returns nothing may too, but what follows the await
    // now runs later: that keeps its TODO.
    final test = !body.isAsynchronous && _isTestCallback(body);
    final void_ = !body.isAsynchronous && !test && _returnsVoid(body);
    final makeAsync = test || void_;
    if (!body.isAsynchronous && !makeAsync) return null;
    final parent = call.parent;
    final operand = switch (parent) {
      PropertyAccess(:final target) ||
      MethodInvocation(:final target) ||
      IndexExpression(:final target) => target == call,
      _ => false,
    };
    return (
      false,
      <MigrationEdit>[
        if (makeAsync) MigrationEdit(body.offset, 0, 'async '),
        ...operand
            ? <MigrationEdit>[
                MigrationEdit(call.offset, 0, '(await '),
                MigrationEdit(call.end, 0, ')'),
              ]
            : <MigrationEdit>[MigrationEdit(call.offset, 0, 'await ')],
      ],
      void_,
    );
  }

  /// Whether [body] is the body of a function or a method declared to
  /// return `void`, which an `async` keeps returning nothing a caller reads.
  static bool _returnsVoid(FunctionBody body) {
    if (body.star != null) return false;
    final returnType = switch (body.parent) {
      FunctionExpression(parent: FunctionDeclaration(:final returnType)) =>
        returnType,
      MethodDeclaration(:final returnType, :final propertyKeyword) =>
        propertyKeyword == null ? returnType : null,
      _ => null,
    };
    return returnType?.type is VoidType;
  }

  /// A TODO at [at] beside an edit made there already, for a rewrite that
  /// a person still has to read.
  void _addTodo(MigrationRule rule, AstNode at) {
    if (!_seen.add(('${rule.id}#todo', at.offset))) return;
    found.add(
      MigrationFinding(
        rule: rule,
        offset: at.offset,
        length: at.length,
        edits: const <MigrationEdit>[],
        todo: _todoFor(rule, at),
      ),
    );
  }

  /// The variable [call]'s value, awaited or not, initializes.
  static VariableDeclaration? _variableHolding(AstNode? call) {
    if (call == null) return null;
    final value = call.parent is AwaitExpression ? call.parent! : call;
    final variable = value.parent;
    return variable is VariableDeclaration && variable.initializer == value
        ? variable
        : null;
  }

  /// Whether the call named by [node] answers a `Future<void>` kept in a
  /// variable.
  static bool _keptNothing(SimpleIdentifier node) =>
      _answersNothing(node) && _variableHolding(node.parent) != null;

  /// Whether the call named by [node] answers a `Future<void>`.
  static bool _answersNothing(SimpleIdentifier node) {
    final type = node.parent is MethodInvocation
        ? (node.parent! as MethodInvocation).staticType
        : null;
    return type is InterfaceType &&
        type.isDartAsyncFuture &&
        type.typeArguments.length == 1 &&
        type.typeArguments.single is VoidType;
  }

  /// A call that answers a `Future` now, held in a local variable where it
  /// cannot be awaited: each read of the variable carries the TODO too,
  /// since the error stands on the read (`device.shaders`, `return
  /// device`), not on the call.
  void _readsOfHeldFuture(SimpleIdentifier node, MigrationRule rule) {
    final call = node.parent;
    final variable = _variableHolding(call);
    if (call is! MethodInvocation || variable == null) return;
    final element = variable.declaredFragment?.element;
    final body = variable.thisOrAncestorOfType<FunctionBody>();
    if (element == null || body == null) return;
    body.accept(_ReadsOf(element, (SimpleIdentifier read) => _add(rule, read)));
  }

  /// A call whose answer changed type, held in a local: each read of the
  /// local the new type does not fit where it goes carries the TODO too,
  /// since the error stands on the read (`return (overlay: overlay, …)` of
  /// a record typed by the old answer), not on the call. A read inside a
  /// record is judged by the record as a whole.
  void _readsOfHeldAnswer(SimpleIdentifier node, MigrationRule rule) {
    final call = node.parent;
    final variable = _variableHolding(call);
    if (call is! MethodInvocation || variable == null) return;
    final element = variable.declaredFragment?.element;
    final body = variable.thisOrAncestorOfType<FunctionBody>();
    final typeSystem = unit.declaredFragment?.element.library.typeSystem;
    if (element == null || body == null || typeSystem == null) return;
    body.accept(
      _ReadsOf(element, (SimpleIdentifier read) {
        Expression whole = read;
        for (var at = whole.parent; ; at = whole.parent) {
          if (at case final Expression e
              when e is ParenthesizedExpression || e is RecordLiteral) {
            whole = e;
          } else if (at?.parent case final RecordLiteral record) {
            whole = record;
          } else {
            break;
          }
        }
        final given = whole.staticType;
        final wanted = _expectedType(whole);
        if (given == null ||
            wanted == null ||
            given is InvalidType ||
            given is DynamicType ||
            typeSystem.isAssignableTo(given, wanted)) {
          return;
        }
        _add(rule, whole);
      }),
    );
  }

  /// Whether [body] is a block of a closure passed straight to `test`,
  /// `testWidgets`, `setUp`, `tearDown`, `setUpAll` or `tearDownAll`.
  static bool _isTestCallback(FunctionBody body) {
    if (body is! BlockFunctionBody || body.star != null) return false;
    final closure = body.parent;
    if (closure is! FunctionExpression) return false;
    final call = closure.parent?.parent;
    return call is MethodInvocation &&
        call.target == null &&
        const <String>{
          'test',
          'testWidgets',
          'setUp',
          'tearDown',
          'setUpAll',
          'tearDownAll',
        }.contains(call.methodName.name);
  }

  String _text(AstNode node) => source.substring(node.offset, node.end);

  /// [target]'s text, in parentheses when it is not a primary.
  String _operand(Expression target) {
    final text = _text(target);
    final primary =
        target is Identifier ||
        target is Literal ||
        target is PropertyAccess ||
        target is MethodInvocation ||
        target is ParenthesizedExpression ||
        target is ThisExpression ||
        target is SuperExpression ||
        target is IndexExpression ||
        target is InstanceCreationExpression ||
        target is FunctionExpressionInvocation;
    return primary ? text : '($text)';
  }

  /// The imports [rule]'s template needs that this library cannot see yet.
  ///
  /// [named] are the names it brings in; a rewrite's are those of its
  /// template.
  List<MigrationEdit> _importsFor(MigrationRule rule, [Set<String>? named]) {
    if (rule.imports.isEmpty) return const <MigrationEdit>[];
    final scope = unit.declaredFragment?.scope;
    // An import may carry a `show` list (`dart:math show pi`): what it
    // shows is named too, lower case or not, and whether the template
    // spells it or not: an extension the rewritten call resolves through
    // (`backend.dart show CollisionWorldStepping` for `world.reindex()`)
    // is never written out.
    final shown = <String>{
      for (final i in rule.imports)
        if (i.indexOf(' show ') case final at when at > 0)
          ...i.substring(at + 6).split(',').map((String n) => n.trim()),
    };
    final names =
        named ??
        <String>{
          ...RegExp(r'\b([A-Z][\w$]*)\b')
              .allMatches(rule.template!.replaceAll(RegExp(r'\{[^}]*\}'), ''))
              .map((Match m) => m.group(1)!),
          ...shown,
        };
    // A template that names no type (`{target}.reindex()`, a method that
    // moved into an extension of another library) needs its import for the
    // call itself to resolve: added wherever this library lacks it.
    final missing =
        scope != null &&
        (names.isEmpty ||
            names.any((String n) => scope.lookup(n).getter == null));
    if (!missing) return const <MigrationEdit>[];
    // Only an import without a prefix brings the bare names a template
    // writes.
    final already = <String?>{
      for (final d in unit.directives.whereType<ImportDirective>())
        if (d.prefix == null) d.uri.stringValue,
    };
    // A name an import of the file brings but its `show` leaves out: shown
    // there, since a second import of the same library would add nothing.
    final showing = <MigrationEdit>[
      for (final n in names)
        if (scope.lookup(n).getter == null) ...?_showOn(n),
    ];
    final directives = unit.directives;
    // After the last import or export: an import after a `part` is an error.
    final before = directives.where(
      (Directive d) => d is! PartDirective && d is! PartOfDirective,
    );
    final at = before.isEmpty ? 0 : before.last.end;
    return <MigrationEdit>[
      ...showing,
      for (final spec in rule.imports)
        if (!already.contains(spec.split(' ').first))
          MigrationEdit(
            at,
            0,
            "${before.isEmpty ? '' : '\n'}${_importDirective(spec)}"
            "${before.isEmpty ? '\n' : ''}",
          ),
    ];
  }

  /// The edit that adds [name] to the `show` of an import of this file
  /// whose library exports it, where none brings it as the file stands
  /// (`flutter3d_sim.dart show ActionDeclaration` for a `ButtonPair` the
  /// migration writes); null where no import without a prefix and with a
  /// `show` exports it, or one hides it, or the file is a part, whose
  /// imports are its library's.
  List<MigrationEdit>? _showOn(String name) {
    for (final d in unit.directives.whereType<ImportDirective>()) {
      final library = d.libraryImport?.importedLibrary;
      if (d.prefix != null ||
          library == null ||
          library.exportNamespace.get2(name) == null) {
        continue;
      }
      final hides = d.combinators.whereType<HideCombinator>().any(
        (HideCombinator c) =>
            c.hiddenNames.any((SimpleIdentifier n) => n.name == name),
      );
      final show = d.combinators.whereType<ShowCombinator>().lastOrNull;
      if (hides || show == null) continue;
      return <MigrationEdit>[MigrationEdit(show.end, 0, ', $name')];
    }
    return null;
  }

  /// `import '<uri>';` for [spec], a URI with an optional `show` list.
  static String _importDirective(String spec) {
    final space = spec.indexOf(' ');
    return space < 0
        ? "import '$spec';"
        : "import '${spec.substring(0, space)}'${spec.substring(space)};";
  }

  // ---------------------------------------------------------------- types

  @override
  void visitNamedType(NamedType node) {
    if (internalByName[node.name.lexeme] case final rules?
        when node.element == null) {
      _useInternal(rules.first, node.name.lexeme, node);
    }
    if (goneLibraryNames[node.name.lexeme] case final rules?
        when node.element == null && node.importPrefix == null) {
      _add(rules.first, node);
    }
    if (movedNames[node.name.lexeme] case final rules?
        when node.element == null && node.importPrefix == null) {
      _moved(node.name, node, rules.first);
    }
    final rules = byType[node.name.lexeme];
    if (rules != null) {
      final element = node.element;
      final resolved = element != null && _ownedAs(element, rules.first);
      final gone = element == null;
      if (resolved || gone) {
        final parent = node.parent;
        // A mixin brings its new members' bodies with it; an implementer
        // or a subclass is who writes them.
        final inClause = parent is ImplementsClause || parent is ExtendsClause;
        for (final rule in rules) {
          switch (rule.kind) {
            case MigrationKind.implementsToWith:
              if (parent is ImplementsClause && resolved) {
                _implementsToWith(node, parent, rule);
              }
            case MigrationKind.manual:
              final wanted = switch (rule.match) {
                MigrationMatch.uses =>
                  rule.members.isEmpty ||
                      (rule.members.contains(rule.type) &&
                          parent is ConstructorName),
                MigrationMatch.subtypes => inClause,
                MigrationMatch.switches => false,
              };
              if (wanted) {
                _add(rule, node);
                if (inClause) _overridesOf(node, rule);
              }
            // Only the three above are kept by type; the rest have maps of
            // their own.
            case MigrationKind.rewrite ||
                MigrationKind.subclassModifier ||
                MigrationKind.regroup ||
                MigrationKind.enumToClass ||
                MigrationKind.recordToClass ||
                MigrationKind.nullToThrow ||
                MigrationKind.argument ||
                MigrationKind.internal ||
                MigrationKind.rename ||
                MigrationKind.parameters ||
                MigrationKind.hookContext ||
                MigrationKind.moved ||
                MigrationKind.subscription:
              break;
          }
        }
      }
    }
    _shadowedRename(node);
    _renameOverrides(node);
    // A renamed class in a type, as in a creation: before `dart fix`, which
    // picks one rename by name where two classes had it.
    if (node.element == null) {
      _renameClass(node.name, node, prefix: node.importPrefix?.name.lexeme);
    }
    super.visitNamedType(node);
  }

  /// A TODO at each member of the class [type] is a supertype in that
  /// overrides one of [type]'s, since the signature it overrides is what
  /// changed: the analyzer's error stands on that member, not on the clause.
  void _overridesOf(NamedType type, MigrationRule rule) {
    final element = type.element;
    final declaration = type.parent?.parent;
    if (element is! InterfaceElement || declaration is! ClassDeclaration) {
      return;
    }
    final body = declaration.body;
    if (body is! BlockClassBody) return;
    for (final member in body.members.whereType<MethodDeclaration>()) {
      final name = member.name.lexeme;
      if (element.getMethod(name) != null ||
          element.getGetter(name) != null ||
          element.getSetter(name) != null) {
        _add(rule, member);
      }
    }
  }

  void _implementsToWith(
    NamedType type,
    ImplementsClause clause,
    MigrationRule rule,
  ) {
    final declaration = clause.parent;
    if (declaration is! ClassDeclaration && declaration is! EnumDeclaration) {
      // A mixin cannot mix in; what it needs is an `on` clause, a choice.
      _add(rule, type);
      return;
    }
    final edits = <MigrationEdit>[];
    final typeText = _text(type);
    // Out of `implements`.
    edits.add(_outOfImplements(clause, type));
    // Into `with`.
    final WithClause? withClause = switch (declaration) {
      ClassDeclaration(:final withClause) ||
      EnumDeclaration(:final withClause) => withClause,
      _ => null,
    };
    if (withClause != null) {
      edits.add(MigrationEdit(withClause.end, 0, ', $typeText'));
    } else {
      final after = switch (declaration) {
        ClassDeclaration(:final extendsClause?) => extendsClause.end,
        ClassDeclaration(:final namePart) => namePart.end,
        EnumDeclaration(:final namePart) => namePart.end,
        _ => clause.offset,
      };
      edits.add(MigrationEdit(after, 0, ' with $typeText'));
    }
    // A class that mixes in a base mixin is base, final or sealed itself.
    if (declaration is ClassDeclaration &&
        declaration.baseKeyword == null &&
        declaration.finalKeyword == null &&
        declaration.sealedKeyword == null) {
      final keyword =
          declaration.interfaceKeyword ??
          declaration.mixinKeyword ??
          declaration.classKeyword;
      if (declaration.interfaceKeyword != null) {
        // `interface` and `base` together are `final` to outside code;
        // leave that decision to a person.
        _add(rule, type);
        return;
      }
      edits.add(MigrationEdit(keyword.offset, 0, 'base '));
    }
    _add(rule, type, edits: edits);
  }

  // --------------------------------------------------- subclass modifiers

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    if (subclassModifiers.isNotEmpty) _subclassModifier(node);
    super.visitClassDeclaration(node);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    if (subclassModifiers.isNotEmpty) _mixinOnModified(node);
    super.visitMixinDeclaration(node);
  }

  /// The rules of [named], a type a clause names, that are about the
  /// engine's class it resolves to.
  List<MigrationRule> _modifiersOf(NamedType named) {
    final rules = subclassModifiers[named.name.lexeme];
    final element = named.element;
    if (rules == null || element == null || !_ownedAs(element, rules.first)) {
      return const <MigrationRule>[];
    }
    return rules;
  }

  /// The `base` rule over a declaration whose supertypes are [supertypes]
  /// (directly, or through the project's own classes), with the clause's
  /// type among [direct] that names it, null when it is further up.
  (MigrationRule, NamedType?)? _baseAbove(
    List<InterfaceType> supertypes,
    List<NamedType> direct,
  ) {
    for (final s in supertypes) {
      final rules = subclassModifiers[s.element.name];
      if (rules == null || !_ownedAs(s.element, rules.first)) continue;
      final rule = rules.where((MigrationRule r) => r.to == 'base').firstOrNull;
      if (rule == null) continue;
      return (
        rule,
        direct.where((NamedType t) => t.element == s.element).firstOrNull,
      );
    }
    return null;
  }

  /// A `final` class named in a clause of the project's own: nothing
  /// outside its package may extend or implement it, so the clause gets a
  /// TODO (holding one is the way out, and a person writes it).
  void _finalNamed(List<NamedType> direct) {
    for (final t in direct) {
      for (final rule in _modifiersOf(t)) {
        if (rule.to == 'final') _add(rule, t);
      }
    }
  }

  void _subclassModifier(ClassDeclaration node) {
    final element = node.declaredFragment?.element;
    if (element == null || _ownedAs(element, null)) return;
    final direct = <NamedType>[
      ?node.extendsClause?.superclass,
      ...?node.withClause?.mixinTypes,
      ...?node.implementsClause?.interfaces,
    ];
    _finalNamed(direct);
    final (rule, named) =
        _baseAbove(element.allSupertypes, direct) ?? (null, null);
    if (rule == null) return;
    final at = named ?? direct.firstOrNull;
    if (at == null) return;
    final modified =
        node.baseKeyword != null ||
        node.finalKeyword != null ||
        node.sealedKeyword != null;
    // `interface` and `base` together are `final` to outside code; that
    // choice is a person's.
    if (!modified && node.interfaceKeyword != null) {
      _add(rule, at);
      return;
    }
    final edits = <MigrationEdit>[];
    if (named != null && named.parent is ImplementsClause) {
      // Outside its library a base class is extended, never implemented;
      // where something else is the superclass, a person decides.
      if (node.extendsClause != null || node.mixinKeyword != null) {
        _add(rule, named);
        return;
      }
      edits
        ..add(_outOfImplements(named.parent! as ImplementsClause, named))
        ..add(MigrationEdit(node.namePart.end, 0, ' extends ${_text(named)}'));
    }
    if (!modified) {
      final keyword = node.mixinKeyword ?? node.classKeyword;
      edits.add(MigrationEdit(keyword.offset, 0, 'base '));
    }
    if (edits.isNotEmpty) _add(rule, at, edits: edits);
  }

  /// A mixin `on` a class that became `base` is `base` itself; one that
  /// implements it, or names a `final` one, is left to a person.
  void _mixinOnModified(MixinDeclaration node) {
    final element = node.declaredFragment?.element;
    if (element == null || _ownedAs(element, null)) return;
    final on = <NamedType>[...?node.onClause?.superclassConstraints];
    final implemented = <NamedType>[...?node.implementsClause?.interfaces];
    _finalNamed(<NamedType>[...on, ...implemented]);
    final (rule, named) =
        _baseAbove(element.allSupertypes, <NamedType>[...on, ...implemented]) ??
        (null, null);
    if (rule == null || named == null) return;
    if (named.parent is ImplementsClause) {
      _add(rule, named);
      return;
    }
    if (node.baseKeyword != null) return;
    _add(
      rule,
      named,
      edits: <MigrationEdit>[
        MigrationEdit(node.mixinKeyword.offset, 0, 'base '),
      ],
    );
  }

  /// The edit that takes [type] out of [clause], with the clause itself
  /// when it was the only type there.
  MigrationEdit _outOfImplements(ImplementsClause clause, NamedType type) {
    if (clause.interfaces.length == 1) {
      final start = clause.implementsKeyword.previous!.end;
      return MigrationEdit(start, clause.end - start, '');
    }
    final index = clause.interfaces.indexOf(type);
    final start = index == 0 ? type.offset : clause.interfaces[index - 1].end;
    final end = index == 0 ? clause.interfaces[1].offset : type.end;
    return MigrationEdit(start, end - start, '');
  }

  // ------------------------------------------------------------- switches

  @override
  void visitSwitchStatement(SwitchStatement node) {
    _switch(
      node,
      node.expression,
      node.members.any(
        (SwitchMember m) =>
            m is SwitchDefault ||
            (m is SwitchPatternCase &&
                m.guardedPattern.whenClause == null &&
                _catchAll(m.guardedPattern.pattern)),
      ),
    );
    super.visitSwitchStatement(node);
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    _switch(
      node,
      node.expression,
      node.cases.any(
        (SwitchExpressionCase c) =>
            c.guardedPattern.whenClause == null &&
            _catchAll(c.guardedPattern.pattern),
      ),
    );
    super.visitSwitchExpression(node);
  }

  static bool _catchAll(DartPattern p) =>
      p is WildcardPattern && p.type == null ||
      p is DeclaredVariablePattern && p.type == null;

  void _switch(AstNode node, Expression scrutinee, bool hasDefault) {
    if (hasDefault) return;
    final type = scrutinee.staticType;
    if (type is! InterfaceType) return;
    for (final over in <String>{
      type.element.name ?? '',
      ...type.allSupertypes.map((InterfaceType s) => s.element.name ?? ''),
    }) {
      for (final rule in bySwitch[over] ?? const <MigrationRule>[]) {
        if (_ownedAs(type.element, rule)) _add(rule, scrutinee);
      }
      for (final rule in openedSwitches[over] ?? const <MigrationRule>[]) {
        if (!_ownedAs(type.element, rule)) continue;
        final edit = _wildcard(node, rule);
        _add(
          rule,
          scrutinee,
          edits: edit == null ? const <MigrationEdit>[] : <MigrationEdit>[edit],
        );
      }
    }
  }

  /// The wildcard that throws, with its TODO, after the last case of
  /// [node]; null for a switch with no case to put it after.
  MigrationEdit? _wildcard(AstNode node, MigrationRule rule) {
    switch (node) {
      case SwitchExpression(:final cases) when cases.isNotEmpty:
        final last = cases.last;
        final indent = _indentOf(last.offset);
        final comma = last.endToken.next;
        final hasComma = comma != null && comma.type == TokenType.COMMA;
        return MigrationEdit(
          hasComma ? comma.end : last.end,
          0,
          '${hasComma ? '' : ','}\n$indent${_todoText(rule)}\n'
          '${indent}_ => throw UnimplementedError(),',
        );
      case SwitchStatement(:final members) when members.isNotEmpty:
        final last = members.last;
        final indent = _indentOf(last.offset);
        return MigrationEdit(
          last.end,
          0,
          '\n$indent${_todoText(rule)}\n${indent}default:\n'
          '$indent  throw UnimplementedError();',
        );
    }
    return null;
  }

  // -------------------------------------------------------------- imports

  /// An operator the left operand's type no longer has, which a rule
  /// about that type lists: `a - b` of two colours that were vectors.
  @override
  void visitBinaryExpression(BinaryExpression node) {
    final type = node.leftOperand.staticType;
    if (valueConversions.isNotEmpty) _convertOperand(node);
    if (node.element == null && type is InterfaceType) {
      final op = node.operator.lexeme;
      for (final rule in <MigrationRule>[
        ...?byMember[op],
        ...?byListedMember[op],
      ]) {
        final on = rule.receiver ?? rule.renamedTo ?? rule.type;
        if (rule.kind == MigrationKind.manual && _isOrExtends(type, on)) {
          _add(rule, node);
          break;
        }
      }
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitExportDirective(ExportDirective node) {
    // A library gone whole, re-exported by the project's own barrel.
    if (node.uri.stringValue case final uri?) {
      for (final rule in byType[uri] ?? const <MigrationRule>[]) {
        if (rule.kind == MigrationKind.manual) _add(rule, node);
      }
      if (internalByUri[uri] case final rule?) _add(rule, node);
    }
    super.visitExportDirective(node);
  }

  @override
  void visitImportDirective(ImportDirective node) {
    final uri = node.uri.stringValue;
    if (uri != null) {
      for (final rule in byType[uri] ?? const <MigrationRule>[]) {
        _add(rule, node);
      }
    }
    _renameCombinators(node);
    super.visitImportDirective(node);
  }

  /// A class renamed since the release, named in a `show` or `hide` of an
  /// engine library that exports it under its new name only: `dart fix`
  /// renames every use and leaves the combinator, which then hides the
  /// class it renamed the uses to.
  void _renameCombinators(ImportDirective node) {
    final library = node.libraryImport?.importedLibrary;
    final uri = node.uri.stringValue ?? '';
    if (library == null || !uri.startsWith('package:')) return;
    if (!ownedPackage(uri.substring(8).split('/').first)) return;
    for (final combinator in node.combinators) {
      final names = switch (combinator) {
        ShowCombinator(:final shownNames) => shownNames,
        HideCombinator(:final hiddenNames) => hiddenNames,
      };
      for (final name in names) {
        if (library.exportNamespace.get2(name.name) != null) continue;
        for (final rule in classRenames[name.name] ?? const <MigrationRule>[]) {
          final to = rule.to;
          if (to == null || library.exportNamespace.get2(to) == null) continue;
          _add(
            rule,
            name,
            edits: <MigrationEdit>[MigrationEdit(name.offset, name.length, to)],
          );
          break;
        }
      }
    }
  }
  // ------------------------------------------------------------- internal

  /// Whether [node] is a member named through a receiver (`x.name`), which
  /// a top-level name gone internal cannot be; an import prefix is not one.
  static bool _isQualifiedMember(SimpleIdentifier node) =>
      switch (node.parent) {
        PrefixedIdentifier(:final prefix, :final identifier) =>
          identifier == node && prefix.element is! PrefixElement,
        PropertyAccess(:final propertyName) => propertyName == node,
        MethodInvocation(:final methodName, :final target) =>
          methodName == node &&
              target != null &&
              !(target is SimpleIdentifier && target.element is PrefixElement),
        _ => false,
      };

  void _useInternal(MigrationRule rule, String name, AstNode at) {
    (_internalUses[rule.package] ??= <String, MigrationRule>{})[name] ??= rule;
    _firstInternalUse[rule.package] ??= at;
    if (at is! Directive) {
      (_internalUseNodes[rule.package] ??= <AstNode>[]).add(at);
    }
  }

  /// Each use of a package's internal names, by package: where the
  /// analyzer's error stands, so the TODO stands there too.
  final Map<String, List<AstNode>> _internalUseNodes =
      <String, List<AstNode>>{};

  /// One finding per import of each package whose internal names the unit
  /// used — or, with no import of it, per import of the engine's, which is
  /// how the names arrived through the facade — naming every name used.
  void finishInternal() {
    if (internalByUri.isNotEmpty) {
      for (final d in unit.directives.whereType<ImportDirective>()) {
        if (internalByUri[d.uri.stringValue] case final rule?) {
          _useInternal(rule, rule.type, d);
        }
      }
    }
    final imports = unit.directives.whereType<ImportDirective>().toList();
    String packageOf(ImportDirective d) {
      final uri = d.uri.stringValue ?? '';
      return uri.startsWith('package:')
          ? uri.substring(8).split('/').first
          : '';
    }

    for (final MapEntry(key: package, value: uses) in _internalUses.entries) {
      final names = uses.keys.toList();
      final first = uses.values.first;
      final since = RegExp(r'since (\S+)\.$')
          .firstMatch(first.message)
          ?.group(1);
      final instead = <String>{for (final r in uses.values) ?r.instead};
      final one = names.length == 1;
      final listed = one
          ? '`${names.single}`'
          : '${names.take(names.length - 1).map((String n) => '`$n`').join(', ')} '
                'and `${names.last}`';
      final rule = MigrationRule(
        id: 'internal-$package',
        kind: MigrationKind.internal,
        package: package,
        type: package,
        message:
            '$listed ${one ? 'was' : 'were'} $package\'s own and '
            '${one ? 'is' : 'are'} not exported'
            '${since == null ? '' : ' since $since'}.'
            '${instead.map((String i) => ' $i').join()}',
        link: first.link,
      );
      final own = imports.where((ImportDirective d) => packageOf(d) == package);
      final engine = imports.where(
        (ImportDirective d) => ownedPackage(packageOf(d)),
      );
      final at = <AstNode>[...(own.isNotEmpty ? own : engine)];
      for (final node in <AstNode>[
        ...at.isEmpty ? <AstNode>[_firstInternalUse[package]!] : at,
        ...?_internalUseNodes[package],
      ]) {
        _add(rule, node);
      }
    }
  }

  // -------------------------------------------------------------- regroup

  /// Whether [node], the name of a call, is the call [rule] is about: a
  /// top-level function of the engine's named [MigrationRule.type], or the
  /// member [MigrationRule.member] of that type.
  bool _callMatches(SimpleIdentifier node, MigrationRule rule) {
    if (rule.member == null) {
      final element = node.element;
      return node.name == rule.type &&
          element != null &&
          element.enclosingElement is LibraryElement &&
          _ownedAs(element, rule);
    }
    return node.name == rule.member && _isMemberOf(node, rule);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName;
    if (name.type case NamedType(
      element: null,
      importPrefix: null,
      name: final token,
    )) {
      _renameClass(token, name.type);
    }
    for (final rule
        in regroups[name.type.name.lexeme] ?? const <MigrationRule>[]) {
      if (name.name?.name == rule.member && _ownedAs(name.type.element, rule)) {
        _regroup(node.argumentList, rule);
      }
    }
    for (final rule
        in toNamedCreations[name.type.name.lexeme] ?? const <MigrationRule>[]) {
      if (name.name?.name == rule.member && _ownedAs(name.type.element, rule)) {
        _toNamed(node.argumentList, rule);
      }
    }
    _manualCreation(node);
    super.visitInstanceCreationExpression(node);
  }

  /// The positional arguments of [arguments] at the places
  /// [MigrationRule.fields] names, each passed by its new name where it
  /// stands: `Gauge(r, 2)` is `Gauge(r, scale: 2)`. A call that also passes
  /// one of those names already is a person's to untangle.
  void _toNamed(ArgumentList arguments, MigrationRule rule) {
    _renameArguments(arguments, rule);
    final positional = <Argument>[
      for (final a in arguments.arguments)
        if (a is! NamedArgument) a,
    ];
    final moved = <(Argument, String)>[
      for (final (i, a) in positional.indexed)
        if (rule.fields['$i'] case final name?) (a, name),
    ];
    if (moved.isEmpty) return;
    final passed = <String>{
      for (final a in arguments.arguments)
        if (a is NamedArgument) a.name.lexeme,
    };
    if (moved.any(((Argument, String) m) => passed.contains(m.$2))) {
      _add(rule, moved.first.$1);
      return;
    }
    _add(
      rule,
      moved.first.$1,
      edits: <MigrationEdit>[
        for (final (a, name) in moved) MigrationEdit(a.offset, 0, '$name: '),
      ],
    );
  }

  /// The named arguments of [arguments] the call has no parameter for any
  /// more whose parameter [rule] renamed (its [MigrationRule.fields] by
  /// name): `Brush(centre: c)` is `Brush(center: c)` where `dart fix` did
  /// not reach the call.
  ///
  /// And a required named parameter the call lacks that [rule] added with
  /// the value old calls get (its `+name` field): passed with it.
  void _renameArguments(ArgumentList arguments, MigrationRule rule) {
    final passed = <String>{
      for (final a in arguments.arguments)
        if (a is NamedArgument) a.name.lexeme,
    };
    final required = <String>{
      for (final p
          in switch (arguments.parent) {
                InstanceCreationExpression(:final constructorName) =>
                  constructorName.element?.formalParameters,
                MethodInvocation(:final methodName) =>
                  switch (methodName.element) {
                    final ExecutableElement e => e.formalParameters,
                    _ => null,
                  },
                _ => null,
              } ??
              const <FormalParameterElement>[])
        if (p.isRequiredNamed) ?p.name,
    };
    final added = <String>[
      for (final MapEntry(:key, :value) in rule.fields.entries)
        if (key.startsWith('+') &&
            required.contains(key.substring(1)) &&
            !passed.contains(key.substring(1)))
          '${key.substring(1)}: $value',
    ];
    final trailing =
        arguments.rightParenthesis.previous?.type == TokenType.COMMA;
    final edits = <MigrationEdit>[
      for (final a in arguments.arguments)
        if (a is NamedArgument && a.correspondingParameter == null)
          if (rule.fields[a.name.lexeme] case final to?)
            to.isEmpty
                ? _removal(a)
                : MigrationEdit(a.name.offset, a.name.length, to),
      if (added.isNotEmpty)
        MigrationEdit(
          arguments.rightParenthesis.offset,
          0,
          trailing
              ? '${added.join(', ')},'
              : '${arguments.arguments.isEmpty ? '' : ', '}${added.join(', ')}',
        ),
    ];
    if (edits.isNotEmpty) _add(rule, arguments, edits: edits);
  }

  /// [argument] gone with its comma, and with its line where it had the
  /// line to itself (a comment after it explained the value removed).
  MigrationEdit _removal(Argument argument) {
    final comma = argument.endToken.next;
    var end = comma?.type == TokenType.COMMA ? comma!.end : argument.end;
    var start = argument.offset;
    final lineStart = _lineStart(start);
    final lineEnd = source.indexOf('\n', end);
    final rest = lineEnd < 0 ? '' : source.substring(end, lineEnd).trim();
    if (source.substring(lineStart, start).trim().isEmpty &&
        (rest.isEmpty || rest.startsWith('//'))) {
      start = lineStart;
      end = lineEnd + 1;
    }
    return MigrationEdit(start, end - start, '');
  }

  /// The named arguments [MigrationRule.members] of [arguments] moved into
  /// one `into: Options(…)`, where the first of them was. A call that
  /// already passes `into` is a person's to merge.
  void _regroup(ArgumentList arguments, MigrationRule rule) {
    final all = arguments.arguments;
    final moved = <NamedArgument>[
      for (final a in all)
        if (a is NamedArgument && rule.members.contains(a.name.lexeme)) a,
    ];
    if (moved.isEmpty) return;
    final already = all.any(
      (Argument a) => a is NamedArgument && a.name.lexeme == rule.into,
    );
    if (already) {
      _add(rule, moved.first);
      return;
    }
    _add(
      rule,
      moved.first,
      edits: <MigrationEdit>[
        MigrationEdit(
          moved.first.offset,
          moved.first.length,
          '${rule.into}: ${rule.options}('
          '${moved.map(_text).join(', ')})',
        ),
        for (final m in moved.skip(1))
          MigrationEdit(
            all[all.indexOf(m) - 1].end,
            m.end - all[all.indexOf(m) - 1].end,
            '',
          ),
        ..._importsFor(rule, <String>{?rule.options}),
      ],
    );
  }

  // -------------------------------------------------------- recordToClass

  /// `.$1` of a value of a record that became a class: the getter the rule
  /// maps it to.
  void _recordField(SimpleIdentifier node) {
    final target = switch (node.parent) {
      PrefixedIdentifier(:final prefix, :final identifier)
          when identifier == node =>
        prefix,
      PropertyAccess(:final realTarget, :final propertyName)
          when propertyName == node =>
        realTarget,
      _ => null,
    };
    final type = target?.staticType;
    if (type is! InterfaceType) return;
    for (final rule in records[type.element.name] ?? const <MigrationRule>[]) {
      final getter = rule.fields[node.name];
      // A field the class keeps under its own name reads as it did.
      if (getter == null ||
          getter == node.name ||
          !_ownedAs(type.element, rule)) {
        continue;
      }
      _add(
        rule,
        node,
        edits: <MigrationEdit>[MigrationEdit(node.offset, node.length, getter)],
      );
    }
  }

  /// A record built where the class it became is expected — returned from
  /// a function that answers it, assigned to a variable of it, passed for
  /// a parameter of it — with the class's own fields: a creation of it.
  ///
  /// A positional field is passed by the name the rule maps its `$1`, `$2`
  /// to: `(20, 8)` for a `NodePosition` is `NodePosition(x: 20, y: 8)`.
  @override
  void visitRecordLiteral(RecordLiteral node) {
    final type = node.staticType;
    if (type is RecordType &&
        (type.positionalFields.isNotEmpty || type.namedFields.isNotEmpty)) {
      final names = <String>[
        for (var i = 1; i <= type.positionalFields.length; i++) '\$$i',
        for (final f in type.namedFields) f.name,
      ];
      final expected = _expectedType(node);
      if (expected is RecordType) _renameRecordLabels(node, expected);
      if (expected is InterfaceType) {
        final owned = <MigrationRule>[
          for (final rule
              in records[expected.element.name] ?? const <MigrationRule>[])
            if (_ownedAs(expected.element, rule)) rule,
        ];
        final made = <(MigrationRule, List<MigrationEdit>)>[
          for (final rule in owned)
            if (_creationOf(node, names, expected.element, rule)
                case final edits?)
              (rule, edits),
        ];
        if (made.firstOrNull case (final rule, final edits)) {
          _add(rule, node, edits: edits);
        } else if (owned.firstOrNull case final rule?) {
          // A record no creation can stand for is a person's to write.
          _add(rule, node);
        }
      }
    }
    if (valueConversions.isNotEmpty) {
      if (_expectedType(node) case final RecordType expected) {
        _convertFields(node, expected);
      }
    }
    super.visitRecordLiteral(node);
  }

  /// The left operand of [node] converted where its type is one a
  /// conversion rule turns into the right operand's: `p + Vector3(…)` of a
  /// `WorldPosition` that was a vector, which has no `+`; and the left of
  /// a `??` reached through `?.` whose right is the old type
  /// (`start?.position ?? Vector3.zero()`), the conversion joining the
  /// null-aware chain.
  void _convertOperand(BinaryExpression node) {
    final left = node.leftOperand;
    final right = node.rightOperand.staticType;
    final nullAware = left is PropertyAccess && left.isNullAware;
    // A `??` whose place takes the new type is the argument kind's to
    // rewrite on its right, not this one's on its left.
    final wanted = _expectedType(node);
    final keepsOld =
        wanted is! InterfaceType ||
        (right is InterfaceType && wanted.element == right.element);
    final coalesces = node.operator.type == TokenType.QUESTION_QUESTION;
    if (coalesces ? nullAware && keepsOld : node.element == null) {
      _convertValue(left, right);
    }
    // And the right of a `??` whose left is the old type already:
    // `startAt ?? level.playerStart?.position`.
    if (coalesces && keepsOld) {
      _convertValue(node.rightOperand, left.staticType);
    }
  }

  /// Each field of [node] converted to the type the record [expected] gives
  /// it: `(name, entity.position)` for a `(String, Vector3)`.
  void _convertFields(RecordLiteral node, RecordType expected) {
    var positional = 0;
    for (final field in node.fields) {
      if (field is RecordLiteralNamedField) {
        final name = field.name.lexeme;
        for (final f in expected.namedFields) {
          if (f.name == name) _convertValue(field.fieldExpression, f.type);
        }
      } else if (positional < expected.positionalFields.length) {
        _convertValue(
          field.fieldExpression,
          expected.positionalFields[positional++].type,
        );
      }
    }
  }

  /// The edits that make [node], a record with the fields [names], a
  /// creation of [type] through its unnamed constructor: its name before
  /// the parenthesis, and each label [rule] renamed. Null where that
  /// constructor does not take those names (every required one among
  /// them), or cannot be `const` where the record is.
  List<MigrationEdit>? _creationOf(
    RecordLiteral node,
    List<String> names,
    InterfaceElement type,
    MigrationRule rule,
  ) {
    final constructor = type.unnamedConstructor;
    if (constructor == null || (node.isConst && !constructor.isConst)) {
      return null;
    }
    final named = <String>{
      for (final p in constructor.formalParameters)
        if (p.isNamed) ?p.name,
    };
    final required = <String>{
      for (final p in constructor.formalParameters)
        if (p.isRequiredNamed) ?p.name,
    };
    final passed = <String>{for (final n in names) rule.fields[n] ?? n};
    if (!passed.every(named.contains) || !required.every(passed.contains)) {
      return null;
    }
    // The class named where the file's imports leave it out: added to the
    // `show` of the one that brings its library, or no creation at all.
    final name = type.name ?? '';
    final scope = unit.declaredFragment?.scope;
    final visible = scope == null || scope.lookup(name).getter == type;
    final shown = visible ? const <MigrationEdit>[] : _showOn(name);
    if (shown == null) return null;
    final positional = _positionalStartsOf(node);
    return <MigrationEdit>[
      ...shown,
      MigrationEdit(node.leftParenthesis.offset, 0, name),
      for (final (label, at) in _labelsOf(node))
        if (rule.fields[label] case final to? when to != label)
          MigrationEdit(at, label.length, to),
      for (var i = 0; i < positional.length; i++)
        MigrationEdit(positional[i], 0, '${rule.fields['\$${i + 1}']}: '),
    ];
  }

  /// Where each positional field of [node] starts, in order: a field at
  /// the record's own depth, after its parenthesis or a comma, that is not
  /// `label: value`.
  static List<int> _positionalStartsOf(RecordLiteral node) {
    final starts = <int>[];
    var depth = 0;
    Token? previous;
    for (
      Token? t = node.leftParenthesis;
      t != null && t != node.rightParenthesis.next;
      t = t.next
    ) {
      final type = t.type;
      if (depth == 1 &&
          t != node.rightParenthesis &&
          (previous == node.leftParenthesis ||
              previous?.type == TokenType.COMMA) &&
          !(t.isIdentifier && t.next?.type == TokenType.COLON)) {
        starts.add(t.offset);
      }
      if (type == TokenType.OPEN_PAREN ||
          type == TokenType.OPEN_SQUARE_BRACKET ||
          type == TokenType.OPEN_CURLY_BRACKET) {
        depth++;
      } else if (type == TokenType.CLOSE_PAREN ||
          type == TokenType.CLOSE_SQUARE_BRACKET ||
          type == TokenType.CLOSE_CURLY_BRACKET) {
        depth--;
      }
      previous = t;
    }
    return starts;
  }

  /// A value of a record that became a class where the project's own code
  /// still writes the record's shape, or the other way round (a parameter
  /// of the project typed `(double, double)` passed for a `NodePosition`, a
  /// method of it declared to answer `({double min, double max})` returning
  /// a `CurveValueRange`, a map of records passed for a map of the class):
  /// the project's type is a person's to change, so a TODO at the value.
  /// Each operand of a `??` or a conditional is looked at on its own.
  void _recordShapeMeetsClass(
    Expression value,
    DartType? wanted, {
    bool orNull = false,
    Expression? whole,
  }) {
    // The TODO stands over the whole value an operand is part of, where
    // the analyzer reports the error.
    final at = whole ?? value;
    if (records.isEmpty || wanted == null) return;
    final typeSystem = unit.declaredFragment?.element.library.typeSystem;
    if (typeSystem == null) return;
    switch (value) {
      case ParenthesizedExpression(:final expression):
        _recordShapeMeetsClass(expression, wanted, whole: at);
        return;
      case BinaryExpression(
        operator: Token(type: TokenType.QUESTION_QUESTION),
        :final leftOperand,
        :final rightOperand,
      ):
        _recordShapeMeetsClass(leftOperand, wanted, orNull: true, whole: at);
        _recordShapeMeetsClass(rightOperand, wanted, whole: at);
        return;
      case ConditionalExpression(:final thenExpression, :final elseExpression):
        _recordShapeMeetsClass(thenExpression, wanted, whole: at);
        _recordShapeMeetsClass(elseExpression, wanted, whole: at);
        return;
      // A literal is made the class where that is what is wanted
      // ([visitRecordLiteral]); where it is not, its record type is the
      // project's own.
      // A local whose type was inferred from such a literal: the literal is
      // made the class in the same pass, and the local with it.
      case RecordLiteral() when wanted is InterfaceType:
      case SimpleIdentifier(:final element?)
          when _localsOfRecordLiterals.contains(element):
        return;
    }
    final written = value.staticType;
    final given = orNull && written != null
        ? typeSystem.promoteToNonNull(written)
        : written;
    if (given == null ||
        given is InvalidType ||
        given is DynamicType ||
        typeSystem.isAssignableTo(given, wanted)) {
      return;
    }
    if (!_mentionsRecord(given) && !_mentionsRecord(wanted)) return;
    final rule = _recordRuleIn(given) ?? _recordRuleIn(wanted);
    if (rule != null) _add(rule, at);
  }

  /// Locals declared without a type and initialized by a record literal,
  /// which [visitRecordLiteral] may make the class.
  final Set<Element> _localsOfRecordLiterals = <Element>{};

  /// The `recordToClass` rule whose class [type] is or holds (as a type
  /// argument, or a field of a record).
  MigrationRule? _recordRuleIn(DartType type) => switch (type) {
    InterfaceType(:final element, :final typeArguments) =>
      (records[element.name] ?? const <MigrationRule>[])
              .where((MigrationRule r) => _ownedAs(element, r))
              .firstOrNull ??
          typeArguments.map(_recordRuleIn).nonNulls.firstOrNull,
    RecordType(:final positionalFields, :final namedFields) => <DartType>[
      for (final f in positionalFields) f.type,
      for (final f in namedFields) f.type,
    ].map(_recordRuleIn).nonNulls.firstOrNull,
    _ => null,
  };

  /// Whether [type] is a record, or holds one as a type argument.
  static bool _mentionsRecord(DartType type) => switch (type) {
    RecordType() => true,
    InterfaceType(:final typeArguments) => typeArguments.any(_mentionsRecord),
    _ => false,
  };

  @override
  void visitReturnStatement(ReturnStatement node) {
    if (node.expression case final value?) {
      _recordShapeMeetsClass(value, _expectedType(value));
      if (valueConversions.isNotEmpty) {
        _convertValue(value, _expectedType(value));
      }
    }
    super.visitReturnStatement(node);
  }

  @override
  void visitExpressionFunctionBody(ExpressionFunctionBody node) {
    _recordShapeMeetsClass(node.expression, _expectedType(node.expression));
    if (valueConversions.isNotEmpty) {
      _convertValue(node.expression, _expectedType(node.expression));
    }
    super.visitExpressionFunctionBody(node);
  }

  /// An element of a list or a set the project typed by a record shape
  /// that is the class now: `<({int first, int count})>[indexWindow(…)]`.
  @override
  void visitListLiteral(ListLiteral node) {
    if (records.isNotEmpty) _elementsMeetClass(node.elements);
    super.visitListLiteral(node);
  }

  @override
  void visitSetOrMapLiteral(SetOrMapLiteral node) {
    if (records.isNotEmpty && node.isSet) _elementsMeetClass(node.elements);
    super.visitSetOrMapLiteral(node);
  }

  void _elementsMeetClass(List<CollectionElement> elements) {
    for (final element in elements) {
      switch (element) {
        case final Expression value:
          _recordShapeMeetsClass(value, _expectedType(value));
        case ForElement(:final body):
          _elementsMeetClass(<CollectionElement>[body]);
        case IfElement(:final thenElement, :final elseElement):
          _elementsMeetClass(<CollectionElement>[thenElement, ?elseElement]);
        default:
      }
    }
  }

  /// The type the first read of [variable] that is passed somewhere asks
  /// for, within the function it is declared in.
  DartType? _expectedOfReads(Element variable, AstNode at) {
    final body = at.thisOrAncestorOfType<FunctionBody>();
    if (body == null) return null;
    final reads = <SimpleIdentifier>[];
    body.accept(_ReadsOf(variable, reads.add));
    for (final read in reads) {
      final parameter = _parameterOf(read);
      if (parameter != null) return parameter.type;
    }
    return null;
  }

  /// The parameter [e] is passed for, a named argument's included.
  static FormalParameterElement? _parameterOf(Expression e) =>
      e.correspondingParameter ??
      switch (e.parent) {
        final NamedArgument a => a.correspondingParameter,
        _ => null,
      };

  /// The type the place [node] stands in asks for, a `Future`'s unwrapped:
  /// a function's return type, a variable's, a parameter's.
  DartType? _expectedType(Expression node) {
    AstNode at = node;
    while (at.parent is ParenthesizedExpression) {
      at = at.parent!;
    }
    final parent = at.parent;
    final DartType? type = switch (parent) {
      ReturnStatement() || ExpressionFunctionBody() => switch (at
          .thisOrAncestorOfType<FunctionBody>()
          ?.parent) {
        FunctionExpression(parent: FunctionDeclaration(:final returnType?)) ||
        MethodDeclaration(:final returnType?) => returnType.type,
        // A closure: the return type of the function type its place asks
        // for (a builder passed for a `FrameSubject Function()`).
        final FunctionExpression closure => switch (_parameterOf(closure)
            ?.type) {
          final FunctionType function => function.returnType,
          _ => null,
        },
        _ => null,
      },
      // A variable of its own type, inferred from the record: what its reads
      // are passed for (`final frame = (…); expectMatchesGolden(frame, …)`).
      VariableDeclaration(:final declaredFragment?, :final parent)
          when parent is VariableDeclarationList && parent.type == null =>
        _expectedOfReads(declaredFragment.element, parent),
      VariableDeclaration(:final declaredFragment?) =>
        declaredFragment.element.type,
      // An element of a list literal: the list's element type; through a
      // collection `for` or `if`, the literal they stand in.
      ListLiteral(:final staticType) => switch (staticType) {
        final InterfaceType list when list.typeArguments.length == 1 =>
          list.typeArguments.single,
        _ => null,
      },
      ForElement() || IfElement() => _elementTypeOf(parent!),
      // A map entry's value: the map's value type.
      MapLiteralEntry(:final value) when value == at => switch (_literalOf(
        parent,
      )?.staticType) {
        final InterfaceType map when map.typeArguments.length == 2 =>
          map.typeArguments.last,
        _ => null,
      },
      _ when at is Expression => _parameterOf(at)?.type,
      _ => null,
    };
    if (type is InterfaceType &&
        (type.isDartAsyncFuture || type.isDartAsyncFutureOr) &&
        type.typeArguments.isNotEmpty) {
      return type.typeArguments.first;
    }
    return type;
  }

  /// The literal a collection element (a `for`, an `if`, a map entry)
  /// stands in, through any `for` or `if` around it.
  static TypedLiteral? _literalOf(AstNode element) {
    AstNode? at = element.parent;
    while (at is ForElement || at is IfElement) {
      at = at!.parent;
    }
    return at is TypedLiteral ? at : null;
  }

  /// The element type of the list or set literal [element] stands in.
  static DartType? _elementTypeOf(AstNode element) =>
      switch (_literalOf(element)?.staticType) {
        final InterfaceType list when list.typeArguments.length == 1 =>
          list.typeArguments.single,
        _ => null,
      };

  /// A field of an object pattern a member rename renamed:
  /// `PerspectiveProjection(:final fovYRadians)` is
  /// `PerspectiveProjection(fovY: final fovYRadians)`, the variable kept.
  @override
  void visitPatternField(PatternField node) {
    final pattern = node.parent;
    final name = node.effectiveName;
    if (pattern is ObjectPattern && node.element == null && name != null) {
      final type = pattern.type.type;
      for (final rule in memberRenames[name] ?? const <MigrationRule>[]) {
        final to = rule.to;
        if (to == null || type is! InterfaceType || !_isOfRule(type, rule)) {
          continue;
        }
        final label = node.name;
        _add(
          rule,
          node,
          edits: <MigrationEdit>[
            if (label?.name case final written?)
              MigrationEdit(written.offset, written.length, to)
            else if (label != null)
              MigrationEdit(label.colon.offset, 1, '$to: '),
          ],
        );
        break;
      }
    }
    super.visitPatternField(node);
  }

  @override
  void visitRecordPattern(RecordPattern node) {
    final type = node.matchedValueType;
    if (type is InterfaceType) {
      for (final rule
          in records[type.element.name] ?? const <MigrationRule>[]) {
        if (_ownedAs(type.element, rule)) _add(rule, node);
      }
    }
    // A value whose branches meet as `Object` because one of them is the
    // class now: `final (r, g, b) = fix ? vision.applyEncoded(…) : (…)`.
    if (type is! InterfaceType || type.isDartCoreObject) {
      final value = switch (node.parent) {
        PatternVariableDeclaration(:final expression) ||
        PatternAssignment(:final expression) => expression,
        _ => null,
      };
      if (value != null) {
        for (final branch in _branchesOf(value)) {
          if (branch.staticType case final InterfaceType made) {
            final rule = (records[made.element.name] ?? const <MigrationRule>[])
                .where((MigrationRule r) => _ownedAs(made.element, r))
                .firstOrNull;
            if (rule != null) {
              _add(rule, node);
              break;
            }
          }
        }
      }
    }
    super.visitRecordPattern(node);
  }

  /// The values [value] may be: each branch of a conditional or a `??`,
  /// through parentheses.
  static List<Expression> _branchesOf(Expression value) => switch (value) {
    ParenthesizedExpression(:final expression) => _branchesOf(expression),
    ConditionalExpression(:final thenExpression, :final elseExpression) =>
      <Expression>[
        ..._branchesOf(thenExpression),
        ..._branchesOf(elseExpression),
      ],
    BinaryExpression(
      operator: Token(type: TokenType.QUESTION_QUESTION),
      :final leftOperand,
      :final rightOperand,
    ) =>
      <Expression>[..._branchesOf(leftOperand), ..._branchesOf(rightOperand)],
    _ => <Expression>[value],
  };

  // --------------------------------------------------------- subscription

  /// A use of the slot [rule] made a method: `x.slot = handler` is
  /// `x.to(handler)`, and a `null` assigned or a read of the slot is a
  /// TODO, since the `Registration` the method answers is what cancels. A
  /// call or a tear-off of the method itself is 1.0 code, and is left.
  void _subscribed(SimpleIdentifier node, MigrationRule rule) {
    final to = rule.to;
    if (to == null) return;
    final parent = node.parent;
    final AstNode slot = switch (parent) {
      PrefixedIdentifier(:final identifier) when identifier == node => parent,
      PropertyAccess(:final propertyName) when propertyName == node => parent,
      _ => node,
    };
    final assignment = slot.parent;
    if (assignment is AssignmentExpression &&
        assignment.leftHandSide == slot &&
        assignment.operator.type == TokenType.EQ) {
      final value = assignment.rightHandSide;
      // A null, or a value that may be one (`on ? draw : null`), cancelled:
      // the method takes a handler, and what cancels is the `Registration`
      // it answered, which a person keeps.
      if (value is NullLiteral ||
          _branchesOf(value).any((Expression b) => b is NullLiteral) ||
          value.staticType?.nullabilitySuffix == NullabilitySuffix.question) {
        _add(rule, assignment);
        return;
      }
      final valueText = source.substring(value.offset, value.end);
      final replacement = switch (slot) {
        PrefixedIdentifier(:final prefix) =>
          '${source.substring(prefix.offset, prefix.end)}.$to($valueText)',
        PropertyAccess(:final target?, :final operator) =>
          '${source.substring(target.offset, target.end)}'
              '${operator.lexeme}$to($valueText)',
        PropertyAccess(:final operator) => '${operator.lexeme}$to($valueText)',
        _ => '$to($valueText)',
      };
      _add(
        rule,
        assignment,
        edits: <MigrationEdit>[
          MigrationEdit(assignment.offset, assignment.length, replacement),
        ],
      );
      return;
    }
    // The method under the slot's name, called or torn off: 1.0 code.
    if (node.element is MethodElement) return;
    if (parent is MethodInvocation && parent.methodName == node) return;
    _add(rule, node);
  }

  // ---------------------------------------------------------- nullToThrow

  /// A call of [rule]'s, named by [name]: its null check right beside it
  /// made a `try … on` the exception, or a TODO where there is none or the
  /// shape around it is not one this writes.
  void _nullToThrow(SimpleIdentifier name, MigrationRule rule) {
    // The whole call, and what it is once awaited or parenthesised.
    final AstNode call = switch (name.parent) {
      final MethodInvocation m when m.methodName == name => m,
      final PrefixedIdentifier p when p.identifier == name => p,
      final PropertyAccess p when p.propertyName == name => p,
      _ => name,
    };
    var value = call;
    while (value.parent is ParenthesizedExpression ||
        value.parent is AwaitExpression) {
      value = value.parent!;
    }

    if (value.parent case final BinaryExpression b
        when b.operator.type == TokenType.QUESTION_QUESTION &&
            b.leftOperand == value) {
      final edits = _tryAroundCoalesce(b, rule);
      _add(rule, b, edits: edits ?? const <MigrationEdit>[]);
      return;
    }
    if (_tryAroundNullCheck(value, rule) case (final at, final edits)) {
      _add(rule, at, edits: edits);
      return;
    }
    _add(rule, call);
  }

  /// [coalesce], `call ?? fallback`, as a `try` with the call and an `on`
  /// with the fallback, around the statement or the `=>` body it is in.
  List<MigrationEdit>? _tryAroundCoalesce(
    BinaryExpression coalesce,
    MigrationRule rule,
  ) {
    String within(AstNode outer, String replacement) =>
        source.substring(outer.offset, coalesce.offset) +
        replacement +
        source.substring(coalesce.end, outer.end);
    final call = _text(coalesce.leftOperand);
    final fallback = _text(coalesce.rightOperand);
    final exception = rule.exception;
    AstNode? holder;
    for (AstNode? n = coalesce.parent; n != null; n = n.parent) {
      if (n is Statement || n is ExpressionFunctionBody) {
        holder = n;
        break;
      }
      if (n is FunctionBody) return null;
    }
    final imports = _importsFor(rule, <String>{?exception});
    switch (holder) {
      case final Statement holder
          when holder is ExpressionStatement || holder is ReturnStatement:
        final indent = _indentOf(holder.offset);
        return <MigrationEdit>[
          MigrationEdit(
            holder.offset,
            holder.length,
            '${_todoText(rule)}\n'
            '${indent}try {\n'
            '$indent  ${_reindent(within(holder, call), '  ')}\n'
            '$indent} on $exception {\n'
            '$indent  ${_reindent(within(holder, fallback), '  ')}\n'
            '$indent}',
          ),
          ...imports,
        ];
      case VariableDeclarationStatement(:final variables)
          when variables.variables.length == 1 &&
              variables.variables.single.initializer != null &&
              !variables.isConst &&
              variables.lateKeyword == null:
        final variable = variables.variables.single;
        final init = variable.initializer!;
        final type =
            _textOrNull(variables.type) ??
            variable.declaredFragment?.element.type.getDisplayString();
        if (type == null) return null;
        final name = variable.name.lexeme;
        final indent = _indentOf(holder.offset);
        return <MigrationEdit>[
          MigrationEdit(
            holder.offset,
            holder.length,
            '${_todoText(rule)}\n'
            '$indent${variables.isFinal ? 'late final ' : ''}$type $name;\n'
            '${indent}try {\n'
            '$indent  $name = ${_reindent(within(init, call), '  ')};\n'
            '$indent} on $exception {\n'
            '$indent  $name = ${_reindent(within(init, fallback), '  ')};\n'
            '$indent}',
          ),
          ...imports,
        ];
      case final ExpressionFunctionBody holder:
        final ExpressionFunctionBody(:functionDefinition, :expression) = holder;
        final indent = _indentOf(holder.offset);
        return <MigrationEdit>[
          MigrationEdit(
            functionDefinition.offset,
            holder.end - functionDefinition.offset,
            '{\n'
            '$indent  ${_todoText(rule)}\n'
            '$indent  try {\n'
            '$indent    return ${_reindent(within(expression, call), '    ')};\n'
            '$indent  } on $exception {\n'
            '$indent    return ${_reindent(within(expression, fallback), '    ')};\n'
            '$indent  }\n'
            '$indent}',
          ),
          ...imports,
        ];
    }
    return null;
  }

  /// `final v = call;` followed by `if (v == null) …` that leaves the
  /// block: the declaration and the check as a `try` that assigns and an
  /// `on` that does what the check did. The finding stands on the check.
  (AstNode, List<MigrationEdit>)? _tryAroundNullCheck(
    AstNode value,
    MigrationRule rule,
  ) {
    final variable = value.parent;
    if (variable is! VariableDeclaration || variable.initializer != value) {
      return null;
    }
    final list = variable.parent;
    final declaration = list?.parent;
    if (list is! VariableDeclarationList ||
        list.variables.length != 1 ||
        list.lateKeyword != null ||
        list.isConst ||
        declaration is! VariableDeclarationStatement) {
      return null;
    }
    final block = declaration.parent;
    if (block is! Block) return null;
    final at = block.statements.indexOf(declaration);
    if (at + 1 >= block.statements.length) return null;
    final check = block.statements[at + 1];
    if (check is! IfStatement || check.elseStatement != null) return null;
    final name = variable.name.lexeme;
    final condition = check.expression;
    bool isName(Expression e) => e is SimpleIdentifier && e.name == name;
    if (condition is! BinaryExpression ||
        condition.operator.type != TokenType.EQ_EQ ||
        !((isName(condition.leftOperand) &&
                condition.rightOperand is NullLiteral) ||
            (isName(condition.rightOperand) &&
                condition.leftOperand is NullLiteral))) {
      return null;
    }
    final then = check.thenStatement;
    final body = then is Block ? then.statements : <Statement>[then];
    if (body.isEmpty || !_leaves(body.last)) return null;
    final type =
        _textOrNull(list.type) ??
        variable.declaredFragment?.element.type.getDisplayString();
    if (type == null) return null;
    final indent = _indentOf(declaration.offset);
    final handled = then is Block
        ? source.substring(_lineStart(body.first.offset), body.last.end)
        : '$indent  ${_text(then)}';
    return (
      condition,
      <MigrationEdit>[
        MigrationEdit(
          declaration.offset,
          check.end - declaration.offset,
          '${_todoText(rule)}\n'
          '$indent${list.isFinal ? 'final ' : ''}$type $name;\n'
          '${indent}try {\n'
          '$indent  $name = ${_reindent(_text(value), '  ')};\n'
          '$indent} on ${rule.exception} {\n'
          '$handled\n'
          '$indent}',
        ),
        ..._importsFor(rule, <String>{?rule.exception}),
      ],
    );
  }

  /// Whether [s] never falls through to the statement after it.
  static bool _leaves(Statement s) =>
      s is ReturnStatement ||
      s is BreakStatement ||
      s is ContinueStatement ||
      (s is ExpressionStatement &&
          (s.expression is ThrowExpression ||
              s.expression is RethrowExpression));

  // ---------------------------------------------- manual calls, by place

  /// The `manual` rules about the call [list] is the arguments of: its
  /// class's or function's own, or the member of its class it calls (a
  /// constructor is the member named as the class, `Type.Type`).
  List<MigrationRule> _manualRulesOfCall(ArgumentList list) {
    final (
      String? type,
      String? member,
      Element? element,
    ) = switch (list.parent) {
      // Through a typedef, the class it names (`ModelPictureTool(…)` makes
      // an `OfferedTool`).
      InstanceCreationExpression(:final constructorName) =>
        switch (constructorName.type.type) {
          final InterfaceType created => (
            created.element.name,
            constructorName.name?.name ?? created.element.name,
            created.element,
          ),
          _ => (
            constructorName.type.name.lexeme,
            constructorName.name?.name ?? constructorName.type.name.lexeme,
            constructorName.type.element,
          ),
        },
      MethodInvocation(:final methodName, :final realTarget) =>
        switch (methodName.element?.enclosingElement) {
          final InterfaceElement owner => (owner.name, methodName.name, owner),
          LibraryElement() => (methodName.name, null, methodName.element),
          _ => switch (realTarget?.staticType) {
            final InterfaceType t => (
              t.element.name,
              methodName.name,
              t.element,
            ),
            _ => (null, null, null),
          },
        },
      _ => (null, null, null),
    };
    if (type == null || element == null) return const <MigrationRule>[];
    bool manual(MigrationRule r) =>
        r.kind == MigrationKind.manual &&
        r.match == MigrationMatch.uses &&
        _named(type, r) &&
        _ownedAs(element, r);
    return <MigrationRule>[
      for (final r in byType[type] ?? const <MigrationRule>[])
        if (manual(r) && r.members.isEmpty) r,
      if (member != null)
        for (final r in byMember[member] ?? const <MigrationRule>[])
          if (manual(r)) r,
    ];
  }

  /// An argument of a type the engine hands out now (a `LinearColor`) passed
  /// for a parameter of the project's own that takes the old one (a
  /// `Vector3`): converted, as a rule's template says, to the old type.
  void _convertValues(ArgumentList node) {
    for (final argument in node.arguments) {
      _convertValue(
        argument.argumentExpression,
        argument.correspondingParameter?.type,
      );
    }
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final value = node.initializer;
    final list = node.parent;
    if (value is RecordLiteral &&
        list is VariableDeclarationList &&
        list.type == null) {
      if (node.declaredFragment?.element case final local?) {
        _localsOfRecordLiterals.add(local);
      }
    }
    // A variable written with the record type its value had, where the
    // value is the class that record became: the class's name.
    final given = value?.staticType;
    final written = list is VariableDeclarationList ? list.type : null;
    if (written is RecordTypeAnnotation &&
        list is VariableDeclarationList &&
        list.variables.length == 1 &&
        given is InterfaceType) {
      for (final rule
          in records[given.element.name] ?? const <MigrationRule>[]) {
        if (!_ownedAs(given.element, rule)) continue;
        _add(
          rule,
          written,
          edits: <MigrationEdit>[
            MigrationEdit(
              written.offset,
              written.length,
              given.element.name ?? '',
            ),
          ],
        );
        break;
      }
    }
    if (value != null &&
        valueConversions.isNotEmpty &&
        list is VariableDeclarationList &&
        list.type != null) {
      _convertValue(value, node.declaredFragment?.element.type);
    }
    super.visitVariableDeclaration(node);
  }

  /// [value] converted where [wants], the type its place takes, is one a
  /// conversion rule turns its type into.
  void _convertValue(Expression value, DartType? wants) {
    final type = value.staticType;
    if (type is! InterfaceType || wants is! InterfaceType) return;
    for (final rule
        in valueConversions[type.element.name] ?? const <MigrationRule>[]) {
      final name = wants.element.name;
      if (name == null || !rule.types.contains(name)) continue;
      _add(
        rule,
        value,
        edits: <MigrationEdit>[
          MigrationEdit(
            value.offset,
            value.length,
            rule.template!
                .replaceAll('{target}', _operand(value))
                .replaceAll('{type}', name),
          ),
          // A conversion that names a type (`WorldPosition.origin`) brings
          // its import where the library cannot see it yet.
          ..._importsFor(rule),
        ],
      );
      return;
    }
  }

  /// A named argument the call no longer has a parameter for, of a call a
  /// `manual` rule is about: the TODO stands on that argument, where the
  /// analyzer's error does, and not only above the statement.
  void _manualArguments(ArgumentList node) {
    final unmatched = <NamedArgument>[
      for (final a in node.arguments)
        if (a is NamedArgument && a.correspondingParameter == null) a,
    ];
    // And an argument the call still has a parameter for, of a type that
    // parameter no longer takes (a callback whose shape changed).
    final typeSystem = unit.declaredFragment?.element.library.typeSystem;
    final mistyped = <Argument>[
      if (typeSystem != null)
        for (final a in node.arguments)
          if ((a.argumentExpression.staticType, a.correspondingParameter?.type)
              case (final DartType given, final DartType wanted)
              when given is! InvalidType &&
                  given is! DynamicType &&
                  !typeSystem.isAssignableTo(given, wanted))
            a,
    ];
    if (unmatched.isEmpty && mistyped.isEmpty) return;
    final rules = <MigrationRule>[
      ..._manualRulesOfCall(node),
      // A rule about the parameter itself, `RunTimeline.stepSim`.
      for (final a in unmatched)
        for (final r in <MigrationRule>[
          ...?byMember[a.name.lexeme],
          ...?byListedMember[a.name.lexeme],
        ])
          if (r.kind == MigrationKind.manual &&
              _named(_manualRulesOfCallType(node), r))
            r,
    ];
    if (rules.isEmpty) return;
    for (final a in <Argument>[...unmatched, ...mistyped]) {
      _add(rules.first, a);
    }
    // And on the call's name, where the analyzer names a parameter it now
    // requires.
    switch (node.parent) {
      case InstanceCreationExpression(:final constructorName):
        _add(rules.first, constructorName);
      case MethodInvocation(:final methodName):
        _add(rules.first, methodName);
    }
  }

  /// The class whose constructor or method [list] is passed to, by name.
  static String? _manualRulesOfCallType(ArgumentList list) =>
      switch (list.parent) {
        InstanceCreationExpression(:final constructorName) =>
          constructorName.type.name.lexeme,
        MethodInvocation(:final methodName) =>
          switch (methodName.element?.enclosingElement) {
            final InterfaceElement owner => owner.name,
            _ => null,
          },
        _ => null,
      };

  /// A creation of a class whose constructor a `manual` rule is about
  /// (`Type.Type`, `Type.named`): the analyzer resolves it, so no use of a
  /// name stands for it elsewhere.
  void _manualCreation(InstanceCreationExpression node) {
    final name = node.constructorName;
    final type = name.type.name.lexeme;
    final member = name.name?.name ?? type;
    for (final r in byMember[member] ?? const <MigrationRule>[]) {
      if (r.kind == MigrationKind.manual &&
          r.match == MigrationMatch.uses &&
          _named(type, r) &&
          _ownedAs(name.type.element, r)) {
        _add(r, name);
      }
    }
  }

  // -------------------------------------------------------------- rename

  /// A class renamed since the release, named by [name] where the analyzer
  /// finds no type ([at] is the creation's type, or the bare call): the new
  /// name, when exactly one rule's new name is in scope here, or a TODO
  /// naming them.
  /// A class renamed since the release whose old name is also one of the
  /// Dart SDK's (`Match`): at the release, the import of the engine's
  /// library shadowed the SDK's name, so in a file that still imports that
  /// package without a prefix every bare use meant the engine's class. Now
  /// the analyzer finds the SDK's, and `dart fix` sees nothing to rename.
  void _shadowedRename(NamedType node) {
    final rules = classRenames[node.name.lexeme];
    final element = node.element;
    // Shadowed by `dart:core`'s (`Match`), or by another of the engine's
    // packages that took the name since (`Unit`, the foundation's unit of
    // measurement, which `package:flutter3d` exports where a strategy game
    // meant its `Unit`, a `StrategyUnit` now).
    final shadowedBy = element?.library?.uri.scheme == 'dart'
        ? 'dart'
        : _packageOf(element);
    if (rules == null ||
        node.importPrefix != null ||
        element == null ||
        shadowedBy == null ||
        (shadowedBy != 'dart' && !_ownedAs(element, null))) {
      return;
    }
    final scope = unit.declaredFragment?.scope;
    for (final rule in rules) {
      if (shadowedBy == rule.package) continue;
      final to = rule.to;
      if (to == null || scope?.lookup(to).getter is! InterfaceElement) {
        continue;
      }
      final imported = unit.directives.whereType<ImportDirective>().any(
        (ImportDirective d) =>
            d.prefix == null &&
            (d.uri.stringValue ?? '').startsWith('package:${rule.package}/') &&
            !d.combinators.any(
              (Combinator c) =>
                  (c is HideCombinator &&
                      c.hiddenNames.any(
                        (SimpleIdentifier n) => n.name == node.name.lexeme,
                      )) ||
                  (c is ShowCombinator &&
                      !c.shownNames.any(
                        (SimpleIdentifier n) => n.name == node.name.lexeme,
                      )),
            ),
      );
      if (!imported) continue;
      _add(
        rule,
        node,
        edits: <MigrationEdit>[
          MigrationEdit(node.name.offset, node.name.length, to),
        ],
      );
      return;
    }
  }

  void _renameClass(Token name, AstNode at, {String? prefix}) {
    final rules = classRenames[name.lexeme];
    if (rules == null) return;
    final scope = unit.declaredFragment?.scope;
    // Under an import prefix, what the prefixed libraries export (their
    // `show` is renamed with the class).
    bool inScope(String to) => prefix == null
        ? scope?.lookup(to).getter is InterfaceElement
        : unit.directives.whereType<ImportDirective>().any(
            (ImportDirective d) =>
                d.prefix?.name == prefix &&
                d.libraryImport?.importedLibrary?.exportNamespace.get2(to)
                    is InterfaceElement,
          );
    final fits = <MigrationRule>[
      for (final r in rules)
        if (r.to case final to?
            when inScope(to) &&
                (prefix != null || !_hiddenFrom(name.lexeme, to)))
          r,
    ];
    if (fits case [final rule]) {
      _add(
        rule,
        at,
        edits: <MigrationEdit>[
          MigrationEdit(name.offset, name.length, rule.to!),
        ],
      );
      return;
    }
    for (final rule in rules) {
      _add(rule, at);
    }
  }

  /// The members a class declares under an old name of a member of [type],
  /// which it extends, implements or mixes in: renamed with it, since
  /// `dart fix` renames the uses and leaves an implementer's declaration,
  /// which then no longer implements anything.
  void _renameOverrides(NamedType type) {
    final clause = type.parent;
    if (clause is! ExtendsClause &&
        clause is! ImplementsClause &&
        clause is! WithClause) {
      return;
    }
    final declaration = clause?.parent;
    if (declaration is! ClassDeclaration) return;
    final body = declaration.body;
    if (body is! BlockClassBody) return;
    final element = type.element;
    if (element is! InterfaceElement || !_ownedAs(element, null)) return;
    // Each name the class declares, a getter, a method or a field, by its
    // token.
    final names = <(Token, AstNode)>[
      for (final m in body.members)
        ...switch (m) {
          MethodDeclaration(:final name) => <(Token, AstNode)>[(name, m)],
          // A field's variables (a declaration of fields, by its shape).
          _ when m is! ConstructorDeclaration => <(Token, AstNode)>[
            for (final list
                in m.childEntities.whereType<VariableDeclarationList>())
              for (final v in list.variables) (v.name, v),
          ],
          _ => const <(Token, AstNode)>[],
        },
    ];
    final declared = <String>{for (final (n, _) in names) n.lexeme};
    for (final (name, node) in names) {
      for (final rule
          in memberRenames[name.lexeme] ?? const <MigrationRule>[]) {
        final to = rule.to;
        if (to == null ||
            declared.contains(to) ||
            !_isOfRule(element.thisType, rule)) {
          continue;
        }
        _add(
          rule,
          node,
          edits: <MigrationEdit>[
            MigrationEdit(name.offset, name.length, to),
            // A field's `this.x` in the class's constructors goes with it.
            if (node is VariableDeclaration)
              for (final formal in _fieldFormals(body, name.lexeme))
                MigrationEdit(formal.offset, formal.length, to),
          ],
        );
        break;
      }
    }
  }

  /// The names of the `this.[field]` parameters of [body]'s constructors.
  static List<Token> _fieldFormals(BlockClassBody body, String field) {
    final found = <FieldFormalParameter>[];
    for (final c in body.members.whereType<ConstructorDeclaration>()) {
      c.parameters.accept(_FieldFormals(found));
    }
    return <Token>[
      for (final f in found)
        if (f.name.lexeme == field) f.name,
    ];
  }

  /// Whether an engine import that brings [to] hides [old] (or [to]): two
  /// classes renamed from one old name (`Pose`, the animation's and the
  /// simulation's), and the file hid the one it did not mean.
  bool _hiddenFrom(String old, String to) {
    for (final d in unit.directives.whereType<ImportDirective>()) {
      final library = d.libraryImport?.importedLibrary;
      final uri = d.uri.stringValue ?? '';
      if (library == null ||
          !uri.startsWith('package:') ||
          !ownedPackage(uri.substring(8).split('/').first) ||
          library.exportNamespace.get2(to) == null) {
        continue;
      }
      final hides = d.combinators.whereType<HideCombinator>().any(
        (HideCombinator c) => c.hiddenNames.any(
          (SimpleIdentifier n) => n.name == old || n.name == to,
        ),
      );
      if (hides) return true;
    }
    return false;
  }

  /// A name that moved to another library, met where the analyzer finds
  /// none: imported from there, under its new name where it has one.
  void _moved(Token name, AstNode at, MigrationRule rule) {
    final to = rule.to ?? name.lexeme;
    _add(
      rule,
      at,
      edits: <MigrationEdit>[
        if (to != name.lexeme) MigrationEdit(name.offset, name.length, to),
        ..._importsFor(rule, <String>{to}),
      ],
    );
  }

  /// A member renamed since the release, met where the analyzer finds
  /// nothing of its old name on its class: the new name.
  void _renameMember(SimpleIdentifier node, List<MigrationRule> rules) {
    for (final rule in rules) {
      final to = rule.to;
      // Or a member of the project's own subtype of the class, whose
      // declaration `_renameOverrides` renamed (a setter's target, which the
      // analyzer leaves unresolved).
      final receiver = _receiverType(node);
      final ofOwnSubtype =
          receiver != null &&
          !_ownedAs(receiver.element, rule) &&
          _isOfRule(receiver, rule);
      if (to == null ||
          !(_isMemberOf(node, rule) ||
              _isFieldOfRecordAlias(node, rule) ||
              ofOwnSubtype)) {
        continue;
      }
      _add(
        rule,
        node,
        edits: <MigrationEdit>[MigrationEdit(node.offset, node.length, to)],
      );
      return;
    }
  }

  /// A use of the project's own member that overrides a renamed one (a
  /// fake's `grounded`, which [_renameOverrides] renames to `isGrounded`):
  /// renamed with its declaration, in the same pass.
  void _renameOverridingUse(SimpleIdentifier node, List<MigrationRule> rules) {
    // A named argument for a `this.x` parameter names the field.
    final element = switch (node.element) {
      final FieldFormalParameterElement formal => formal.field,
      final other => other,
    };
    final owner = element?.enclosingElement;
    if (owner is! InterfaceElement || _ownedAs(owner, null)) return;
    for (final rule in rules) {
      final to = rule.to;
      if (to == null ||
          !_isOfRule(owner.thisType, rule) ||
          owner.getGetter(to) != null ||
          owner.getMethod(to) != null) {
        continue;
      }
      _add(
        rule,
        node,
        edits: <MigrationEdit>[MigrationEdit(node.offset, node.length, to)],
      );
      return;
    }
  }

  /// A named argument for a `this.x` parameter of the project's own class
  /// whose field `x` overrides a renamed member: renamed with the field.
  void _renameOverridingArguments(ArgumentList node) {
    for (final a in node.arguments) {
      if (a is! NamedArgument) continue;
      final parameter = a.correspondingParameter;
      if (parameter is! FieldFormalParameterElement) continue;
      final owner = parameter.field?.enclosingElement;
      if (owner is! InterfaceElement || _ownedAs(owner, null)) continue;
      for (final rule
          in memberRenames[a.name.lexeme] ?? const <MigrationRule>[]) {
        final to = rule.to;
        if (to == null || !_isOfRule(owner.thisType, rule)) continue;
        _add(
          rule,
          a,
          edits: <MigrationEdit>[
            MigrationEdit(a.name.offset, a.name.length, to),
          ],
        );
        break;
      }
    }
  }

  /// Whether [node] reads a field of a record typedef named as [rule]'s
  /// type (`ModelCredit`, a record whose `licence` is `license`).
  bool _isFieldOfRecordAlias(SimpleIdentifier node, MigrationRule rule) {
    final target = switch (node.parent) {
      PrefixedIdentifier(:final prefix, :final identifier)
          when identifier == node =>
        prefix,
      PropertyAccess(:final realTarget, :final propertyName)
          when propertyName == node =>
        realTarget,
      _ => null,
    };
    final type = target?.staticType;
    return type is RecordType && _named(type.alias?.element.name, rule);
  }

  /// The labels of [node], a record literal built where a record typedef
  /// is expected, that a member rename of that typedef renamed.
  void _renameRecordLabels(RecordLiteral node, RecordType expected) {
    final alias = expected.alias?.element.name;
    if (alias == null) return;
    for (final (label, at) in _labelsOf(node)) {
      for (final rule in memberRenames[label] ?? const <MigrationRule>[]) {
        final to = rule.to;
        if (to == null || !_named(alias, rule)) continue;
        _add(
          rule,
          node,
          edits: <MigrationEdit>[MigrationEdit(at, label.length, to)],
        );
        break;
      }
    }
  }

  /// Each named field's label of [node] with its offset: an identifier
  /// right after the opening parenthesis or a comma at the literal's own
  /// depth, followed by a colon.
  static List<(String, int)> _labelsOf(RecordLiteral node) {
    final labels = <(String, int)>[];
    var depth = 0;
    Token? previous;
    for (
      Token? t = node.leftParenthesis;
      t != null && t != node.rightParenthesis.next;
      t = t.next
    ) {
      final type = t.type;
      if (type == TokenType.OPEN_PAREN ||
          type == TokenType.OPEN_SQUARE_BRACKET ||
          type == TokenType.OPEN_CURLY_BRACKET) {
        depth++;
      } else if (type == TokenType.CLOSE_PAREN ||
          type == TokenType.CLOSE_SQUARE_BRACKET ||
          type == TokenType.CLOSE_CURLY_BRACKET) {
        depth--;
      } else if (depth == 1 &&
          t.isIdentifier &&
          t.next?.type == TokenType.COLON &&
          (previous == node.leftParenthesis ||
              previous?.type == TokenType.COMMA)) {
        labels.add((t.lexeme, t.offset));
      }
      previous = t;
    }
    return labels;
  }

  // ------------------------------------------------------------ argument

  @override
  void visitArgumentList(ArgumentList node) {
    _manualArguments(node);
    if (records.isNotEmpty) {
      for (final argument in node.arguments) {
        _recordShapeMeetsClass(
          argument.argumentExpression,
          argument.correspondingParameter?.type,
        );
      }
    }
    if (memberRenames.isNotEmpty) _renameOverridingArguments(node);
    if (valueConversions.isNotEmpty) _convertValues(node);
    if (arguments.isNotEmpty) {
      for (final argument in node.arguments) {
        final name = switch (argument) {
          NamedArgument(:final name) => name.lexeme,
          _ => argument.correspondingParameter?.name,
        };
        for (final rule in arguments[name] ?? const <MigrationRule>[]) {
          if (_invokes(node, rule)) _argument(argument, rule);
        }
      }
    }
    super.visitArgumentList(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (arguments.isNotEmpty && node.operator.type == TokenType.EQ) {
      final (
        SimpleIdentifier? field,
        DartType? on,
      ) = switch (node.leftHandSide) {
        PropertyAccess(:final propertyName, :final realTarget) => (
          propertyName,
          realTarget.staticType,
        ),
        PrefixedIdentifier(:final identifier, :final prefix) => (
          identifier,
          prefix.staticType,
        ),
        // A field of the class the code is in, or of what it mixes in.
        final SimpleIdentifier name
            when node.writeElement?.enclosingElement is InterfaceElement =>
          (name, _enclosingThis(name)),
        _ => (null, null),
      };
      if (field != null && on is InterfaceType) {
        for (final rule in arguments[field.name] ?? const <MigrationRule>[]) {
          final aboutAField =
              rule.member == null || rule.members.contains(rule.member);
          if (aboutAField &&
              _isOfRule(on, rule) &&
              _ownedAs(on.element, rule)) {
            _assigned(node, field, rule);
          }
        }
      }
    }
    super.visitAssignmentExpression(node);
  }

  /// Whether [list] is the arguments of a call [rule] is about: a creation
  /// of [MigrationRule.type] or a subclass, a method of it — only the one
  /// named [MigrationRule.member] when that is no parameter it rewrites —
  /// or the top-level function of that name.
  bool _invokes(ArgumentList list, MigrationRule rule) {
    final member = rule.members.contains(rule.member) ? null : rule.member;
    switch (list.parent) {
      case InstanceCreationExpression(:final constructorName):
        final element = constructorName.type.element;
        return element is InterfaceElement &&
            _ownedAs(element, rule) &&
            _isOfRule(element.thisType, rule) &&
            (member == null ||
                member == (constructorName.name?.name ?? rule.type) ||
                member == constructorName.name?.name);
      case MethodInvocation(:final methodName, :final realTarget):
        final element = methodName.element;
        final enclosing = element?.enclosingElement;
        if (enclosing is LibraryElement) {
          return rule.member == null &&
              methodName.name == rule.type &&
              _ownedAs(element, rule);
        }
        if (member != null && methodName.name != member) return false;
        final on = enclosing is InterfaceElement
            ? enclosing.thisType
            : _classNamed(methodName) ??
                  switch (realTarget?.staticType ??
                      _enclosingThis(methodName)) {
                    final InterfaceType type => type,
                    _ => null,
                  };
        return on != null && _isOfRule(on, rule) && _ownedAs(on.element, rule);
    }
    return false;
  }

  /// [argument] renamed and its value rewritten as [rule] says, when the
  /// value is of a type the rule rewrites.
  void _argument(Argument argument, MigrationRule rule) {
    final value = argument.argumentExpression;
    if (_fitsAlready(argument, rule)) return;
    final values = _valuesOfOldType(value, rule);
    if (values.isEmpty) return;
    final edits = <MigrationEdit>[
      if ((rule.to, argument) case (final to?, NamedArgument(:final name)))
        MigrationEdit(name.offset, name.length, to),
    ];
    if (rule.template case final template?) {
      for (final v in values) {
        final text = _valueText(template, v);
        if (text == null) {
          _add(rule, v);
          return;
        }
        edits.add(MigrationEdit(v.offset, v.length, text));
      }
      edits.addAll(_importsFor(rule));
    }
    if (edits.isNotEmpty) _add(rule, argument, edits: edits);
  }

  /// Whether [argument] is already what [rule] makes of it: a rule that
  /// names no old [MigrationRule.types] and keeps the parameter's name
  /// (`onDressed: f` wrapped into `(dressed) => (f)(…)`, `frameWorkBudget:
  /// 2000` into a `Duration`) matches its own result again, and the next
  /// pass of `migrate` wrapped it once more. A value the parameter takes as
  /// it stands is left alone.
  bool _fitsAlready(Argument argument, MigrationRule rule) {
    if (rule.types.isNotEmpty || rule.to != null) return false;
    final given = argument.argumentExpression.staticType;
    final wanted = argument.correspondingParameter?.type;
    final typeSystem = unit.declaredFragment?.element.library.typeSystem;
    if (given == null || wanted == null || typeSystem == null) return false;
    if (given is DynamicType || given is InvalidType) return false;
    // A closure whose parameters name no type takes them from the
    // parameter as it is now, and so fits whatever its body was written
    // for (`(frames) => step(frames)` handed a `PartyStep`): only the
    // rule's own result is taken for one that fits.
    final value = argument.argumentExpression;
    final template = rule.template;
    if (value is FunctionExpression &&
        template != null &&
        template.contains('{value}') &&
        (value.parameters?.parameters.any(
              (FormalParameter p) => !p.isExplicitlyTyped,
            ) ??
            false)) {
      return _madeBy(template, _text(value));
    }
    return typeSystem.isAssignableTo(given, wanted);
  }

  /// Whether [text] is what [template] writes around some value, spaces
  /// aside.
  static bool _madeBy(String template, String text) {
    String bare(String s) => s.replaceAll(RegExp(r'\s+'), '');
    final pattern = bare(template)
        .split('{value}')
        .map(RegExp.escape)
        .join(r'[\s\S]*');
    return RegExp('^$pattern\$').hasMatch(bare(text));
  }

  /// The parts of [value] [rule] rewrites: [value] itself when it is of an
  /// old type, or the branches of a `??` or a `?:` that are, where the
  /// others are of the new type already (`old?.glow ?? Vector4(…)`).
  List<Expression> _valuesOfOldType(Expression value, MigrationRule rule) {
    if (_typeFits(value, rule)) return <Expression>[value];
    if (rule.types.isEmpty) return const <Expression>[];
    return switch (value) {
      BinaryExpression(:final operator, :final leftOperand, :final rightOperand)
          when operator.type == TokenType.QUESTION_QUESTION =>
        <Expression>[
          ..._valuesOfOldType(leftOperand, rule),
          ..._valuesOfOldType(rightOperand, rule),
        ],
      ConditionalExpression(:final thenExpression, :final elseExpression) =>
        <Expression>[
          ..._valuesOfOldType(thenExpression, rule),
          ..._valuesOfOldType(elseExpression, rule),
        ],
      ParenthesizedExpression(:final expression) => _valuesOfOldType(
        expression,
        rule,
      ),
      _ => const <Expression>[],
    };
  }

  /// `x.field = value` with [field] renamed and the value rewritten.
  void _assigned(
    AssignmentExpression node,
    SimpleIdentifier field,
    MigrationRule rule,
  ) {
    final value = node.rightHandSide;
    final values = _valuesOfOldType(value, rule);
    if (values.isEmpty) return;
    final edits = <MigrationEdit>[
      if (rule.to case final to?) MigrationEdit(field.offset, field.length, to),
    ];
    if (rule.template case final template?) {
      for (final v in values) {
        final text = _valueText(template, v);
        if (text == null) {
          _add(rule, v);
          return;
        }
        edits.add(MigrationEdit(v.offset, v.length, text));
      }
      edits.addAll(_importsFor(rule));
    }
    if (edits.isNotEmpty) _add(rule, node, edits: edits);
  }

  /// A read of a field [rules] retyped whose value is then used as the old
  /// type — `lamp.glow.x`, `view.clearColor.setValues(…)` — which no
  /// rewrite of a value reaches: a TODO.
  void _readOfOldType(SimpleIdentifier node, List<MigrationRule> rules) {
    final AstNode whole = switch (node.parent) {
      final PrefixedIdentifier p when p.identifier == node => p,
      final PropertyAccess p when p.propertyName == node => p,
      _ => node,
    };
    final outer = whole.parent;
    final used = switch (outer) {
      PropertyAccess(:final target) ||
      MethodInvocation(:final target) => target == whole,
      PrefixedIdentifier(:final prefix) => prefix == whole,
      _ => false,
    };
    if (!used) return;
    // `.x` of the old type, which the new one names otherwise: renamed
    // where the analyzer finds no such member on the new type.
    final SimpleIdentifier? read = switch (outer) {
      PropertyAccess(:final propertyName) => propertyName,
      PrefixedIdentifier(:final identifier) => identifier,
      _ => null,
    };
    for (final rule in rules) {
      if (rule.types.isEmpty || !_isMemberOf(node, rule)) continue;
      if (read != null && read.element == null) {
        if (rule.fields[read.name] case final renamed?) {
          _add(
            rule,
            read,
            edits: <MigrationEdit>[
              MigrationEdit(read.offset, read.length, renamed),
            ],
          );
          continue;
        }
      }
      _add(rule, node);
    }
  }

  /// Whether every argument of [arguments] has a parameter of the resolved
  /// call and a type that parameter takes: the call compiles as it is.
  bool _fitsItsParameters(ArgumentList arguments) {
    final typeSystem = unit.declaredFragment?.element.library.typeSystem;
    if (typeSystem == null || arguments.arguments.isEmpty) return false;
    return arguments.arguments.every(
      (Argument a) => switch ((
        a.argumentExpression.staticType,
        a.correspondingParameter?.type,
      )) {
        (final DartType given, final DartType wanted) =>
          given is! InvalidType &&
              given is! DynamicType &&
              typeSystem.isAssignableTo(given, wanted),
        _ => false,
      },
    );
  }

  /// Whether [value] is of a type [rule] rewrites.
  static bool _typeFits(Expression value, MigrationRule rule) {
    if (rule.types.isEmpty) return true;
    final type = value.staticType;
    return type is InterfaceType &&
        rule.types.any((String t) => _isOrExtends(type, t));
  }

  /// The number [value] is written as (`0.15`, `-2`, `1e-3`), or null where
  /// it is anything but a literal.
  static double? _numberOf(Expression value) => switch (value) {
    IntegerLiteral(:final value?) => value.toDouble(),
    DoubleLiteral(:final value) => value,
    PrefixExpression(operator: Token(type: TokenType.MINUS), :final operand) =>
      switch (_numberOf(operand)) {
        final double n => -n,
        null => null,
      },
    ParenthesizedExpression(:final expression) => _numberOf(expression),
    _ => null,
  };

  /// [template] with [value] in it: `{components}` the components as a
  /// vector's creation lists them (or `v.x, v.y, …` of a name), `{value}`
  /// the value itself, bare where the template hands it on as an argument
  /// and in parentheses where it is an operand. Null where [value] has no
  /// components this can write without evaluating it twice.
  String? _valueText(String template, Expression value) {
    // A colour turned into a vector only to be passed on as one, where the
    // template makes it a colour again with the same numbers: the colour.
    if (template == 'LinearColor({components})' &&
        value is MethodInvocation &&
        (value.methodName.name == 'toVector3' ||
            value.methodName.name == 'toVector4') &&
        value.argumentList.arguments.isEmpty) {
      final target = value.realTarget;
      final type = target?.staticType;
      if (target != null &&
          type is InterfaceType &&
          type.element.name == 'LinearColor') {
        return _text(target);
      }
    }
    final parts = template.contains('{components}') ? _components(value) : '';
    if (parts == null) return null;
    // A number written as such, scaled and rounded by the template
    // (`Duration(microseconds: ({value} * 1e6).round())`): the whole number
    // itself, so the result stays a constant inside a `const` creation,
    // where a method call is refused.
    final number = _numberOf(value);
    final scaled = number == null
        ? template
        : template.replaceAllMapped(
            RegExp(r'\(\{value\} \* (\d+(?:\.\d+)?(?:e\d+)?)\)\.round\(\)'),
            (Match m) => (number * double.parse(m[1]!)).round().toString(),
          );
    final text = scaled.replaceAll('{components}', parts);
    return text.replaceAllMapped('{value}', (Match m) {
      final before = text.substring(0, m.start).trimRight();
      final after = text.substring(m.end).trimLeft();
      final handedOn =
          (before.isEmpty ||
              before.endsWith('(') ||
              before.endsWith(',') ||
              before.endsWith(':') ||
              before.endsWith('[')) &&
          (after.isEmpty ||
              after.startsWith(')') ||
              after.startsWith(',') ||
              after.startsWith(']'));
      return handedOn ? _text(value) : _operand(value);
    });
  }

  /// [value]'s components, comma-separated: a vector made right there
  /// gives its own arguments as written, a name of a vector its fields.
  String? _components(Expression value) {
    if (value
        case InstanceCreationExpression(
          constructorName: ConstructorName(name: null),
          argumentList: ArgumentList(:final arguments),
        )
        when arguments.isNotEmpty &&
            arguments.every((Argument a) => a is! NamedArgument)) {
      return arguments.map(_text).join(', ');
    }
    final type = value.staticType;
    final fields = switch (type is InterfaceType ? type.element.name : null) {
      'Vector2' => const <String>['x', 'y'],
      'Vector3' => const <String>['x', 'y', 'z'],
      'Vector4' => const <String>['x', 'y', 'z', 'w'],
      _ => null,
    };
    if (fields == null || !_isPath(value)) return null;
    final name = _text(value);
    return fields.map((String f) => '$name.$f').join(', ');
  }

  /// Whether [e] is a name or a chain of field reads, which reads the same
  /// value however many times it is written.
  static bool _isPath(Expression e) => switch (e) {
    Identifier() || ThisExpression() => true,
    PropertyAccess(:final target?) => _isPath(target),
    _ => false,
  };

  // --------------------------------------------------------- hookContext

  /// `hookContext` rules by the hook's name, for an override and a call.
  final Map<String, List<MigrationRule>> hooks =
      <String, List<MigrationRule>>{};

  /// Where a `hookContext` rule was already carried out. A hook's entry
  /// and its engine implementations' entries (`ModelDecoder.decode`,
  /// `GltfLoader.decode`) match the same call; the first one rewrites it.
  final Set<int> _hooked = <int>{};

  /// An override of a hook that takes one context now: its parameters
  /// become the context, and each one it reads becomes a local read from
  /// the context's field, so the body is left as it was written.
  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    for (final rule in hooks[node.name.lexeme] ?? const <MigrationRule>[]) {
      if (_overridesHook(node, rule)) _hookOverride(node, rule);
    }
    super.visitMethodDeclaration(node);
  }

  /// Whether [node] is an override of [rule]'s hook: a method of a class or
  /// mixin, not the engine's own declaration, under the hook's type.
  bool _overridesHook(MethodDeclaration node, MigrationRule rule) {
    if (node.isStatic || node.isGetter || node.isSetter) return false;
    final enclosing = node.declaredFragment?.element.enclosingElement;
    if (enclosing is! InterfaceElement) return false;
    if (enclosing.name == rule.type && _ownedAs(enclosing, rule)) return false;
    return enclosing.allSupertypes.any(
      (InterfaceType s) =>
          s.element.name == rule.type && _ownedAs(s.element, rule),
    );
  }

  /// The name the hook's declaration gives its one parameter now: what an
  /// override names it too.
  String? _hookParameterName(MethodDeclaration node, MigrationRule rule) {
    final enclosing = node.declaredFragment?.element.enclosingElement;
    if (enclosing is! InterfaceElement) return null;
    for (final s in enclosing.allSupertypes) {
      if (s.element.name != rule.type) continue;
      final method = s.element.getMethod(node.name.lexeme);
      if (method?.formalParameters case [final only]) return only.name;
    }
    return null;
  }

  void _hookOverride(MethodDeclaration node, MigrationRule rule) {
    final parameters = node.parameters;
    if (parameters == null || !_hooked.add(parameters.offset)) return;
    final list = parameters.parameters;
    // Already one parameter of the context's type: migrated.
    if (list.length == 1 &&
        _textOrNull(list.single.type)?.startsWith(rule.options!) == true) {
      return;
    }
    final reads = <(String, String)>[];
    var position = 0;
    for (final p in list) {
      final name = p.name?.lexeme;
      final key = p.isNamed ? name : '${position++}';
      final field = rule.fields[key];
      if (name == null || field == null) {
        // A parameter the table does not know: a person's to place.
        _add(rule, node.name.isSynthetic ? node : parameters);
        return;
      }
      reads.add((name, field));
    }
    final body = node.body;
    final bodyText = _text(body);
    final taken = <String>{
      for (final (name, _) in reads) name,
      ...RegExp(r'[A-Za-z_$][\w$]*')
          .allMatches(bodyText)
          .map((Match m) => m.group(0)!),
    };
    // The hook's own name for its context first, so the override does not
    // rename the parameter it overrides.
    final context = <String>[
      ?_hookParameterName(node, rule),
      'context',
      'hookContext',
      'given',
    ].firstWhere((String n) => !taken.contains(n));
    // A `$` before the name is an interpolation (`'$name.f3d'`), a use like
    // any other; a `.` before it is another object's member.
    final used = <(String, String)>[
      for (final (name, field) in reads)
        if (RegExp('(?<![\\w.])${RegExp.escape(name)}(?![\\w\$])')
            .hasMatch(bodyText))
          (name, field),
    ];
    final indent = '${_indentOf(node.offset)}  ';
    final lets = <String>[
      for (final (name, field) in used)
        '${indent}final $name = $context.$field;',
    ];
    final edits = <MigrationEdit>[
      MigrationEdit(
        parameters.offset,
        parameters.length,
        '(${rule.options} $context)',
      ),
    ];
    switch (body) {
      case BlockFunctionBody(:final block) when lets.isNotEmpty:
        edits.add(
          MigrationEdit(block.leftBracket.end, 0, '\n${lets.join('\n')}'),
        );
      case ExpressionFunctionBody(:final expression) when lets.isNotEmpty:
        final returns = node.returnType?.toSource() != 'void';
        final statement = returns
            ? 'return ${_text(expression)};'
            : '${_text(expression)};';
        final outer = _indentOf(node.offset);
        edits.add(
          MigrationEdit(
            body.offset,
            body.length,
            '{\n${lets.join('\n')}\n$indent$statement\n$outer}',
          ),
        );
      default:
        break;
    }
    _add(
      rule,
      parameters,
      edits: <MigrationEdit>[
        ...edits,
        ..._importsFor(rule, <String>{?rule.options}),
      ],
    );
  }

  /// Whether [node], the name of a call, calls [rule]'s hook: on a receiver
  /// (or in a class) of the hook's type or one under it, an override of a
  /// project's own included, which is where the other checks look away.
  bool _callsHook(SimpleIdentifier node, MigrationRule rule) {
    final receiver = _receiverType(node);
    if (receiver == null) return false;
    if (receiver.element.name == rule.type) {
      return _ownedAs(receiver.element, rule);
    }
    return receiver.allSupertypes.any(
      (InterfaceType s) =>
          s.element.name == rule.type && _ownedAs(s.element, rule),
    );
  }

  /// A call of a hook that takes one context now: its arguments become the
  /// context's, each named by the field [MigrationRule.fields] maps it to.
  ///
  /// A hook that took nothing (its entry maps no fields) is called with
  /// nothing: the call is handed a context asking for nothing,
  /// `const Context()`, which is what it read before.
  void _hookCall(ArgumentList arguments, MigrationRule rule) {
    final all = arguments.arguments;
    if (all.isEmpty && rule.fields.isEmpty) {
      if (!_hooked.add(arguments.offset)) return;
      _add(
        rule,
        arguments,
        edits: <MigrationEdit>[
          MigrationEdit(
            arguments.leftParenthesis.end,
            0,
            'const ${rule.options}()',
          ),
          ..._importsFor(rule, <String>{?rule.options}),
        ],
      );
      return;
    }
    if (all.isEmpty || !_hooked.add(arguments.offset)) return;
    // Already one argument building the context: migrated.
    if (all.length == 1 && _text(all.single).startsWith('${rule.options}(')) {
      return;
    }
    final named = <String>[];
    var position = 0;
    for (final a in all) {
      final key = a is NamedArgument ? a.name.lexeme : '${position++}';
      final field = rule.fields[key];
      if (field == null) {
        _add(rule, a);
        return;
      }
      final value = a is NamedArgument ? _text(a.argumentExpression) : _text(a);
      named.add('$field: $value');
    }
    _add(
      rule,
      all.first,
      edits: <MigrationEdit>[
        MigrationEdit(
          all.first.offset,
          all.last.end - all.first.offset,
          '${rule.options}(${named.join(', ')})',
        ),
        ..._importsFor(rule, <String>{?rule.options}),
      ],
    );
  }

  // ---------------------------------------------------------------- text

  String? _textOrNull(AstNode? node) => node == null ? null : _text(node);

  /// Where the line holding [offset] starts; the first line has nothing
  /// before it to search.
  int _lineStart(int offset) =>
      offset == 0 ? 0 : source.lastIndexOf('\n', offset - 1) + 1;

  /// The whitespace the line holding [offset] starts with.
  String _indentOf(int offset) =>
      RegExp(r'^[ \t]*')
          .stringMatch(source.substring(_lineStart(offset), offset))!;

  /// [text]'s lines after its first, moved right by [by].
  static String _reindent(String text, String by) =>
      text.replaceAll('\n', '\n$by');

  String _todoText(MigrationRule rule) =>
      '// TODO(flutter3d-1.0): ${rule.message} See ${rule.link}';
}

/// Calls [found] with each read of [element] under the node it visits.
final class _ReadsOf extends RecursiveAstVisitor<void> {
  _ReadsOf(this.element, this.found);
  final Element element;
  final void Function(SimpleIdentifier read) found;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element == element && !node.inDeclarationContext()) found(node);
  }
}

/// Collects the `this.x` parameters under the node it visits, whether or
/// not they carry a default.
final class _FieldFormals extends RecursiveAstVisitor<void> {
  _FieldFormals(this.found);
  final List<FieldFormalParameter> found;

  @override
  void visitFieldFormalParameter(FieldFormalParameter node) {
    found.add(node);
    super.visitFieldFormalParameter(node);
  }
}
