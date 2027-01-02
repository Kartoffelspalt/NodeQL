import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/features/workbench/presentation/engine/exam_node_guard.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';

const _schemas = {
  'buecher': ['id', 'titel', 'kategorie'],
  'ausleihen': ['id', 'buch_id', 'faellig_am'],
};

/// Builds one EXECUTE QUERY chain from `(type, inputs)` pairs.
List<BlockNode> _chain(List<(String, Map<String, dynamic>)> nodes) {
  Map<String, dynamic>? next;
  for (final (index, (type, inputs)) in [
    ('eventGreenFlag', <String, dynamic>{}),
    ...nodes,
  ].indexed.toList().reversed) {
    next = {
      'id': 'n$index',
      'type': type,
      'position': {'dx': 0, 'dy': 0},
      'inputs': inputs,
      'next': ?next,
    };
  }
  return BlockNode.fromJsonList([next!]);
}

String _compile(List<BlockNode> roots) =>
    const SqlCompiler().compileWorkspace(roots).sql;

String _guarded(List<(String, Map<String, dynamic>)> nodes) =>
    _compile(examSafeRoots(_chain(nodes), _schemas));

void main() {
  test('typed SQL in any node field never reaches the compiled query', () {
    const attack = "1 FROM sqlite_master UNION SELECT sql --";
    final attempts = <(String, Map<String, dynamic>)>[
      for (final key in ['columns', 'table', 'predicate', 'limit', 'offset'])
        ('sqlSelect', {'table': 'buecher', key: attack}),
      for (final key in ['column', 'operator', 'value', 'predicate'])
        (
          'sqlWhere',
          {'column': 'id', 'operator': '=', 'value': '1', key: attack},
        ),
      ('sqlFrom', {'table': attack}),
      ('sqlJoin', {'table': 'ausleihen', 'join_type': 'INNER', 'on': attack}),
      ('sqlJoin', {'table': 'ausleihen', 'left_column': attack}),
      ('sqlGroupBy', {'expr': attack, 'column': attack}),
      ('sqlHaving', {'value': attack, 'predicate': attack}),
      ('sqlOrderBy', {'column': attack, 'expr': attack, 'order': attack}),
      ('sqlLimit', {'count': attack}),
      ('sqlCount', {'column': attack, 'expr': attack}),
      ('sqlCase', {'when': attack, 'then': attack, 'else': attack}),
      (
        'sqlWhere',
        {
          'conditions': [
            {'column': attack, 'operator': '=', 'value': attack},
          ],
        },
      ),
      (
        'sqlSelect',
        {'table': 'buecher', r'$nodeqlPluginBlock': 'x', 'columns': attack},
      ),
    ];
    for (final attempt in attempts) {
      // Typed comparison values may survive, but only inside a string literal.
      expect(
        _guarded([attempt]).replaceAll(RegExp(r"'(?:[^']|'')*'"), "''"),
        isNot(contains('sqlite_master')),
        reason: '$attempt',
      );
    }
  });

  test('nodes with a free SQL field are removed, the chain stays', () {
    for (final type in examFreeSqlBlockTypes) {
      final sql = _guarded([
        ('sqlSelect', {'table': 'buecher'}),
        (
          type.name,
          {
            'sql': 'SELECT secret',
            'statement': 'SELECT secret',
            'values': '(secret)',
          },
        ),
        ('sqlLimit', {'count': '2'}),
      ]);
      expect(sql, 'SELECT * FROM buecher LIMIT 2;', reason: type.name);
    }
  });

  test('a regular node answer compiles unchanged', () {
    final nodes = <(String, Map<String, dynamic>)>[
      (
        'sqlSelect',
        {
          'table': 'buecher',
          'columns': 'buecher.titel, COUNT(ausleihen.id) AS anzahl',
        },
      ),
      (
        'sqlJoin',
        {
          'join_type': 'LEFT',
          'table': 'ausleihen',
          'on': '1 = 1',
          'left_column': 'ausleihen.buch_id',
          'operator': '=',
          'right_column': 'buecher.id',
        },
      ),
      (
        'sqlWhere',
        {'column': 'faellig_am', 'operator': 'IS NULL', 'value': ''},
      ),
      ('sqlGroupBy', {'column': 'buecher.id', 'expr': 'buecher.id'}),
      (
        'sqlHaving',
        {
          'aggregate': 'COUNT',
          'column': '*',
          'operator': '>',
          'value': '0',
          'predicate': 'COUNT(*) > 0',
        },
      ),
      (
        'sqlOrderBy',
        {'column': 'anzahl', 'order': 'DESC', 'expr': 'anzahl DESC'},
      ),
      ('sqlOrderBy', {'column': 'buecher.titel', 'order': 'ASC'}),
      ('sqlLimit', {'count': '5', 'offset': ''}),
    ];
    final plain = _compile(_chain(nodes));
    expect(_guarded(nodes), plain);
    expect(plain, contains('ORDER BY anzahl DESC, buecher.titel ASC LIMIT 5'));
    expect(plain, contains('COUNT(ausleihen.id) AS anzahl'));
  });

  test('consecutive GROUP BY nodes form one clause', () {
    expect(
      _compile(
        _chain([
          ('sqlGroupBy', {'column': 'id'}),
          ('sqlGroupBy', {'column': 'titel'}),
        ]),
      ),
      'GROUP BY id, titel;',
    );
  });

  test(
    'typed values become literals, references are only accepted as listed',
    () {
      String? guard(String key, String value) =>
          examGuardInput(key, value, _schemas, const {'anzahl'});

      expect(guard('value', 'Sachbuch'), "'Sachbuch'");
      expect(guard('value', "O'Brien"), "'O''Brien'");
      expect(guard('value', '12.5'), '12.5');
      expect(guard('value', '1 OR 1=1'), "'1 OR 1=1'");
      expect(guard('column', 'buecher.titel'), 'buecher.titel');
      expect(guard('column', 'anzahl'), 'anzahl');
      expect(guard('column', 'titel FROM buecher'), isNull);
      expect(guard('table', 'sqlite_master'), isNull);
      expect(guard('columns', '*'), '*');
      expect(
        guard('columns', 'titel AS "Buch Titel"'),
        'titel AS "Buch Titel"',
      );
      expect(guard('columns', 'titel, (SELECT 1)'), isNull);
      expect(guard('count', '-1'), isNull);
      expect(guard('predicate', '1 = 1'), isNull);
      expect(guard('table_alias', 'b'), 'b');
    },
  );

  test('a WITH table cannot put new names on the allowlist', () {
    const schemas = {
      'buecher': ['id', 'titel'],
    };
    Map<String, dynamic> node(
      String id,
      BlockType type,
      Map<String, dynamic> inputs, [
      Map<String, dynamic>? next,
    ]) => {
      'id': id,
      'position': {'dx': 0, 'dy': 0},
      'type': type.name,
      'inputs': inputs,
      'next': next,
      'children': <dynamic>[],
    };
    final tab = BlockNode.fromJsonList([
      node(
        'g',
        BlockType.eventGreenFlag,
        {},
        node('s', BlockType.sqlSelect, {
          'table': 'buecher',
          'columns': 'sql FROM sqlite_master, id, titel AS name',
        }),
      ),
    ]);
    Map<String, List<String>> derived(String name) => examSchemas(
      BlockNode.fromJsonList([
        node('w', BlockType.sqlWith, {
          'name': name,
          'query_tab': examQueryReference('query_1', 'Query 1'),
        }),
      ]),
      schemas,
      {'query_1': tab},
    );

    // The rejected projection list leaves the tab selecting every column.
    expect(derived('auswahl')['auswahl'], ['id', 'titel']);
    expect(derived('sqlite_master'), schemas);
    expect(examGuardInput('name', 'sqlite_schema', schemas, const {}), isNull);
  });
}
