import 'package:flutter/material.dart';

/// Puts an SQL expression together from buttons and lists. The only typed
/// parts are literal values, which are quoted here.
Future<String?> showExamExpressionDialog({
  required BuildContext context,
  required List<String> columns,
  required List<String> functions,
  required bool Function(String expression) isValid,
  required String localeCode,
  EditableTextContextMenuBuilder? contextMenuBuilder,
  List<String> separators = const [],
  List<(String, String)> queries = const [],
}) => showDialog<String>(
  context: context,
  builder: (_) => _ExpressionDialog(
    columns: columns,
    functions: functions,
    isValid: isValid,
    german: localeCode == 'de',
    contextMenuBuilder: contextMenuBuilder,
    separators: separators,
    queries: queries,
  ),
);

class _ExpressionDialog extends StatefulWidget {
  const _ExpressionDialog({
    required this.columns,
    required this.functions,
    required this.isValid,
    required this.german,
    required this.contextMenuBuilder,
    required this.separators,
    required this.queries,
  });

  final List<String> columns;
  final List<String> functions;
  final bool Function(String) isValid;
  final bool german;
  final EditableTextContextMenuBuilder? contextMenuBuilder;

  /// Extra tokens of value lists (",") and ranges ("AND").
  final List<String> separators;

  /// Other tabs that can stand in as a subquery: reference and name.
  final List<(String, String)> queries;

  @override
  State<_ExpressionDialog> createState() => _ExpressionDialogState();
}

class _ExpressionDialogState extends State<_ExpressionDialog> {
  final _tokens = <String>[];
  final _value = TextEditingController();

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  String get _expression {
    final buffer = StringBuffer();
    var glue = true;
    for (final token in _tokens) {
      if (!glue && token != ')' && token != ',') buffer.write(' ');
      buffer.write(token);
      glue = token.endsWith('(');
    }
    return buffer.toString();
  }

  void _add(String token) => setState(() => _tokens.add(token));

  void _addValue() {
    final value = _value.text.trim();
    if (value.isEmpty) return;
    _add(
      RegExp(r'^-?\d+(\.\d+)?$').hasMatch(value)
          ? value
          : "'${value.replaceAll("'", "''")}'",
    );
    _value.clear();
  }

  Widget _picker(String key, String hint, List<(String, String)> entries) =>
      DropdownButton<String>(
        key: ValueKey<String>(key),
        isExpanded: true,
        hint: Text(hint),
        items: [
          for (final (token, label) in entries)
            DropdownMenuItem(value: token, child: Text(label)),
        ],
        onChanged: (token) {
          if (token != null) _add(token);
        },
      );

  @override
  Widget build(BuildContext context) {
    final german = widget.german;
    final material = MaterialLocalizations.of(context);
    final expression = _expression;
    return AlertDialog(
      title: Text(german ? 'Ausdruck bauen' : 'Build expression'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                expression.isEmpty ? '…' : expression,
                key: const ValueKey<String>('expression-preview'),
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              _picker('expression-column', german ? 'Spalte' : 'Column', [
                for (final column in widget.columns) (column, column),
              ]),
              _picker('expression-function', german ? 'Funktion' : 'Function', [
                for (final name in widget.functions) ('$name(', name),
              ]),
              if (widget.queries.isNotEmpty)
                DropdownButton<String>(
                  key: const ValueKey<String>('expression-query'),
                  isExpanded: true,
                  hint: Text(
                    german ? 'Unterabfrage aus Tab' : 'Subquery from tab',
                  ),
                  items: [
                    for (final (reference, name) in widget.queries)
                      DropdownMenuItem(value: reference, child: Text(name)),
                  ],
                  // A subquery is the whole value.
                  onChanged: (reference) => Navigator.pop(context, reference),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final token in [
                    '+',
                    '-',
                    '*',
                    '/',
                    '%',
                    '||',
                    '(',
                    ')',
                    ',',
                    'DISTINCT',
                    'NULL',
                    'CURRENT_DATE',
                    "'now'",
                    ...widget.separators.where((token) => token != ','),
                  ])
                    ActionChip(
                      key: ValueKey<String>('expression-token-$token'),
                      label: Text(token),
                      onPressed: () => _add(token),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('expression-value'),
                      controller: _value,
                      contextMenuBuilder: widget.contextMenuBuilder,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: german ? 'Zahl oder Text' : 'Number or text',
                      ),
                      onSubmitted: (_) => _addValue(),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('expression-add-value'),
                    onPressed: _addValue,
                    icon: const Icon(Icons.add),
                  ),
                  IconButton(
                    key: const ValueKey<String>('expression-undo'),
                    onPressed: _tokens.isEmpty
                        ? null
                        : () => setState(_tokens.removeLast),
                    icon: const Icon(Icons.backspace_outlined),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(material.cancelButtonLabel),
        ),
        FilledButton(
          key: const ValueKey<String>('expression-submit'),
          onPressed: widget.isValid(expression)
              ? () => Navigator.pop(context, expression)
              : null,
          child: Text(material.okButtonLabel),
        ),
      ],
    );
  }
}
