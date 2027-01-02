import 'dart:convert';

/// Portable formats for query-result reuse outside NodeQL.
enum SqlResultExportFormat { csv, json, tsv }

String sqlResultExportExtension(SqlResultExportFormat format) =>
    switch (format) {
      SqlResultExportFormat.csv => 'csv',
      SqlResultExportFormat.json => 'json',
      SqlResultExportFormat.tsv => 'tsv',
    };

String sqlResultExportLabel(SqlResultExportFormat format) => switch (format) {
  SqlResultExportFormat.csv => 'CSV',
  SqlResultExportFormat.json => 'JSON',
  SqlResultExportFormat.tsv => 'TSV',
};

/// Encodes result rows without losing column order. CSV works with spreadsheet
/// applications, JSON with APIs/scripts, and TSV can be pasted into tables.
String encodeSqlResultRows(
  List<Map<String, String>> rows,
  SqlResultExportFormat format,
) {
  if (format == SqlResultExportFormat.json) {
    return const JsonEncoder.withIndent('  ').convert(rows);
  }

  final columns = <String>{for (final row in rows) ...row.keys};
  final tsv = format == SqlResultExportFormat.tsv;
  final separator = tsv ? '\t' : ',';
  final specialCharacters = tsv ? RegExp(r'[\r\n]+') : RegExp(r'[,"\r\n]');
  // Spreadsheets run cells starting with these characters as formulas. Pasted
  // tab-separated text is also stripped of leading quotes and spaces first.
  final formula = RegExp(tsv ? r'^[\s"]*[=+\-@]' : r'^[=+\-@\t\r]');
  String cell(String raw) {
    var value = tsv
        ? raw.replaceAll('\t', ' ').replaceAll(specialCharacters, ' ')
        : raw;
    // Plain numbers such as -5 stay numbers.
    if (formula.hasMatch(value) && num.tryParse(raw) == null) {
      value = "'$value";
    }
    if (tsv) return value;
    if (!value.contains(specialCharacters)) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  return <String>[
    columns.map(cell).join(separator),
    for (final row in rows)
      columns.map((column) => cell(row[column] ?? '')).join(separator),
  ].join('\n');
}
