import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_file_access.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_runtime.dart';
import 'package:sqlite3/sqlite3.dart';

SqlCompileResult _compile(String type, Map<String, dynamic> inputs) {
  const position = {'dx': 0, 'dy': 0};
  return SqlCompiler().compileWorkspace([
    BlockNode.fromJson({
      'id': 'r',
      'type': 'eventGreenFlag',
      'position': position,
      'next': {'id': 'n', 'type': type, 'position': position, 'inputs': inputs},
    }),
  ]);
}

void main() {
  late Directory directory;
  late String outside;
  late SqlRuntimeController runtime;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('nodeql-file-access-');
    outside = '${directory.path}/outside.sqlite';
    final path = '${directory.path}/project.sqlite';
    sqlite3.open(path)
      ..execute('CREATE TABLE t(a)')
      ..close();
    runtime = SqlRuntimeController();
    await runtime.attachDatabasePath(path);
  });

  tearDown(() {
    runtime.dispose();
    directory.deleteSync(recursive: true);
  });

  test('detects statements that reach other files', () {
    for (final sql in [
      "ATTACH 'a' AS b",
      "select 1; attach database 'a' as b;",
      "VACUUM INTO 'a'",
      r"SELECT $x('); ATTACH 'a' AS b; --')",
      "/* c */ATTACH/**/'a' AS b",
    ]) {
      expect(sqlAccessesOtherFiles(sql), isTrue, reason: sql);
    }
    for (final sql in [
      "SELECT 'vacuum cleaner' FROM t",
      'SELECT "attach", [vacuum], `attach` FROM t',
      'SELECT attached_at FROM t -- ATTACH',
      'SELECT 1 /* VACUUM */',
    ]) {
      expect(sqlAccessesOtherFiles(sql), isFalse, reason: sql);
    }
  });

  test('no character can hide a statement inside a variable', () {
    // SQLite only ends such a variable at ASCII whitespace or a bracket.
    for (final char in ['\u00a0', '\ufeff', '\u2003', '\u3000', '\u0085']) {
      for (final variable in ['\$x($char\')', '\$x$char(\')']) {
        final sql = "SELECT $variable; ATTACH '$outside' AS z; --'";
        expect(sqlAccessesOtherFiles(sql), isTrue, reason: variable);
      }
    }
  });

  test('SQLite itself refuses other files on a restricted connection', () {
    final existing = '${directory.path}/existing.sqlite';
    sqlite3.open(existing)
      ..execute('CREATE TABLE e(a)')
      ..close();
    final database = sqlite3.open('${directory.path}/project.sqlite');
    addTearDown(database.close);
    forbidOtherFileChanges(database);

    expect(
      () => database.execute("ATTACH '$outside' AS z; CREATE TABLE z.w(c)"),
      throwsA(isA<SqliteException>()),
    );
    expect(File(outside).existsSync(), isFalse);
    expect(() {
      database.execute("ATTACH '$existing' AS old");
      database.execute('INSERT INTO old.e VALUES (1)');
    }, throwsA(isA<SqliteException>()));
  });

  test('a visual program cannot create other files without approval', () async {
    final compiled = _compile('sqlReindex', {
      'target': "; ATTACH '$outside' AS z; CREATE TABLE z.w(c)",
    });
    await runtime.executeProgram(compiled.program);
    expect(File(outside).existsSync(), isFalse);
  });

  test('an approved ATTACH block still runs', () async {
    final compiled = _compile('sqlAttachDatabase', {
      'path': outside,
      'schema': 'z',
    });
    await runtime.executeProgram(compiled.program, allowOtherFiles: true);
    expect(File(outside).existsSync(), isTrue);
  });

  test('the automatic preview never attaches another database', () async {
    sqlite3.open(outside)
      ..execute('CREATE TABLE secret(x); INSERT INTO secret VALUES (1)')
      ..close();
    final result = await runtime.executeReadOnlyPreview(
      "ATTACH '$outside' AS z; SELECT x FROM z.secret",
    );
    expect(result.success, isFalse);
  });

  test('name fields cannot smuggle in further statements', () {
    for (final type in [
      'sqlReindex',
      'sqlAnalyze',
      'sqlSavepoint',
      'sqlRollbackToSavepoint',
      'sqlReleaseSavepoint',
    ]) {
      final sql = _compile(type, {
        'target': 'x; DROP TABLE t',
        'name': 'x; DROP TABLE t',
      }).sql;
      expect(sql, contains('"x; DROP TABLE t"'), reason: type);
    }
    expect(
      _compile('sqlReindex', {'target': 'main.t'}).sql,
      contains('REINDEX main.t'),
    );
  });
}
