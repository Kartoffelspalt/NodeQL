/// The SQL expressions an exam answer may contain: columns, literals, listed
/// functions, arithmetic and parentheses. There is no way to nest a query.
library;

/// Functions offered by the expression builder, with their argument counts.
const examFunctions = <String, (int, int)>{
  'COUNT': (1, 1),
  'SUM': (1, 1),
  'AVG': (1, 1),
  'MIN': (1, 9),
  'MAX': (1, 9),
  'TOTAL': (1, 1),
  'GROUP_CONCAT': (1, 2),
  'UPPER': (1, 1),
  'LOWER': (1, 1),
  'LENGTH': (1, 1),
  'SUBSTR': (2, 3),
  'TRIM': (1, 2),
  'LTRIM': (1, 2),
  'RTRIM': (1, 2),
  'REPLACE': (3, 3),
  'INSTR': (2, 2),
  'ABS': (1, 1),
  'ROUND': (1, 2),
  'DATE': (1, 3),
  'TIME': (1, 3),
  'DATETIME': (1, 3),
  'JULIANDAY': (1, 3),
  'STRFTIME': (2, 4),
  'COALESCE': (2, 9),
  'IFNULL': (2, 2),
  'NULLIF': (2, 2),
};

const examOperators = <String>['+', '-', '*', '/', '%', '||'];

const _distinctFunctions = {'COUNT', 'SUM', 'AVG', 'GROUP_CONCAT'};
const _constants = {
  'NULL',
  'CURRENT_DATE',
  'CURRENT_TIME',
  'CURRENT_TIMESTAMP',
};

// Only SQLite's own whitespace separates tokens, and neither comment opener is
// an operator, so the check reads an expression exactly as SQLite will.
final _token = RegExp(
  r'''[ \t\n\f\r]*(?:('(?:[^']|'')*')|(\d+(?:\.\d+)?)|([\p{L}_][\p{L}\p{N}_]*)|(\|\||-(?!-)|/(?!\*)|[+*%(),.]))''',
  unicode: true,
);

/// Whether [source] is a harmless expression. [isColumn] decides which column
/// names, optionally qualified as `table.column`, may be referenced.
bool isExamExpression(String source, bool Function(String reference) isColumn) {
  final tokens = <({String text, bool word, bool literal})>[];
  var offset = 0;
  final input = source.trimRight();
  while (offset < input.length) {
    final match = _token.matchAsPrefix(input, offset);
    if (match == null) return false;
    offset = match.end;
    tokens.add((
      text:
          match.group(1) ?? match.group(2) ?? match.group(3) ?? match.group(4)!,
      word: match.group(3) != null,
      literal: match.group(1) != null || match.group(2) != null,
    ));
  }

  var position = 0;
  var depth = 0;
  String peek() => position < tokens.length ? tokens[position].text : '';
  bool take(String text) {
    if (peek() != text) return false;
    position++;
    return true;
  }

  late bool Function() expression;
  bool operand() {
    if (position >= tokens.length) return false;
    if (take('-')) return operand();
    if (take('(')) return expression() && take(')');
    final token = tokens[position++];
    if (token.literal) return true;
    if (!token.word) return false;
    final name = token.text.toUpperCase();
    if (take('(')) {
      final arity = examFunctions[name];
      if (arity == null) return false;
      if (name == 'COUNT' && take('*')) return take(')');
      if (peek().toUpperCase() == 'DISTINCT') {
        if (!_distinctFunctions.contains(name)) return false;
        position++;
      }
      var arguments = 0;
      do {
        if (!expression()) return false;
        arguments++;
      } while (take(','));
      return arguments >= arity.$1 && arguments <= arity.$2 && take(')');
    }
    if (take('.')) {
      if (position >= tokens.length) return false;
      final column = tokens[position++];
      return column.word && isColumn('${token.text}.${column.text}');
    }
    return _constants.contains(name) || isColumn(token.text);
  }

  expression = () {
    // Bounds the recursion for stored answers.
    if (++depth > 32) return false;
    if (!operand()) return false;
    while (examOperators.contains(peek())) {
      position++;
      if (!operand()) return false;
    }
    depth--;
    return true;
  };

  return tokens.isNotEmpty && expression() && position == tokens.length;
}
