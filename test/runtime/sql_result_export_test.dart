import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_result_export.dart';

void main() {
  const rows = <Map<String, String>>[
    {'name': 'Ada, Lovelace', 'note': 'first\nprogrammer'},
    {'name': 'Grace', 'note': '"COBOL"'},
  ];

  test('CSV escapes portable result values', () {
    expect(
      encodeSqlResultRows(rows, SqlResultExportFormat.csv),
      'name,note\n"Ada, Lovelace","first\nprogrammer"\nGrace,"""COBOL"""',
    );
  });

  test('JSON and TSV retain all visible result fields', () {
    expect(
      encodeSqlResultRows(rows, SqlResultExportFormat.json),
      contains('Ada, Lovelace'),
    );
    expect(
      encodeSqlResultRows(rows, SqlResultExportFormat.tsv),
      'name\tnote\nAda, Lovelace\tfirst programmer\nGrace\t"COBOL"',
    );
  });

  test('delimited exports keep the first-seen order of sparse columns', () {
    const sparseRows = <Map<String, String>>[
      {'name': 'Ada', 'note': 'first'},
      {'note': 'second', 'name': 'Grace', 'year': '1952'},
    ];

    expect(
      encodeSqlResultRows(sparseRows, SqlResultExportFormat.csv),
      'name,note,year\nAda,first,\nGrace,second,1952',
    );
    expect(
      encodeSqlResultRows(sparseRows, SqlResultExportFormat.tsv),
      'name\tnote\tyear\nAda\tfirst\t\nGrace\tsecond\t1952',
    );
  });

  test('spreadsheet formulas are exported as text', () {
    const formulas = <Map<String, String>>[
      {'=1+1': '=HYPERLINK("x")', 'b': '@SUM(A1)'},
      {'=1+1': '+cmd', 'b': '-2+3'},
      {'=1+1': '-5', 'b': '+4.5'},
    ];

    expect(
      encodeSqlResultRows(formulas, SqlResultExportFormat.csv),
      '\'=1+1,b\n"\'=HYPERLINK(""x"")",\'@SUM(A1)\n\'+cmd,\'-2+3\n-5,+4.5',
    );
    expect(
      encodeSqlResultRows(formulas, SqlResultExportFormat.tsv),
      '\'=1+1\tb\n\'=HYPERLINK("x")\t\'@SUM(A1)\n\'+cmd\t\'-2+3\n-5\t+4.5',
    );
  });

  test('quotes cannot hide a formula from a pasted TSV cell', () {
    expect(
      encodeSqlResultRows(const [
        {'a': '"=1+1"', 'b': ' =1+1', 'c': '\n@SUM(A1)', 'd': ' -5'},
      ], SqlResultExportFormat.tsv),
      'a\tb\tc\td\n\'"=1+1"\t\' =1+1\t\' @SUM(A1)\t -5',
    );
  });
}
