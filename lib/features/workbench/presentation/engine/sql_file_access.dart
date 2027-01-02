import 'package:nodeql/core/platform/sqlite.dart';

/// SQLite tokens that matter here: literals, quoted names, comments and
/// variables are consumed whole so that only real words are inspected.
final _token = RegExp(
  r"'(?:[^']|'')*'?"
  r'|"(?:[^"]|"")*"?'
  r'|`(?:[^`]|``)*`?'
  r'|\[[^\]]*\]?'
  r'|--[^\n]*'
  r'|/\*[\s\S]*?(?:\*/|$)'
  // Tcl-style variables such as $x(') may contain quote characters.
  // Like SQLite, only ASCII whitespace or a bracket ends it: \s would not do.
  r'|[$@:#](?:[A-Za-z0-9_$\u0080-\uffff]|::)+(?:\([^ \t\n\v\f\r)]*\)?)?'
  r'|([A-Za-z_\u0080-\ufefe\uff00-\uffff][A-Za-z0-9_$\u0080-\uffff]*)'
  r'|[\s\S]',
);

/// Whether [sql] can read or create files besides the connected database.
bool sqlAccessesOtherFiles(String sql) => _token.allMatches(sql).any((match) {
  final word = match[1]?.toUpperCase();
  return word == 'ATTACH' || word == 'VACUUM';
});

/// Makes SQLite refuse to create or write other database files, as a second
/// line of defence should [sqlAccessesOtherFiles] ever miss a statement.
void forbidOtherFileChanges(CommonDatabase database) {
  const enableAttachCreate = 1020; // SQLITE_DBCONFIG_ENABLE_ATTACH_CREATE
  const enableAttachWrite = 1021; // SQLITE_DBCONFIG_ENABLE_ATTACH_WRITE
  database.config
    ..setIntConfig(enableAttachCreate, 0)
    ..setIntConfig(enableAttachWrite, 0);
}
