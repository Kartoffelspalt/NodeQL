import 'package:nodeql/core/platform/storage.dart';
import 'package:nodeql/core/platform/sql_task.dart';

import 'package:file_picker/file_picker.dart';
import 'package:nodeql/core/platform/picked_file.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:nodeql/engine/learning/sql_exercise_evaluator.dart';
import 'package:nodeql/features/tutorial/remote_workshop_sql.dart';
import 'package:nodeql/features/tutorial/workshop_dataset.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_file_access.dart';
import 'package:path/path.dart' as p;
import 'package:nodeql/core/platform/sqlite.dart';

class TableSchema {
  const TableSchema({required this.name, required this.columns});

  final String name;
  final List<String> columns;
}

class SqlExecutionResult {
  const SqlExecutionResult({
    required this.success,
    required this.message,
    this.rows = const <Map<String, String>>[],
    this.truncated = false,
    this.changedDatabase = false,
  });

  final bool success;
  final String message;
  final List<Map<String, String>> rows;
  final bool truncated;
  final bool changedDatabase;
}

class SqlRuntimeState {
  const SqlRuntimeState({
    this.dbPath,
    this.schemas = const <TableSchema>[],
    this.lastSql = '',
    this.lastRows = const <Map<String, String>>[],
    this.lastMessage,
  });

  final String? dbPath;
  final List<TableSchema> schemas;
  final String lastSql;
  final List<Map<String, String>> lastRows;
  final String? lastMessage;

  SqlRuntimeState copyWith({
    String? dbPath,
    List<TableSchema>? schemas,
    String? lastSql,
    List<Map<String, String>>? lastRows,
    String? lastMessage,
  }) {
    return SqlRuntimeState(
      dbPath: dbPath ?? this.dbPath,
      schemas: schemas ?? this.schemas,
      lastSql: lastSql ?? this.lastSql,
      lastRows: lastRows ?? this.lastRows,
      lastMessage: lastMessage,
    );
  }
}

final sqlRuntimeProvider =
    StateNotifierProvider<SqlRuntimeController, SqlRuntimeState>(
      (ref) => SqlRuntimeController(),
    );

class SqlRuntimeController extends StateNotifier<SqlRuntimeState> {
  SqlRuntimeController({
    SqlRuntimeState initialState = const SqlRuntimeState(),
    bool readOnly = false,
  }) : _readOnly = readOnly,
       super(initialState);
  static const _securityChannel = MethodChannel('nodeql/security_scope');
  static const int _maxPreviewRows = 500;
  final bool _readOnly;
  int _sessionGeneration = 0;

  bool _isCurrentSession(int generation) =>
      mounted && generation == _sessionGeneration;

  /// Restores a project's output and invalidates work started in another one.
  void restoreSession(SqlRuntimeState snapshot) {
    _sessionGeneration++;
    state = snapshot;
  }

  Future<void> pickDatabase() async {
    final generation = _sessionGeneration;
    final file = await FilePicker.pickFile(
      dialogTitle: 'Select SQLite database',
      type: FileType.custom,
      allowedExtensions: <String>['db', 'sqlite', 'sqlite3'],
    );
    final sourcePath = await pickedFilePath(file);
    if (sourcePath == null || !_isCurrentSession(generation)) return;

    try {
      if (isMacOS) {
        await _securityChannel.invokeMethod<bool>('start', <String, dynamic>{
          'path': sourcePath,
        });
      }

      final localDbPath = await _copyIntoSandbox(sourcePath: sourcePath);
      if (!_isCurrentSession(generation)) return;
      await attachDatabasePath(localDbPath);
    } catch (e) {
      if (!_isCurrentSession(generation)) return;
      state = state.copyWith(lastMessage: 'Failed to open database: $e');
    }
  }

  Future<void> attachDatabasePath(String dbPath) async {
    final generation = _sessionGeneration;
    final exists = await fileAt(dbPath).exists();
    if (!_isCurrentSession(generation)) return;
    if (!exists) {
      state = state.copyWith(lastMessage: 'Database file not found: $dbPath');
      return;
    }
    try {
      final schemas = _reflectSchema(dbPath);
      state = state.copyWith(
        dbPath: dbPath,
        schemas: schemas,
        lastMessage: schemas.isEmpty
            ? 'DB loaded, but no user tables found.'
            : 'DB loaded: ${schemas.length} table(s)',
      );
    } catch (e) {
      state = state.copyWith(lastMessage: 'Failed to open database: $e');
    }
  }

  /// Removes the database and query output associated with the current
  /// project. Project loading must not leave a previous project's database
  /// attached when the next project has no database configured.
  void clearDatabase() {
    restoreSession(const SqlRuntimeState());
  }

  Future<String> createEmptyDatabase({
    String? preferredName,
    String? directoryPath,
  }) async {
    final generation = _sessionGeneration;
    final dbDir = directoryAt(
      directoryPath ??
          p.join((await getApplicationSupportDirectory()).path, 'nodeql_db'),
    );
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }
    final base = (preferredName == null || preferredName.trim().isEmpty)
        ? 'project_${DateTime.now().millisecondsSinceEpoch}'
        : preferredName.trim();
    final fileName = base.endsWith('.db') ? base : '$base.db';
    final targetPath = await _uniqueDatabasePath(dbDir.path, fileName);
    final database = sqlite3.open(targetPath);
    try {
      database.execute('PRAGMA user_version = 1;');
    } finally {
      database.close();
    }
    if (_isCurrentSession(generation)) await attachDatabasePath(targetPath);
    return targetPath;
  }

  Future<SqlExecutionResult> executeWithSnapshot(
    String sql, {
    bool allowOtherFiles = true,
  }) async {
    if (!allowOtherFiles && sqlAccessesOtherFiles(sql)) {
      const message = 'ATTACH and VACUUM were not approved.';
      state = state.copyWith(
        lastSql: sql,
        lastRows: const [],
        lastMessage: message,
      );
      return const SqlExecutionResult(success: false, message: message);
    }
    final generation = _sessionGeneration;
    final dbPath = state.dbPath;
    if (dbPath == null) {
      const message = 'No database connected.';
      state = state.copyWith(lastMessage: message);
      return const SqlExecutionResult(success: false, message: message);
    }
    File? snapshot;
    var changesDatabase = false;
    // Do not capture this StateNotifier in an Isolate.run closure. The
    // notifier's Riverpod context contains non-sendable futures, which made
    // automatic workspace previews fail with "Invalid argument(s)".
    final readOnly = _readOnly;
    try {
      changesDatabase = await runSqlTask(
        () => _containsWriteStatements(dbPath, sql),
      );
      if (!_isCurrentSession(generation)) {
        return const SqlExecutionResult(
          success: false,
          message: 'Runtime closed.',
        );
      }
      if (_readOnly && changesDatabase) {
        const message = 'Workshop data is read-only. Build a SELECT query.';
        state = state.copyWith(
          lastSql: sql,
          lastRows: const [],
          lastMessage: message,
        );
        return const SqlExecutionResult(success: false, message: message);
      }
      if (changesDatabase) {
        snapshot = await _createSnapshot(dbPath);
      }
      final result = await runSqlTask(
        () => _runQuery(
          dbPath,
          sql,
          _maxPreviewRows,
          readOnly: readOnly,
          allowOtherFiles: allowOtherFiles,
        ),
      );
      if (!_isCurrentSession(generation)) {
        return const SqlExecutionResult(
          success: false,
          message: 'Runtime closed.',
        );
      }
      final rows = result.rows;
      final message = result.truncated
          ? 'OK (showing first $_maxPreviewRows rows)'
          : 'OK';
      state = state.copyWith(
        lastSql: sql,
        lastRows: rows,
        lastMessage: message,
        schemas: changesDatabase ? _reflectSchema(dbPath) : null,
      );
      return SqlExecutionResult(
        success: true,
        message: message,
        rows: rows,
        truncated: result.truncated,
        changedDatabase: changesDatabase,
      );
    } catch (e) {
      if (snapshot != null) {
        await _restoreSnapshot(dbPath, snapshot);
      }
      if (!_isCurrentSession(generation)) {
        return const SqlExecutionResult(
          success: false,
          message: 'Runtime closed.',
        );
      }
      final message = 'Rolled back: $e';
      state = state.copyWith(
        lastSql: sql,
        lastRows: const [],
        lastMessage: message,
      );
      return SqlExecutionResult(
        success: false,
        message: message,
        changedDatabase: changesDatabase,
      );
    } finally {
      if (snapshot != null && await snapshot.exists()) {
        await snapshot.delete();
      }
    }
  }

  /// Executes SQL for the automatic workbench preview without allowing the
  /// preview to change the connected database. This is intentionally separate
  /// from [executeWithSnapshot]: opening a project must never turn its stored
  /// workspace into an implicit write capability.
  Future<SqlExecutionResult> executeReadOnlyPreview(String sql) async {
    return _executeReadOnly(sql, downloadedWorkshop: false);
  }

  Future<void> executeDownloadedWorkshopQuery(
    String sql, {
    required String rejectedMessage,
  }) async {
    if (!isDownloadedWorkshopQuery(sql)) {
      state = state.copyWith(
        lastSql: sql,
        lastRows: const [],
        lastMessage: rejectedMessage,
      );
      return;
    }
    await _executeReadOnly(sql, downloadedWorkshop: true);
  }

  Future<SqlExecutionResult> _executeReadOnly(
    String sql, {
    required bool downloadedWorkshop,
  }) async {
    final generation = _sessionGeneration;
    final dbPath = state.dbPath;
    if (dbPath == null && !downloadedWorkshop) {
      const message = 'No database connected.';
      state = state.copyWith(lastMessage: message);
      return const SqlExecutionResult(success: false, message: message);
    }
    try {
      if (sqlAccessesOtherFiles(sql)) {
        throw const FormatException(
          'Automatic previews cannot open other files.',
        );
      }
      final result = await runSqlTask(
        () => _runReadOnlyPreview(
          sql,
          _maxPreviewRows,
          databasePath: downloadedWorkshop ? null : dbPath,
        ),
      );
      if (!_isCurrentSession(generation)) {
        return const SqlExecutionResult(
          success: false,
          message: 'Runtime closed.',
        );
      }
      final message = result.truncated
          ? 'OK (showing first $_maxPreviewRows rows)'
          : 'OK';
      state = state.copyWith(
        lastSql: sql,
        lastRows: result.rows,
        lastMessage: message,
      );
      return SqlExecutionResult(
        success: true,
        message: message,
        rows: result.rows,
        truncated: result.truncated,
      );
    } catch (e) {
      if (!_isCurrentSession(generation)) {
        return const SqlExecutionResult(
          success: false,
          message: 'Runtime closed.',
        );
      }
      final message = 'Live preview blocked: $e';
      state = state.copyWith(
        lastSql: sql,
        lastRows: const [],
        lastMessage: message,
      );
      return SqlExecutionResult(success: false, message: message);
    }
  }

  /// Runs a visual SQLite program. SQLite text is rendered only here, at the
  /// database adapter boundary, rather than being assembled by workspace UI.
  /// [allowOtherFiles] must only be set after the user approved the statements
  /// that reach beyond the connected database.
  Future<void> executeProgram(
    SqliteProgram program, {
    bool allowOtherFiles = false,
  }) async {
    final rendered = const SqliteDialectRenderer().render(program);
    if (rendered.sql.trim().isEmpty) {
      state = state.copyWith(lastMessage: 'No executable SQLite operation.');
      return;
    }
    await executeWithSnapshot(rendered.sql, allowOtherFiles: allowOtherFiles);
  }

  /// Checks a visual query against a SQLite reference query without allowing
  /// either query to mutate the connected project database.
  Future<SqlExerciseEvaluation> evaluateProgram(
    SqliteProgram program, {
    required String solutionSql,
    bool orderSensitive = false,
    bool compareColumnNames = false,
  }) {
    final dbPath = state.dbPath;
    if (dbPath == null) {
      return Future<SqlExerciseEvaluation>.value(
        const SqlExerciseEvaluation(
          verdict: SqlExerciseVerdict.databaseUnavailable,
          message: 'No database connected.',
        ),
      );
    }
    final submission = const SqliteDialectRenderer().render(program).sql;
    return const SqlExerciseEvaluator().evaluate(
      databasePath: dbPath,
      submissionSql: submission,
      solutionSql: solutionSql,
      orderSensitive: orderSensitive,
      compareColumnNames: compareColumnNames,
    );
  }

  void setMessage(String message) {
    state = state.copyWith(lastMessage: message);
  }

  void clearResults() {
    state = state.copyWith(lastSql: '', lastRows: const [], lastMessage: null);
  }

  List<TableSchema> _reflectSchema(String path) {
    final database = sqlite3.open(path);
    try {
      final tables = database.select('''
        SELECT name
        FROM sqlite_schema
        WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
        ORDER BY name
        ''');
      return <TableSchema>[
        for (final row in tables)
          TableSchema(
            name: row['name'] as String,
            columns: database
                .select(
                  'PRAGMA table_info(${_quoteIdentifier(row['name'] as String)})',
                )
                .map((column) => column['name'] as String)
                .toList(growable: false),
          ),
      ];
    } finally {
      database.close();
    }
  }

  String _quoteIdentifier(String identifier) {
    return '"${identifier.replaceAll('"', '""')}"';
  }

  Future<File> _createSnapshot(String dbPath) async {
    final snapshot = fileAt('$dbPath.snapshot');
    await fileAt(dbPath).copy(snapshot.path);
    return snapshot;
  }

  Future<void> _restoreSnapshot(String dbPath, File snapshot) async {
    await snapshot.copy(dbPath);
  }

  static _QueryResult _runQuery(
    String path,
    String sql,
    int maxRows, {
    bool readOnly = false,
    bool allowOtherFiles = true,
  }) {
    final database = sqlite3.open(
      path,
      mode: readOnly ? OpenMode.readOnly : OpenMode.readWriteCreate,
    );
    var statements = <CommonPreparedStatement>[];
    try {
      if (!allowOtherFiles) forbidOtherFileChanges(database);
      // SQLite foreign-key enforcement is connection-local and disabled by
      // default. Every NodeQL execution uses a fresh worker connection, so it
      // must be enabled before preparing or running user statements.
      database.execute('PRAGMA foreign_keys = ON;');
      try {
        statements = database.prepareMultiple(sql);
      } on Object {
        // sqlite3_exec compiles and executes each statement in sequence. This
        // supports scripts where a later statement uses a table created by an
        // earlier statement in the same editor run.
        database.execute(sql);
        for (final candidate in _splitSqlStatements(sql).reversed) {
          try {
            final statement = database.prepare(candidate);
            statements.add(statement);
            if (!statement.isReadOnly) {
              return const _QueryResult(rows: [], truncated: false);
            }
            return _readPreparedStatements(<CommonPreparedStatement>[
              statement,
            ], maxRows);
          } on Object {
            // A trailing comment or an internal CREATE TRIGGER fragment is
            // not a standalone statement. Continue to the preceding chunk.
          }
        }
        return const _QueryResult(rows: [], truncated: false);
      }
      return _readPreparedStatements(statements, maxRows);
    } finally {
      for (final statement in statements) {
        statement.close();
      }
      database.close();
    }
  }

  static _QueryResult _runReadOnlyPreview(
    String sql,
    int maxRows, {
    required String? databasePath,
  }) {
    final database = databasePath == null
        ? sqlite3.openInMemory()
        : sqlite3.open(databasePath, mode: OpenMode.readOnly);
    var statements = <CommonPreparedStatement>[];
    try {
      forbidOtherFileChanges(database);
      if (databasePath == null) {
        seedWorkshopDataset(database);
        database.execute('PRAGMA query_only = ON; PRAGMA temp_store = MEMORY;');
      }
      statements = database.prepareMultiple(sql, vtab: databasePath != null);
      if (statements.isEmpty ||
          statements.any((statement) => !statement.isReadOnly)) {
        throw const FormatException(
          'Automatic previews accept only read-only SQL statements.',
        );
      }
      return _readPreparedStatements(statements, maxRows);
    } finally {
      for (final statement in statements) {
        statement.close();
      }
      database.close();
    }
  }

  static _QueryResult _readPreparedStatements(
    Iterable<CommonPreparedStatement> statements,
    int maxRows,
  ) {
    var rows = const <Map<String, String>>[];
    var truncated = false;
    for (final statement in statements) {
      final cursor = statement.selectCursor();
      final statementRows = <Map<String, String>>[];
      List<String>? previewColumns;
      while (cursor.moveNext()) {
        if (cursor.columnNames.isEmpty) continue;
        if (statementRows.length >= maxRows) {
          truncated = true;
          break;
        }
        previewColumns ??= _previewColumnNames(
          cursor.columnNames,
          cursor.tableNames,
        );
        final row = cursor.current;
        statementRows.add(<String, String>{
          for (var index = 0; index < previewColumns.length; index++)
            previewColumns[index]: '${row.columnAt(index) ?? ''}',
        });
      }
      if (cursor.columnNames.isNotEmpty) {
        rows = statementRows;
      }
    }
    return _QueryResult(rows: rows, truncated: truncated);
  }

  static bool _containsWriteStatements(String path, String sql) {
    final database = sqlite3.open(path);
    var statements = <CommonPreparedStatement>[];
    try {
      statements = database.prepareMultiple(sql);
      return statements.any((statement) => !statement.isReadOnly);
    } on Object {
      // Dependent multi-statement scripts may not be preparable before their
      // first schema change runs. Treat them as writes so rollback protection
      // is in place before attempting execution.
      return true;
    } finally {
      for (final statement in statements) {
        statement.close();
      }
      database.close();
    }
  }

  static List<String> _splitSqlStatements(String sql) {
    const normal = 0;
    const singleQuote = 1;
    const doubleQuote = 2;
    const backtickQuote = 3;
    const bracketQuote = 4;
    const lineComment = 5;
    const blockComment = 6;
    var state = normal;
    var start = 0;
    final statements = <String>[];

    for (var index = 0; index < sql.length; index++) {
      final char = sql[index];
      final next = index + 1 < sql.length ? sql[index + 1] : '';
      switch (state) {
        case normal:
          if (char == "'") {
            state = singleQuote;
          } else if (char == '"') {
            state = doubleQuote;
          } else if (char == '`') {
            state = backtickQuote;
          } else if (char == '[') {
            state = bracketQuote;
          } else if (char == '-' && next == '-') {
            state = lineComment;
            index++;
          } else if (char == '/' && next == '*') {
            state = blockComment;
            index++;
          } else if (char == ';') {
            final statement = sql.substring(start, index).trim();
            if (statement.isNotEmpty) statements.add(statement);
            start = index + 1;
          }
        case singleQuote:
          if (char == "'" && next == "'") {
            index++;
          } else if (char == "'") {
            state = normal;
          }
        case doubleQuote:
          if (char == '"' && next == '"') {
            index++;
          } else if (char == '"') {
            state = normal;
          }
        case backtickQuote:
          if (char == '`' && next == '`') {
            index++;
          } else if (char == '`') {
            state = normal;
          }
        case bracketQuote:
          if (char == ']') state = normal;
        case lineComment:
          if (char == '\n' || char == '\r') state = normal;
        case blockComment:
          if (char == '*' && next == '/') {
            state = normal;
            index++;
          }
      }
    }

    final trailing = sql.substring(start).trim();
    if (trailing.isNotEmpty) statements.add(trailing);
    return statements;
  }

  static List<String> _previewColumnNames(
    List<String> columnNames,
    List<String?>? tableNames,
  ) {
    final duplicateNames = <String>{};
    final nameCounts = <String, int>{};
    for (final name in columnNames) {
      final count = (nameCounts[name] ?? 0) + 1;
      nameCounts[name] = count;
      if (count > 1) duplicateNames.add(name);
    }

    final result = <String>[];
    final usedLabels = <String, int>{};
    for (var index = 0; index < columnNames.length; index++) {
      final name = columnNames[index];
      final table = tableNames != null && index < tableNames.length
          ? tableNames[index]
          : null;
      final baseLabel = duplicateNames.contains(name) && table != null
          ? '$table.$name'
          : name;
      final occurrence = (usedLabels[baseLabel] ?? 0) + 1;
      usedLabels[baseLabel] = occurrence;
      result.add(occurrence == 1 ? baseLabel : '$baseLabel ($occurrence)');
    }
    return result;
  }

  Future<String> _uniqueDatabasePath(String directory, String fileName) async {
    final extension = p.extension(fileName);
    final baseName = p.basenameWithoutExtension(fileName);
    var candidate = p.join(directory, fileName);
    var suffix = 1;
    while (await fileAt(candidate).exists()) {
      candidate = p.join(directory, '$baseName-$suffix$extension');
      suffix += 1;
    }
    return candidate;
  }

  Future<String> _copyIntoSandbox({
    required String sourcePath,
    Uint8List? bytes,
  }) async {
    final supportDir = await getApplicationSupportDirectory();
    final dbDir = directoryAt(p.join(supportDir.path, 'nodeql_db'));
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }

    // Imported databases are independent projects. A later import with the
    // same filename must not replace an earlier one (or its unsaved changes).
    final targetPath = await _uniqueDatabasePath(
      dbDir.path,
      p.basename(sourcePath),
    );
    final target = fileAt(targetPath);
    if (bytes != null && bytes.isNotEmpty) {
      await target.writeAsBytes(bytes, flush: true);
      return targetPath;
    }

    await fileAt(sourcePath).copy(targetPath);
    return targetPath;
  }
}

class _QueryResult {
  const _QueryResult({required this.rows, required this.truncated});

  final List<Map<String, String>> rows;
  final bool truncated;
}
