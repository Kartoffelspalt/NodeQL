part of 'workbench_page.dart';

/// The regular NodeQL workbench with isolated, session-local data.
class ExamNodeWorkspace extends StatefulWidget {
  const ExamNodeWorkspace({
    super.key,
    required this.catalog,
    required this.schemas,
    required this.initialWorkspaceJson,
    required this.enabled,
    required this.onChanged,
    this.title,
    this.resultRows = const [],
    this.resultMessage,
    this.onRun,
    this.onSave,
    this.onSettings,
    this.toolbarActions = const [],
  });

  final TranslationCatalog catalog;
  final Map<String, List<String>> schemas;
  final String? initialWorkspaceJson;
  final bool enabled;
  final String? title;
  final List<Map<String, String>> resultRows;
  final String? resultMessage;
  final ValueChanged<String>? onRun;
  final void Function(String workspaceJson, String answer, String activeSql)
  onChanged;
  final Future<void> Function()? onSave;
  final VoidCallback? onSettings;
  final List<Widget> toolbarActions;

  @override
  State<ExamNodeWorkspace> createState() => _ExamNodeWorkspaceState();
}

class _ExamNodeWorkspaceState extends State<ExamNodeWorkspace> {
  late final ProviderContainer _providers = ProviderContainer(
    overrides: [
      workspaceProvider.overrideWith((_) {
        final controller = WorkspaceController()
          ..resetWithRoot(recordUndo: false, clearHistory: true);
        return controller
          ..tabQueries = (() => examTabQueries(
            _providers.read(workspaceTabsProvider.notifier).toProjectJson(),
          ))
          ..otherTabs = (() {
            final tabs = _providers.read(workspaceTabsProvider);
            return [
              for (final tab in tabs.tabs)
                if (tab.id != tabs.activeTabId) (tab.id, tab.name),
            ];
          })
          ..inputGuard = (key, value) => examGuardInput(
            key,
            value,
            examSchemas(
              controller.allBlocks(),
              widget.schemas,
              controller.tabQueries!(),
            ),
            examSelectAliases(controller.allBlocks()),
          );
      }),
      sqlModeProvider.overrideWith(
        (_) =>
            SqlModeController.session(initialMode: SqlAbstractionMode.advanced),
      ),
      workbenchLayoutProvider.overrideWith(
        (_) => WorkbenchLayoutController.session(),
      ),
      sqlRuntimeProvider.overrideWith(
        (_) => SqlRuntimeController(
          readOnly: true,
          initialState: SqlRuntimeState(
            schemas: [
              for (final table in widget.schemas.entries)
                TableSchema(name: table.key, columns: table.value),
            ],
          ),
        ),
      ),
    ],
  );

  var _restoreFailed = false;
  var _publishScheduled = false;
  VoidCallback? _closeInlineOption;

  @override
  void initState() {
    super.initState();
    final tabs = _providers.read(workspaceTabsProvider.notifier);
    if (widget.initialWorkspaceJson case final source?) {
      try {
        _restoreFailed = !tabs.loadFromProjectJson(jsonDecode(source));
      } on FormatException {
        _restoreFailed = true;
      }
    }
    if (_restoreFailed) return;
    tabs.setExecutionMode(WorkspaceExecutionMode.activeTab);
    _providers.listen(workspaceProvider, (previous, next) {
      if (previous?.revision != next.revision && next.draggingId == null) {
        _schedulePublish();
      }
    });
    _providers.listen(workspaceTabsProvider, (_, _) => _schedulePublish());
    _schedulePublish();
  }

  void _schedulePublish() {
    if (_publishScheduled) return;
    _publishScheduled = true;
    scheduleMicrotask(() {
      _publishScheduled = false;
      if (!mounted) return;
      final tabs = _providers
          .read(workspaceTabsProvider.notifier)
          .toProjectJson();
      final items = tabs['items'] as List<Map<String, dynamic>>;
      final queries = examTabQueries(tabs);
      final answer = <String>[];
      var activeSql = '';
      for (final (index, item) in items.indexed) {
        final workspace = item['workspace'] as Map<String, dynamic>;
        final roots = examSafeRoots(
          BlockNode.fromJsonList(
            (workspace['roots'] as List).cast<Map<String, dynamic>>(),
          ),
          widget.schemas,
          queries,
          {'${item['id']}'},
        );
        final sql = const SqlCompiler().compileWorkspace(roots).sql.trim();
        if (item['id'] == tabs['activeTabId']) activeSql = sql;
        if (sql.isNotEmpty) {
          final label = widget.catalog.text('exam.queryNumber', {
            'number': index + 1,
          });
          answer.add('-- $label\n$sql');
        }
      }
      widget.onChanged(jsonEncode(tabs), answer.join('\n\n'), activeSql);
    });
  }

  @override
  void dispose() {
    _closeInlineOption?.call();
    _providers.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ExamNodeWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _closeInlineOption?.call();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: _providers,
    child: _ExamNodePolicy(
      catalog: widget.catalog,
      onInlineOption: (closer) => _closeInlineOption = closer,
      child: WorkbenchPage._exam(
        _ExamWorkbenchOptions(
          catalog: widget.catalog,
          title: widget.title,
          enabled: widget.enabled && !_restoreFailed,
          resultRows: widget.resultRows,
          resultMessage: _restoreFailed
              ? widget.catalog.text('exam.workspaceError')
              : widget.resultMessage,
          onRun: _restoreFailed ? null : widget.onRun,
          onSave: widget.onSave,
          onSettings: widget.onSettings,
          toolbarActions: widget.toolbarActions,
        ),
      ),
    ),
  );
}

class _ExamWorkbenchOptions {
  const _ExamWorkbenchOptions({
    required this.catalog,
    required this.title,
    required this.enabled,
    required this.resultRows,
    required this.resultMessage,
    required this.onRun,
    required this.onSave,
    required this.onSettings,
    required this.toolbarActions,
  });

  final TranslationCatalog catalog;
  final String? title;
  final bool enabled;
  final List<Map<String, String>> resultRows;
  final String? resultMessage;
  final ValueChanged<String>? onRun;
  final Future<void> Function()? onSave;
  final VoidCallback? onSettings;
  final List<Widget> toolbarActions;
}

class _ExamNodePolicy extends InheritedTheme {
  const _ExamNodePolicy({
    required this.catalog,
    required this.onInlineOption,
    required super.child,
  });

  final TranslationCatalog catalog;
  final ValueChanged<VoidCallback?> onInlineOption;

  static _ExamNodePolicy? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ExamNodePolicy>();

  @override
  bool updateShouldNotify(_ExamNodePolicy oldWidget) =>
      catalog != oldWidget.catalog;

  @override
  Widget wrap(BuildContext context, Widget child) => _ExamNodePolicy(
    catalog: catalog,
    onInlineOption: onInlineOption,
    child: child,
  );
}

TranslationCatalog _nodeEditorCatalog(BuildContext context) =>
    _ExamNodePolicy.maybeOf(context)?.catalog ?? translationCatalogOf(context);

Widget _nodeInputContextMenu(BuildContext context, EditableTextState editor) =>
    _ExamNodePolicy.maybeOf(context) == null
    ? AdaptiveTextSelectionToolbar.editableText(editableTextState: editor)
    : const SizedBox.shrink();
