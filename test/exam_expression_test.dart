import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/features/workbench/presentation/engine/exam_expression.dart';

void main() {
  bool column(String reference) => const {
    'preis',
    'menge',
    'datum',
    'name',
    'buecher.titel',
  }.contains(reference);

  test('accepts calculations, functions and aggregates', () {
    for (final source in [
      'preis * menge',
      '(preis + 1) * -2',
      "date('now', '-14 day')",
      "UPPER(name) || ' x'",
      'COUNT(*)',
      'COUNT(DISTINCT buecher.titel)',
      'MIN(datum)',
      'ROUND(AVG(preis), 2)',
      'CURRENT_DATE',
      "julianday('now') - julianday(datum)",
    ]) {
      expect(isExamExpression(source, column), isTrue, reason: source);
    }
  });

  test('rejects queries, unknown names and broken syntax', () {
    for (final source in [
      '',
      '(SELECT preis FROM buecher)',
      'preis; DROP TABLE buecher',
      'preis FROM buecher',
      "load_extension('x')",
      'randomblob(100)',
      'unbekannt',
      'preis --',
      'preis /* x */',
      '"preis"',
      'preis = 1',
      'UPPER(name, name)',
      'UPPER(DISTINCT name)',
      '(preis',
      'preis menge',
      '${'(' * 100}preis${')' * 100}',
    ]) {
      expect(isExamExpression(source, column), isFalse, reason: source);
    }
  });

  test('rejects comment openers and spaces SQLite reads differently', () {
    for (final source in [
      "preis --'\n FROM secret --'",
      'preis --1',
      'preis /*1',
      'preis\u00a0+ 1',
      'preis +\ufeff1',
    ]) {
      expect(isExamExpression(source, column), isFalse, reason: source);
    }
    for (final source in ['preis - -1', "name || '--'", 'preis /\n 2']) {
      expect(isExamExpression(source, column), isTrue, reason: source);
    }
  });
}
