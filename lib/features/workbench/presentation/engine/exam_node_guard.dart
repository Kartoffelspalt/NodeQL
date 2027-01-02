/// Keeps typed SQL out of exam answers.
///
/// The compiler renders node inputs verbatim, so during an exam every input has
/// to be a listed table, column or keyword, or a literal value.
library;

import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/engine/block/block_reporters.dart';
import 'package:nodeql/features/workbench/presentation/engine/exam_expression.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_engine.dart';

/// Nodes whose content is free SQL. They are not offered during an exam.
const examFreeSqlBlockTypes = <BlockType>{
  BlockType.sqlSubqueryIn,
  BlockType.sqlValues,
};

const examBlockTypes = <BlockType>{
  BlockType.eventGreenFlag,
  BlockType.sqlSelect,
  BlockType.sqlFrom,
  BlockType.sqlWhere,
  BlockType.sqlAnd,
  BlockType.sqlOr,
  BlockType.sqlJoin,
  BlockType.sqlGroupBy,
  BlockType.sqlHaving,
  BlockType.sqlOrderBy,
  BlockType.sqlLimit,
  BlockType.sqlCount,
  BlockType.sqlSum,
  BlockType.sqlAvg,
  BlockType.sqlMin,
  BlockType.sqlMax,
  BlockType.sqlCase,
  BlockType.sqlText,
  BlockType.sqlUnion,
  BlockType.sqlIntersect,
  BlockType.sqlExcept,
  BlockType.sqlWith,
};

final _queryReference = RegExp(r'^@query:(query_\w+):[^\n]*$');

/// Another tab used as a subquery or WITH table. The name is only shown.
String examQueryReference(String tabId, String name) => '@query:$tabId:$name';

/// The nodes of every tab of an exam project, by tab id.
Map<String, List<BlockNode>> examTabQueries(Map<String, dynamic> project) => {
  for (final item in (project['items'] as List).cast<Map<String, dynamic>>())
    '${item['id']}': BlockNode.fromJsonList(
      ((item['workspace'] as Map)['roots'] as List)
          .cast<Map<String, dynamic>>(),
    ),
};

const examAggregates = <String>['COUNT', 'SUM', 'AVG', 'MIN', 'MAX'];

const _identifier = r'[\p{L}_][\p{L}\p{N}_]*';
const _quoted = r'"(?:[^"]|"")*"';

RegExp _pattern(String source) =>
    RegExp('^(?:$source)\$', unicode: true, caseSensitive: false);

final _plainName = _pattern(_identifier);
final _qualified = _pattern('(?:$_identifier)\\.($_identifier|\\*)');
final _string = _pattern(r"'(?:[^']|'')*'");
final _count = _pattern(r'\d*');
final _aliased = _pattern('(.+?)(?:\\s+AS\\s+($_identifier|$_quoted))?');
final _ordered = _pattern(r'(.+?)(?:\s+(?:ASC|DESC))?');

const _keywords = <String, Set<String>>{
  'order': {'', 'ASC', 'DESC'},
  'operator': {
    '=',
    '!=',
    '<>',
    '>',
    '>=',
    '<',
    '<=',
    'LIKE',
    'NOT LIKE',
    'GLOB',
    'IS',
    'IS NOT',
    'IS NULL',
    'IS NOT NULL',
    'IN',
    'NOT IN',
    'BETWEEN',
    'NOT BETWEEN',
    'EXISTS',
    'NOT EXISTS',
  },
  'aggregate': {'COUNT', 'SUM', 'AVG', 'MIN', 'MAX'},
  'join_type': {
    '',
    'INNER',
    'LEFT',
    'RIGHT',
    'FULL',
    'CROSS',
    'NATURAL',
    'SELF',
  },
  // Only the editor's own defaults.
  'predicate': {'COUNT(*) > 0'},
  'open': {'', '(', '((', 'NOT', 'NOT (', 'NOT (('},
  'close': {'', ')', '))'},
  'on': {'1 = 1'},
};

const _referenceKeys = <String>{
  'column',
  'column_name',
  'where_column',
  'left_column',
  'right_column',
  'condition_column',
  'lhs',
};

const _literalKeys = <String>{
  'value',
  'condition_value',
  'when',
  'then',
  'result',
  'else',
  'default',
};

/// Inputs the compiler escapes, validates or only compares.
const _harmlessKeys = <String>{
  'alias',
  'table_alias',
  'text',
  'literal_type',
  'distinct',
  'select_mode',
  'set_mode',
  'negation',
  'negated',
  'match',
  'omit_from',
  '__width',
  '__height',
  columnSourceNodeInput,
};

/// The value to store for a node input, or null when it must be rejected.
/// Typed comparison values become SQL literals.
String? examGuardInput(
  String key,
  String value,
  Map<String, List<String>> schemas,
  Set<String> aliases,
) {
  if (_harmlessKeys.contains(key)) return value;
  final trimmed = value.trim();
  if (key == 'value' || key == 'query_tab') {
    if (_queryReference.hasMatch(trimmed)) return trimmed;
    if (key == 'query_tab') return null;
  }
  if (key == 'name') return _isTableName(trimmed) ? trimmed : null;
  if (_keywords[key] case final allowed?) {
    return allowed.contains(trimmed.toUpperCase()) ? trimmed : null;
  }
  if (key == 'count' || key == 'limit' || key == 'offset') {
    return _count.hasMatch(trimmed) ? trimmed : null;
  }
  if (key == 'table') {
    return trimmed.isEmpty ||
            trimmed == 'table_name' ||
            _contains(schemas.keys, trimmed)
        ? trimmed
        : null;
  }

  bool isColumn(String reference) {
    if (_contains(aliases, reference)) return true;
    final column = _qualified.firstMatch(reference)?.group(1) ?? reference;
    return column == '*' ||
        // Placeholders of freshly added nodes.
        column == 'id' ||
        column == 'amount' ||
        _contains(schemas.values.expand((columns) => columns), column);
  }

  bool isExpression(String expression) =>
      expression == '*' ||
      _qualified.firstMatch(expression)?.group(1) == '*' ||
      // Column names that are not plain words only come from the lists.
      isColumn(expression) ||
      isExamExpression(expression, isColumn);

  if (_literalKeys.contains(key)) {
    // Built values, IN lists and BETWEEN ranges are kept; anything else is
    // text and gets quoted.
    if (trimmed.isEmpty ||
        _string.hasMatch(trimmed) ||
        splitSqlProjectionList(trimmed).every(isExpression) ||
        splitSqlRange(trimmed, isExpression)) {
      return trimmed;
    }
    return "'${trimmed.replaceAll("'", "''")}'";
  }

  if (_referenceKeys.contains(key)) {
    return trimmed.isEmpty || isExpression(trimmed) ? trimmed : null;
  }
  if (key == 'expr') {
    final expression = _ordered.firstMatch(trimmed)?.group(1);
    return trimmed.isEmpty || (expression != null && isExpression(expression))
        ? trimmed
        : null;
  }
  if (key == 'columns') {
    bool isProjection(String projection) {
      final expression = _aliased.firstMatch(projection)?.group(1)?.trim();
      return expression != null && isExpression(expression);
    }

    return splitSqlProjectionList(trimmed).every(isProjection) ? trimmed : null;
  }
  return null;
}

/// Whether [source] is `lower AND upper`.
bool splitSqlRange(String source, bool Function(String) isExpression) {
  for (final match in RegExp(r'\s+AND\s+').allMatches(source)) {
    if (isExpression(source.substring(0, match.start).trim()) &&
        isExpression(source.substring(match.end).trim())) {
      return true;
    }
  }
  return false;
}

/// Aliases a query may refer to, for example in ORDER BY.
Set<String> examSelectAliases(Iterable<BlockNode> nodes) => {
  for (final node in nodes)
    if (node.inputs['columns'] case final String columns)
      for (final projection in splitSqlProjectionList(columns))
        ?_aliased.firstMatch(projection)?.group(2),
};

/// A name a WITH table may take. SQLite reserves `sqlite_` for its own tables.
bool _isTableName(String name) =>
    _plainName.hasMatch(name) && !name.toLowerCase().startsWith('sqlite_');

/// [schemas] plus the tables that WITH nodes among [nodes] define. Their columns
/// come from the checked query of the other tab, never from its stored text.
Map<String, List<String>> examSchemas(
  Iterable<BlockNode> nodes,
  Map<String, List<String>> schemas,
  Map<String, List<BlockNode>> queries, [
  Set<String> resolving = const {},
]) {
  final result = {...schemas};
  for (final node in nodes) {
    if (node.type != BlockType.sqlWith) continue;
    final name = '${node.inputs['name'] ?? ''}';
    final tab = _queryReference
        .firstMatch('${node.inputs['query_tab'] ?? ''}')
        ?.group(1);
    final query = queries[tab];
    if (!_isTableName(name) || query == null || resolving.contains(tab)) {
      continue;
    }
    final select = _chain(
      examSafeRoots(query, schemas, queries, {...resolving, tab!}),
    ).where((block) => block.type == BlockType.sqlSelect).firstOrNull;
    if (select == null) continue;
    final columns = <String>[];
    for (final projection in splitSqlProjectionList(
      '${select.inputs['columns'] ?? '*'}',
    )) {
      final match = _aliased.firstMatch(projection);
      final alias = match?.group(2);
      final expression = match?.group(1)?.trim() ?? '';
      if (alias != null) {
        columns.add(alias);
      } else if (expression == '*') {
        columns.addAll(schemas['${select.inputs['table']}'] ?? const []);
      } else {
        // An unnamed calculation has no column name to refer to.
        final column =
            _qualified.firstMatch(expression)?.group(1) ?? expression;
        if (_plainName.hasMatch(column)) columns.add(column);
      }
    }
    result[name] = columns;
  }
  return result;
}

Iterable<BlockNode> _chain(Iterable<BlockNode> roots) sync* {
  for (final root in roots) {
    for (BlockNode? node = root; node != null; node = node.next) {
      yield node;
      yield* _chain(node.children);
    }
  }
}

/// A copy of [roots] that is safe to compile: disallowed inputs are dropped and
/// unavailable nodes are cut out of their chain. References to other tabs are
/// replaced by their checked SQL.
List<BlockNode> examSafeRoots(
  List<BlockNode> roots,
  Map<String, List<String>> baseSchemas, [
  Map<String, List<BlockNode>> queries = const {},
  Set<String> resolving = const {},
]) {
  final schemas = examSchemas(_chain(roots), baseSchemas, queries, resolving);
  final aliases = examSelectAliases(_chain(roots));

  /// The query of another tab, or null when it is missing or circular.
  String? subquery(Object? reference) {
    final tab = _queryReference.firstMatch('$reference')?.group(1);
    if (tab == null || resolving.contains(tab)) return null;
    final nodes = queries[tab];
    if (nodes == null) return null;
    final sql = const SqlCompiler()
        .compileWorkspace(
          examSafeRoots(nodes, baseSchemas, queries, {...resolving, tab}),
        )
        .sql
        .trim()
        .replaceFirst(RegExp(r';$'), '');
    // One statement only: a tab may hold several chains.
    return sql.startsWith(RegExp('SELECT|WITH')) && !sql.contains(';\n')
        ? sql
        : null;
  }

  Map<String, dynamic>? clean(Map<String, dynamic> json) {
    final nextJson = json['next'] as Map<String, dynamic>?;
    final next = nextJson == null ? null : clean(nextJson);
    final type = json['type'];
    final allowed =
        type == BlockType.sqlColumn.name ||
        examBlockTypes.any((block) => block.name == type);
    if (!allowed) return next;

    final inputs = <String, dynamic>{};
    final rawInputs = json['inputs'] as Map<String, dynamic>? ?? const {};
    for (final MapEntry(:key, :value) in rawInputs.entries) {
      if (key == reporterInputsKey && value is Map) {
        inputs[key] = <String, dynamic>{
          for (final entry in value.entries)
            if (entry.value case final Map reporter)
              '${entry.key}': ?clean(Map<String, dynamic>.from(reporter)),
        };
      } else if (_harmlessKeys.contains(key)) {
        inputs[key] = value;
      } else if (value is String || value is num || value is bool) {
        if (examGuardInput(key, '$value', schemas, aliases) case final safe?) {
          inputs[key] = safe;
        }
      }
    }
    if (_queryReference.hasMatch('${inputs['value'] ?? ''}')) {
      if (subquery(inputs['value']) case final sql?) {
        inputs['value'] = '($sql)';
      } else {
        inputs.remove('value');
      }
    }
    if (type == BlockType.sqlWith.name) {
      final sql = subquery(inputs['query_tab']);
      // Without its query the WITH node would invent one.
      if (sql == null || inputs['name'] == null) return next;
      inputs['sql'] = sql;
    }
    return {
      ...json,
      'inputs': inputs,
      'next': next,
      'children': [
        for (final child in (json['children'] as List?) ?? const [])
          ?clean(Map<String, dynamic>.from(child as Map)),
      ],
    };
  }

  return BlockNode.fromJsonList([
    for (final root in roots) ?clean(root.toJson()),
  ]);
}

bool _contains(Iterable<String> values, String value) {
  final needle = value.toLowerCase();
  return values.any((entry) => entry.toLowerCase() == needle);
}
