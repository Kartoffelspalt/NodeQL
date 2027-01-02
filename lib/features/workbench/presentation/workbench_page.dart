import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;
import 'package:nodeql/core/licenses/license_page.dart';
import 'package:flutter/foundation.dart';
import 'package:nodeql/core/platform/picked_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/engine/block/block_reporters.dart';
import 'package:nodeql/engine/block/block_syntax.dart';
import 'package:nodeql/engine/plugins/plugin_manifest.dart';
import 'package:nodeql/engine/plugins/plugin_repository.dart';
import 'package:nodeql/data/project/project_file_upgrade_service.dart';
import 'package:nodeql/data/project/project_file_paths.dart';
import 'package:nodeql/features/workbench/demo/web_demo_project.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_backwards_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_auto_execution_guard.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_file_access.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_to_nodes_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/block_snap_diagnostics.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_labels.dart';
import 'package:nodeql/features/workbench/presentation/engine/sqlite_function_catalog.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_mode.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_notice_localizer.dart';
import 'package:nodeql/features/workbench/presentation/engine/plugin_registry.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_runtime.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_result_export.dart';
import 'package:nodeql/features/workbench/presentation/engine/exam_node_guard.dart';
import 'package:nodeql/features/workbench/presentation/engine/exam_expression.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_engine.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_tabs.dart';
import 'package:nodeql/features/workbench/presentation/engine/open_projects.dart';
import 'package:nodeql/features/workbench/presentation/widgets/project_tabs_bar.dart';
import 'package:nodeql/features/workbench/presentation/workbench_layout_controller.dart';
import 'package:nodeql/features/workbench/presentation/scratch_style.dart';
import 'package:nodeql/features/workbench/presentation/widgets/block_shape_painter.dart';
import 'package:nodeql/features/workbench/presentation/widgets/exam_expression_dialog.dart';
import 'package:nodeql/features/workbench/presentation/widgets/join_node_content.dart';
import 'package:nodeql/features/workbench/presentation/widgets/database_browser_dialog.dart';
import 'package:nodeql/features/workbench/presentation/widgets/desktop_feature_notice.dart';
import 'package:nodeql/features/workbench/presentation/widgets/sql_code_editor.dart';
import 'package:nodeql/features/tutorial/tutorial_controller.dart';
import 'package:nodeql/features/tutorial/tutorial_dialog.dart';
import 'package:nodeql/features/tutorial/learning_path_authoring.dart';
import 'package:nodeql/features/tutorial/learning_path_interactions.dart';
import 'package:nodeql/features/tutorial/remote_workshop.dart';
import 'package:nodeql/features/tutorial/learning_path_timeline.dart';
import 'package:nodeql/features/tutorial/workshop_admin_extension.dart';
import 'package:nodeql/features/tutorial/tutorial_models.dart';
import 'package:nodeql/features/tutorial/tutorial_practice.dart';
import 'package:nodeql/features/tutorial/tutorial_practice_panel.dart';
import 'package:nodeql/features/tutorial/workshop_database.dart';
import 'package:nodeql/features/onboarding/onboarding_flow.dart';
import 'package:nodeql/features/onboarding/onboarding_launch_controller.dart';
import 'package:nodeql/core/theme/nodeql_brutal_pressable.dart';
import 'package:nodeql/core/theme/theme_controller.dart';
import 'package:file_picker/file_picker.dart';
import 'package:nodeql/localization/translation_catalog.dart';
import 'package:nodeql/localization/translation_controller.dart';
import 'package:nodeql/localization/translation_language_metadata.dart';
import 'package:nodeql/localization/translation_models.dart';
import 'package:nodeql/localization/supported_languages.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:nodeql/core/platform/storage.dart';

part 'exam_node_workspace.dart';

const int _maxVisibleColumnSelections = 3;
const String _appIconAsset = 'assets/appicon/iconv4dark.png';

/// Web buttons explain desktop-only features; native buttons keep their action.
class _DesktopFeatureGate extends StatelessWidget {
  const _DesktopFeatureGate({
    required this.featureName,
    required this.catalog,
    required this.builder,
    this.enabled = true,
  });

  final String featureName;
  final TranslationCatalog catalog;
  final Widget Function(VoidCallback? showNotice) builder;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || !enabled) return builder(null);
    return builder(() {
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) =>
              DesktopFeatureNotice(featureName: featureName, catalog: catalog),
        ),
      );
    });
  }
}

typedef _ReporterAddedCallback =
    void Function(
      BlockNode owner,
      String inputKey,
      BlockNode reporter,
      BlockNode rootReporter,
    );

class _NodeQlAppIcon extends StatelessWidget {
  const _NodeQlAppIcon({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    _appIconAsset,
    width: size,
    height: size,
    fit: BoxFit.cover,
    errorBuilder: (context, error, stackTrace) => Image.asset(
      _appIconAsset,
      package: 'nodeql',
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => SizedBox.square(
        dimension: size,
        child: const Icon(Icons.account_tree_rounded),
      ),
    ),
  );
}

const double _inlineLineHeight = 28;
const double _workbenchToolbarHeight = 68;
const double _joinFirstLineOffset = 8;
const double _joinSecondLineOffset = 18;

ButtonStyle _nodeQlFilledButtonCornerStyle(BuildContext context) {
  return ButtonStyle(
    shape: WidgetStatePropertyAll<OutlinedBorder>(
      RoundedRectangleBorder(
        borderRadius: NodeQlSurfaceStyle.of(context).mediumBorderRadius,
      ),
    ),
  );
}

double _measureSingleLineText(String text, TextStyle style) {
  if (text.isEmpty) return 0;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: TextDirection.ltr,
  )..layout(minWidth: 0, maxWidth: 1600);
  final width = painter.width;
  painter.dispose();
  return width;
}

class _SimpleNodeDiagnostic {
  const _SimpleNodeDiagnostic({required this.title, required this.message});

  final String title;
  final String message;
}

class _SaveProjectIntent extends Intent {
  const _SaveProjectIntent();
}

class _NewProjectIntent extends Intent {
  const _NewProjectIntent();
}

class _OpenProjectIntent extends Intent {
  const _OpenProjectIntent();
}

class _SaveProjectAsIntent extends Intent {
  const _SaveProjectAsIntent();
}

class _CycleWorkspaceTabIntent extends Intent {
  const _CycleWorkspaceTabIntent({this.backwards = false});

  final bool backwards;
}

enum _SettingsAction { plugins, languages, tutorial, about }

enum _SettingsSection {
  personalization,
  display,
  motion,
  accessibility,
  languageRegion,
  extensions,
  learning,
  about,
}

class _RopeHighlightColors {
  const _RopeHighlightColors({
    required this.source,
    required this.target,
    required this.halo,
  });

  final Color source;
  final Color target;
  final Color halo;

  factory _RopeHighlightColors.of(BuildContext context) {
    final workspace = NodeQlWorkbenchColors.of(context).workspace;
    final dark =
        Theme.of(context).brightness == Brightness.dark ||
        workspace.computeLuminance() < .28;
    return dark
        ? const _RopeHighlightColors(
            source: Color(0xFF8ADFFF),
            target: Color(0xFFFFC078),
            halo: Color(0xD9FFFFFF),
          )
        : const _RopeHighlightColors(
            source: Color(0xFF38BDF8),
            target: Color(0xFFF97316),
            halo: Color(0xB8000000),
          );
  }
}

Map<String, _SimpleNodeDiagnostic> _nodeDiagnostics({
  required TranslationCatalog catalog,
  required SqlAbstractionMode mode,
  required List<BlockNode> roots,
  required SqlRuntimeState runtime,
  required SqlCompileResult compileResult,
}) {
  final diagnostics = <String, _SimpleNodeDiagnostic>{};
  for (final warning in compileResult.warnings) {
    final node = _nodeForCompilerWarning(roots, warning);
    if (node != null) {
      diagnostics[node.id] = _SimpleNodeDiagnostic(
        title: mode == SqlAbstractionMode.simple
            ? catalog.text('notice.title.compileSimple')
            : catalog.text('notice.title.compileAdvanced'),
        message: mode == SqlAbstractionMode.simple
            ? localizedSimpleCompileWarning(catalog, warning)
            : warning,
      );
    }
  }
  final runtimeMessage = runtime.lastMessage;
  if (runtimeMessage == null || runtimeMessage.trim().isEmpty) {
    return diagnostics;
  }
  if (!_looksLikeRuntimeError(runtimeMessage)) return diagnostics;
  // A previous execution must not mark nodes after the workspace changed, and
  // SQL typed directly into the output pane has no visual origin.
  if (runtime.lastSql != compileResult.sql) return diagnostics;
  final projection = const SqlBackwardsCompiler().project(
    compilation: compileResult,
    sqliteError: runtimeMessage,
  );
  if (projection == null) return diagnostics;
  final node = _findNodeById(roots, projection.nodeId);
  if (node == null) return diagnostics;
  diagnostics[node.id] = _SimpleNodeDiagnostic(
    title: mode == SqlAbstractionMode.simple
        ? catalog.text('notice.title.runtimeSimple')
        : catalog.text('notice.title.runtimeAdvanced'),
    message: mode == SqlAbstractionMode.simple
        ? localizedSimpleRuntimeError(catalog, runtimeMessage)
        : runtimeMessage,
  );
  return diagnostics;
}

bool _looksLikeRuntimeError(String message) {
  final normalized = message.toLowerCase();
  return normalized.contains('error') ||
      normalized.contains('exception') ||
      normalized.contains('no such table') ||
      normalized.contains('no such column') ||
      normalized.contains('no database connected') ||
      normalized.contains('database file not found') ||
      normalized.contains('syntax error') ||
      normalized.startsWith('rolled back:') ||
      normalized.startsWith('failed ');
}

BlockNode? _nodeForCompilerWarning(List<BlockNode> roots, String warning) {
  final idMatch = RegExp(r'"([^"]+)"').firstMatch(warning);
  final id = idMatch?.group(1);
  if (id == null) return null;
  return _findNodeById(roots, id);
}

String _visibleCompileWarnings({
  required TranslationCatalog catalog,
  required SqlAbstractionMode mode,
  required List<String> warnings,
}) {
  if (mode != SqlAbstractionMode.simple) return warnings.join('\n');
  return warnings
      .map((warning) => localizedSimpleCompileWarning(catalog, warning))
      .join('\n');
}

String _friendlyVisibleRuntimeMessage({
  required TranslationCatalog catalog,
  required SqlAbstractionMode mode,
  required String message,
}) {
  if (mode != SqlAbstractionMode.simple || !_looksLikeRuntimeError(message)) {
    return message;
  }
  return localizedSimpleRuntimeError(catalog, message);
}

_SimpleNodeDiagnostic _dragRejectedDiagnostic(
  TranslationCatalog catalog,
  SqlAbstractionMode mode,
) {
  if (mode == SqlAbstractionMode.simple) {
    return _SimpleNodeDiagnostic(
      title: catalog.text('notice.drag.simpleTitle'),
      message: catalog.text('notice.drag.simpleMessage'),
    );
  }
  return _SimpleNodeDiagnostic(
    title: catalog.text('notice.drag.advancedTitle'),
    message: catalog.text('notice.drag.advancedMessage'),
  );
}

BlockNode? _findNodeById(List<BlockNode> roots, String id) {
  return _firstNodeWhere(roots, (node) => node.id == id);
}

BlockNode? _firstNodeWhere(
  Iterable<BlockNode> roots,
  bool Function(BlockNode node) predicate,
) {
  for (final root in roots) {
    final found = _firstNodeInTree(root, predicate, <String>{});
    if (found != null) return found;
  }
  return null;
}

BlockNode? _firstNodeInTree(
  BlockNode node,
  bool Function(BlockNode node) predicate,
  Set<String> seen,
) {
  if (!seen.add(node.id)) return null;
  if (predicate(node)) return node;
  for (final child in node.children) {
    final found = _firstNodeInTree(child, predicate, seen);
    if (found != null) return found;
  }
  final next = node.next;
  return next == null ? null : _firstNodeInTree(next, predicate, seen);
}

Color _sqlColorForType(BlockType type) {
  if (type == BlockType.eventGreenFlag) return ScratchPalette.events;
  if (isJoinType(type)) return ScratchPalette.sqlJoin;
  return switch (blockVisualKindForType(type)) {
    BlockVisualKind.statement when type == BlockType.sqlSelect =>
      ScratchPalette.sqlQuery,
    BlockVisualKind.statement
        when type == BlockType.sqlInsert ||
            type == BlockType.sqlInsertOrReplace ||
            type == BlockType.sqlUpsert ||
            type == BlockType.sqlUpdate ||
            type == BlockType.sqlDelete =>
      ScratchPalette.sqlMutation,
    BlockVisualKind.statement
        when type == BlockType.sqlCreateTable ||
            type == BlockType.sqlCreateIndex ||
            type == BlockType.sqlDropIndex ||
            type == BlockType.sqlCreateView ||
            type == BlockType.sqlDropView ||
            type == BlockType.sqlCreateTrigger ||
            type == BlockType.sqlDropTrigger ||
            type == BlockType.sqlCreateVirtualTable ||
            type == BlockType.sqlAlterTable ||
            type == BlockType.sqlTruncate ||
            type == BlockType.sqlDropTable ||
            type == BlockType.sqlGrant ||
            type == BlockType.sqlRevoke =>
      ScratchPalette.sqlSchema,
    BlockVisualKind.statement => ScratchPalette.sqlTransaction,
    BlockVisualKind.setOperator => ScratchPalette.sqlSet,
    BlockVisualKind.join => ScratchPalette.sqlJoin,
    BlockVisualKind.expression => ScratchPalette.sqlExpression,
    BlockVisualKind.terminal => ScratchPalette.sqlTransaction,
    BlockVisualKind.container => ScratchPalette.control,
    BlockVisualKind.clause when type == BlockType.sqlFrom =>
      ScratchPalette.sqlSource,
    BlockVisualKind.clause
        when type == BlockType.sqlWhere ||
            type == BlockType.sqlAnd ||
            type == BlockType.sqlOr ||
            type == BlockType.sqlOrderBy ||
            type == BlockType.sqlLimit =>
      ScratchPalette.sqlFilter,
    BlockVisualKind.clause => ScratchPalette.sqlAggregate,
    BlockVisualKind.trigger => ScratchPalette.events,
    BlockVisualKind.pluginStatement ||
    BlockVisualKind.pluginValue ||
    BlockVisualKind.pluginContainer => ScratchPalette.myBlocks,
  };
}

class WorkbenchPage extends ConsumerStatefulWidget {
  const WorkbenchPage({super.key, this.onOpenExam}) : _exam = null;

  const WorkbenchPage._exam(this._exam) : onOpenExam = null;

  final Future<void> Function()? onOpenExam;
  final _ExamWorkbenchOptions? _exam;

  @override
  ConsumerState<WorkbenchPage> createState() => _WorkbenchPageState();
}

class _WorkbenchPageState extends ConsumerState<WorkbenchPage> {
  static const _menuChannel = MethodChannel('nodeql/menu');
  static const _projectUpgradeService = ProjectFileUpgradeService();
  static const _databaseBrowserKeys = <LogicalKeyboardKey>[
    LogicalKeyboardKey.keyD,
    LogicalKeyboardKey.keyB,
    LogicalKeyboardKey.keyB,
  ];
  static const _databaseBrowserKeyTimeout = Duration(seconds: 2);
  static const _onboardingImportKeys = <LogicalKeyboardKey>[
    LogicalKeyboardKey.keyI,
    LogicalKeyboardKey.keyO,
    LogicalKeyboardKey.keyS,
  ];
  final TransformationController _transform = TransformationController();
  final FocusNode _workspaceFocus = FocusNode();
  final SqlHighlightingController _customSqlController =
      SqlHighlightingController();
  final SqlCompiler _compiler = const SqlCompiler();
  final GlobalKey _onboardingLayerKey = GlobalKey();
  final Map<OnboardingTarget, GlobalKey> _onboardingTargetKeys =
      <OnboardingTarget, GlobalKey>{
        OnboardingTarget.nodePalette: GlobalKey(),
        OnboardingTarget.workspace: GlobalKey(),
        OnboardingTarget.databaseTools: GlobalKey(),
        OnboardingTarget.workshop: GlobalKey(),
      };
  SqlPaletteCategory _activeCategory = SqlPaletteCategory.queryLanguage;
  String? _activeProjectPath;
  String? _activeProjectBookmark;
  String _activeProjectId = 'default';
  String? _activeProjectName;
  bool _autosaveEnabledForProject = true;
  List<Map<String, dynamic>> _recentProjects = <Map<String, dynamic>>[];
  Timer? _autosaveDebounce;
  bool _autosaveReady = false;
  bool _openingExam = false;
  bool _projectLoadInProgress = false;
  bool _projectPickerOpen = false;
  bool _projectSaveAsInProgress = false;
  Timer? _livePreviewDebounce;
  String _lastLivePreviewSql = '';
  String? _livePreviewDatabasePath;
  String? _queuedLivePreviewSql;
  bool _livePreviewExecuting = false;
  bool _blockDiagnosticsRunning = false;
  int _blockDiagnosticsRunToken = 0;
  Future<void>? _pendingSave;
  String? _savedFingerprint;
  List<Map<String, dynamic>> _sessionEntries = <Map<String, dynamic>>[];
  final Set<String> _trustedDatabases = <String>{};
  bool _newApproval = false;

  /// The runtime section of a project whose database was not connected.
  Map<String, dynamic>? _unconnectedDatabase;
  AppLifecycleListener? _exitListener;
  bool _quitting = false;
  bool _startupHintShown = false;
  int _databaseBrowserKeyIndex = 0;
  int _onboardingImportKeyIndex = 0;
  bool _sqlEditorRequested = false;

  /// The free SQL editor does not exist during an exam, whatever a stored
  /// session asks for.
  bool get _showCustomSqlEditor => widget._exam == null && _sqlEditorRequested;
  bool _executingCustomSql = false;
  DateTime? _databaseBrowserLastKeyAt;
  DateTime? _onboardingImportLastKeyAt;
  bool _databaseBrowserOpen = false;
  bool _workshopMode = false;
  OnboardingDefinition? _activeOnboarding;
  bool _useDefaultOnboarding = false;
  int _onboardingStepIndex = 0;
  static const bool _showStartupHint = false;

  static const String _startupHintText =
      'Since various changes in the underlying engine, some projects may not '
      'load correctly. If you encounter issues, please check your project files '
      'or restore from a backup.';

  @override
  void initState() {
    super.initState();
    if (widget._exam != null) return;
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    _menuChannel.setMethodCallHandler(_handleNativeMenuAction);
    if (!kIsWeb && ref.read(workshopAdminPanelProvider) == null) {
      Future<void>.microtask(
        () => ref.read(pluginPaletteProvider.notifier).reload(),
      );
    }
    ref.listenManual<int>(
      workspaceProvider.select((state) => state.revision),
      (_, _) => _scheduleAutosave(),
    );
    ref.listenManual<int>(
      workspaceTabsProvider.select((state) => state.revision),
      (_, _) => _scheduleAutosave(),
    );
    ref.listenManual<String?>(
      sqlRuntimeProvider.select((state) => state.dbPath),
      (_, _) => _scheduleAutosave(),
    );
    _customSqlController.addListener(_scheduleAutosave);
    _exitListener = AppLifecycleListener(onExitRequested: _handleExitRequest);
    unawaited(_initializeAutosave());
    unawaited(_initializeFirstRunOnboarding());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showStartupHintOnce();
    });
  }

  Future<void> _showStartupHintOnce() async {
    if (!_showStartupHint) return;
    if (_startupHintShown) return;
    _startupHintShown = true;

    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Alert'),
        content: Text(_startupHintText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _initializeFirstRunOnboarding() async {
    // The web demo opens on an example that visitors can try immediately.
    if (kIsWeb || ref.read(workshopAdminPanelProvider) != null) return;
    final controller = ref.read(onboardingLaunchProvider.notifier);
    await controller.initialize();
    if (!mounted || !ref.read(onboardingLaunchProvider).shouldShow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(onboardingLaunchProvider).shouldShow) {
        _startDefaultOnboarding();
      }
    });
  }

  @override
  void dispose() {
    if (widget._exam == null) {
      HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
      _menuChannel.setMethodCallHandler(null);
    }
    _exitListener?.dispose();
    _customSqlController.removeListener(_scheduleAutosave);
    _autosaveDebounce?.cancel();
    _livePreviewDebounce?.cancel();
    _workspaceFocus.dispose();
    _customSqlController.dispose();
    super.dispose();
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (_workshopMode) return false;
    final keyboard = HardwareKeyboard.instance;
    final isSaveShortcut =
        event.logicalKey == LogicalKeyboardKey.keyS &&
        (keyboard.isMetaPressed || keyboard.isControlPressed) &&
        !keyboard.isShiftPressed;
    if (isSaveShortcut) {
      unawaited(_saveProject(context));
      return true;
    }

    if (_isTextInputFocused() ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed) {
      _resetDatabaseBrowserKeys();
      _resetOnboardingImportKeys();
      return false;
    }

    final now = DateTime.now();
    if (!kIsWeb && _advanceDatabaseBrowserKeys(event.logicalKey, now)) {
      unawaited(_openDatabaseBrowser());
      return true;
    }
    if (_advanceOnboardingImportKeys(event.logicalKey, now)) {
      unawaited(_importOnboarding());
      return true;
    }
    return false;
  }

  bool _isTextInputFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _advanceDatabaseBrowserKeys(LogicalKeyboardKey key, DateTime now) {
    final lastKeyAt = _databaseBrowserLastKeyAt;
    if (lastKeyAt != null &&
        now.difference(lastKeyAt) > _databaseBrowserKeyTimeout) {
      _resetDatabaseBrowserKeys();
    }

    final expectedKey = _databaseBrowserKeys[_databaseBrowserKeyIndex];
    if (key == expectedKey) {
      _databaseBrowserKeyIndex++;
      _databaseBrowserLastKeyAt = now;
      if (_databaseBrowserKeyIndex == _databaseBrowserKeys.length) {
        _resetDatabaseBrowserKeys();
        return true;
      }
      return false;
    }

    _databaseBrowserKeyIndex = key == _databaseBrowserKeys.first ? 1 : 0;
    _databaseBrowserLastKeyAt = _databaseBrowserKeyIndex == 0 ? null : now;
    return false;
  }

  void _resetDatabaseBrowserKeys() {
    _databaseBrowserKeyIndex = 0;
    _databaseBrowserLastKeyAt = null;
  }

  bool _advanceOnboardingImportKeys(LogicalKeyboardKey key, DateTime now) {
    final lastKeyAt = _onboardingImportLastKeyAt;
    if (lastKeyAt != null &&
        now.difference(lastKeyAt) > _databaseBrowserKeyTimeout) {
      _resetOnboardingImportKeys();
    }
    final expectedKey = _onboardingImportKeys[_onboardingImportKeyIndex];
    if (key == expectedKey) {
      _onboardingImportKeyIndex++;
      _onboardingImportLastKeyAt = now;
      if (_onboardingImportKeyIndex == _onboardingImportKeys.length) {
        _resetOnboardingImportKeys();
        return true;
      }
      return false;
    }
    _onboardingImportKeyIndex = key == _onboardingImportKeys.first ? 1 : 0;
    _onboardingImportLastKeyAt = _onboardingImportKeyIndex == 0 ? null : now;
    return false;
  }

  void _resetOnboardingImportKeys() {
    _onboardingImportKeyIndex = 0;
    _onboardingImportLastKeyAt = null;
  }

  Future<void> _openDatabaseBrowser() async {
    if (kIsWeb || _databaseBrowserOpen || !mounted) return;
    final databasePath = ref.read(sqlRuntimeProvider).dbPath;
    if (databasePath == null) return;
    _databaseBrowserOpen = true;
    try {
      final catalog = ref.read(translationControllerProvider).catalog;
      await showDialog<void>(
        context: context,
        builder: (_) => DatabaseBrowserDialog(
          databasePath: databasePath,
          catalog: catalog,
          initialMode: SqlAbstractionMode.simple,
          sqlExecutor: ref
              .read(sqlRuntimeProvider.notifier)
              .executeWithSnapshot,
        ),
      );
    } finally {
      _databaseBrowserOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final exam = widget._exam;
    final translationState = exam == null
        ? ref.watch(translationControllerProvider)
        : null;
    final catalog = exam?.catalog ?? translationState!.catalog;
    final locale = translationState?.locale ?? Locale(catalog.locale);
    final projectName =
        exam?.title ?? _activeProjectName ?? catalog.text('project.untitled');
    final onboarding = _useDefaultOnboarding && _activeOnboarding != null
        ? _availableOnboarding(defaultNodeQlOnboarding(catalog))
        : _activeOnboarding;
    if (exam == null &&
        !kIsWeb &&
        (_workshopMode || ref.watch(workshopAdminPanelProvider) != null)) {
      return _WorkshopProviderScope(
        onExit: _exitWorkshop,
        projectName: _workshopMode ? projectName : null,
      );
    }
    // Keep this shell reactive to workspace edits; autosave itself is driven
    // by the listeners registered in initState rather than by build().
    ref.watch(workspaceProvider.select((state) => state.revision));
    ref.watch(workspaceTabsProvider.select((state) => state.revision));
    final workspaceRoots = ref.read(workspaceProvider).roots;
    final runtimeState = ref.watch(sqlRuntimeProvider);
    final runtime = exam == null
        ? runtimeState
        : SqlRuntimeState(
            schemas: runtimeState.schemas,
            lastRows: exam.resultRows,
            lastMessage: exam.resultMessage,
          );
    final mode = ref.watch(sqlModeProvider);
    final columnLinkMode = ref.watch(
      workspaceProvider.select((state) => state.columnLinkMode),
    );
    final pluginState = kIsWeb || exam != null
        ? const PluginPaletteState()
        : ref.watch(pluginPaletteProvider);
    final executionRoots = exam == null
        ? ref.read(workspaceTabsProvider.notifier).executionRoots()
        : examSafeRoots(
            workspaceRoots,
            {for (final schema in runtime.schemas) schema.name: schema.columns},
            examTabQueries(
              ref.read(workspaceTabsProvider.notifier).toProjectJson(),
            ),
          );
    final compileResult = _compiler.compileWorkspace(
      executionRoots,
      pluginBlocks: pluginState.blocksByQualifiedId,
    );
    final sql = compileResult.sql;
    if (exam == null) {
      _scheduleLivePreview(
        sql,
        runtime.dbPath,
        requiresManualExecution: requiresManualSqlExecution(executionRoots),
      );
    }
    final nodeDiagnostics = _nodeDiagnostics(
      catalog: catalog,
      mode: mode,
      roots: workspaceRoots,
      runtime: runtime,
      compileResult: compileResult,
    );
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        if (exam == null) ...const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.keyS, meta: true):
              _SaveProjectIntent(),
          SingleActivator(LogicalKeyboardKey.keyS, control: true):
              _SaveProjectIntent(),
          SingleActivator(LogicalKeyboardKey.keyN, meta: true, shift: true):
              _NewProjectIntent(),
          SingleActivator(LogicalKeyboardKey.keyN, control: true, shift: true):
              _NewProjectIntent(),
          SingleActivator(LogicalKeyboardKey.keyO, meta: true, shift: true):
              _OpenProjectIntent(),
          SingleActivator(LogicalKeyboardKey.keyO, control: true, shift: true):
              _OpenProjectIntent(),
          SingleActivator(LogicalKeyboardKey.keyS, meta: true, shift: true):
              _SaveProjectAsIntent(),
          SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true):
              _SaveProjectAsIntent(),
        },
        if (!_showCustomSqlEditor &&
            (exam?.enabled ?? true)) ...const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.tab, control: true):
              _CycleWorkspaceTabIntent(),
          SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true):
              _CycleWorkspaceTabIntent(backwards: true),
        },
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          if (exam == null) ...{
            _SaveProjectIntent: CallbackAction<_SaveProjectIntent>(
              onInvoke: (_) {
                unawaited(_saveProject(context));
                return null;
              },
            ),
            _NewProjectIntent: CallbackAction<_NewProjectIntent>(
              onInvoke: (_) {
                unawaited(_newProject(context));
                return null;
              },
            ),
            _OpenProjectIntent: CallbackAction<_OpenProjectIntent>(
              onInvoke: (_) {
                unawaited(_openProject(context));
                return null;
              },
            ),
            _SaveProjectAsIntent: CallbackAction<_SaveProjectAsIntent>(
              onInvoke: (_) {
                unawaited(_saveProjectAs(context));
                return null;
              },
            ),
          },
          _CycleWorkspaceTabIntent: CallbackAction<_CycleWorkspaceTabIntent>(
            onInvoke: (intent) {
              if (ref.read(workspaceProvider).draggingId == null &&
                  ref
                      .read(workspaceTabsProvider.notifier)
                      .cycleTab(backwards: intent.backwards)) {
                _workspaceFocus.requestFocus();
              }
              return null;
            },
          ),
        },
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: SafeArea(
            child: Stack(
              key: _onboardingLayerKey,
              children: [
                Column(
                  children: [
                    _TopBar(
                      catalog: catalog,
                      projectName: projectName,
                      languageChoices:
                          translationState?.languageChoices ?? const [],
                      localeCode: locale.toLanguageTag(),
                      onLocale: (code) => ref
                          .read(translationControllerProvider.notifier)
                          .setLocaleTag(code),
                      onManageLanguages: () => _openLanguageManager(context),
                      onPickDb: () =>
                          ref.read(sqlRuntimeProvider.notifier).pickDatabase(),
                      mountedDatabaseName: kIsWeb && runtime.dbPath != null
                          ? p.basename(runtime.dbPath!)
                          : null,
                      canBrowseDb: runtime.dbPath != null,
                      onBrowseDb: () => unawaited(_openDatabaseBrowser()),
                      examActions: exam?.toolbarActions,
                      onExecuteGuarded: exam != null
                          ? exam.enabled &&
                                    exam.onRun != null &&
                                    sql.trim().isNotEmpty
                                ? () => exam.onRun!(sql.trim())
                                : null
                          : () {
                              if (compileResult.sql.trim().isEmpty) {
                                ref
                                    .read(sqlRuntimeProvider.notifier)
                                    .setMessage(
                                      compileResult.warnings.isEmpty
                                          ? catalog.text('runtime.noExecutable')
                                          : _visibleCompileWarnings(
                                              catalog: catalog,
                                              mode: mode,
                                              warnings: compileResult.warnings,
                                            ),
                                    );
                                return;
                              }
                              unawaited(
                                _runProgram(
                                  compileResult,
                                  compileResult.warnings.isEmpty
                                      ? null
                                      : catalog.text(
                                          'runtime.executedWithWarnings',
                                          {
                                            'warnings': _visibleCompileWarnings(
                                              catalog: catalog,
                                              mode: mode,
                                              warnings: compileResult.warnings,
                                            ),
                                          },
                                        ),
                                ),
                              );
                            },
                      columnLinkMode: columnLinkMode,
                      onColumnLinkModeChanged: exam?.enabled == false
                          ? null
                          : () => ref
                                .read(workspaceProvider.notifier)
                                .setColumnLinkMode(!columnLinkMode),
                      mode: mode,
                      onModeChanged: (next) =>
                          ref.read(sqlModeProvider.notifier).setMode(next),
                      onSettings: exam == null
                          ? () => _openSettings(context)
                          : exam.onSettings,
                      showExamEntry: widget.onOpenExam != null,
                      onOpenExam:
                          _autosaveReady &&
                              !_openingExam &&
                              !_projectLoadInProgress
                          ? _openExamMode
                          : null,
                      onOnboarding: _startDefaultOnboarding,
                      databaseToolsKey:
                          _onboardingTargetKeys[OnboardingTarget
                              .databaseTools]!,
                      workshopKey:
                          _onboardingTargetKeys[OnboardingTarget.workshop]!,
                      onWorkshop: _enterWorkshop,
                      onDiagnostics: () => _openBlockDiagnostics(context),
                    ),
                    if (exam == null)
                      ProjectTabsBar(
                        projects: ref.watch(openProjectsProvider),
                        activeProjectId: _activeProjectId,
                        catalog: catalog,
                        enabled: _canChangeProject && !_projectPickerOpen,
                        onSelect: (id) => unawaited(_switchProject(id)),
                        onClose: (id) => unawaited(_closeProject(id)),
                        onOpen: () => unawaited(_openProject(context)),
                        onNew: () => unawaited(_newProject(context)),
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final layout = ref.watch(workbenchLayoutProvider);
                          final compact = constraints.maxWidth < 1180;
                          final paletteWidth = compact
                              ? layout.paletteWidth.clamp(200.0, 280.0)
                              : layout.paletteWidth;
                          final runtimeExtents = _runtimeDockExtents(
                            size: constraints.biggest,
                            layout: layout,
                          );
                          final workspaceWidth = math.max(
                            0.0,
                            constraints.maxWidth - 78.0 - paletteWidth,
                          );
                          final workspaceRightInset = runtimeExtents.$1
                              .clamp(0.0, math.max(0.0, workspaceWidth - 120.0))
                              .toDouble();
                          final ideRightInset = runtimeExtents.$1
                              .clamp(
                                0.0,
                                math.max(0.0, constraints.maxWidth - 120.0),
                              )
                              .toDouble();
                          final workspaceBottomInset =
                              switch (layout.runtimePanelLayout) {
                                RuntimePanelLayoutMode.rightSplit => 0.0,
                                RuntimePanelLayoutMode.commandBottom ||
                                RuntimePanelLayoutMode.previewBottom =>
                                  runtimeExtents.$2,
                              };
                          final editor = Stack(
                            children: [
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                bottom: workspaceBottomInset,
                                child: _showCustomSqlEditor
                                    ? Padding(
                                        padding: EdgeInsetsDirectional.only(
                                          end: ideRightInset,
                                        ),
                                        child: _SqlIdePane(
                                          controller: _customSqlController,
                                          runtime: runtime,
                                          catalog: catalog,
                                          executing: _executingCustomSql,
                                          onExecute:
                                              _executeCustomSqlFromEditor,
                                          onCreateNodes:
                                              _createNodesFromCustomSql,
                                          onClear: _clearCustomSqlEditor,
                                          onClose: () =>
                                              _toggleCustomSqlEditor(sql),
                                        ),
                                      )
                                    : Row(
                                        children: [
                                          _CategoryRail(
                                            active: _activeCategory,
                                            hasPlugins:
                                                pluginState.entries.isNotEmpty,
                                            catalog: catalog,
                                            onSelect: (next) => setState(
                                              () => _activeCategory = next,
                                            ),
                                          ),
                                          KeyedSubtree(
                                            key:
                                                _onboardingTargetKeys[OnboardingTarget
                                                    .nodePalette],
                                            child: AnimatedSize(
                                              duration: Duration(
                                                milliseconds:
                                                    layout.reduceMotion
                                                    ? 0
                                                    : (layout.highRefreshMode
                                                          ? 240
                                                          : 300),
                                              ),
                                              curve: Curves.easeOutQuart,
                                              alignment: AlignmentDirectional
                                                  .centerStart,
                                              clipBehavior: Clip.hardEdge,
                                              child: _Palette(
                                                key: const ValueKey<String>(
                                                  'node-palette',
                                                ),
                                                category: _activeCategory,
                                                runtime: runtime,
                                                mode: mode,
                                                localeCode: locale.languageCode,
                                                catalog: catalog,
                                                width: paletteWidth,
                                                pluginEntries:
                                                    pluginState.entries,
                                                onAdd: (type, defaults) {
                                                  final controller = ref.read(
                                                    workspaceProvider.notifier,
                                                  );
                                                  controller.addTemplate(
                                                    type,
                                                    controller
                                                        .suggestedTemplatePosition(
                                                          type,
                                                        ),
                                                    defaults: defaults,
                                                  );
                                                  if (exam != null) {
                                                    _workspaceFocus
                                                        .requestFocus();
                                                  }
                                                },
                                              ),
                                            ),
                                          ),
                                          _ThrottledResizeHandle(
                                            value: layout.paletteWidth,
                                            resetValue: 250,
                                            axis: _ResizeAxis.horizontal,
                                            deltaMultiplier:
                                                Directionality.of(context) ==
                                                    TextDirection.rtl
                                                ? -1
                                                : 1,
                                            minValue: 200,
                                            maxValue: 520,
                                            highRefreshMode:
                                                layout.highRefreshMode,
                                            reduceMotion: layout.reduceMotion,
                                            onChanged: ref
                                                .read(
                                                  workbenchLayoutProvider
                                                      .notifier,
                                                )
                                                .setPaletteWidth,
                                          ),
                                          Expanded(
                                            child: KeyedSubtree(
                                              key:
                                                  _onboardingTargetKeys[OnboardingTarget
                                                      .workspace],
                                              child: Stack(
                                                children: [
                                                  PositionedDirectional(
                                                    top: 0,
                                                    start: 0,
                                                    end: workspaceRightInset,
                                                    bottom: 0,
                                                    child: Column(
                                                      children: [
                                                        Expanded(
                                                          child: _WorkspaceCanvas(
                                                            key:
                                                                const ValueKey<
                                                                  String
                                                                >(
                                                                  'workspace-canvas',
                                                                ),
                                                            focusNode:
                                                                _workspaceFocus,
                                                            transform:
                                                                _transform,
                                                            paletteWidth:
                                                                72.0 +
                                                                paletteWidth,
                                                            columnLinkManagerTopInset:
                                                                _workspaceTabsHeight,
                                                            diagnostics:
                                                                nodeDiagnostics,
                                                            onSaveProject:
                                                                exam == null
                                                                ? () =>
                                                                      _saveProject(
                                                                        context,
                                                                      )
                                                                : exam.onSave ??
                                                                      () async {},
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  PositionedDirectional(
                                                    top: 0,
                                                    start: 0,
                                                    end: workspaceRightInset,
                                                    child: _WorkspaceTabsBar(
                                                      catalog: catalog,
                                                      onWorkspaceSelected:
                                                          _workspaceFocus
                                                              .requestFocus,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                              _FloatingRuntimeWindows(
                                sql: sql,
                                runtime: runtime,
                                mode: mode,
                                localeCode: locale.languageCode,
                                catalog: catalog,
                                layout: layout,
                                customMode: _showCustomSqlEditor,
                                onToggleCustomMode: () =>
                                    _toggleCustomSqlEditor(sql),
                              ),
                            ],
                          );
                          return exam?.enabled == false
                              ? ExcludeFocus(
                                  child: IgnorePointer(child: editor),
                                )
                              : editor;
                        },
                      ),
                    ),
                  ],
                ),
                if (onboarding != null)
                  Positioned.fill(
                    top: _workbenchToolbarHeight,
                    child: NodeQlOnboardingOverlay(
                      definition: onboarding,
                      stepIndex: _onboardingStepIndex,
                      targetRectFor: (target) => _onboardingTargetRect(
                        target,
                      )?.shift(const Offset(0, -_workbenchToolbarHeight)),
                      onNext: _advanceOnboarding,
                      onSkip: _stopOnboarding,
                      catalog: catalog,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _startDefaultOnboarding() {
    setState(() {
      _activeOnboarding = _availableOnboarding(
        defaultNodeQlOnboarding(
          ref.read(translationControllerProvider).catalog,
        ),
      );
      _useDefaultOnboarding = true;
      _onboardingStepIndex = 0;
    });
  }

  Future<void> _importOnboarding() async {
    final selected = await FilePicker.pickFile(
      dialogTitle: 'Onboarding-Walkthrough auswählen',
      type: FileType.custom,
      allowedExtensions: const <String>['json'],
    );
    final path = await pickedFilePath(selected);
    if (path == null) return;
    try {
      final definition = OnboardingDefinition.fromJsonString(
        await fileAt(path).readAsString(),
      );
      if (!mounted) return;
      setState(() {
        _activeOnboarding = _availableOnboarding(definition);
        _useDefaultOnboarding = false;
        _onboardingStepIndex = 0;
      });
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Onboarding konnte nicht geladen werden: $error'),
        ),
      );
    }
  }

  OnboardingDefinition? _availableOnboarding(OnboardingDefinition definition) {
    if (!kIsWeb) return definition;
    final steps = definition.steps
        .where((step) => step.target != OnboardingTarget.workshop)
        .toList(growable: false);
    return steps.isEmpty
        ? null
        : OnboardingDefinition(name: definition.name, steps: steps);
  }

  void _advanceOnboarding() {
    final definition = _activeOnboarding;
    if (definition == null) return;
    setState(() {
      if (_onboardingStepIndex == definition.steps.length - 1) {
        _activeOnboarding = null;
        unawaited(ref.read(onboardingLaunchProvider.notifier).markSeen());
      } else {
        _onboardingStepIndex += 1;
      }
    });
  }

  void _stopOnboarding() {
    setState(() => _activeOnboarding = null);
    unawaited(ref.read(onboardingLaunchProvider.notifier).markSeen());
  }

  Rect? _onboardingTargetRect(OnboardingTarget target) {
    final layerContext = _onboardingLayerKey.currentContext;
    final targetContext = _onboardingTargetKeys[target]?.currentContext;
    if (layerContext == null || targetContext == null) return null;
    final layer = layerContext.findRenderObject();
    final targetBox = targetContext.findRenderObject();
    if (layer is! RenderBox || targetBox is! RenderBox || !targetBox.hasSize) {
      return null;
    }
    return targetBox.localToGlobal(Offset.zero, ancestor: layer) &
        targetBox.size;
  }

  void _scheduleLivePreview(
    String sql,
    String? databasePath, {
    required bool requiresManualExecution,
  }) {
    final normalizedSql = sql.trim();
    if (_projectLoadInProgress ||
        _showCustomSqlEditor ||
        databasePath == null ||
        normalizedSql.isEmpty ||
        requiresManualExecution) {
      _livePreviewDebounce?.cancel();
      _queuedLivePreviewSql = null;
      return;
    }
    final databaseChanged = _livePreviewDatabasePath != databasePath;
    if (databaseChanged) {
      _livePreviewDatabasePath = databasePath;
      _lastLivePreviewSql = '';
      _queuedLivePreviewSql = null;
    }
    if (normalizedSql == _lastLivePreviewSql ||
        normalizedSql == _queuedLivePreviewSql) {
      return;
    }
    _livePreviewDebounce?.cancel();
    final delay = kIsWeb && databaseChanged
        ? Duration.zero
        : const Duration(milliseconds: 420);
    _livePreviewDebounce = Timer(delay, () {
      unawaited(_executeLivePreview(normalizedSql, databasePath));
    });
  }

  Future<void> _executeLivePreview(String sql, String databasePath) async {
    if (!mounted ||
        _projectLoadInProgress ||
        _livePreviewDatabasePath != databasePath) {
      return;
    }
    if (_livePreviewExecuting) {
      _queuedLivePreviewSql = sql;
      return;
    }
    if (sql == _lastLivePreviewSql) return;
    _livePreviewExecuting = true;
    final projectId = _activeProjectId;
    try {
      await ref.read(sqlRuntimeProvider.notifier).executeReadOnlyPreview(sql);
      if (mounted && projectId == _activeProjectId) _lastLivePreviewSql = sql;
    } finally {
      _livePreviewExecuting = false;
      final queued = _queuedLivePreviewSql;
      _queuedLivePreviewSql = null;
      final queuedDatabasePath = _livePreviewDatabasePath;
      if (mounted &&
          queued != null &&
          queued != _lastLivePreviewSql &&
          queuedDatabasePath != null) {
        unawaited(_executeLivePreview(queued, queuedDatabasePath));
      }
    }
  }

  Future<void> _runProgram(
    SqlCompileResult compiled,
    String? warningMessage,
  ) async {
    final runtime = ref.read(sqlRuntimeProvider.notifier);
    final needsApproval = sqlAccessesOtherFiles(compiled.sql);
    if (needsApproval) {
      final projectId = _activeProjectId;
      final approved = await _confirmRisk(
        title: 'security.otherFiles.title',
        message: 'security.otherFiles.message',
        detail: compiled.sql,
        confirm: 'security.otherFiles.confirm',
      );
      if (!approved || projectId != _activeProjectId) return;
    }
    final execution = runtime.executeProgram(
      compiled.program,
      allowOtherFiles: needsApproval,
    );
    if (warningMessage != null) runtime.setMessage(warningMessage);
    await execution;
  }

  Future<bool> _confirmRisk({
    required String title,
    required String message,
    required String detail,
    required String confirm,
  }) async {
    final catalog = ref.read(translationControllerProvider).catalog;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(catalog.text(title)),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(catalog.text(message)),
                const SizedBox(height: 12),
                SelectableText(
                  detail,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey<String>('security-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: Text(catalog.text('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('security-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(catalog.text(confirm)),
          ),
        ],
      ),
    );
    return approved ?? false;
  }

  void _toggleCustomSqlEditor(String generatedSql) {
    if (!_showCustomSqlEditor &&
        _customSqlController.text.trim().isEmpty &&
        generatedSql.trim().isNotEmpty) {
      _customSqlController.value = TextEditingValue(
        text: generatedSql,
        selection: TextSelection.collapsed(offset: generatedSql.length),
      );
    }
    setState(() => _sqlEditorRequested = !_sqlEditorRequested);
  }

  Future<void> _executeCustomSqlFromEditor() async {
    final sql = _customSqlController.text.trim();
    final runtime = ref.read(sqlRuntimeProvider);
    if (sql.isEmpty || runtime.dbPath == null || _executingCustomSql) return;
    setState(() => _executingCustomSql = true);
    await ref.read(sqlRuntimeProvider.notifier).executeWithSnapshot(sql);
    if (mounted) setState(() => _executingCustomSql = false);
  }

  void _clearCustomSqlEditor() {
    _customSqlController.clear();
    setState(() {});
  }

  void _createNodesFromCustomSql() {
    final result = SqlToNodesCompiler().compile(_customSqlController.text);
    final catalog = ref.read(translationControllerProvider).catalog;
    if (!result.hasNodes) {
      final detail = result.warnings.isEmpty
          ? catalog.text('runtime.ideImportNone')
          : result.warnings.first;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(detail)));
      return;
    }
    ref
        .read(workspaceTabsProvider.notifier)
        .addImportedWorkspace(
          result.roots,
          name: catalog.text('runtime.ideImportTab'),
        );
    setState(() => _sqlEditorRequested = false);
    final warningSuffix = result.warnings.isEmpty
        ? ''
        : catalog.text('runtime.ideImportPartial', <String, Object?>{
            'count': result.warnings.length,
          });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${catalog.text('runtime.ideImportSuccess', <String, Object?>{'count': result.importedStatementCount})}$warningSuffix',
        ),
      ),
    );
  }

  Future<void> _initializeAutosave() async {
    try {
      final restored = await _restoreAutosave();
      if (kIsWeb && !restored && mounted) {
        await _loadWebDemoProject();
      }
    } finally {
      if (mounted) {
        _captureActiveProject();
        await _restoreOpenTabs();
        // Only now does the registry list every tab again.
        if (_newApproval) await _saveProjectRegistry();
      }
      if (mounted) {
        setState(() => _autosaveReady = true);
        await _syncRecentProjectsToNativeMenu();
      }
    }
  }

  Future<void> _loadWebDemoProject() async {
    final support = await getApplicationSupportDirectory();
    if (!mounted) return;
    final databasePath = createWebDemoDatabase(
      directoryPath: p.join(support.path, 'web_demo'),
    );
    final query = SqlToNodesCompiler().compile(webDemoQuery);
    final workspace = ref.read(workspaceProvider.notifier);
    workspace.loadFromJsonString(
      jsonEncode(<String, dynamic>{
        'roots': query.roots.map((root) => root.toJson()).toList(),
        'scale': 1,
        'pan': <String, double>{'dx': 0, 'dy': 0},
      }),
    );
    final demoRoot = ref.read(workspaceProvider).roots.single;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(ref.read(workspaceProvider).roots.firstOrNull, demoRoot)) {
        return;
      }
      workspace.applyRenderMetricsToLayout();
    });
    ref
        .read(workspaceTabsProvider.notifier)
        .resetToCurrentWorkspace(name: 'Top Math scores');
    _activeProjectName = 'NodeQL Demo';
    await ref
        .read(sqlRuntimeProvider.notifier)
        .attachDatabasePath(databasePath);
    if (mounted) await _writeAutosave();
  }

  void _scheduleAutosave() {
    _autosaveDebounce?.cancel();
    if (!_autosaveReady || _projectLoadInProgress || _quitting) return;
    _autosaveDebounce = Timer(
      const Duration(milliseconds: 550),
      _persistSession,
    );
  }

  /// Keeps the tab markers and the on-disk session up to date.
  Future<void> _persistSession() async {
    if (!mounted || _projectLoadInProgress || _workshopMode) return;
    _captureActiveProject();
    await _writeAutosave();
    if (!mounted || _quitting) return;
    try {
      await _saveProjectRegistry();
    } catch (_) {
      // Best-effort, like the autosave. The next change retries.
    }
  }

  Future<void> _openExamMode() async {
    final openExam = widget.onOpenExam;
    if (openExam == null || _openingExam || _projectLoadInProgress) return;
    setState(() => _openingExam = true);
    try {
      await _pendingSave;
      if (!mounted) return;
      if (_autosaveEnabledForProject) {
        _autosaveDebounce?.cancel();
        await _writeAutosave(reportFailure: true);
      } else {
        await _saveProject(context);
        if (_activeProjectPath == null) return;
      }
      if (mounted) await openExam();
    } catch (_) {
      if (!mounted) return;
      final catalog = ref.read(translationControllerProvider).catalog;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(catalog.text('exam.transitionError'))),
      );
    } finally {
      if (mounted) setState(() => _openingExam = false);
    }
  }

  Future<void> _writeAutosave({bool reportFailure = false}) async {
    if (!_autosaveEnabledForProject || _projectLoadInProgress) return;
    // Snapshot both the project identity and its contents before the first
    // await. A project can be switched while the support directory is being
    // resolved; writing with the later active id would otherwise place the
    // old workspace in the new project's autosave file.
    final projectId = _activeProjectId;
    final payload = jsonEncode(_projectEnvelope());
    try {
      final autosave = await _snapshotFile(projectId);
      if (_projectLoadInProgress || projectId != _activeProjectId) return;
      await autosave.writeAsString(payload, flush: true);
    } catch (_) {
      if (reportFailure) rethrow;
      // Autosave is best-effort. A later workspace change retries the write.
    }
  }

  Future<File> _snapshotFile(String projectId) async {
    final support = await getApplicationSupportDirectory();
    return fileAt(p.join(support.path, 'nodeql_autosave_$projectId.nodeql'));
  }

  Future<void> _deleteSnapshot(String projectId) async {
    final snapshot = await _snapshotFile(projectId);
    if (await snapshot.exists()) await snapshot.delete();
  }

  /// The content to restore for a project: unsaved work from its snapshot, or
  /// else its file. A null fingerprint means the content counts as saved.
  Future<({String source, String? savedFingerprint})?> _readStoredProject(
    String projectId, {
    required String? path,
    required String? savedFingerprint,
  }) async {
    final support = await getApplicationSupportDirectory();
    String? snapshot;
    for (final name in <String>[
      'nodeql_autosave_$projectId.nodeql',
      'nodeql_autosave_$projectId.sqp',
      'scratchql_autosave_$projectId.scratchql',
      'scratchql_autosave_$projectId.sqp',
    ]) {
      final file = fileAt(p.join(support.path, name));
      if (!await file.exists()) continue;
      snapshot = await _readBoundedProjectSource(file);
      if (snapshot != null && snapshot.trim().isEmpty) snapshot = null;
      break;
    }
    if (snapshot != null &&
        savedFingerprint != null &&
        projectFingerprint(snapshot) != savedFingerprint) {
      return (source: snapshot, savedFingerprint: savedFingerprint);
    }
    if (path != null && await fileAt(path).exists()) {
      try {
        final source = await _readBoundedProjectSource(fileAt(path));
        if (source != null && source.trim().isNotEmpty) {
          return (source: source, savedFingerprint: null);
        }
      } catch (_) {}
    }
    if (snapshot == null) return null;
    // Without a readable file or a recorded save, this work exists only here.
    return (
      source: snapshot,
      savedFingerprint: savedFingerprint != null && path == null ? null : '',
    );
  }

  Map<String, dynamic>? _sessionEntry(String projectId) =>
      _sessionEntries.where((e) => e['id'] == projectId).firstOrNull;

  Future<bool> _restoreAutosave() async {
    await _loadProjectRegistry();
    final session = _sessionEntry(_activeProjectId);
    final entry =
        session ??
        _recentProjects.where((p) => p['id'] == _activeProjectId).firstOrNull;
    if (entry != null) {
      _activeProjectName = entry['name']?.toString();
      _activeProjectBookmark = entry['securityBookmark'] as String?;
      _activeProjectPath = await _restoreProjectPath(entry);
    }
    final stored = await _readStoredProject(
      _activeProjectId,
      path: _activeProjectPath,
      savedFingerprint: session?['savedFingerprint'] as String?,
    );
    if (stored == null) return false;
    await _loadProjectPayload(stored.source, projectPath: _activeProjectPath);
    _savedFingerprint = stored.savedFingerprint;
    _customSqlController.text = session?['customSql'] as String? ?? '';
    _sqlEditorRequested = session?['showSqlEditor'] as bool? ?? false;
    return true;
  }

  /// Brings back the other tabs of the last run without activating them.
  Future<void> _restoreOpenTabs() async {
    if (_sessionEntries.isEmpty) return;
    final open = ref.read(openProjectsProvider.notifier);
    final active = open.find(_activeProjectId)!;
    final restored = <OpenProject>[];
    for (final entry in _sessionEntries) {
      final id = '${entry['id']}';
      if (id == _activeProjectId) {
        restored.add(active);
        continue;
      }
      try {
        final path = await _restoreProjectPath(entry);
        final stored = await _readStoredProject(
          id,
          path: path,
          savedFingerprint: entry['savedFingerprint'] as String?,
        );
        if (stored == null) continue;
        restored.add(
          OpenProject(
            id: id,
            name: '${entry['name']}',
            path: path,
            bookmark: entry['securityBookmark'] as String?,
            source: stored.source,
            savedFingerprint:
                stored.savedFingerprint ?? projectFingerprint(stored.source),
            customSql: entry['customSql'] as String? ?? '',
            showSqlEditor: entry['showSqlEditor'] as bool? ?? false,
          ),
        );
      } catch (_) {
        // One unreadable project must not keep the others closed.
      }
    }
    if (!restored.contains(active)) restored.add(active);
    if (mounted) open.replaceAll(restored);
  }

  Future<AppExitResponse> _handleExitRequest() async {
    if (!_autosaveReady) return AppExitResponse.exit;
    if (_projectLoadInProgress ||
        _projectSaveAsInProgress ||
        _projectPickerOpen) {
      return AppExitResponse.cancel;
    }
    setState(() => _projectPickerOpen = true);
    try {
      await _pendingSave;
      _autosaveDebounce?.cancel();
      // In a workshop the canvas holds the exercise, not the project, which
      // was captured when the workshop opened.
      if (!_workshopMode) {
        _captureActiveProject();
        await _writeAutosave();
      }
      if (!mounted) return AppExitResponse.exit;
      final dirty = ref
          .read(openProjectsProvider)
          .where((project) => project.isDirty)
          .toList();
      if (dirty.isNotEmpty) {
        final catalog = ref.read(translationControllerProvider).catalog;
        final save = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(catalog.text('project.quitTitle')),
            content: Text(
              catalog.text('project.quitMessage', {
                'names': dirty.map((project) => project.name).join(', '),
              }),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(catalog.text('project.closeCancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(catalog.text('project.quitDiscard')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(catalog.text('project.quitSave')),
              ),
            ],
          ),
        );
        if (save == null || !mounted) return AppExitResponse.cancel;
        if (save) {
          for (final project in dirty) {
            if (!await _saveBeforeExit(project)) return AppExitResponse.cancel;
          }
        } else {
          await _discardBeforeExit(dirty);
        }
      }
      await _saveProjectRegistry();
      return AppExitResponse.exit;
    } finally {
      if (mounted) setState(() => _projectPickerOpen = false);
    }
  }

  /// Returns false when the project is still unsaved, which keeps the app open.
  Future<bool> _saveBeforeExit(OpenProject project) async {
    final path = project.path;
    if (path != null) {
      try {
        await fileAt(path).writeAsString(project.source, flush: true);
      } on Object catch (error) {
        if (mounted) _showSaveFailed(project.name, error);
        return false;
      }
      final fingerprint = projectFingerprint(project.source);
      if (project.id == _activeProjectId) _savedFingerprint = fingerprint;
      ref
          .read(openProjectsProvider.notifier)
          .remember(
            OpenProject(
              id: project.id,
              name: project.name,
              path: path,
              bookmark: project.bookmark,
              source: project.source,
              savedFingerprint: fingerprint,
              runtime: project.runtime,
              customSql: project.customSql,
              showSqlEditor: project.showSqlEditor,
            ),
          );
      return true;
    }
    // A project without a file needs "Save As", which works on the active one.
    if (_workshopMode) {
      _exitWorkshop();
      await WidgetsBinding.instance.endOfFrame;
    }
    setState(() => _projectPickerOpen = false);
    await _switchProject(project.id);
    if (!mounted || _activeProjectId != project.id) return false;
    await _saveProject(context);
    if (!mounted) return false;
    setState(() => _projectPickerOpen = true);
    return _activeProjectId != project.id;
  }

  Future<void> _discardBeforeExit(List<OpenProject> dirty) async {
    _quitting = true;
    final open = ref.read(openProjectsProvider.notifier);
    for (final project in dirty) {
      await _deleteSnapshot(project.id);
      final path = project.path;
      if (path == null || !await fileAt(path).exists()) open.close(project.id);
    }
    final remaining = ref.read(openProjectsProvider);
    if (!remaining.any((project) => project.id == _activeProjectId)) {
      _activeProjectId =
          remaining.firstOrNull?.id ??
          'project_${DateTime.now().microsecondsSinceEpoch}';
    }
  }

  void _showSaveFailed(String name, Object error) {
    final catalog = ref.read(translationControllerProvider).catalog;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          catalog.text('project.saveFailed', {'name': name, 'error': error}),
        ),
      ),
    );
  }

  Future<void> _newProject(BuildContext context) async {
    if (!_canChangeProject || _projectPickerOpen) return;
    setState(() => _projectPickerOpen = true);
    try {
      final catalog = ref.read(translationControllerProvider).catalog;
      final createDb = ValueNotifier<bool>(true);
      final autosaveProject = ValueNotifier<bool>(true);
      final projectName = TextEditingController(text: 'NodeQL Project');
      final dbName = TextEditingController(text: 'nodeql_project');
      final yes = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(catalog.text('project.new.title')),
          content: ValueListenableBuilder<bool>(
            valueListenable: createDb,
            builder: (context, value, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(catalog.text('project.new.openTab')),
                const SizedBox(height: 10),
                TextField(
                  controller: projectName,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: catalog.text('project.new.projectName'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Checkbox(
                      value: value,
                      onChanged: (v) => createDb.value = v ?? false,
                    ),
                    Expanded(
                      child: Text(catalog.text('project.new.createDatabase')),
                    ),
                  ],
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: autosaveProject,
                  builder: (context, autosaveEnabled, _) => Row(
                    children: [
                      Checkbox(
                        value: autosaveEnabled,
                        onChanged: (v) => autosaveProject.value = v ?? true,
                      ),
                      Expanded(
                        child: Text(catalog.text('project.new.autosave')),
                      ),
                    ],
                  ),
                ),
                if (value)
                  TextField(
                    controller: dbName,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: catalog.text('project.new.databaseName'),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(catalog.text('common.no')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(catalog.text('common.yes')),
            ),
          ],
        ),
      );
      if (yes == true) {
        final selectedDirectory = kIsWeb
            ? (await getApplicationSupportDirectory()).path
            : await FilePicker.getDirectoryPath(
                dialogTitle: catalog.text('project.new.directoryDialog'),
              );
        if (selectedDirectory == null) {
          dbName.dispose();
          projectName.dispose();
          createDb.dispose();
          return;
        }
        final projectDirectory = directoryAt(selectedDirectory);
        await projectDirectory.create(recursive: true);
        final rawProjectName = projectName.text.trim().isEmpty
            ? catalog.text('project.untitled')
            : projectName.text.trim();
        final projectPath = await _availableProjectPath(
          projectDirectory,
          rawProjectName,
        );
        await _pendingSave;
        if (!mounted || !_canChangeProject) return;
        _autosaveDebounce?.cancel();
        await _writeAutosave();
        if (!mounted || !_canChangeProject) return;
        _captureActiveProject();
        setState(() => _projectLoadInProgress = true);
        try {
          _autosaveDebounce?.cancel();
          _livePreviewDebounce?.cancel();
          _unconnectedDatabase = null;
          ref.read(sqlRuntimeProvider.notifier).clearDatabase();
          _customSqlController.clear();
          _sqlEditorRequested = false;
          ref.read(workspaceProvider.notifier).resetWithRoot();
          ref
              .read(workspaceTabsProvider.notifier)
              .resetToCurrentWorkspace(
                name: catalog.text('tabs.defaultName', {'number': '1'}),
              );
          if (createDb.value) {
            try {
              await ref
                  .read(sqlRuntimeProvider.notifier)
                  .createEmptyDatabase(
                    preferredName: dbName.text,
                    directoryPath: projectDirectory.path,
                  );
            } catch (e) {
              ref
                  .read(sqlRuntimeProvider.notifier)
                  .setMessage(
                    catalog.text('project.createDatabaseFailed', {'error': e}),
                  );
            }
          }
          setState(() {
            _activeProjectPath = projectPath;
            _activeProjectId =
                'project_${DateTime.now().microsecondsSinceEpoch}';
            _activeProjectName = rawProjectName;
            _savedFingerprint = null;
            _autosaveEnabledForProject = autosaveProject.value;
            _upsertRecentProject();
          });
          final payload = jsonEncode(_projectEnvelope());
          await fileAt(projectPath).writeAsString(payload, flush: true);
          _savedFingerprint = projectFingerprint(payload);
          await _rememberProjectBookmark(projectPath);
          _upsertRecentProject();
          _captureActiveProject();
          await _saveProjectRegistry();
          await _syncRecentProjectsToNativeMenu();
        } finally {
          _projectLoadInProgress = false;
          if (mounted) {
            setState(() {});
            _scheduleAutosave();
          }
        }
      }
      dbName.dispose();
      projectName.dispose();
      createDb.dispose();
      autosaveProject.dispose();
    } finally {
      if (mounted) setState(() => _projectPickerOpen = false);
    }
  }

  Future<void> _saveProjectAs(BuildContext context) async {
    if (_projectLoadInProgress ||
        _projectSaveAsInProgress ||
        _projectPickerOpen) {
      return;
    }
    setState(() => _projectSaveAsInProgress = true);
    try {
      final catalog = ref.read(translationControllerProvider).catalog;
      final previousId = _activeProjectId;
      final serializedProject = jsonEncode(_projectEnvelope());
      final savedFile = await FilePicker.saveFile(
        dialogTitle: catalog.text('project.saveDialog'),
        fileName: 'project.nodeql',
        bytes: Uint8List.fromList(utf8.encode(serializedProject)),
      );
      // The browser download API returns null even after a successful download.
      if (savedFile == null && !kIsWeb) return;
      final path = kIsWeb
          ? (_activeProjectPath ??
                p.join(
                  (await getApplicationSupportDirectory()).path,
                  'project.nodeql',
                ))
          : savedFile!.toFilePath();
      if (!mounted) return;
      setState(() {
        _activeProjectPath = path;
        _activeProjectId = 'project_${DateTime.now().millisecondsSinceEpoch}';
        _activeProjectName = _projectNameFromPath(path);
        _upsertRecentProject();
      });
      await fileAt(path).writeAsString(serializedProject, flush: true);
      await _rememberProjectBookmark(path);
      _savedFingerprint = projectFingerprint(serializedProject);
      _captureActiveProject(replacingId: previousId);
      await _deleteSnapshot(previousId);
      await _writeAutosave();
      _upsertRecentProject();
      await _saveProjectRegistry();
      await _syncRecentProjectsToNativeMenu();
    } finally {
      if (mounted) setState(() => _projectSaveAsInProgress = false);
    }
  }

  Future<void> _saveProject(BuildContext context) {
    final pendingSave = _pendingSave;
    if (pendingSave != null) return pendingSave;
    if (!_autosaveReady || _projectLoadInProgress || _projectPickerOpen) {
      return Future<void>.value();
    }

    final save = _performSaveProject(context);
    _pendingSave = save;
    return save.whenComplete(() {
      if (identical(_pendingSave, save)) {
        _pendingSave = null;
      }
    });
  }

  Future<void> _performSaveProject(BuildContext context) async {
    final path = _activeProjectPath;
    if (path == null || kIsWeb) {
      await _saveProjectAs(context);
      return;
    }

    final payload = jsonEncode(_projectEnvelope());
    await fileAt(path).writeAsString(payload, flush: true);
    _savedFingerprint = projectFingerprint(payload);
    _captureActiveProject();
    await _writeAutosave();
    _upsertRecentProject();
    await _saveProjectRegistry();
    await _syncRecentProjectsToNativeMenu();
  }

  bool get _canChangeProject =>
      _autosaveReady &&
      !_projectLoadInProgress &&
      !_projectSaveAsInProgress &&
      !_executingCustomSql &&
      !_blockDiagnosticsRunning;

  void _captureActiveProject({String? replacingId}) {
    final catalog = ref.read(translationControllerProvider).catalog;
    final source = jsonEncode(_projectEnvelope());
    ref
        .read(openProjectsProvider.notifier)
        .remember(
          OpenProject(
            id: _activeProjectId,
            name: _activeProjectName ?? catalog.text('project.untitled'),
            path: _activeProjectPath,
            bookmark: _activeProjectBookmark,
            source: source,
            savedFingerprint: _savedFingerprint ??= projectFingerprint(source),
            runtime: ref.read(sqlRuntimeProvider),
            customSql: _customSqlController.text,
            showSqlEditor: _showCustomSqlEditor,
          ),
          replacingId: replacingId,
        );
  }

  Future<void> _openProject(BuildContext context) async {
    if (!_canChangeProject || _projectPickerOpen) return;
    setState(() => _projectPickerOpen = true);
    try {
      final catalog = ref.read(translationControllerProvider).catalog;
      final result = await FilePicker.pickFiles(
        dialogTitle: catalog.text('project.openDialog'),
        type: FileType.custom,
        allowedExtensions: <String>['nodeql', 'scratchql', 'sqlq', 'sqp'],
      );
      if (result.isEmpty || !context.mounted) return;
      final paths = <String>{};
      for (final selected in result) {
        if (!context.mounted) return;
        String? path;
        try {
          path = await pickedFilePath(
            selected,
            maximumBytes: ProjectFileLimits.maxSourceBytes,
          );
          if (path == null || !context.mounted || !paths.add(path)) continue;
          final open = ref.read(openProjectsProvider.notifier).findByPath(path);
          if (open != null) {
            await _switchProject(open.id, fromPicker: true);
            continue;
          }
          final source = await _readProjectForOpening(context, path);
          if (source == null || !mounted) continue;
          final bookmark = await _createProjectBookmark(path);
          if (!mounted) return;
          final existing = _recentProjects
              .where((project) => project['path'] == path)
              .firstOrNull;
          await _activateLoadedProject(
            source: source,
            projectId:
                existing?['id']?.toString() ??
                'project_${DateTime.now().microsecondsSinceEpoch}',
            name: existing?['name']?.toString() ?? _projectNameFromPath(path),
            path: path,
            bookmark: bookmark,
          );
        } on Object catch (error) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                catalog.text('project.openFailed', {
                  'name': path == null ? selected.name : p.basename(path),
                  'error': error,
                }),
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _projectPickerOpen = false);
    }
  }

  Future<void> _closeProject(String id) async {
    if (!_canChangeProject || _projectPickerOpen) return;
    final projects = ref.read(openProjectsProvider.notifier);
    if (projects.find(id) == null) return;
    await _pendingSave;
    if (!mounted) return;
    _captureActiveProject();
    final project = projects.find(id)!;
    final catalog = ref.read(translationControllerProvider).catalog;
    setState(() => _projectPickerOpen = true);
    bool? choice = project.isDirty ? null : false;
    try {
      choice ??= await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(catalog.text('project.closeTitle')),
          content: Text(
            catalog.text('project.closeMessage', {'name': project.name}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(catalog.text('project.closeCancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(catalog.text('project.closeDiscard')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(catalog.text('project.closeSave')),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _projectPickerOpen = false);
    }
    if (choice == null || !mounted) return;
    if (choice) {
      if (project.path == null || kIsWeb) {
        await _switchProject(id);
        if (!mounted) return;
        await _saveProject(context);
        // A cancelled Save As keeps the unsaved project open.
        if (_activeProjectId == id) return;
        id = _activeProjectId;
      } else {
        try {
          await fileAt(
            project.path!,
          ).writeAsString(project.source, flush: true);
        } on Object catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  catalog.text('project.saveFailed', {
                    'name': project.name,
                    'error': error,
                  }),
                ),
              ),
            );
          }
          return;
        }
      }
    }
    if (!mounted) return;
    final remaining = ref
        .read(openProjectsProvider)
        .where((project) => project.id != id)
        .toList();
    if (_activeProjectId == id) {
      if (remaining.isNotEmpty) {
        await _switchProject(remaining.last.id);
        if (_activeProjectId == id) return;
      } else {
        _autosaveDebounce?.cancel();
        _livePreviewDebounce?.cancel();
        _unconnectedDatabase = null;
        ref.read(sqlRuntimeProvider.notifier).clearDatabase();
        ref.read(workspaceProvider.notifier).resetWithRoot();
        ref.read(workspaceTabsProvider.notifier).resetToCurrentWorkspace();
        _customSqlController.clear();
        setState(() {
          _activeProjectId = 'project_${DateTime.now().microsecondsSinceEpoch}';
          _activeProjectName = null;
          _activeProjectPath = null;
          _activeProjectBookmark = null;
          _savedFingerprint = null;
          _autosaveEnabledForProject = true;
          _sqlEditorRequested = false;
        });
        _captureActiveProject();
      }
    }
    projects.close(id);
    await _deleteSnapshot(id);
    await _saveProjectRegistry();
    if (mounted) setState(() {});
  }

  Future<String?> _readProjectForOpening(
    BuildContext context,
    String path,
  ) async {
    final source = await _readBoundedProjectSource(fileAt(path));
    if (source == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Project files must not exceed '
              '${ProjectFileLimits.maxSourceBytes ~/ (1024 * 1024)} MiB.',
            ),
          ),
        );
      }
      return null;
    }
    final inspection = _projectUpgradeService.inspect(source);
    if (inspection.kind == ProjectFileUpgradeKind.current) return source;

    final catalog = ref.read(translationControllerProvider).catalog;
    if (!inspection.canUpgrade) {
      if (!context.mounted) return null;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(catalog.text('project.upgrade.unsupportedTitle')),
          content: Text(
            catalog.text('project.upgrade.unsupportedMessage', {
              'error': inspection.message ?? inspection.sourceFormat,
            }),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(catalog.text('project.upgrade.close')),
            ),
          ],
        ),
      );
      return null;
    }

    if (!context.mounted) return null;
    final shouldUpgrade = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(catalog.text('project.upgrade.title')),
        content: Text(
          catalog.text('project.upgrade.message', {
            'format': inspection.sourceFormat,
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(catalog.text('project.upgrade.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(catalog.text('project.upgrade.confirm')),
          ),
        ],
      ),
    );
    if (shouldUpgrade != true) return null;

    final backupPath = _projectBackupPath(path);
    try {
      await fileAt(path).copy(backupPath);
      final upgraded = _projectUpgradeService.upgrade(source);
      await fileAt(path).writeAsString(upgraded, flush: true);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              catalog.text('project.upgrade.completed', {'path': backupPath}),
            ),
          ),
        );
      }
      return upgraded;
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              catalog.text('project.upgrade.failed', {'error': error}),
            ),
          ),
        );
      }
      return null;
    }
  }

  Future<String?> _readBoundedProjectSource(File file) async {
    final bytes = BytesBuilder(copy: false);
    var byteLength = 0;
    await for (final chunk in file.openRead()) {
      byteLength += chunk.length;
      if (!ProjectFileLimits.allowsSourceSize(byteLength)) return null;
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  String _projectBackupPath(String projectPath) {
    final timestamp = DateTime.now().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final directory = p.dirname(projectPath);
    final extension = p.extension(projectPath);
    final name = p.basenameWithoutExtension(projectPath);
    return p.join(directory, '$name.backup-$timestamp$extension');
  }

  Future<void> _openSettings(BuildContext context) async {
    final catalog = ref.read(translationControllerProvider).catalog;
    final action = await showDialog<_SettingsAction>(
      context: context,
      builder: (_) => _AppleSettingsDialog(catalog: catalog),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _SettingsAction.plugins:
        await _openPluginManager(this.context);
      case _SettingsAction.languages:
        await _openLanguageManager(this.context);
      case _SettingsAction.tutorial:
        _enterWorkshop();
      case _SettingsAction.about:
        await _openAbout(this.context);
    }
  }

  Future<void> _openBlockDiagnostics(BuildContext context) async {
    final translations = ref.read(translationControllerProvider);
    final catalog = translations.catalog;
    final localeCode = translations.locale.languageCode;
    final report = buildBlockSnapDiagnosticReport();
    final allowedCases = report.allowedCases;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(catalog.text('diagnostics.blocks.title')),
        content: SizedBox(
          width: 680,
          height: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                catalog.text('diagnostics.blocks.summary', {
                  'total': report.total,
                  'allowed': report.allowed,
                  'blocked': report.blocked,
                }),
              ),
              const SizedBox(height: 8),
              Text(catalog.text('diagnostics.blocks.allowed')),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: allowedCases.length,
                  itemBuilder: (context, index) {
                    final entry = allowedCases[index];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(
                        '${_diagnosticLabel(entry.previous, localeCode)} -> '
                        '${_diagnosticLabel(entry.next, localeCode)}',
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton.icon(
            onPressed: _blockDiagnosticsRunning
                ? null
                : () {
                    Navigator.of(context).pop();
                    _runVisibleBlockDiagnostics(allowedCases);
                  },
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(catalog.text('diagnostics.blocks.start')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(catalog.text('common.close')),
          ),
        ],
      ),
    );
  }

  String _diagnosticLabel(BlockType type, String localeCode) {
    return sqlLabelFor(
      type,
      SqlAbstractionMode.advanced,
      const <String, dynamic>{},
      localeCode,
    ).replaceAll('\n', ' ');
  }

  Future<void> _runVisibleBlockDiagnostics(
    List<BlockSnapDiagnosticCase> cases,
  ) async {
    if (_blockDiagnosticsRunning || cases.isEmpty) return;
    final controller = ref.read(workspaceProvider.notifier);
    final catalog = ref.read(translationControllerProvider).catalog;
    final originalWorkspace = controller.toJsonString();
    final token = ++_blockDiagnosticsRunToken;

    setState(() => _blockDiagnosticsRunning = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          catalog.text('diagnostics.blocks.started', {'count': cases.length}),
        ),
        duration: const Duration(milliseconds: 1500),
      ),
    );

    try {
      for (var index = 0; index < cases.length; index++) {
        if (!mounted ||
            token != _blockDiagnosticsRunToken ||
            !_blockDiagnosticsRunning) {
          break;
        }
        await _playSnapDiagnosticCase(cases[index]);
      }
    } finally {
      if (mounted && token == _blockDiagnosticsRunToken) {
        controller.restorePreviewSnapshot(originalWorkspace);
        setState(() => _blockDiagnosticsRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(catalog.text('diagnostics.blocks.completed')),
            duration: const Duration(milliseconds: 1500),
          ),
        );
      }
    }
  }

  Future<void> _playSnapDiagnosticCase(BlockSnapDiagnosticCase testCase) async {
    final controller = ref.read(workspaceProvider.notifier);
    controller.resetWithRoot(recordUndo: false);
    final target = testCase.previous == BlockType.eventGreenFlag
        ? ref.read(workspaceProvider).roots.single
        : controller.addTemplate(
            testCase.previous,
            const Offset(260, 180),
            autoSnap: false,
            recordUndo: false,
          );
    final dragged = controller.addTemplate(
      testCase.next,
      const Offset(600, 180),
      autoSnap: false,
      recordUndo: false,
    );

    await Future<void>.delayed(const Duration(milliseconds: 90));
    controller.startDrag(
      dragged.position + const Offset(10, 10),
      recordUndo: false,
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));

    final destination = Offset(
      target.position.dx,
      target.position.dy + controller.blockHeight(target),
    );
    final totalDelta = destination - dragged.position;
    const steps = 12;
    final stepDelta = totalDelta / steps.toDouble();
    for (var step = 0; step < steps; step++) {
      controller.updateDrag(stepDelta);
      await Future<void>.delayed(const Duration(milliseconds: 18));
    }
    controller.endDrag(recordUndo: false);
    await Future<void>.delayed(const Duration(milliseconds: 90));
  }

  void _enterWorkshop() {
    if (kIsWeb || _workshopMode) return;
    unawaited(ref.read(tutorialControllerProvider.notifier).initialize());
    _autosaveDebounce?.cancel();
    if (_autosaveReady) _captureActiveProject();
    setState(() => _workshopMode = true);
  }

  void _exitWorkshop() {
    if (!_workshopMode) return;
    setState(() => _workshopMode = false);
  }

  Future<void> _openAbout(BuildContext context) async {
    final package = await PackageInfo.fromPlatform();
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NodeQlLicensePage(
          applicationVersion: '${package.version}+${package.buildNumber}',
          applicationIcon: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: const _NodeQlAppIcon(size: 64),
          ),
        ),
      ),
    );
  }

  Future<void> _openPluginManager(BuildContext context) async {
    if (kIsWeb) return;
    final catalog = ref.read(translationControllerProvider).catalog;
    unawaited(ref.read(pluginPaletteProvider.notifier).reload());
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => DefaultTabController(
        length: 2,
        child: AlertDialog(
          title: Text(catalog.text('plugins.title')),
          content: SizedBox(
            width: 720,
            height: 500,
            child: Consumer(
              builder: (context, ref, _) {
                final plugins = ref.watch(pluginPaletteProvider);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TabBar(
                      tabs: [
                        Tab(text: catalog.text('plugins.installedTab')),
                        Tab(text: catalog.text('plugins.repositoriesTab')),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _InstalledPluginsView(
                            plugins: plugins,
                            catalog: catalog,
                            onUninstall: (id) => ref
                                .read(pluginPaletteProvider.notifier)
                                .uninstall(id),
                          ),
                          _PluginRepositoriesView(
                            plugins: plugins,
                            catalog: catalog,
                            onAdd: () => _addPluginRepository(dialogContext),
                            onRefresh: () => ref
                                .read(pluginPaletteProvider.notifier)
                                .refreshRepositories(),
                            onRemove: (url) => ref
                                .read(pluginPaletteProvider.notifier)
                                .removeRepository(url),
                            onInstall: (entry) =>
                                _installRepositoryPlugin(dialogContext, entry),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () =>
                  ref.read(pluginPaletteProvider.notifier).reload(),
              icon: const Icon(Icons.refresh),
              label: Text(catalog.text('plugins.reload')),
            ),
            FilledButton.icon(
              key: const ValueKey<String>('install-plugin-manifest'),
              onPressed: () => _installPluginManifest(dialogContext),
              style: _nodeQlFilledButtonCornerStyle(dialogContext),
              icon: const Icon(Icons.add),
              label: Text(catalog.text('plugins.install')),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(catalog.text('common.close')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addPluginRepository(BuildContext context) async {
    final catalog = ref.read(translationControllerProvider).catalog;
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(catalog.text('plugins.repository.add')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: catalog.text('plugins.repository.url'),
            hintText: 'https://example.org/nodeql/catalog.json',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(catalog.text('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(catalog.text('plugins.repository.add')),
          ),
        ],
      ),
    );
    if (url == null || url.isEmpty) return;
    try {
      await ref.read(pluginPaletteProvider.notifier).addRepository(url);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(
            catalog.text('plugins.repository.failed', {'error': error}),
          ),
        ),
      );
    }
  }

  Future<void> _installRepositoryPlugin(
    BuildContext context,
    PluginRepositoryEntry entry,
  ) async {
    final catalog = ref.read(translationControllerProvider).catalog;
    try {
      await ref
          .read(pluginPaletteProvider.notifier)
          .installRepositoryPlugin(entry);
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(
            catalog.text('plugins.installed', {
              'name': entry.name,
              'version': entry.version,
            }),
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(
            catalog.text('plugins.installFailed', {'error': error}),
          ),
        ),
      );
    }
  }

  Future<void> _openLanguageManager(BuildContext context) async {
    final controller = ref.read(translationControllerProvider.notifier);
    unawaited(controller.refreshManifest());
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Consumer(
        builder: (context, ref, _) {
          final translations = ref.watch(translationControllerProvider);
          final catalog = translations.catalog;
          final available = translations.available;
          return AlertDialog(
            title: Text(catalog.text('languages.title')),
            content: SizedBox(
              width: 620,
              height: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (translations.error != null)
                    MaterialBanner(
                      content: Text(translations.error!),
                      actions: [
                        TextButton(
                          onPressed: () => controller.refreshManifest(),
                          child: Text(catalog.text('languages.refresh')),
                        ),
                      ],
                    ),
                  Expanded(
                    child: RadioGroup<String>(
                      groupValue: translations.locale.toLanguageTag(),
                      onChanged: (value) {
                        if (value != null) controller.setLocaleTag(value);
                      },
                      child: ListView(
                        children: [
                          for (final language in supportedLanguages)
                            if (!available.any(
                              (item) => item.locale == language.code,
                            ))
                              ListTile(
                                onTap: () =>
                                    controller.setLocaleTag(language.code),
                                leading: const Icon(Icons.translate),
                                title: Text(language.nativeName),
                                subtitle: Text(
                                  catalog.text('languages.builtIn'),
                                ),
                                trailing: Radio<String>(value: language.code),
                              ),
                          if (!translations.syncing &&
                              translations.error == null &&
                              available.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(catalog.text('languages.empty')),
                            ),
                          for (final package in translations.installed.values)
                            if (!supportedLanguages.any(
                                  (item) => item.code == package.locale,
                                ) &&
                                !available.any(
                                  (item) => item.locale == package.locale,
                                ))
                              ListTile(
                                onTap: () =>
                                    controller.setLocaleTag(package.locale),
                                leading: const Icon(Icons.translate),
                                title: Text(
                                  translationNativeName(package.locale),
                                ),
                                subtitle: Text(
                                  catalog.text('languages.installed', {
                                    'revision': package.revision,
                                  }),
                                ),
                                trailing:
                                    translations.catalog.locale ==
                                        package.locale
                                    ? const Icon(
                                        Icons.check_circle,
                                        color: Colors.green,
                                      )
                                    : null,
                              ),
                          for (final language in available)
                            _LanguagePackTile(
                              language: language,
                              installed:
                                  translations.installed[language.locale],
                              active:
                                  translations.locale.toLanguageTag() ==
                                  language.locale,
                              builtIn: supportedLanguages.any(
                                (item) => item.code == language.locale,
                              ),
                              catalog: catalog,
                              onInstall: () => controller.install(language),
                              onRemove: () =>
                                  controller.remove(language.locale),
                              onSelect: () =>
                                  controller.setLocaleTag(language.locale),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (translations.syncing) const LinearProgressIndicator(),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: controller.openContributionGuide,
                icon: const Icon(Icons.volunteer_activism_outlined),
                label: Text(catalog.text('languages.contribute')),
              ),
              TextButton.icon(
                onPressed: controller.refreshManifest,
                icon: const Icon(Icons.refresh),
                label: Text(catalog.text('languages.refresh')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(catalog.text('common.close')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _installPluginManifest(BuildContext context) async {
    final catalog = ref.read(translationControllerProvider).catalog;
    final result = await FilePicker.pickFile(
      dialogTitle: catalog.text('plugins.selectDialog'),
      type: FileType.custom,
      allowedExtensions: const <String>['json'],
    );
    final path = await pickedFilePath(result);
    if (path == null) return;
    try {
      final manifest = await ref
          .read(pluginPaletteProvider.notifier)
          .installManifest(fileAt(path));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            catalog.text('plugins.installed', {
              'name': manifest.name,
              'version': manifest.version,
            }),
          ),
        ),
      );
    } on Object catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            catalog.text('plugins.installFailed', {'error': error}),
          ),
        ),
      );
    }
  }

  String _projectNameFromPath(String path) {
    final file = p.basename(path);
    if (file.endsWith('.nodeql')) {
      return file.substring(0, file.length - '.nodeql'.length);
    }
    if (file.endsWith('.scratchql')) {
      return file.substring(0, file.length - '.scratchql'.length);
    }
    if (file.endsWith('.sqlq')) return file.substring(0, file.length - 5);
    if (file.endsWith('.sqp')) return file.substring(0, file.length - 4);
    return file;
  }

  Map<String, dynamic> _projectEnvelope() {
    final workspace =
        jsonDecode(ref.read(workspaceProvider.notifier).toJsonString())
            as Map<String, dynamic>;
    final runtime = ref.read(sqlRuntimeProvider);
    final mode = ref.read(sqlModeProvider);
    final locale = ref.read(translationControllerProvider).locale;
    final theme = ref.read(nodeQlThemeProvider);
    final dbPath = runtime.dbPath;
    final projectPath = _activeProjectPath;
    final dbRelativePath = dbPath != null && projectPath != null
        ? _relativePathIfInsideProject(dbPath, projectPath)
        : null;
    var runtimePayload = <String, dynamic>{'dbPath': dbPath};
    if (dbRelativePath != null) {
      runtimePayload['dbRelativePath'] = dbRelativePath;
    }
    // A declined database stays in the project file as it was written.
    if (dbPath == null && _unconnectedDatabase != null) {
      runtimePayload = _unconnectedDatabase!;
    }
    return <String, dynamic>{
      'format': 'nodeql_project_v2',
      'version': 2,
      'workspace': workspace,
      'tabs': ref.read(workspaceTabsProvider.notifier).toProjectJson(),
      'runtime': runtimePayload,
      'ui': <String, dynamic>{
        'mode': mode.name,
        'locale': locale.languageCode,
        'theme': theme.theme.name,
      },
      'settings': <String, dynamic>{
        'autosaveEnabled': _autosaveEnabledForProject,
      },
    };
  }

  String? _relativePathIfInsideProject(String dbPath, String projectPath) {
    return ProjectFilePaths.relativeDatabasePath(dbPath, projectPath);
  }

  Future<void> _loadProjectPayload(
    String source, {
    String? projectPath,
    SqlRuntimeState? sessionRuntime,
  }) async {
    Map<String, dynamic>? decoded;
    try {
      decoded = jsonDecode(source) as Map<String, dynamic>;
    } catch (_) {}

    // The runtime belongs to the project, just like the workspace. Clear it
    // first so projects without a database do not keep the previous project's
    // connection and query results.
    ref.read(sqlRuntimeProvider.notifier).clearDatabase();
    _unconnectedDatabase = null;

    if (decoded == null || !_isProjectEnvelopeFormat(decoded['format'])) {
      _autosaveEnabledForProject = true;
      ref.read(workspaceProvider.notifier).loadFromJsonString(source);
      ref.read(workspaceTabsProvider.notifier).resetToCurrentWorkspace();
      return;
    }

    final settings = decoded['settings'] as Map<String, dynamic>? ?? {};
    _autosaveEnabledForProject = settings['autosaveEnabled'] as bool? ?? true;

    final workspace =
        (decoded['workspace'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final loadedTabs = ref
        .read(workspaceTabsProvider.notifier)
        .loadFromProjectJson(decoded['tabs']);
    if (!loadedTabs) {
      ref
          .read(workspaceProvider.notifier)
          .loadFromJsonString(jsonEncode(workspace));
      ref.read(workspaceTabsProvider.notifier).resetToCurrentWorkspace();
    }

    final runtime = decoded['runtime'] as Map<String, dynamic>? ?? {};
    final dbPath = _resolveProjectDbPath(
      runtime['dbPath'] as String?,
      runtime['dbRelativePath'] as String?,
      projectPath,
    );
    final named = dbPath != null && dbPath.trim().isNotEmpty;
    if (sessionRuntime != null) {
      ref.read(sqlRuntimeProvider.notifier).restoreSession(sessionRuntime);
      if (named &&
          sessionRuntime.dbPath == null &&
          !await _isTrustedDatabase(dbPath, projectPath)) {
        _unconnectedDatabase = runtime;
      }
    } else if (named) {
      // Decide before touching the path: even checking whether a network
      // path exists would contact its server.
      if (!await _isTrustedDatabase(dbPath, projectPath)) {
        if (!mounted) return;
        final approved = await _confirmRisk(
          title: 'security.database.title',
          message: 'security.database.message',
          detail: dbPath,
          confirm: 'security.database.confirm',
        );
        if (!mounted) return;
        if (!approved) {
          _unconnectedDatabase = runtime;
          return;
        }
        _trustedDatabases.add(dbPath);
        _newApproval = true;
      }
      await ref.read(sqlRuntimeProvider.notifier).attachDatabasePath(dbPath);
    }
  }

  Future<bool> _isTrustedDatabase(String dbPath, String? projectPath) async {
    // The browser file system only holds files the user put there.
    if (kIsWeb) return true;
    final support = await getApplicationSupportDirectory();
    return ProjectFilePaths.isTrustedDatabasePath(
      dbPath,
      projectPath: projectPath,
      appDatabaseDirectory: p.join(support.path, 'nodeql_db'),
      trustedPaths: _trustedDatabases,
      isLink: isLink,
    );
  }

  String? _resolveProjectDbPath(
    String? dbPath,
    String? dbRelativePath,
    String? projectPath,
  ) {
    return ProjectFilePaths.resolveDatabasePath(
      dbPath,
      dbRelativePath,
      projectPath,
    );
  }

  bool _isProjectEnvelopeFormat(Object? format) {
    return format == 'nodeql_project_v2' || format == 'scratchql_project_v2';
  }

  void _upsertRecentProject() {
    final idx = _recentProjects.indexWhere((p) => p['id'] == _activeProjectId);
    final item = <String, dynamic>{
      'id': _activeProjectId,
      'name':
          _activeProjectName ??
          ref
              .read(translationControllerProvider)
              .catalog
              .text('project.untitled'),
      'path': _activeProjectPath,
      if (_activeProjectBookmark != null)
        'securityBookmark': _activeProjectBookmark,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    if (idx >= 0) {
      _recentProjects[idx] = item;
    } else {
      _recentProjects.insert(0, item);
    }
  }

  Future<File> _registryFile() async {
    final support = await getApplicationSupportDirectory();
    return fileAt(p.join(support.path, 'nodeql_projects.json'));
  }

  Future<String> _availableProjectPath(Directory directory, String name) async {
    final baseName = _projectFileStem(name);
    var candidate = p.join(directory.path, '$baseName.nodeql');
    var suffix = 2;
    while (await fileAt(candidate).exists()) {
      candidate = p.join(directory.path, '$baseName-$suffix.nodeql');
      suffix += 1;
    }
    return candidate;
  }

  String _projectFileStem(String name) {
    final sanitized = name
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-')
        .replaceAll(RegExp(r'\s+'), ' ');
    final withoutExtension = sanitized.toLowerCase().endsWith('.nodeql')
        ? sanitized.substring(0, sanitized.length - '.nodeql'.length)
        : sanitized;
    final cleaned = withoutExtension.trim();
    return cleaned.isEmpty ? 'project' : cleaned;
  }

  Future<void> _loadProjectRegistry() async {
    final file = await _registryFile();
    if (!await file.exists()) return;
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    _activeProjectId = '${decoded['activeProjectId'] ?? 'default'}';
    final projects = (decoded['projects'] as List<dynamic>? ?? <dynamic>[])
        .cast<Map<String, dynamic>>();
    _recentProjects = projects;
    _trustedDatabases.addAll(
      (decoded['trustedDatabases'] as List<dynamic>? ?? <dynamic>[])
          .whereType<String>(),
    );
    _sessionEntries = (decoded['openProjects'] as List<dynamic>? ?? <dynamic>[])
        .cast<Map<String, dynamic>>();
  }

  Future<String?> _createProjectBookmark(String path) async {
    if (!isMacOS) return null;
    try {
      return await const MethodChannel(
        'nodeql/security_scope',
      ).invokeMethod<String>('bookmark', <String, dynamic>{'path': path});
    } catch (_) {
      return null;
    }
  }

  Future<void> _rememberProjectBookmark(String path) async {
    _activeProjectBookmark = await _createProjectBookmark(path);
  }

  Future<String?> _restoreProjectPath(Map<String, dynamic> project) async {
    final path = project['path'] as String?;
    final bookmark = project['securityBookmark'] as String?;
    if (!isMacOS || bookmark == null || bookmark.isEmpty) {
      return path;
    }
    try {
      final resolvedPath = await const MethodChannel('nodeql/security_scope')
          .invokeMethod<String>('startBookmark', <String, dynamic>{
            'bookmark': bookmark,
          });
      return resolvedPath ?? path;
    } catch (_) {
      return path;
    }
  }

  Future<void> _saveProjectRegistry() async {
    final file = await _registryFile();
    // Databases in use were chosen or approved here, so reopening is silent.
    _trustedDatabases.addAll([
      ?ref.read(sqlRuntimeProvider).dbPath,
      for (final project in ref.read(openProjectsProvider))
        ?project.runtime?.dbPath,
    ]);
    final payload = <String, dynamic>{
      'activeProjectId': _activeProjectId,
      'projects': _recentProjects,
      'openProjects': <Map<String, dynamic>>[
        for (final project in ref.read(openProjectsProvider))
          <String, dynamic>{
            'id': project.id,
            'name': project.name,
            'path': project.path,
            if (project.bookmark != null) 'securityBookmark': project.bookmark,
            'savedFingerprint': project.savedFingerprint,
            if (project.customSql.isNotEmpty) 'customSql': project.customSql,
            'showSqlEditor': project.showSqlEditor,
          },
      ],
      'trustedDatabases': _trustedDatabases.toList(),
      'version': 1,
    };
    // Synchronous, so overlapping saves cannot interleave in the file.
    file.writeAsStringSync(jsonEncode(payload), flush: true);
  }

  Future<void> _switchProject(
    String projectId, {
    bool fromPicker = false,
  }) async {
    if (!_canChangeProject ||
        (_projectPickerOpen && !fromPicker) ||
        projectId == _activeProjectId) {
      return;
    }
    final open = ref.read(openProjectsProvider.notifier).find(projectId);
    if (open != null) {
      await _activateLoadedProject(
        source: open.source,
        projectId: open.id,
        name: open.name,
        path: open.path,
        bookmark: open.bookmark,
        session: open,
      );
      return;
    }
    final target = _recentProjects
        .where((p) => p['id'] == projectId)
        .toList(growable: false);
    if (target.isEmpty) return;
    final path = await _restoreProjectPath(target.first);
    if (path == null || !await fileAt(path).exists()) return;
    if (!mounted) return;
    final source = await _readProjectForOpening(context, path);
    if (source == null) return;
    await _activateLoadedProject(
      source: source,
      projectId: projectId,
      name: target.first['name']?.toString() ?? _projectNameFromPath(path),
      path: path,
      bookmark: target.first['securityBookmark'] as String?,
    );
  }

  Future<void> _activateLoadedProject({
    required String source,
    required String projectId,
    required String name,
    required String? path,
    required String? bookmark,
    OpenProject? session,
  }) async {
    if (!_canChangeProject) return;
    await _pendingSave;
    if (!mounted || !_canChangeProject) return;
    _autosaveDebounce?.cancel();
    await _writeAutosave();
    if (!mounted || !_canChangeProject) return;
    _captureActiveProject();
    final previous = ref
        .read(openProjectsProvider.notifier)
        .find(_activeProjectId)!;
    _projectLoadInProgress = true;
    _autosaveDebounce?.cancel();
    _livePreviewDebounce?.cancel();
    _lastLivePreviewSql = '';
    _livePreviewDatabasePath = null;
    _queuedLivePreviewSql = null;

    final previousId = _activeProjectId;
    final previousName = _activeProjectName;
    final previousPath = _activeProjectPath;
    final previousBookmark = _activeProjectBookmark;
    final previousFingerprint = _savedFingerprint;
    var loaded = false;
    try {
      // Set identity before the workspace emits its revision changes. The
      // autosave guard above keeps those intermediate changes off disk.
      setState(() {
        _activeProjectId = projectId;
        _activeProjectName = name;
        _activeProjectPath = path;
        _activeProjectBookmark = bookmark;
      });
      // Unset for saved content, so the loaded state becomes the reference.
      _savedFingerprint = session != null && session.isDirty
          ? session.savedFingerprint
          : null;
      await _loadProjectPayload(
        source,
        projectPath: path,
        sessionRuntime: session?.runtime,
      );
      if (!mounted) return;
      _customSqlController.text = session?.customSql ?? '';
      _sqlEditorRequested = session?.showSqlEditor ?? false;
      _captureActiveProject();
      loaded = true;
      _upsertRecentProject();
      await _saveProjectRegistry();
      await _syncRecentProjectsToNativeMenu();
    } catch (error) {
      if (loaded) return;
      if (!mounted) return;
      await _loadProjectPayload(
        previous.source,
        projectPath: previous.path,
        sessionRuntime: previous.runtime,
      );
      _customSqlController.text = previous.customSql;
      _sqlEditorRequested = previous.showSqlEditor;
      if (!mounted) return;
      setState(() {
        _activeProjectId = previousId;
        _activeProjectName = previousName;
        _activeProjectPath = previousPath;
        _activeProjectBookmark = previousBookmark;
        _savedFingerprint = previousFingerprint;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ref.read(translationControllerProvider).catalog.text(
              'project.openFailed',
              {'name': name, 'error': error},
            ),
          ),
        ),
      );
    } finally {
      _projectLoadInProgress = false;
      if (mounted) setState(() {});
      if (loaded && mounted) _scheduleAutosave();
    }
  }

  Future<void> _syncRecentProjectsToNativeMenu() async {
    if (kIsWeb) return;
    try {
      await _menuChannel.invokeMethod<void>('setRecentProjects', {
        'items': _recentProjects
            .map((p) => {'id': '${p['id']}', 'name': '${p['name']}'})
            .toList(growable: false),
      });
    } catch (_) {}
  }

  Future<void> _handleNativeMenuAction(MethodCall call) async {
    if (_workshopMode) return;
    switch (call.method) {
      case 'newProject':
        await _newProject(context);
        break;
      case 'openProject':
        await _openProject(context);
        break;
      case 'saveProject':
        await _saveProject(context);
        break;
      case 'saveProjectAs':
        await _saveProjectAs(context);
        break;
      case 'undo':
        ref.read(workspaceProvider.notifier).undo();
        break;
      case 'redo':
        ref.read(workspaceProvider.notifier).redo();
        break;
      case 'deleteSelected':
        await _handleDeleteWithRootConfirmation(context, ref);
        break;
      case 'recentProject':
        final args = call.arguments as Map?;
        final id = args?['id'] as String?;
        if (id != null) {
          await _switchProject(id);
        }
        break;
      default:
        break;
    }
  }
}

class _AppleSettingsDialog extends ConsumerStatefulWidget {
  const _AppleSettingsDialog({required this.catalog});

  final TranslationCatalog catalog;

  @override
  ConsumerState<_AppleSettingsDialog> createState() =>
      _AppleSettingsDialogState();
}

class _AppleSettingsDialogState extends ConsumerState<_AppleSettingsDialog> {
  _SettingsSection _section = _SettingsSection.personalization;

  bool get _isGerman => Localizations.localeOf(context).languageCode == 'de';
  String _text(String de, String en) => _isGerman ? de : en;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    return Dialog.fullscreen(
      key: const ValueKey<String>('settings-dialog'),
      child: Material(
        color: colors.panel,
        child: SafeArea(
          child: Stack(
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 244,
                    child: ColoredBox(
                      color: colors.panelElevated,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(22, 22, 12, 14),
                            child: Text(
                              widget.catalog.text('settings.title'),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              children: [
                                _SettingsSidebarItem(
                                  icon: Icons.palette_outlined,
                                  label: _text(
                                    'Personalisierung',
                                    'Personalization',
                                  ),
                                  selected:
                                      _section ==
                                      _SettingsSection.personalization,
                                  onTap: () => setState(
                                    () => _section =
                                        _SettingsSection.personalization,
                                  ),
                                ),
                                _SettingsSidebarItem(
                                  icon: Icons.desktop_windows_outlined,
                                  label: _text('Display', 'Display'),
                                  selected:
                                      _section == _SettingsSection.display,
                                  onTap: () => setState(
                                    () => _section = _SettingsSection.display,
                                  ),
                                ),
                                _SettingsSidebarItem(
                                  icon: Icons.motion_photos_on_outlined,
                                  label: 'Motion',
                                  selected: _section == _SettingsSection.motion,
                                  onTap: () => setState(
                                    () => _section = _SettingsSection.motion,
                                  ),
                                ),
                                _SettingsSidebarItem(
                                  icon: Icons.accessibility_new_rounded,
                                  label: _text(
                                    'Bedienungshilfen',
                                    'Accessibility',
                                  ),
                                  selected:
                                      _section ==
                                      _SettingsSection.accessibility,
                                  onTap: () => setState(
                                    () => _section =
                                        _SettingsSection.accessibility,
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.fromLTRB(12, 14, 12, 6),
                                  child: Divider(height: 1),
                                ),
                                _SettingsSidebarItem(
                                  icon: Icons.language_rounded,
                                  label: _text(
                                    'Sprache & Region',
                                    'Language & Region',
                                  ),
                                  selected:
                                      _section ==
                                      _SettingsSection.languageRegion,
                                  onTap: () => setState(
                                    () => _section =
                                        _SettingsSection.languageRegion,
                                  ),
                                ),
                                _SettingsSidebarItem(
                                  icon: Icons.extension_outlined,
                                  label: _text('Erweiterungen', 'Extensions'),
                                  selected:
                                      _section == _SettingsSection.extensions,
                                  onTap: () => setState(
                                    () =>
                                        _section = _SettingsSection.extensions,
                                  ),
                                ),
                                _SettingsSidebarItem(
                                  icon: Icons.school_outlined,
                                  label: _text('Lernen', 'Learning'),
                                  selected:
                                      _section == _SettingsSection.learning,
                                  onTap: () => setState(
                                    () => _section = _SettingsSection.learning,
                                  ),
                                ),
                                _SettingsSidebarItem(
                                  icon: Icons.info_outline_rounded,
                                  label: _text('Über NodeQL', 'About NodeQL'),
                                  selected: _section == _SettingsSection.about,
                                  onTap: () => setState(
                                    () => _section = _SettingsSection.about,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  VerticalDivider(width: 1, color: colors.border),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: NodeQlDesign.standard,
                      switchInCurve: Curves.easeOutCubic,
                      child: KeyedSubtree(
                        key: ValueKey<_SettingsSection>(_section),
                        child: _buildDetail(),
                      ),
                    ),
                  ),
                ],
              ),
              PositionedDirectional(
                top: 8,
                end: 12,
                child: IconButton(
                  key: const ValueKey<String>('settings-close'),
                  tooltip: _text('Einstellungen schließen', 'Close settings'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetail() => switch (_section) {
    _SettingsSection.personalization => _personalizationPage(),
    _SettingsSection.display => _displayPage(),
    _SettingsSection.motion => _motionPage(),
    _SettingsSection.accessibility => _accessibilityPage(),
    _SettingsSection.languageRegion => _actionPage(
      title: _text('Sprache & Region', 'Language & Region'),
      description: _text(
        'Wähle die Sprache für Oberfläche, Blöcke und Lerninhalte.',
        'Choose the language for the interface, blocks, and learning content.',
      ),
      icon: Icons.language_rounded,
      buttonLabel: widget.catalog.text('settings.languages'),
      action: _SettingsAction.languages,
      buttonKey: const ValueKey<String>('settings-languages'),
    ),
    _SettingsSection.extensions => _actionPage(
      title: _text('Erweiterungen', 'Extensions'),
      description: _text(
        'Verwalte zusätzliche NodeQL-Blöcke und lokale Integrationen.',
        'Manage additional NodeQL blocks and local integrations.',
      ),
      icon: Icons.extension_outlined,
      buttonLabel: widget.catalog.text('settings.plugins'),
      action: _SettingsAction.plugins,
      buttonKey: const ValueKey<String>('settings-manage-plugins'),
    ),
    _SettingsSection.learning => _actionPage(
      title: _text('Lernen', 'Learning'),
      description: _text(
        'Öffne den Workshop, um SQLite und NodeQL Schritt für Schritt zu üben.',
        'Open the workshop to practice SQLite and NodeQL step by step.',
      ),
      icon: Icons.school_outlined,
      buttonLabel: widget.catalog.text('settings.tutorial'),
      action: _SettingsAction.tutorial,
      buttonKey: const ValueKey<String>('settings-tutorial'),
    ),
    _SettingsSection.about => _actionPage(
      title: _text('Über NodeQL', 'About NodeQL'),
      description: _text(
        'Versionsinformationen, Lizenzen und Hinweise zur Anwendung.',
        'Version information, licenses, and app notices.',
      ),
      icon: Icons.info_outline_rounded,
      buttonLabel: widget.catalog.text('settings.about'),
      action: _SettingsAction.about,
      buttonKey: const ValueKey<String>('settings-about'),
    ),
  };

  Widget _page({required String title, required Widget child}) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 22),
        Expanded(child: SingleChildScrollView(child: child)),
      ],
    ),
  );

  Widget _personalizationPage() {
    final settings = ref.watch(nodeQlThemeProvider);
    const colors = <Color>[
      Color(0xFF2563EB),
      Color(0xFF7C3AED),
      Color(0xFFDB2777),
      Color(0xFFEA580C),
      Color(0xFF16A34A),
      Color(0xFF0891B2),
    ];
    return _page(
      title: _text('Personalisierung', 'Personalization'),
      child: _SettingsGroup(
        title: _text('Akzentfarbe', 'Accent color'),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final color in colors)
              InkWell(
                onTap: () => ref
                    .read(nodeQlThemeProvider.notifier)
                    .setAccentColor(color),
                borderRadius: BorderRadius.circular(999),
                child: AnimatedContainer(
                  duration: NodeQlDesign.quick,
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color:
                          settings.accentColor?.toARGB32() == color.toARGB32()
                          ? Theme.of(context).colorScheme.onSurface
                          : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  child: settings.accentColor?.toARGB32() == color.toARGB32()
                      ? const Icon(Icons.check_rounded, color: Colors.white)
                      : null,
                ),
              ),
            if (settings.accentColor != null)
              IconButton(
                tooltip: _text('Akzent zurücksetzen', 'Reset accent'),
                onPressed: ref
                    .read(nodeQlThemeProvider.notifier)
                    .clearAccentColor,
                icon: const Icon(Icons.restart_alt_rounded),
              ),
          ],
        ),
      ),
    );
  }

  Widget _displayPage() {
    final settings = ref.watch(nodeQlThemeProvider);
    return _page(
      title: _text('Display', 'Display'),
      child: _SettingsGroup(
        title: _text('Erscheinungsbild', 'Appearance'),
        child: RadioGroup<NodeQlTheme>(
          groupValue: settings.theme,
          onChanged: (theme) {
            if (theme != null) {
              ref.read(nodeQlThemeProvider.notifier).setTheme(theme);
            }
          },
          child: Column(
            children: [
              for (final theme in <NodeQlTheme>[
                NodeQlTheme.light,
                NodeQlTheme.dark,
                NodeQlTheme.midnight,
                NodeQlTheme.matrix,
              ])
                RadioListTile<NodeQlTheme>(
                  contentPadding: EdgeInsets.zero,
                  value: theme,
                  title: Text(
                    widget.catalog.text('settings.theme.${theme.name}'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _motionPage() {
    final layout = ref.watch(workbenchLayoutProvider);
    final controller = ref.read(workbenchLayoutProvider.notifier);
    return _page(
      title: 'Motion',
      child: _SettingsGroup(
        title: _text('Animationen', 'Animations'),
        child: Column(
          children: [
            SwitchListTile.adaptive(
              key: const ValueKey<String>('settings-120hz-mode'),
              contentPadding: EdgeInsets.zero,
              value: layout.highRefreshMode,
              secondary: const Icon(Icons.speed_rounded),
              title: Text(_text('120-Hz-Modus', '120 Hz mode')),
              subtitle: Text(
                _text(
                  'Ghost- und Snap-Animationen mit Display-VSync synchronisieren.',
                  'Synchronize ghost and snap animations with display VSync.',
                ),
              ),
              onChanged: layout.reduceMotion
                  ? null
                  : controller.setHighRefreshMode,
            ),
            const Divider(),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: layout.reduceMotion,
              secondary: const Icon(Icons.motion_photos_off_outlined),
              title: Text(_text('Bewegung reduzieren', 'Reduce motion')),
              subtitle: Text(
                _text(
                  'Resize- und Oberflächenanimationen minimieren.',
                  'Minimize resize and interface animations.',
                ),
              ),
              onChanged: controller.setReduceMotion,
            ),
          ],
        ),
      ),
    );
  }

  Widget _accessibilityPage() {
    final layout = ref.watch(workbenchLayoutProvider);
    return _page(
      title: _text('Bedienungshilfen', 'Accessibility'),
      child: _SettingsGroup(
        title: _text('Visuelle Bewegung', 'Visual motion'),
        child: SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: layout.reduceMotion,
          secondary: const Icon(Icons.accessibility_new_rounded),
          title: Text(_text('Bewegung reduzieren', 'Reduce motion')),
          subtitle: Text(
            _text(
              'Reduziert animierte Übergänge und Resize-Effekte.',
              'Reduces animated transitions and resize effects.',
            ),
          ),
          onChanged: ref.read(workbenchLayoutProvider.notifier).setReduceMotion,
        ),
      ),
    );
  }

  Widget _actionPage({
    required String title,
    required String description,
    required IconData icon,
    required String buttonLabel,
    required _SettingsAction action,
    required ValueKey<String> buttonKey,
  }) => _page(
    title: title,
    child: _SettingsGroup(
      title: title,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(description),
        trailing: _DesktopFeatureGate(
          featureName: title,
          catalog: widget.catalog,
          enabled:
              action == _SettingsAction.plugins ||
              action == _SettingsAction.tutorial,
          builder: (showNotice) => FilledButton.tonal(
            key: buttonKey,
            clipBehavior: Clip.antiAlias,
            onPressed: showNotice ?? () => Navigator.of(context).pop(action),
            style: _nodeQlFilledButtonCornerStyle(context),
            child: Text(buttonLabel),
          ),
        ),
      ),
    ),
  );
}

class _SettingsSidebarItem extends StatelessWidget {
  const _SettingsSidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Material(
      color: selected
          ? Theme.of(context).colorScheme.primary.withValues(alpha: .18)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.panelElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.border),
          ),
          child: child,
        ),
      ],
    );
  }
}

class _WorkshopProviderScope extends StatelessWidget {
  const _WorkshopProviderScope({required this.onExit, this.projectName});

  final VoidCallback onExit;
  final String? projectName;

  @override
  Widget build(BuildContext context) => ProviderScope(
    key: const ValueKey('workshop-provider-scope'),
    overrides: [
      workspaceProvider.overrideWith((ref) {
        return WorkspaceController()
          ..resetWithRoot(recordUndo: false, clearHistory: true);
      }),
      workspaceTabsProvider.overrideWith((ref) {
        final workspace = ref.read(workspaceProvider.notifier);
        return WorkspaceTabsController(
          workspace,
          initialWorkspaceJson: workspace.toJsonString(),
        );
      }),
      sqlRuntimeProvider.overrideWith((ref) {
        final database = WorkshopDatabase.create();
        ref.onDispose(database.dispose);
        return SqlRuntimeController(
          initialState: database.initialState,
          readOnly: false,
        );
      }),
      sqlModeProvider.overrideWith((ref) => SqlModeController.session()),
    ],
    child: _WorkshopWorkspaceView(onExit: onExit, projectName: projectName),
  );
}

class _WorkshopWorkspaceView extends ConsumerStatefulWidget {
  const _WorkshopWorkspaceView({required this.onExit, this.projectName});

  final VoidCallback onExit;
  final String? projectName;

  @override
  ConsumerState<_WorkshopWorkspaceView> createState() =>
      _WorkshopWorkspaceViewState();
}

class _WorkshopWorkspaceViewState
    extends ConsumerState<_WorkshopWorkspaceView> {
  final TransformationController _transform = TransformationController();
  final FocusNode _workspaceFocus = FocusNode();
  final SqlCompiler _compiler = const SqlCompiler();
  SqlPaletteCategory _activeCategory = SqlPaletteCategory.queryLanguage;
  double? _practicePanelHeight;
  TutorialPracticeSession? _practice;
  AuthoredLearningPath? _authoredPath;
  bool _authoredPreview = false;
  int _authoredStepIndex = 0;
  int _authoredNodeIndex = 0;
  bool _authoredNodeInserted = false;
  Map<String, String> _authoredNodeIds = const <String, String>{};
  Set<String> _authoredCompletedSteps = const <String>{};
  final Set<String> _authoredInteractions = {};
  String? _authoredExecutedSql;
  bool _loadingAuthoredStep = false;
  int _authoredLoadToken = 0;
  bool _runningSql = false;
  String? _creationWorkspaceJson;
  SqlAbstractionMode? _creationMode;
  Matrix4? _creationTransform;
  final _downloads = RemoteWorkshopRepository();

  @override
  void dispose() {
    _transform.dispose();
    _workspaceFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final translationState = ref.watch(translationControllerProvider);
    final catalog = translationState.catalog;
    final localeCode = translationState.locale.languageCode;
    final workspace = ref.watch(workspaceProvider);
    final runtimeState = ref.watch(sqlRuntimeProvider);
    final mode = ref.watch(sqlModeProvider);
    ref.listen(workspaceProvider, (previous, next) {
      _rememberAuthoredInteractions(previous, next);
      if (previous?.revision != next.revision) _saveAuthoredProgress();
    });
    ref.listen(sqlModeProvider, (_, _) => _saveAuthoredProgress());
    final adminPanelBuilder = ref.watch(workshopAdminPanelProvider);
    final authoring =
        adminPanelBuilder != null && ref.watch(workshopAuthoringProvider);
    final creationHighlights = ref.watch(workshopAuthoringHighlightsProvider);
    ref.listen(workshopAuthoringProvider, (previous, next) {
      if (adminPanelBuilder != null && previous == false && next) {
        _restoreCreationWorkspace();
      }
    });
    final roots = workspace.roots;
    final practice = _practice;
    final authoredPath = _authoredPath;
    final runtime = authoredPath != null && isDownloadedWorkshop(authoredPath)
        ? runtimeState.copyWith(schemas: WorkshopDatabase.practiceSchemas)
        : runtimeState;
    final authoredStep = authoredPath == null
        ? null
        : authoredPath.steps[_authoredStepIndex];
    final authoredNode = authoredStep == null
        ? null
        : _activeAuthoredNode(authoredStep);
    final authoredGuide = authoredNode == null
        ? null
        : _learningNodeGuide(authoredNode.type, localeCode, mode);
    final definition = practice == null
        ? null
        : tutorialPracticeDefinitions[practice.mode];
    final compileResult = _compiler.compileWorkspace(roots);
    final pending = authoredStep == null || _loadingAuthoredStep
        ? null
        : _pendingAuthoredAction(authoredStep, compileResult.sql);
    final focusIds = <String>{
      for (final target in [...?authoredStep?.highlights, ...?pending?.refs])
        ?_authoredNodeIds[target],
    };
    final input = pending?.input;
    final inputNodeId = _authoredNodeIds[pending?.nodeRef];
    final focusedInput = input == null || inputNodeId == null
        ? null
        : (nodeId: inputNodeId, input: input);
    final missing = pending == null || authoredStep == null
        ? null
        : authoredStep.nodes
              .where(
                (node) =>
                    pending.refs.contains(node.ref) &&
                    _findAuthoredNode(node.ref) == null,
              )
              .firstOrNull;
    final guidedTarget =
        missing ?? (!_activeAuthoredNodeExists() ? authoredNode : null);
    final result = definition?.evaluate(
      roots,
      practice?.stepIndex ?? 0,
      currentSql: compileResult.sql,
      executedSql: runtime.lastSql,
      executionSucceeded: runtime.lastMessage?.startsWith('OK') == true,
    );
    final diagnostics = _nodeDiagnostics(
      catalog: catalog,
      mode: mode,
      roots: roots,
      runtime: runtime,
      compileResult: compileResult,
    );
    final adminActionBuilder = ref.watch(workshopAdminActionProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            _WorkshopModeTopBar(
              catalog: catalog,
              projectName: widget.projectName,
              authoring: authoring,
              showClose: adminPanelBuilder == null,
              languageChoices: translationState.languageChoices,
              localeCode: translationState.locale.toLanguageTag(),
              onLocale: (code) => ref
                  .read(translationControllerProvider.notifier)
                  .setLocaleTag(code),
              mode: mode,
              running: _runningSql,
              guideRun: pending?.action == LearningPathAction.runQuery,
              guideColumnLink:
                  pending?.action == LearningPathAction.linkColumns,
              columnLinkMode: workspace.columnLinkMode,
              onToggleColumnLink: () => ref
                  .read(workspaceProvider.notifier)
                  .setColumnLinkMode(!workspace.columnLinkMode),
              onRun: () => unawaited(_runWorkshopSql()),
              onModeChanged: (next) =>
                  unawaited(ref.read(sqlModeProvider.notifier).setMode(next)),
              onLessons: () => _openTutorial(context),
              adminAction: adminActionBuilder?.call(
                context,
                ref,
                _startAuthoredPath,
              ),
              onClose: () {
                _saveAuthoredProgress();
                widget.onExit();
              },
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final layout = ref.watch(workbenchLayoutProvider);
                  final compact = constraints.maxWidth < 1180;
                  final paletteWidth = compact
                      ? layout.paletteWidth.clamp(200.0, 280.0)
                      : layout.paletteWidth;
                  final creationWidth = (constraints.maxWidth * .38)
                      .clamp(360.0, 520.0)
                      .toDouble();
                  final runtimeExtents = authoring
                      ? (creationWidth, 0.0)
                      : _runtimeDockExtents(
                          size: constraints.biggest,
                          layout: layout,
                        );
                  final workspaceWidth = math.max(
                    0.0,
                    constraints.maxWidth - 78.0 - paletteWidth,
                  );
                  final workspaceRightInset = runtimeExtents.$1
                      .clamp(0.0, math.max(0.0, workspaceWidth - 120.0))
                      .toDouble();
                  final workspaceBottomInset = authoring
                      ? 0.0
                      : switch (layout.runtimePanelLayout) {
                          RuntimePanelLayoutMode.rightSplit => 0.0,
                          RuntimePanelLayoutMode.commandBottom ||
                          RuntimePanelLayoutMode.previewBottom =>
                            runtimeExtents.$2,
                        };
                  final practicePanelMinHeight = 220.0;
                  final practicePanelMaxHeight = math.max(
                    practicePanelMinHeight,
                    constraints.maxHeight - 250.0,
                  );
                  final preferredPracticePanelHeight =
                      (constraints.maxHeight * .42)
                          .clamp(280.0, 420.0)
                          .toDouble();
                  final practicePanelHeight =
                      (_practicePanelHeight ?? preferredPracticePanelHeight)
                          .clamp(practicePanelMinHeight, practicePanelMaxHeight)
                          .toDouble();
                  return Stack(
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        bottom: workspaceBottomInset,
                        child: Row(
                          children: [
                            _CategoryRail(
                              active: _activeCategory,
                              hasPlugins: false,
                              catalog: catalog,
                              onSelect: (next) =>
                                  setState(() => _activeCategory = next),
                            ),
                            AnimatedSize(
                              duration: Duration(
                                milliseconds: layout.reduceMotion
                                    ? 0
                                    : (layout.highRefreshMode ? 240 : 300),
                              ),
                              curve: Curves.easeOutQuart,
                              alignment: AlignmentDirectional.centerStart,
                              clipBehavior: Clip.hardEdge,
                              child: _Palette(
                                key: ValueKey<String>(
                                  'workshop-palette-'
                                  '${authoredPath?.id ?? practice?.mode.name ?? 'overview'}-'
                                  '${authoredPath == null ? practice?.stepIndex ?? 0 : _authoredStepIndex}-'
                                  '${authoredPath == null ? '' : '$_authoredNodeIndex-${_activeAuthoredNodeExists()}'}-'
                                  '${mode.name}',
                                ),
                                category: missing == null
                                    ? _activeCategory
                                    : _categoryForLearningNode(missing.type),
                                runtime: runtime,
                                mode: mode,
                                localeCode: localeCode,
                                catalog: catalog,
                                width: paletteWidth,
                                pluginEntries: const <PluginPaletteEntry>[],
                                guidedBlockType: guidedTarget?.type,
                                guidedLabel: guidedTarget == null
                                    ? null
                                    : _learningNodeGuide(
                                        guidedTarget.type,
                                        localeCode,
                                        mode,
                                      ).label,
                                onAdd: _addWorkshopNode,
                              ),
                            ),
                            _ThrottledResizeHandle(
                              value: layout.paletteWidth,
                              resetValue: 250,
                              axis: _ResizeAxis.horizontal,
                              deltaMultiplier:
                                  Directionality.of(context) ==
                                      TextDirection.rtl
                                  ? -1
                                  : 1,
                              minValue: 200,
                              maxValue: 520,
                              highRefreshMode: layout.highRefreshMode,
                              reduceMotion: layout.reduceMotion,
                              onChanged: ref
                                  .read(workbenchLayoutProvider.notifier)
                                  .setPaletteWidth,
                            ),
                            Expanded(
                              child: Stack(
                                children: [
                                  PositionedDirectional(
                                    top: 0,
                                    start: 0,
                                    end: workspaceRightInset,
                                    bottom: 0,
                                    child: Column(
                                      children: [
                                        if (!authoring &&
                                            authoredPath != null &&
                                            authoredStep != null) ...[
                                          LearningPathTimelinePanel(
                                            catalog: catalog,
                                            path: authoredPath,
                                            stepIndex: _authoredStepIndex,
                                            mode: mode,
                                            completedStepIds:
                                                _authoredCompletedSteps,
                                            onStep: _showAuthoredStep,
                                            onClose: _closeAuthoredPath,
                                            pendingAction: pending == null
                                                ? null
                                                : _authoredActionLabel(
                                                    authoredStep,
                                                    pending,
                                                    missing,
                                                    catalog,
                                                    localeCode,
                                                    mode,
                                                  ),
                                            onContinue:
                                                authoredNode == null &&
                                                    pending == null &&
                                                    !_loadingAuthoredStep
                                                ? () => _continueAuthoredGuide(
                                                    expectedStepId:
                                                        authoredStep.id,
                                                  )
                                                : null,
                                            lockNavigation: true,
                                          ),
                                          if (authoredNode != null &&
                                              authoredGuide != null)
                                            _GuidedLearningCard(
                                              guide: authoredGuide,
                                              current: _authoredNodePosition(
                                                authoredStep,
                                              ),
                                              total: _guidedNodeCount(
                                                authoredStep,
                                              ),
                                              inserted:
                                                  _activeAuthoredNodeExists(),
                                              onContinue:
                                                  !_loadingAuthoredStep &&
                                                      pending == null &&
                                                      _activeAuthoredNodeExists()
                                                  ? () =>
                                                        _continueAuthoredGuide(
                                                          expectedStepId:
                                                              authoredStep.id,
                                                          expectedNodeRef:
                                                              authoredNode.ref,
                                                        )
                                                  : null,
                                            ),
                                        ] else if (!authoring &&
                                            practice != null &&
                                            definition != null &&
                                            result != null)
                                          AnimatedSwitcher(
                                            duration: const Duration(
                                              milliseconds: 220,
                                            ),
                                            switchInCurve: Curves.easeOutCubic,
                                            child: TutorialPracticePanel(
                                              key: ValueKey<String>(
                                                'practice-${practice.mode.name}-'
                                                '${practice.stepIndex}',
                                              ),
                                              catalog: catalog,
                                              session: practice,
                                              definition: definition,
                                              result: result,
                                              abstractionMode: mode,
                                              localeCode: localeCode,
                                              liveSql: compileResult.sql,
                                              onCheck: () => _checkPractice(
                                                practice.mode,
                                                practice.stepIndex,
                                              ),
                                              onHint: _showHint,
                                              onClose: _closePractice,
                                              height: practicePanelHeight,
                                              minHeight: practicePanelMinHeight,
                                              maxHeight: practicePanelMaxHeight,
                                              onHeightChanged: (nextHeight) =>
                                                  setState(
                                                    () => _practicePanelHeight =
                                                        nextHeight,
                                                  ),
                                            ),
                                          )
                                        else if (!authoring)
                                          _WorkshopEmptyCoach(
                                            catalog: catalog,
                                            onChoosePath: () =>
                                                _openTutorial(context),
                                          ),
                                        Expanded(
                                          child: _WorkspaceCanvas(
                                            key: const ValueKey(
                                              'workshop-workspace-canvas',
                                            ),
                                            focusNode: _workspaceFocus,
                                            transform: _transform,
                                            paletteWidth: 72.0 + paletteWidth,
                                            showColumnLinkManager: !authoring,
                                            diagnostics: diagnostics,
                                            learningPathCallouts: authoring
                                                ? const []
                                                : _authoredGuideCallouts(
                                                    authoredStep,
                                                    authoredNode,
                                                    authoredGuide,
                                                  ),
                                            learningPathNodeIds:
                                                _authoredNodeIds,
                                            learningPathHighlights: authoring
                                                ? creationHighlights
                                                : focusIds,
                                            learningPathInputHighlight:
                                                authoring ? null : focusedInput,
                                            onPaletteNodeAdded:
                                                _registerAuthoredNode,
                                            onReporterAdded:
                                                _registerAuthoredReporter,
                                            onSaveProject: () async {},
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (adminPanelBuilder != null)
                        PositionedDirectional(
                          top: 0,
                          bottom: 0,
                          end: 0,
                          width: creationWidth,
                          child: ExcludeFocus(
                            excluding: !authoring,
                            child: Offstage(
                              offstage: !authoring,
                              child: Container(
                                decoration: BoxDecoration(
                                  border: BorderDirectional(
                                    start: BorderSide(
                                      color: Theme.of(context).dividerColor,
                                    ),
                                  ),
                                ),
                                child: adminPanelBuilder(
                                  context,
                                  ref,
                                  _tryCreatedWorkshop,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (!authoring)
                        _FloatingRuntimeWindows(
                          sql: compileResult.sql,
                          runtime: runtime,
                          mode: mode,
                          localeCode: localeCode,
                          catalog: catalog,
                          layout: layout,
                          customMode: false,
                          showCustomModeToggle: false,
                          onToggleCustomMode: () {},
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _tryCreatedWorkshop(AuthoredLearningPath path) async {
    if (_loadingAuthoredStep || path.steps.isEmpty) return;
    _creationWorkspaceJson ??= ref
        .read(workspaceProvider.notifier)
        .toJsonString();
    _creationMode ??= ref.read(sqlModeProvider);
    _creationTransform ??= _transform.value.clone();
    await _startAuthoredPath(path, preview: true);
    if (mounted) ref.read(workshopAuthoringProvider.notifier).state = false;
  }

  void _restoreCreationWorkspace() {
    _closeAuthoredPath();
    final source = _creationWorkspaceJson;
    _creationWorkspaceJson = null;
    if (source != null) {
      ref.read(workspaceProvider.notifier).loadFromJsonString(source);
    }
    final mode = _creationMode;
    _creationMode = null;
    if (mode != null) {
      unawaited(ref.read(sqlModeProvider.notifier).setMode(mode));
    }
    _transform.value = _creationTransform ?? Matrix4.identity();
    _creationTransform = null;
    ref.read(sqlRuntimeProvider.notifier).clearResults();
  }

  Future<void> _runWorkshopSql() async {
    if (_runningSql || _loadingAuthoredStep) return;
    final roots = ref.read(workspaceProvider).roots;
    final sql = _compiler.compileWorkspace(roots).sql.trim();
    final runtime = ref.read(sqlRuntimeProvider.notifier);
    if (sql.isEmpty) {
      runtime.setMessage(
        ref
            .read(translationControllerProvider)
            .catalog
            .text('runtime.noExecutable'),
      );
      return;
    }
    setState(() => _runningSql = true);
    final stepToken = _authoredLoadToken;
    _authoredExecutedSql = null;
    try {
      final path = _authoredPath;
      if (path != null && isDownloadedWorkshop(path)) {
        await runtime.executeDownloadedWorkshopQuery(
          sql,
          rejectedMessage: ref
              .read(translationControllerProvider)
              .catalog
              .text('tutorial.download.queryRejected'),
        );
      } else {
        // Lessons can be imported, so they never reach other files.
        await runtime.executeWithSnapshot(sql, allowOtherFiles: false);
      }
      if (mounted &&
          stepToken == _authoredLoadToken &&
          ref.read(sqlRuntimeProvider).lastMessage?.startsWith('OK') == true) {
        _authoredExecutedSql = sql;
      }
    } finally {
      if (mounted) setState(() => _runningSql = false);
    }
  }

  Future<void> _openTutorial(BuildContext context) async {
    final tutorial = ref.read(tutorialControllerProvider.notifier);
    final initialization = Future.wait<void>([
      tutorial.initialize(),
      ref.read(learningPathLibraryProvider.notifier).initialize(),
    ]);
    final catalog = ref.read(translationControllerProvider).catalog;
    Widget buildTutorial() => TutorialDialog(
      catalog: catalog,
      initialProgress: ref.read(tutorialControllerProvider).lessonProgress,
      authoredPaths: ref.read(learningPathLibraryProvider).paths,
      downloads: ref.read(workshopAdminActionProvider) == null
          ? _downloads
          : null,
      workshopProgress: ref.read(tutorialControllerProvider).workshopProgress,
      onStartAuthoredPath: _startAuthoredPath,
      onProgressChanged: (mode, progress) => ref
          .read(tutorialControllerProvider.notifier)
          .saveLessonProgress(mode, progress),
      onStartPractice: _startPractice,
      onComplete: () =>
          ref.read(tutorialControllerProvider.notifier).complete(),
    );
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          !ref.read(tutorialControllerProvider).loading &&
              !ref.read(learningPathLibraryProvider).loading
          ? buildTutorial()
          : FutureBuilder<void>(
              future: initialization,
              builder: (dialogContext, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Dialog(
                    child: SizedBox(
                      key: ValueKey('tutorial-loading'),
                      width: 280,
                      height: 160,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  );
                }
                return buildTutorial();
              },
            ),
    );
  }

  Future<void> _startPractice(TutorialKnowledgeMode mode) async {
    if (ref.read(tutorialControllerProvider).loading) {
      await ref.read(tutorialControllerProvider.notifier).initialize();
    }
    if (!mounted) return;
    final definition = tutorialPracticeDefinitions[mode]!;
    final abstractionMode = ref.read(sqlModeProvider);
    ref.read(sqlRuntimeProvider.notifier).clearResults();
    final progress = ref.read(tutorialControllerProvider).progressFor(mode);
    final pathAlreadyComplete = List<int>.generate(
      definition.stepCount,
      (index) => index,
    ).every(progress.completedPracticeSteps.contains);
    final completedSteps = pathAlreadyComplete
        ? const <int>{}
        : progress.completedPracticeSteps;
    final stepIndex = definition.nextStep(completedSteps);
    final workspace = ref.read(workspaceProvider.notifier)
      ..resetWithRoot(recordUndo: false, clearHistory: true);
    for (final seed in definition.starterFor(abstractionMode, stepIndex)) {
      workspace.addTemplate(
        seed.type,
        workspace.suggestedTemplatePosition(seed.type),
        defaults: seed.defaults,
        recordUndo: false,
      );
    }
    final catalog = ref.read(translationControllerProvider).catalog;
    ref
        .read(workspaceTabsProvider.notifier)
        .resetToCurrentWorkspace(name: catalog.text('${definition.key}.tab'));
    _transform.value = Matrix4.identity();
    if (!mounted) return;
    setState(() {
      _authoredPath = null;
      _authoredPreview = false;
      _authoredNodeIds = const <String, String>{};
      _activeCategory = _categoryForPracticeStep(definition.steps[stepIndex]);
      _practice = TutorialPracticeSession(
        mode: mode,
        stepIndex: stepIndex,
        completedSteps: completedSteps,
      );
    });
  }

  Future<void> _checkPractice(
    TutorialKnowledgeMode expectedMode,
    int expectedStepIndex,
  ) async {
    final session = _practice;
    if (session == null ||
        session.completed ||
        session.mode != expectedMode ||
        session.stepIndex != expectedStepIndex) {
      return;
    }
    final definition = tutorialPracticeDefinitions[session.mode]!;
    final roots = ref.read(workspaceProvider).roots;
    final sql = _compiler.compileWorkspace(roots).sql;
    final runtime = ref.read(sqlRuntimeProvider);
    final result = definition.evaluate(
      roots,
      session.stepIndex,
      currentSql: sql,
      executedSql: runtime.lastSql,
      executionSucceeded: runtime.lastMessage?.startsWith('OK') == true,
    );
    if (!result.complete) {
      setState(() => _practice = session.copyWith(attempted: true));
      return;
    }

    final tutorial = ref.read(tutorialControllerProvider);
    final progress = tutorial.progressFor(session.mode);
    final completedSteps = <int>{...session.completedSteps, session.stepIndex};
    final finished = List<int>.generate(
      definition.stepCount,
      (index) => index,
    ).every(completedSteps.contains);
    final nextStepIndex = finished ? session.stepIndex : session.stepIndex + 1;
    if (!finished && definition.steps[nextStepIndex].startFresh) {
      ref.read(sqlRuntimeProvider.notifier).clearResults();
      final workspace = ref.read(workspaceProvider.notifier)
        ..resetWithRoot(recordUndo: false, clearHistory: true);
      for (final seed in definition.starterFor(
        ref.read(sqlModeProvider),
        nextStepIndex,
      )) {
        workspace.addTemplate(
          seed.type,
          workspace.suggestedTemplatePosition(seed.type),
          defaults: seed.defaults,
          recordUndo: false,
        );
      }
      _transform.value = Matrix4.identity();
    }
    setState(() {
      if (!finished) {
        _activeCategory = _categoryForPracticeStep(
          definition.steps[nextStepIndex],
        );
      }
      _practice = session.copyWith(
        stepIndex: nextStepIndex,
        completedSteps: completedSteps,
        showHint: false,
        attempted: false,
        completed: finished,
      );
    });
    await ref
        .read(tutorialControllerProvider.notifier)
        .saveLessonProgress(
          session.mode,
          progress.copyWith(
            completedPracticeSteps: completedSteps,
            completed: progress.completed || finished,
            practiceCompleted: finished,
          ),
        );
  }

  void _showHint() {
    final session = _practice;
    if (session == null) return;
    setState(() => _practice = session.copyWith(showHint: true));
  }

  void _closePractice() => setState(() => _practice = null);

  Future<void> _startAuthoredPath(
    AuthoredLearningPath path, {
    bool restart = false,
    bool preview = false,
  }) async {
    if (path.steps.isEmpty) return;
    _saveAuthoredProgress();
    var progress = const NodeQlWorkshopProgress();
    if (!preview) {
      await ref.read(tutorialControllerProvider.notifier).initialize();
      if (!mounted) return;
      progress = ref
          .read(tutorialControllerProvider)
          .workshopProgressFor(path.id);
    }
    final repeat = progress.isCompleteFor(path.steps.map((step) => step.id));
    final savedStepIndex = path.steps.indexWhere(
      (step) => step.id == progress.currentStepId,
    );
    var resume =
        !preview &&
        !restart &&
        !repeat &&
        savedStepIndex >= 0 &&
        progress.workspaceJson != null;
    _loadingAuthoredStep = true;
    final token = ++_authoredLoadToken;
    final workspace = ref.read(workspaceProvider.notifier);
    if (resume) {
      try {
        workspace.loadFromJsonString(progress.workspaceJson!);
      } on Object {
        resume = false;
      }
    }
    final stepIndex = resume ? savedStepIndex : 0;
    final step = path.steps[stepIndex];
    await ref
        .read(sqlModeProvider.notifier)
        .setMode(
          resume
              ? (progress.abstractionMode == 'advanced'
                    ? SqlAbstractionMode.advanced
                    : SqlAbstractionMode.simple)
              : (step.mode == LearningPathMode.simple
                    ? SqlAbstractionMode.simple
                    : SqlAbstractionMode.advanced),
        );
    if (!mounted || token != _authoredLoadToken) return;
    if (!resume) workspace.resetWithRoot(recordUndo: false, clearHistory: true);
    ref.read(sqlRuntimeProvider.notifier).clearResults();
    _transform.value = Matrix4.identity();
    var nodeIndex = resume
        ? step.nodes.indexWhere((node) => node.ref == progress.currentNodeRef)
        : -1;
    if (nodeIndex < 0) {
      nodeIndex = step.nodes.indexWhere(
        (node) => node.type != BlockType.eventGreenFlag,
      );
    }
    setState(() {
      _practice = null;
      _authoredPath = path;
      _authoredPreview = preview;
      _authoredStepIndex = stepIndex;
      _authoredNodeIndex = nodeIndex < 0 ? step.nodes.length : nodeIndex;
      _authoredNodeIds = _withAuthoredStartNode(
        step,
        resume ? progress.nodeIds : const <String, String>{},
      );
      _authoredCompletedSteps = resume
          ? progress.completedStepIds
          : const <String>{};
      _authoredInteractions
        ..clear()
        ..addAll(resume ? progress.interactions : const <String>{});
      _authoredExecutedSql = null;
      _authoredNodeInserted = resume && progress.nodeInserted;
      _loadingAuthoredStep = false;
      final node = _activeAuthoredNode(step);
      if (node != null) _activeCategory = _categoryForLearningNode(node.type);
    });
    _saveAuthoredProgress();
  }

  void _showAuthoredStep(int index) {
    final path = _authoredPath;
    if (path == null || index < 0 || index >= path.steps.length) return;
    _saveAuthoredProgress();
    setState(() {
      _loadingAuthoredStep = true;
      _authoredStepIndex = index;
    });
    unawaited(_loadAuthoredStep(path, index));
  }

  Future<void> _loadAuthoredStep(AuthoredLearningPath path, int index) async {
    final token = ++_authoredLoadToken;
    final step = path.steps[index];
    await ref
        .read(sqlModeProvider.notifier)
        .setMode(
          step.mode == LearningPathMode.simple
              ? SqlAbstractionMode.simple
              : SqlAbstractionMode.advanced,
        );
    if (!mounted || token != _authoredLoadToken || _authoredPath != path) {
      return;
    }
    ref.read(sqlRuntimeProvider.notifier).clearResults();
    final firstNodeIndex = step.nodes.indexWhere(
      (node) => node.type != BlockType.eventGreenFlag,
    );
    setState(() {
      _authoredNodeIndex = firstNodeIndex < 0
          ? step.nodes.length
          : firstNodeIndex;
      _authoredInteractions.clear();
      _authoredExecutedSql = null;
      _authoredNodeIds = _withAuthoredStartNode(step, _authoredNodeIds);
      _authoredNodeInserted = false;
      _loadingAuthoredStep = false;
      final node = _activeAuthoredNode(step);
      if (node != null) {
        _activeCategory = _categoryForLearningNode(node.type);
        final existing = ref
            .read(workspaceProvider.notifier)
            .findAnyNodeById(_authoredNodeIds[node.ref] ?? '');
        _authoredNodeInserted = existing?.type == node.type;
      }
    });
    _saveAuthoredProgress();
  }

  bool _activeAuthoredNodeExists() {
    final path = _authoredPath;
    if (path == null || !_authoredNodeInserted) return false;
    final node = _activeAuthoredNode(path.steps[_authoredStepIndex]);
    if (node == null) return false;
    return ref
            .read(workspaceProvider.notifier)
            .findAnyNodeById(_authoredNodeIds[node.ref] ?? '')
            ?.type ==
        node.type;
  }

  BlockNode? _findAuthoredNode(String nodeRef) {
    final id = _authoredNodeIds[nodeRef];
    return id == null
        ? null
        : ref.read(workspaceProvider.notifier).findAnyNodeById(id);
  }

  Map<String, String> _withAuthoredStartNode(
    LearningPathStep step,
    Map<String, String> existing,
  ) {
    final templates = step.nodes.where(
      (node) => node.type == BlockType.eventGreenFlag,
    );
    if (templates.isEmpty) return existing;
    final start = ref
        .read(workspaceProvider)
        .roots
        .where((node) => node.type == BlockType.eventGreenFlag)
        .firstOrNull;
    return {
      ...existing,
      if (start != null)
        for (final node in templates) node.ref: start.id,
    };
  }

  LearningPathRequirement? _pendingAuthoredAction(
    LearningPathStep step,
    String sql,
  ) => pendingLearningPathRequirement(
    step: step,
    nodeIndex: _authoredNodeIndex,
    findNode: _findAuthoredNode,
    columnSourceId: (id) =>
        ref.read(workspaceProvider.notifier).columnSourceForNode(id)?.id,
    interactions: _authoredInteractions,
    currentQueryRan: !_runningSql && _authoredExecutedSql == sql.trim(),
  );

  String _authoredActionLabel(
    LearningPathStep step,
    LearningPathRequirement rule,
    LearningPathNodeTemplate? missing,
    TranslationCatalog catalog,
    String localeCode,
    SqlAbstractionMode mode,
  ) {
    String label(String nodeRef) {
      final node = step.nodes.where((node) => node.ref == nodeRef).firstOrNull;
      return node == null
          ? nodeRef
          : _learningNodeGuide(node.type, localeCode, mode).displayedLabel;
    }

    if (missing != null) {
      return catalog.text('tutorial.action.missingNode', {
        'node': label(missing.ref),
      });
    }
    return learningPathRequirementLabel(catalog, rule, label);
  }

  void _rememberAuthoredInteractions(
    WorkspaceState? previous,
    WorkspaceState next,
  ) {
    final path = _authoredPath;
    if (path == null || _loadingAuthoredStep) return;
    final edit = next.inputEdit;
    for (final rule in path.steps[_authoredStepIndex].requirements) {
      final id = _authoredNodeIds[rule.nodeRef];
      if (id == null) continue;
      if (rule.action == LearningPathAction.enterInput &&
          edit != null &&
          edit != previous?.inputEdit &&
          edit.nodeId == id &&
          edit.inputs.contains(rule.input)) {
        _authoredInteractions.add(
          learningPathInteractionKey(rule.action, id, rule.input),
        );
      } else if (rule.action == LearningPathAction.selectNode &&
          previous?.selectedBlockIds != next.selectedBlockIds &&
          next.selectedBlockIds.contains(id)) {
        _authoredInteractions.add(learningPathInteractionKey(rule.action, id));
      }
    }
  }

  void _saveAuthoredProgress({bool completed = false}) {
    final path = _authoredPath;
    if (path == null || _loadingAuthoredStep || _authoredPreview) return;
    final step = path.steps[_authoredStepIndex];
    final workspace = ref.read(workspaceProvider.notifier);
    unawaited(
      ref
          .read(tutorialControllerProvider.notifier)
          .saveWorkshopProgress(
            path.id,
            NodeQlWorkshopProgress(
              currentStepId: step.id,
              currentNodeRef: _activeAuthoredNode(step)?.ref ?? '',
              nodeInserted: _activeAuthoredNodeExists(),
              completedStepIds: _authoredCompletedSteps,
              completed: completed,
              workspaceJson: workspace.toJsonString(),
              nodeIds: _authoredNodeIds,
              abstractionMode: ref.read(sqlModeProvider).name,
              interactions: Set.unmodifiable(_authoredInteractions),
            ),
          ),
    );
  }

  LearningPathNodeTemplate? _activeAuthoredNode(LearningPathStep step) {
    if (_authoredNodeIndex < 0 || _authoredNodeIndex >= step.nodes.length) {
      return null;
    }
    return step.nodes[_authoredNodeIndex];
  }

  int _guidedNodeCount(LearningPathStep step) =>
      step.nodes.where((node) => node.type != BlockType.eventGreenFlag).length;

  int _authoredNodePosition(LearningPathStep step) => step.nodes
      .take(_authoredNodeIndex + 1)
      .where((node) => node.type != BlockType.eventGreenFlag)
      .length;

  void _addWorkshopNode(BlockType type, Map<String, dynamic>? defaults) {
    final controller = ref.read(workspaceProvider.notifier);
    final node = controller.addTemplate(
      type,
      controller.suggestedTemplatePosition(type),
      defaults: defaults,
    );
    _registerAuthoredNode(node);
  }

  void _registerAuthoredNode(
    BlockNode node, {
    VoidCallback? onDefaultsApplied,
  }) {
    final path = _authoredPath;
    if (path == null || _loadingAuthoredStep) return;
    final step = path.steps[_authoredStepIndex];
    final active = _activeAuthoredNode(step);
    final target = active?.type == node.type && !_activeAuthoredNodeExists()
        ? active
        : step.nodes
              .take(_authoredNodeIndex)
              .where(
                (candidate) =>
                    candidate.type == node.type &&
                    _findAuthoredNode(candidate.ref) == null &&
                    step.requirements.any(
                      (rule) => rule.refs.contains(candidate.ref),
                    ),
              )
              .firstOrNull;
    if (target == null) return;
    node.inputs.addAll(target.defaults);
    onDefaultsApplied?.call();
    setState(() {
      if (target == active) _authoredNodeInserted = true;
      _authoredNodeIds = Map.unmodifiable(<String, String>{
        ..._authoredNodeIds,
        target.ref: node.id,
      });
    });
    _saveAuthoredProgress();
  }

  void _registerAuthoredReporter(
    BlockNode owner,
    String inputKey,
    BlockNode reporter,
    BlockNode rootReporter,
  ) {
    _registerAuthoredNode(
      reporter,
      onDefaultsApplied: () => ref
          .read(workspaceProvider.notifier)
          .refreshReporterInput(owner, inputKey, rootReporter),
    );
  }

  void _continueAuthoredGuide({
    String? expectedStepId,
    String? expectedNodeRef,
  }) {
    final path = _authoredPath;
    if (path == null || _loadingAuthoredStep) return;
    final step = path.steps[_authoredStepIndex];
    final active = _activeAuthoredNode(step);
    if ((expectedStepId != null && expectedStepId != step.id) ||
        (expectedNodeRef != null && expectedNodeRef != active?.ref) ||
        (active != null && !_activeAuthoredNodeExists()) ||
        (step.requirements.isNotEmpty &&
            _pendingAuthoredAction(
                  step,
                  _compiler
                      .compileWorkspace(ref.read(workspaceProvider).roots)
                      .sql,
                ) !=
                null)) {
      return;
    }
    var nextIndex = _authoredNodeIndex + 1;
    while (nextIndex < step.nodes.length &&
        step.nodes[nextIndex].type == BlockType.eventGreenFlag) {
      nextIndex++;
    }
    if (nextIndex < step.nodes.length) {
      setState(() {
        _authoredNodeIndex = nextIndex;
        final next = step.nodes[nextIndex];
        _authoredNodeInserted =
            ref
                .read(workspaceProvider.notifier)
                .findAnyNodeById(_authoredNodeIds[next.ref] ?? '')
                ?.type ==
            next.type;
        _activeCategory = _categoryForLearningNode(step.nodes[nextIndex].type);
      });
      _saveAuthoredProgress();
      return;
    }
    _authoredCompletedSteps = {..._authoredCompletedSteps, step.id};
    if (_authoredStepIndex + 1 < path.steps.length) {
      _showAuthoredStep(_authoredStepIndex + 1);
    } else {
      _saveAuthoredProgress(completed: true);
      final catalog = ref.read(translationControllerProvider).catalog;
      _closeAuthoredPath(saveProgress: false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            catalog.text('tutorial.official.finished', {
              'title': path.titleFor(catalog.locale),
            }),
          ),
        ),
      );
    }
  }

  List<LearningPathNodeCallout> _authoredGuideCallouts(
    LearningPathStep? step,
    LearningPathNodeTemplate? node,
    _LearningNodeGuide? guide,
  ) {
    final callouts = step?.callouts ?? const <LearningPathNodeCallout>[];
    if (!_activeAuthoredNodeExists() ||
        node == null ||
        guide == null ||
        callouts.any((callout) => callout.targetRef == node.ref)) {
      return callouts;
    }
    return <LearningPathNodeCallout>[
      ...callouts,
      LearningPathNodeCallout(
        id: 'guide-${node.ref}',
        targetRef: node.ref,
        title: guide.displayedLabel,
        body:
            '${guide.explanation}\n${guide.modeReference}\nSQLite: ${guide.sqliteCommand}'
            '${guide.comparison == null ? '' : '\n${guide.comparison}'}',
      ),
    ];
  }

  void _closeAuthoredPath({bool saveProgress = true}) {
    if (saveProgress) _saveAuthoredProgress();
    final path = _authoredPath;
    if (path != null && isDownloadedWorkshop(path)) {
      _loadingAuthoredStep = true;
      ref
          .read(workspaceProvider.notifier)
          .resetWithRoot(recordUndo: false, clearHistory: true);
      ref.read(sqlRuntimeProvider.notifier).clearResults();
    }
    _authoredLoadToken++;
    setState(() {
      _authoredPath = null;
      _authoredPreview = false;
      _authoredNodeIndex = 0;
      _authoredNodeInserted = false;
      _authoredNodeIds = const <String, String>{};
      _authoredCompletedSteps = const <String>{};
      _authoredInteractions.clear();
      _authoredExecutedSql = null;
      _loadingAuthoredStep = false;
    });
  }

  SqlPaletteCategory _categoryForPracticeStep(TutorialPracticeStep step) {
    if (step.focusNodes.contains(BlockType.sqlText)) {
      return SqlPaletteCategory.dataTypes;
    }
    if (step.focusNodes.any(
      const <BlockType>{
        BlockType.sqlInsert,
        BlockType.sqlInsertOrReplace,
        BlockType.sqlUpsert,
        BlockType.sqlUpdate,
        BlockType.sqlDelete,
      }.contains,
    )) {
      return SqlPaletteCategory.dml;
    }
    if (step.focusNodes.any(
      const <BlockType>{
        BlockType.sqlCreateTable,
        BlockType.sqlCreateIndex,
        BlockType.sqlCreateView,
      }.contains,
    )) {
      return SqlPaletteCategory.ddl;
    }
    if (step.focusNodes.any(
      const <BlockType>{
        BlockType.sqlBeginTransaction,
        BlockType.sqlCommit,
        BlockType.sqlSavepoint,
        BlockType.sqlRollbackToSavepoint,
        BlockType.sqlReleaseSavepoint,
      }.contains,
    )) {
      return SqlPaletteCategory.txn;
    }
    return SqlPaletteCategory.queryLanguage;
  }
}

SqlPaletteCategory _categoryForLearningNode(BlockType type) {
  if (type == BlockType.sqlText) return SqlPaletteCategory.dataTypes;
  if (const <BlockType>{
    BlockType.sqlInsert,
    BlockType.sqlInsertOrReplace,
    BlockType.sqlUpsert,
    BlockType.sqlUpdate,
    BlockType.sqlDelete,
  }.contains(type)) {
    return SqlPaletteCategory.dml;
  }
  if (const <BlockType>{
    BlockType.sqlCreateTable,
    BlockType.sqlCreateIndex,
    BlockType.sqlDropIndex,
    BlockType.sqlCreateView,
    BlockType.sqlDropView,
    BlockType.sqlCreateTrigger,
    BlockType.sqlDropTrigger,
    BlockType.sqlCreateVirtualTable,
    BlockType.sqlAlterTable,
    BlockType.sqlTruncate,
    BlockType.sqlDropTable,
  }.contains(type)) {
    return SqlPaletteCategory.ddl;
  }
  if (const <BlockType>{
    BlockType.sqlBeginTransaction,
    BlockType.sqlSavepoint,
    BlockType.sqlRollbackToSavepoint,
    BlockType.sqlReleaseSavepoint,
    BlockType.sqlCommit,
    BlockType.sqlEndTransaction,
    BlockType.sqlRollback,
  }.contains(type)) {
    return SqlPaletteCategory.txn;
  }
  return SqlPaletteCategory.queryLanguage;
}

class _LearningNodeGuide {
  const _LearningNodeGuide({
    required this.label,
    required this.explanation,
    required this.sqliteCommand,
    this.comparison,
    this.modeLabel,
    this.modeReference,
    this.addPrompt,
    this.addedSuffix,
    this.waitingMessage,
    this.continueLabel,
  });

  final String label;
  final String explanation;
  final String sqliteCommand;
  final String? comparison;
  final String? modeLabel;
  final String? modeReference;
  final String? addPrompt;
  final String? addedSuffix;
  final String? waitingMessage;
  final String? continueLabel;

  String get displayedLabel => modeLabel ?? label;

  _LearningNodeGuide forMode(
    BlockType type,
    String localeCode,
    SqlAbstractionMode mode,
  ) {
    final simpleLabel = label;
    final sqliteLabel = _sqliteKeywordFor(type, localeCode);
    final de = localeCode == 'de';
    final simple = mode == SqlAbstractionMode.simple;
    return _LearningNodeGuide(
      label: label,
      explanation: explanation,
      sqliteCommand: sqliteCommand,
      comparison: comparison,
      modeLabel: simple ? simpleLabel : sqliteLabel,
      modeReference: simple
          ? (de
                ? '„$simpleLabel“ heißt in SQLite „$sqliteLabel“. '
                      'Wechsle zu Erweitert, um den SQLite-Begriff auf dem Node zu sehen.'
                : '“$simpleLabel” is called “$sqliteLabel” in SQLite. '
                      'Switch to Advanced to see the SQLite term on the node.')
          : (de
                ? 'SQLite nennt diesen Node „$sqliteLabel“. '
                      'Im Einfach-Modus heißt er „$simpleLabel“. '
                : 'SQLite calls this node “$sqliteLabel”. '
                      'In Simple Mode it is “$simpleLabel”.'),
      addPrompt: de ? 'Jetzt einfügen' : 'Add now',
      addedSuffix: de ? 'eingefügt' : 'added',
      waitingMessage: de
          ? 'Der violett-lime markierte Node in der Auswahl ist jetzt der einzige nächste Schritt.'
          : 'The purple-lime highlighted node in the palette is the only next step now.',
      continueLabel: de ? 'Weiter' : 'Continue',
    );
  }
}

String _sqliteKeywordFor(BlockType type, String localeCode) {
  final label = sqlLabelFor(
    type,
    SqlAbstractionMode.advanced,
    const <String, dynamic>{},
    localeCode,
  );
  return RegExp(r'[A-Z][A-Z_ ]*').firstMatch(label)?.group(0)?.trim() ?? label;
}

_LearningNodeGuide _learningNodeGuide(
  BlockType type,
  String localeCode,
  SqlAbstractionMode mode,
) {
  final de = localeCode == 'de';
  _LearningNodeGuide guide(
    String deLabel,
    String enLabel,
    String deBody,
    String enBody,
    String command, [
    String? deComparison,
    String? enComparison,
  ]) => _LearningNodeGuide(
    label: de ? deLabel : enLabel,
    explanation: de ? deBody : enBody,
    sqliteCommand: command,
    comparison: de ? deComparison : enComparison,
  );
  final result = switch (type) {
    BlockType.sqlSelect => guide(
      'Daten auswählen',
      'Select data',
      'SELECT bestimmt, welche Spalten du aus einer Tabelle sehen möchtest.',
      'SELECT defines which columns you want to see from a table.',
      'SELECT column FROM table',
    ),
    BlockType.sqlFrom => guide(
      'Quelle festlegen',
      'Choose a source',
      'FROM nennt die Tabelle, aus der SQLite Daten liest.',
      'FROM names the table SQLite reads data from.',
      'FROM table',
    ),
    BlockType.sqlWhere => guide(
      'Zeilen filtern',
      'Filter rows',
      'WHERE behält nur Zeilen, die zu deiner Bedingung passen.',
      'WHERE keeps only rows that match your condition.',
      'WHERE column = value',
      'WHERE filtert einzelne Zeilen vor einer Gruppierung; HAVING filtert Gruppen danach.',
      'WHERE filters rows before grouping; HAVING filters groups afterwards.',
    ),
    BlockType.sqlAnd => guide(
      'Filter weiter einschränken',
      'Narrow a filter',
      'AND verlangt, dass beide Bedingungen wahr sind.',
      'AND requires both conditions to be true.',
      'AND column = value',
      'AND macht das Ergebnis kleiner, OR bietet eine Alternative.',
      'AND makes the result smaller; OR offers an alternative.',
    ),
    BlockType.sqlOr => guide(
      'Alternative erlauben',
      'Allow an alternative',
      'OR akzeptiert Zeilen, wenn mindestens eine Bedingung wahr ist.',
      'OR accepts rows when at least one condition is true.',
      'OR column = value',
      'OR macht das Ergebnis breiter, AND macht es enger.',
      'OR broadens the result; AND narrows it.',
    ),
    BlockType.sqlOrderBy => guide(
      'Ergebnisse sortieren',
      'Sort results',
      'ORDER BY ordnet die bereits gefundenen Zeilen alphabetisch oder numerisch.',
      'ORDER BY arranges the rows already found alphabetically or numerically.',
      'ORDER BY column ASC',
      'ORDER BY sortiert einzelne Zeilen. GROUP BY fasst gleiche Werte für Berechnungen zusammen.',
      'ORDER BY sorts rows. GROUP BY combines equal values for calculations.',
    ),
    BlockType.sqlGroupBy => guide(
      'Zeilen gruppieren',
      'Group rows',
      'GROUP BY bündelt gleiche Werte, damit du je Gruppe zählen oder rechnen kannst.',
      'GROUP BY bundles equal values so you can count or calculate per group.',
      'GROUP BY column',
      'GROUP BY bildet Gruppen für COUNT, SUM oder AVG. ORDER BY sortiert dagegen nur das Ergebnis.',
      'GROUP BY creates groups for COUNT, SUM, or AVG. ORDER BY only sorts the result.',
    ),
    BlockType.sqlLimit => guide(
      'Ergebnis begrenzen',
      'Limit results',
      'LIMIT begrenzt, wie viele Ergebniszeilen angezeigt werden.',
      'LIMIT restricts how many result rows are shown.',
      'LIMIT 5',
    ),
    BlockType.sqlText => guide(
      'Einen Wert bereitstellen',
      'Provide a value',
      'Dieser runde Reporter liefert Text oder eine Zahl für einen leeren Wert-Slot.',
      'This round reporter supplies text or a number for an empty value slot.',
      "'Text' / 42",
    ),
    BlockType.sqlLeftJoin => guide(
      'Tabellen verbinden',
      'Join tables',
      'LEFT JOIN verbindet passende Daten und behält alle Zeilen der linken Tabelle.',
      'LEFT JOIN combines matching data and keeps all left-table rows.',
      'LEFT JOIN table ON left.id = right.id',
    ),
    BlockType.sqlInsert => guide(
      'Daten hinzufügen',
      'Add data',
      'INSERT bereitet einen neuen Datensatz vor. Er wird erst nach deinem manuellen Lauf geschrieben.',
      'INSERT prepares a new record. It is written only after your manual run.',
      'INSERT INTO table (column) VALUES (value)',
    ),
    BlockType.sqlUpdate => guide(
      'Daten gezielt ändern',
      'Change data precisely',
      'UPDATE ändert vorhandene Daten. WHERE schützt davor, versehentlich alle Zeilen zu ändern.',
      'UPDATE changes data. WHERE protects against changing every row by accident.',
      'UPDATE table SET column = value WHERE id = value',
    ),
    BlockType.sqlDelete => guide(
      'Daten gezielt entfernen',
      'Remove data precisely',
      'DELETE entfernt Zeilen erst nach manueller Ausführung. Verwende immer WHERE.',
      'DELETE removes rows only after manual execution. Always use WHERE.',
      'DELETE FROM table WHERE id = value',
    ),
    BlockType.sqlCreateTable => guide(
      'Eine Tabelle anlegen',
      'Create a table',
      'CREATE TABLE beschreibt eine Tabellenstruktur und wird nie automatisch ausgeführt.',
      'CREATE TABLE describes a schema and is never executed automatically.',
      'CREATE TABLE name (column TYPE)',
    ),
    BlockType.sqlCreateIndex => guide(
      'Suche beschleunigen',
      'Speed up lookups',
      'CREATE INDEX erstellt einen Suchhelfer für häufig gefilterte oder sortierte Spalten.',
      'CREATE INDEX creates a lookup helper for frequently filtered or sorted columns.',
      'CREATE INDEX name ON table (column)',
    ),
    BlockType.sqlCreateView => guide(
      'Abfrage als Sicht speichern',
      'Save a query as a view',
      'CREATE VIEW gibt einer Abfrage einen wiederverwendbaren Namen.',
      'CREATE VIEW gives a query a reusable name.',
      'CREATE VIEW name AS SELECT …',
    ),
    BlockType.sqlBeginTransaction => guide(
      'Sicheren Änderungsblock beginnen',
      'Start a safe change block',
      'BEGIN fasst Änderungen zusammen, damit sie gemeinsam bestätigt oder zurückgenommen werden können.',
      'BEGIN groups changes so they can be committed or rolled back together.',
      'BEGIN TRANSACTION',
    ),
    BlockType.sqlCommit => guide(
      'Änderungen bestätigen',
      'Confirm changes',
      'COMMIT macht alle Änderungen der laufenden Transaktion dauerhaft.',
      'COMMIT makes all changes in the current transaction permanent.',
      'COMMIT',
    ),
    BlockType.sqlSavepoint => guide(
      'Zwischenstand setzen',
      'Set a checkpoint',
      'SAVEPOINT markiert einen Zwischenstand innerhalb einer Transaktion.',
      'SAVEPOINT marks a checkpoint inside a transaction.',
      'SAVEPOINT name',
    ),
    BlockType.sqlRollbackToSavepoint => guide(
      'Zum Zwischenstand zurückkehren',
      'Return to a checkpoint',
      'ROLLBACK TO macht nur Änderungen nach einem Savepoint rückgängig.',
      'ROLLBACK TO undoes only changes made after a savepoint.',
      'ROLLBACK TO SAVEPOINT name',
    ),
    BlockType.sqlReleaseSavepoint => guide(
      'Zwischenstand abschließen',
      'Release a checkpoint',
      'RELEASE beendet einen Savepoint, ohne die gesamte Transaktion zu bestätigen.',
      'RELEASE finishes a savepoint without committing the whole transaction.',
      'RELEASE SAVEPOINT name',
    ),
    _ => guide(
      'Node verstehen',
      'Understand this node',
      'Dieser Node erweitert deine SQLite-Abfrage. Ziehe ihn ein und prüfe anschließend den erzeugten Befehl.',
      'This node extends your SQLite query. Add it, then inspect the generated command.',
      type.name,
    ),
  };
  return result.forMode(type, localeCode, mode);
}

class _GuidedLearningCard extends StatelessWidget {
  const _GuidedLearningCard({
    required this.guide,
    required this.current,
    required this.total,
    required this.inserted,
    required this.onContinue,
  });

  final _LearningNodeGuide guide;
  final int current;
  final int total;
  final bool inserted;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    return Container(
      key: const ValueKey('guided-learning-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF2E1065).withValues(alpha: .22),
        border: const Border(
          bottom: BorderSide(color: Color(0xFFB9FF39), width: 2),
          top: BorderSide(color: Color(0xFFB9FF39), width: 1),
          left: BorderSide(color: Color(0xFFB9FF39), width: 1),
          right: BorderSide(color: Color(0xFFB9FF39), width: 1),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: const Color(0xFFB9FF39),
            foregroundColor: const Color(0xFF171126),
            child: Text('$current/$total'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  inserted
                      ? '${guide.displayedLabel} ${guide.addedSuffix}'
                      : '${guide.addPrompt}: ${guide.displayedLabel}',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  inserted
                      ? '${guide.explanation}\n${guide.modeReference}\nSQLite: ${guide.sqliteCommand}'
                            '${guide.comparison == null ? '' : '\n${guide.comparison}'}'
                      : guide.waitingMessage!,
                  style: TextStyle(color: colors.muted, height: 1.35),
                ),
                if (inserted) ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const ValueKey('guided-learning-continue'),
                    onPressed: onContinue,
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(guide.continueLabel!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkshopModeTopBar extends StatelessWidget {
  const _WorkshopModeTopBar({
    required this.catalog,
    this.projectName,
    this.authoring = false,
    this.showClose = true,
    required this.languageChoices,
    required this.localeCode,
    required this.onLocale,
    required this.mode,
    required this.running,
    required this.guideRun,
    required this.guideColumnLink,
    required this.columnLinkMode,
    required this.onToggleColumnLink,
    required this.onRun,
    required this.onModeChanged,
    required this.onLessons,
    this.adminAction,
    required this.onClose,
  });

  final TranslationCatalog catalog;
  final String? projectName;
  final bool authoring;
  final bool showClose;
  final List<SupportedLanguage> languageChoices;
  final String localeCode;
  final ValueChanged<String> onLocale;
  final SqlAbstractionMode mode;
  final bool running;
  final bool guideRun;
  final bool guideColumnLink;
  final bool columnLinkMode;
  final VoidCallback onToggleColumnLink;
  final VoidCallback onRun;
  final ValueChanged<SqlAbstractionMode> onModeChanged;
  final VoidCallback onLessons;
  final Widget? adminAction;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final actions = <Widget>[
      SegmentedButton<SqlAbstractionMode>(
        key: const ValueKey('workshop-sql-mode'),
        style: NodeQlDesign.modeSegmentedButtonStyle(context),
        segments: [
          ButtonSegment(
            value: SqlAbstractionMode.simple,
            label: Text(catalog.text('toolbar.simple')),
          ),
          ButtonSegment(
            value: SqlAbstractionMode.advanced,
            label: Text(catalog.text('toolbar.advanced')),
          ),
        ],
        selected: <SqlAbstractionMode>{mode},
        onSelectionChanged: (selection) => onModeChanged(selection.first),
      ),
      const SizedBox(width: 10),
      DropdownButton<String>(
        key: const ValueKey<String>('workshop-language-selector'),
        value: localeCode,
        dropdownColor: colors.panelElevated,
        iconEnabledColor: colors.topBarForeground,
        underline: const SizedBox.shrink(),
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: colors.topBarForeground),
        items: languageChoices
            .map(
              (language) => DropdownMenuItem<String>(
                value: language.code,
                child: Text(
                  language.nativeName,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.topBarForeground,
                  ),
                ),
              ),
            )
            .toList(),
        onChanged: (value) {
          if (value != null) onLocale(value);
        },
      ),
      const SizedBox(width: 10),
      if (!authoring)
        FilledButton.icon(
          key: const ValueKey('workshop-run-sqlite'),
          onPressed: running ? null : onRun,
          style: guideRun
              ? FilledButton.styleFrom(
                  side: const BorderSide(color: _workshopFocusColor, width: 2),
                )
              : null,
          icon: running
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.play_arrow_rounded),
          label: Text(catalog.text('toolbar.runSql')),
        ),
      IconButton(
        key: const ValueKey('workshop-column-link-tool'),
        onPressed: onToggleColumnLink,
        tooltip: catalog.text('toolbar.connectColumns'),
        isSelected: columnLinkMode,
        selectedIcon: const Icon(Icons.link_rounded),
        icon: const Icon(Icons.format_paint_outlined),
        style: guideColumnLink
            ? IconButton.styleFrom(
                side: const BorderSide(color: _workshopFocusColor, width: 2),
              )
            : null,
      ),
      const SizedBox(width: 10),
      if (!authoring)
        FilledButton.icon(
          key: const ValueKey('workshop-choose-path'),
          onPressed: onLessons,
          icon: const Icon(Icons.route_outlined),
          label: Text(catalog.text('tutorial.window.paths')),
        ),
      const SizedBox(width: 6),
      if (!authoring && adminAction != null) ...[
        adminAction!,
        const SizedBox(width: 6),
      ],
    ];
    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: colors.topBar,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: const _NodeQlAppIcon(size: 36),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  catalog.text(
                    authoring
                        ? 'tutorial.studio.title'
                        : 'tutorial.window.title',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.topBarForeground,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (projectName case final name?) _ProjectNameLabel(name),
                Text(
                  catalog.text(
                    authoring
                        ? 'tutorial.studio.dockedHelp'
                        : 'tutorial.window.subtitle',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
            ),
          ),
          if (showClose)
            IconButton(
              key: const ValueKey('workshop-mode-exit'),
              onPressed: onClose,
              tooltip: catalog.text('tutorial.window.close'),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
    );
  }
}

class _WorkshopEmptyCoach extends StatelessWidget {
  const _WorkshopEmptyCoach({
    required this.catalog,
    required this.onChoosePath,
  });

  final TranslationCatalog catalog;
  final VoidCallback onChoosePath;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.panelElevated,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final introduction = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.school_outlined, color: Color(0xFF60A5FA)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      catalog.text('tutorial.window.emptyTitle'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      catalog.text('tutorial.window.emptyBody'),
                      style: TextStyle(color: colors.muted),
                    ),
                  ],
                ),
              ),
            ],
          );
          final guide = Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _WorkshopGuideStep(
                icon: Icons.route_outlined,
                label: catalog.text('tutorial.window.guide.pick'),
              ),
              _WorkshopGuideStep(
                icon: Icons.account_tree_outlined,
                label: catalog.text('tutorial.window.guide.build'),
              ),
              _WorkshopGuideStep(
                icon: Icons.task_alt_outlined,
                label: catalog.text('tutorial.window.guide.check'),
              ),
            ],
          );
          final action = FilledButton.icon(
            key: const ValueKey('workshop-empty-choose-path'),
            onPressed: onChoosePath,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(catalog.text('tutorial.window.paths')),
          );
          if (constraints.maxWidth < 760) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                introduction,
                const SizedBox(height: 12),
                guide,
                const SizedBox(height: 12),
                action,
              ],
            );
          }
          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [introduction, const SizedBox(height: 12), guide],
                ),
              ),
              const SizedBox(width: 16),
              action,
            ],
          );
        },
      ),
    );
  }
}

class _WorkshopGuideStep extends StatelessWidget {
  const _WorkshopGuideStep({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: colors.panel,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}

class _ProjectNameLabel extends StatelessWidget {
  const _ProjectNameLabel(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: name,
    excludeFromSemantics: true,
    child: Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: NodeQlWorkbenchColors.of(context).topBarForeground,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.catalog,
    required this.projectName,
    required this.languageChoices,
    required this.localeCode,
    required this.onLocale,
    required this.onManageLanguages,
    required this.onPickDb,
    this.mountedDatabaseName,
    required this.canBrowseDb,
    required this.onBrowseDb,
    required this.onExecuteGuarded,
    required this.columnLinkMode,
    required this.onColumnLinkModeChanged,
    required this.mode,
    required this.onModeChanged,
    required this.onSettings,
    required this.showExamEntry,
    required this.onOpenExam,
    required this.onOnboarding,
    required this.databaseToolsKey,
    required this.workshopKey,
    required this.onWorkshop,
    required this.onDiagnostics,
    this.examActions,
  });

  final TranslationCatalog catalog;
  final String projectName;
  final List<SupportedLanguage> languageChoices;
  final String localeCode;
  final ValueChanged<String> onLocale;
  final VoidCallback onManageLanguages;
  final VoidCallback onPickDb;
  final String? mountedDatabaseName;
  final bool canBrowseDb;
  final VoidCallback onBrowseDb;
  final VoidCallback? onExecuteGuarded;
  final bool columnLinkMode;
  final VoidCallback? onColumnLinkModeChanged;
  final SqlAbstractionMode mode;
  final ValueChanged<SqlAbstractionMode> onModeChanged;
  final VoidCallback? onSettings;
  final bool showExamEntry;
  final VoidCallback? onOpenExam;
  final VoidCallback onOnboarding;
  final Key databaseToolsKey;
  final Key workshopKey;
  final VoidCallback onWorkshop;
  final VoidCallback onDiagnostics;
  final List<Widget>? examActions;

  @override
  Widget build(BuildContext context) {
    final workbenchColors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final exam = examActions != null;
    return Container(
      height: _workbenchToolbarHeight,
      padding: const EdgeInsets.symmetric(horizontal: NodeQlDesign.space4),
      decoration: BoxDecoration(
        color: workbenchColors.topBar,
        border: Border(
          bottom: BorderSide(
            color: workbenchColors.border.withValues(alpha: .8),
            width: surfaceStyle.borderWidth,
          ),
        ),
        boxShadow: surfaceStyle.hardShadow,
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(surfaceStyle.radiusSmall),
            child: const _NodeQlAppIcon(size: 36),
          ),
          const SizedBox(width: NodeQlDesign.space2),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(240, MediaQuery.sizeOf(context).width * .20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  catalog.text('app.name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: workbenchColors.topBarForeground,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                _ProjectNameLabel(projectName),
              ],
            ),
          ),
          const SizedBox(width: NodeQlDesign.space4),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  KeyedSubtree(
                    key: databaseToolsKey,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!exam) ...[
                          Tooltip(
                            message: catalog.text('toolbar.mountDatabase'),
                            child: NodeQlBrutalPressable(
                              child: OutlinedButton.icon(
                                onPressed: onPickDb,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor:
                                      workbenchColors.topBarForeground,
                                  side: BorderSide(
                                    color: workbenchColors.border,
                                    width: surfaceStyle.borderWidth,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.storage_outlined,
                                  size: 18,
                                ),
                                label: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 160,
                                  ),
                                  child: Text(
                                    mountedDatabaseName ??
                                        catalog.text('toolbar.mountDatabase'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: NodeQlDesign.space2),
                          _DesktopFeatureGate(
                            featureName: catalog.text('toolbar.browseDatabase'),
                            catalog: catalog,
                            builder: (showNotice) => Tooltip(
                              message: catalog.text('toolbar.browseDatabase'),
                              child: NodeQlBrutalPressable(
                                child: OutlinedButton(
                                  key: const ValueKey<String>(
                                    'open-database-browser',
                                  ),
                                  onPressed:
                                      showNotice ??
                                      (canBrowseDb ? onBrowseDb : null),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor:
                                        workbenchColors.topBarForeground,
                                    fixedSize: const Size(44, 40),
                                    padding: EdgeInsets.zero,
                                    side: BorderSide(
                                      color: workbenchColors.border,
                                      width: surfaceStyle.borderWidth,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.table_chart_outlined,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: NodeQlDesign.space2),
                        ],
                        NodeQlBrutalPressable(
                          radius: surfaceStyle.radiusMedium,
                          child: FilledButton.icon(
                            key: const ValueKey<String>('run-sqlite'),
                            onPressed: onExecuteGuarded,
                            style: _nodeQlFilledButtonCornerStyle(context),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 19,
                            ),
                            label: Text(
                              catalog.text(
                                exam ? 'exam.runSql' : 'toolbar.runSql',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: NodeQlDesign.space2),
                  IconButton(
                    key: const ValueKey('column-link-tool'),
                    onPressed: onColumnLinkModeChanged,
                    tooltip: catalog.text('toolbar.connectColumns'),
                    color: workbenchColors.topBarForeground,
                    isSelected: columnLinkMode,
                    selectedIcon: const Icon(Icons.link_rounded),
                    style: IconButton.styleFrom(
                      backgroundColor: columnLinkMode
                          ? Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .22)
                          : Colors.transparent,
                    ),
                    icon: const Icon(Icons.format_paint_outlined),
                  ),
                  const SizedBox(width: NodeQlDesign.space1),
                  if (!exam)
                    SegmentedButton<SqlAbstractionMode>(
                      key: const ValueKey<String>('workbench-sql-mode'),
                      style: NodeQlDesign.modeSegmentedButtonStyle(context),
                      segments: [
                        ButtonSegment(
                          value: SqlAbstractionMode.simple,
                          label: Text(catalog.text('toolbar.simple')),
                        ),
                        ButtonSegment(
                          value: SqlAbstractionMode.advanced,
                          label: Text(catalog.text('toolbar.advanced')),
                        ),
                      ],
                      selected: <SqlAbstractionMode>{mode},
                      onSelectionChanged: (selection) =>
                          onModeChanged(selection.first),
                    ),
                  const SizedBox(width: NodeQlDesign.space2),
                  if (exam) ...examActions!,
                ],
              ),
            ),
          ),
          const SizedBox(width: NodeQlDesign.space2),
          if (!exam) ...[
            Row(
              key: const ValueKey('toolbar-language-controls'),
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  key: const ValueKey('toolbar-language-selector'),
                  value: localeCode,
                  dropdownColor: workbenchColors.panelElevated,
                  iconEnabledColor: workbenchColors.topBarForeground,
                  underline: const SizedBox.shrink(),
                  style: TextStyle(color: workbenchColors.topBarForeground),
                  items: languageChoices
                      .map(
                        (l) => DropdownMenuItem(
                          value: l.code,
                          child: Text(
                            l.nativeName,
                            style: TextStyle(
                              color: workbenchColors.topBarForeground,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) onLocale(v);
                  },
                ),
                IconButton(
                  key: const ValueKey('toolbar-manage-languages'),
                  tooltip: catalog.text('languages.title'),
                  color: workbenchColors.topBarForeground,
                  onPressed: onManageLanguages,
                  icon: const Icon(Icons.download_outlined),
                ),
              ],
            ),
            IconButton(
              key: const ValueKey<String>('open-onboarding'),
              onPressed: onOnboarding,
              tooltip: catalog.text('toolbar.onboarding'),
              color: workbenchColors.topBarForeground,
              icon: const Icon(Icons.help_outline_rounded),
            ),
          ],
          IconButton(
            onPressed: onSettings,
            tooltip: catalog.text('toolbar.settings'),
            color: workbenchColors.topBarForeground,
            icon: const Icon(Icons.settings),
          ),
          if (showExamEntry)
            IconButton(
              key: const ValueKey<String>('open-exam-mode'),
              onPressed: onOpenExam,
              tooltip: catalog.text('exam.title'),
              color: workbenchColors.topBarForeground,
              icon: const Icon(Icons.assignment_outlined),
            ),
          const SizedBox(width: NodeQlDesign.space2),
          if (!exam)
            _DesktopFeatureGate(
              featureName: catalog.text('toolbar.workshop'),
              catalog: catalog,
              builder: (showNotice) => KeyedSubtree(
                key: workshopKey,
                child: NodeQlBrutalPressable(
                  radius: surfaceStyle.radiusMedium,
                  child: FilledButton.icon(
                    key: const ValueKey('open-workshop'),
                    onPressed: showNotice ?? onWorkshop,
                    style: _nodeQlFilledButtonCornerStyle(context).copyWith(
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                      ),
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ),
                    icon: const Icon(Icons.school_rounded, size: 22),
                    label: Text(catalog.text('toolbar.workshop')),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LanguagePackTile extends StatelessWidget {
  const _LanguagePackTile({
    required this.language,
    required this.installed,
    required this.active,
    required this.catalog,
    required this.onInstall,
    required this.onRemove,
    required this.onSelect,
    this.builtIn = false,
  });

  final TranslationLanguage language;
  final TranslationPackage? installed;
  final bool active;
  final TranslationCatalog catalog;
  final VoidCallback onInstall;
  final VoidCallback onRemove;
  final VoidCallback onSelect;
  final bool builtIn;

  @override
  Widget build(BuildContext context) {
    final hasUpdate =
        installed != null && installed!.revision < language.revision;
    return ListTile(
      leading: Icon(
        language.direction == TranslationDirection.rtl
            ? Icons.format_textdirection_r_to_l
            : Icons.translate,
      ),
      title: Text(language.nativeName),
      subtitle: Text(
        installed == null
            ? catalog.text('languages.available', {
                'completion': language.completion,
              })
            : catalog.text('languages.installed', {
                'revision': installed!.revision,
              }),
      ),
      onTap: installed == null && !builtIn ? null : onSelect,
      trailing: Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (active) const Icon(Icons.check_circle, color: Colors.green),
          if (installed == null || hasUpdate)
            TextButton(
              onPressed: onInstall,
              child: Text(
                catalog.text(
                  hasUpdate ? 'languages.update' : 'languages.install',
                ),
              ),
            ),
          if (installed != null && !installed!.isBundled)
            IconButton(
              onPressed: onRemove,
              tooltip: catalog.text('languages.remove'),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    );
  }
}

class _InstalledPluginsView extends StatelessWidget {
  const _InstalledPluginsView({
    required this.plugins,
    required this.catalog,
    required this.onUninstall,
  });

  final PluginPaletteState plugins;
  final TranslationCatalog catalog;
  final ValueChanged<String> onUninstall;

  @override
  Widget build(BuildContext context) {
    if (plugins.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      children: [
        Text(
          plugins.pluginsDirectory ?? catalog.text('plugins.loadingDirectory'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (plugins.manifests.isEmpty)
          ListTile(
            leading: const Icon(Icons.extension_off),
            title: Text(catalog.text('plugins.none')),
            subtitle: Text(catalog.text('plugins.noneHint')),
          ),
        for (final manifest in plugins.manifests)
          ListTile(
            leading: Icon(
              manifest.schemaVersion >= 2
                  ? Icons.hub_outlined
                  : Icons.extension,
            ),
            title: Text(manifest.name),
            subtitle: Text(
              '${manifest.id}  •  ${manifest.version}  •  SDK v${manifest.schemaVersion}\n'
              '${catalog.text('plugins.blocks', {'count': manifest.blocks.length})}'
              '${manifest.dataSources.isEmpty ? '' : '  •  ${catalog.text('plugins.dataSources', {'count': manifest.dataSources.length})}'}'
              '${manifest.networkHosts.isEmpty ? '' : '\n${catalog.text('plugins.networkHosts')}: ${manifest.networkHosts.join(', ')}'}',
            ),
            isThreeLine: true,
            trailing: IconButton(
              tooltip: catalog.text('plugins.uninstall'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () => onUninstall(manifest.id),
            ),
          ),
        for (final issue in plugins.issues)
          ListTile(
            leading: const Icon(Icons.warning_amber, color: Colors.orange),
            title: Text(issue.message),
            subtitle: Text(issue.path),
          ),
      ],
    );
  }
}

class _PluginRepositoriesView extends StatelessWidget {
  const _PluginRepositoriesView({
    required this.plugins,
    required this.catalog,
    required this.onAdd,
    required this.onRefresh,
    required this.onRemove,
    required this.onInstall,
  });

  final PluginPaletteState plugins;
  final TranslationCatalog catalog;
  final VoidCallback onAdd;
  final VoidCallback onRefresh;
  final ValueChanged<Uri> onRemove;
  final ValueChanged<PluginRepositoryEntry> onInstall;

  @override
  Widget build(BuildContext context) {
    final workbenchColors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                catalog.text('plugins.repository.hint'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            IconButton(
              onPressed: onRefresh,
              tooltip: catalog.text('plugins.repository.refresh'),
              icon: const Icon(Icons.sync),
            ),
            FilledButton.tonalIcon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_link),
              label: Text(catalog.text('plugins.repository.add')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: plugins.repositories.isEmpty
              ? Center(child: Text(catalog.text('plugins.repository.none')))
              : ListView(
                  children: [
                    for (final source in plugins.repositories) ...[
                      ListTile(
                        leading: const Icon(Icons.cloud_outlined),
                        title: Text(
                          plugins.repositoryCatalogs[source.url]?.name ??
                              source.url.host,
                        ),
                        subtitle: Text(source.url.toString()),
                        trailing: IconButton(
                          onPressed: () => onRemove(source.url),
                          tooltip: catalog.text('plugins.repository.remove'),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                      if (plugins.repositoryErrors[source.url]
                          case final error?)
                        ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.warning_amber,
                            color: Colors.orange,
                          ),
                          title: Text(error),
                        ),
                      for (final entry
                          in plugins.repositoryCatalogs[source.url]?.entries ??
                              const <PluginRepositoryEntry>[])
                        Padding(
                          padding: EdgeInsets.only(
                            right: surfaceStyle.shadowOffset.dx,
                            bottom: NodeQlDesign.space3,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: surfaceStyle.mediumBorderRadius,
                              boxShadow: surfaceStyle.hardShadow,
                            ),
                            child: Material(
                              color: workbenchColors.panel,
                              shape: RoundedRectangleBorder(
                                borderRadius: surfaceStyle.mediumBorderRadius,
                                side: surfaceStyle.borderSide(
                                  workbenchColors.border,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                leading: const Icon(Icons.extension_outlined),
                                title: Text(entry.name),
                                subtitle: Text(
                                  '${entry.id}  •  ${entry.version}\n${entry.description}',
                                ),
                                isThreeLine: true,
                                trailing: FilledButton(
                                  onPressed: () => onInstall(entry),
                                  child: Text(catalog.text('plugins.install')),
                                ),
                              ),
                            ),
                          ),
                        ),
                      const Divider(),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

enum SqlPaletteCategory {
  queryLanguage,
  dataTypes,
  dml,
  ddl,
  txn,
  database,
  plugins,
}

class _PaletteItem {
  const _PaletteItem({
    required this.key,
    required this.type,
    required this.label,
    required this.description,
    required this.color,
    this.defaults,
  });

  final String key;
  final BlockType type;
  final String label;
  final String description;
  final Color color;
  final Map<String, dynamic>? defaults;
}

class _PaletteDragData {
  const _PaletteDragData(this.type, this.defaults);

  final BlockType type;
  final Map<String, dynamic>? defaults;
}

bool _isReporterDragData(_PaletteDragData data) =>
    isReporterType(data.type) || data.defaults?[pluginShapeInput] == 'value';

class _CategoryRail extends StatelessWidget {
  const _CategoryRail({
    required this.active,
    required this.onSelect,
    required this.hasPlugins,
    required this.catalog,
  });

  final SqlPaletteCategory active;
  final ValueChanged<SqlPaletteCategory> onSelect;
  final bool hasPlugins;
  final TranslationCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final entries = <(SqlPaletteCategory, IconData, Color)>[
      (SqlPaletteCategory.queryLanguage, Icons.code, ScratchPalette.motion),
      (SqlPaletteCategory.dataTypes, Icons.data_object, ScratchPalette.sensing),
      (SqlPaletteCategory.dml, Icons.edit_note, ScratchPalette.control),
      (SqlPaletteCategory.ddl, Icons.schema, ScratchPalette.operators),
      (SqlPaletteCategory.txn, Icons.account_tree, ScratchPalette.variables),
      (SqlPaletteCategory.database, Icons.storage, ScratchPalette.sqlSource),
      if (hasPlugins)
        (SqlPaletteCategory.plugins, Icons.extension, ScratchPalette.myBlocks),
    ];

    return SizedBox(
      width: 72,
      child: ListView(
        children: entries.map((e) {
          final selected = active == e.$1;
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: NodeQlDesign.space2,
              vertical: NodeQlDesign.space1,
            ),
            child: Semantics(
              button: true,
              selected: selected,
              child: Tooltip(
                message: catalog.text('palette.rail.${e.$1.name}'),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => onSelect(e.$1),
                    borderRadius: BorderRadius.circular(
                      surfaceStyle.radiusMedium,
                    ),
                    child: AnimatedContainer(
                      duration: NodeQlDesign.quick,
                      curve: Curves.easeOutCubic,
                      height: 48,
                      decoration: BoxDecoration(
                        color: e.$3.withValues(alpha: selected ? 1 : .16),
                        borderRadius: BorderRadius.circular(
                          surfaceStyle.radiusMedium,
                        ),
                        border: Border.all(
                          color: selected
                              ? e.$3.withValues(alpha: .8)
                              : Colors.transparent,
                          width: selected ? surfaceStyle.borderWidth : 1,
                        ),
                        boxShadow: selected ? surfaceStyle.hardShadow : null,
                      ),
                      child: Icon(e.$2, color: selected ? Colors.white : e.$3),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _Palette extends StatefulWidget {
  const _Palette({
    required this.category,
    required this.runtime,
    required this.mode,
    required this.localeCode,
    required this.catalog,
    required this.width,
    required this.pluginEntries,
    required this.onAdd,
    this.guidedBlockType,
    this.guidedLabel,
    super.key,
  });

  final SqlPaletteCategory category;
  final SqlRuntimeState runtime;
  final SqlAbstractionMode mode;
  final String localeCode;
  final TranslationCatalog catalog;
  final double width;
  final List<PluginPaletteEntry> pluginEntries;
  final void Function(BlockType type, Map<String, dynamic>? defaults) onAdd;
  final BlockType? guidedBlockType;
  final String? guidedLabel;

  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final workbenchColors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final tileWidth = (widget.width - 32).clamp(160.0, 500.0);
    final query = _query.trim().toLowerCase();
    final candidates = query.isEmpty
        ? _blocksForCategory(widget.category)
        : _allSearchableBlocks();
    final sourceBlocks = _ExamNodePolicy.maybeOf(context) == null
        ? candidates
        : candidates
              .where(
                (block) =>
                    examBlockTypes.contains(block.type) &&
                    (widget.category == SqlPaletteCategory.dataTypes ||
                        block.type != BlockType.sqlText),
              )
              .toList(growable: false);
    final blocks = query.isEmpty
        ? sourceBlocks
        : sourceBlocks
              .where((block) {
                return block.label.toLowerCase().contains(query) ||
                    block.description.toLowerCase().contains(query) ||
                    block.key.toLowerCase().contains(query);
              })
              .toList(growable: false);
    final orderedBlocks = widget.guidedBlockType == null
        ? blocks
        : [
            ...blocks.where((block) => block.type == widget.guidedBlockType),
            ...blocks.where((block) => block.type != widget.guidedBlockType),
          ];

    return SizedBox(
      width: widget.width,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              contextMenuBuilder: _nodeInputContextMenu,
              enableIMEPersonalizedLearning:
                  _ExamNodePolicy.maybeOf(context) == null,
              onChanged: (value) => setState(() => _query = value),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: Icon(
                  Icons.search,
                  color: workbenchColors.muted,
                  size: 20,
                ),
                hintText: widget.catalog.text('palette.search'),
                hintStyle: TextStyle(color: workbenchColors.muted),
                filled: true,
                fillColor: workbenchColors.panelElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(surfaceStyle.radiusSmall),
                  borderSide: BorderSide(
                    color: workbenchColors.border,
                    width: surfaceStyle.borderWidth,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(surfaceStyle.radiusSmall),
                  borderSide: BorderSide(
                    color: workbenchColors.border,
                    width: surfaceStyle.borderWidth,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(surfaceStyle.radiusSmall),
                  borderSide: BorderSide(
                    color: surfaceStyle.isBrutalist
                        ? workbenchColors.border
                        : const Color(0xFF60A5FA),
                    width: surfaceStyle.isBrutalist ? 3.5 : 1,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    query.isEmpty
                        ? _categoryTitle(widget.category, widget.localeCode)
                        : widget.catalog.text('palette.searchResults'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${blocks.length}',
                  style: TextStyle(color: workbenchColors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: orderedBlocks
                  .map(
                    (block) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PaletteCard(
                        paletteKey: block.key,
                        type: block.type,
                        label: block.label,
                        description: block.description,
                        color: block.color,
                        node: _templateNode(block.type, block.defaults),
                        languageCode: widget.localeCode,
                        mode: widget.mode,
                        width: tileWidth,
                        guided: block.type == widget.guidedBlockType,
                        guidedLabel: block.type == widget.guidedBlockType
                            ? widget.guidedLabel
                            : null,
                        onAdd: () => widget.onAdd(block.type, block.defaults),
                        onHelp: () => _showCommandHelp(
                          context,
                          block.label,
                          block.description,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  List<_PaletteItem> _blocksForCategory(SqlPaletteCategory category) {
    String lbl(BlockType type) =>
        isJoinType(type) && widget.mode == SqlAbstractionMode.simple
        ? joinNodeTitle(joinStrings(widget.localeCode), widget.mode)
        : sqlLabelFor(type, widget.mode, const {}, widget.localeCode);
    _PaletteItem native(BlockType type) => _PaletteItem(
      key: type.name,
      type: type,
      label: lbl(type),
      description: _commandHelp(type, widget.localeCode),
      color: _colorForType(type),
    );
    _PaletteItem dataType(
      String storageClass,
      String defaultValue,
      String descriptionDe,
      String descriptionEn,
    ) {
      final defaults = <String, dynamic>{
        'literal_type': storageClass,
        'text': defaultValue,
      };
      return _PaletteItem(
        key: 'sqlite.datatype.$storageClass',
        type: BlockType.sqlText,
        label: sqlLabelFor(
          BlockType.sqlText,
          widget.mode,
          defaults,
          widget.localeCode,
        ),
        description: widget.localeCode == 'de' ? descriptionDe : descriptionEn,
        color: _colorForType(BlockType.sqlText),
        defaults: defaults,
      );
    }

    return switch (category) {
      SqlPaletteCategory.queryLanguage => <_PaletteItem>[
        native(BlockType.eventGreenFlag),
        native(BlockType.sqlSelect),
        native(BlockType.sqlFrom),
        native(BlockType.sqlWhere),
        native(BlockType.sqlAnd),
        native(BlockType.sqlOr),
        native(BlockType.sqlJoin),
        native(BlockType.sqlGroupBy),
        native(BlockType.sqlHaving),
        native(BlockType.sqlOrderBy),
        native(BlockType.sqlLimit),
        native(BlockType.sqlCount),
        native(BlockType.sqlSum),
        native(BlockType.sqlAvg),
        native(BlockType.sqlMin),
        native(BlockType.sqlMax),
        native(BlockType.sqlCase),
        native(BlockType.sqlSubqueryIn),
        native(BlockType.sqlUnion),
        native(BlockType.sqlIntersect),
        native(BlockType.sqlExcept),
        native(BlockType.sqlWith),
        native(BlockType.sqlValues),
        native(BlockType.sqlExplain),
      ],
      SqlPaletteCategory.dataTypes => <_PaletteItem>[
        dataType(
          'null',
          '',
          'Der SQLite-NULL-Wert: kein Wert beziehungsweise unbekannt.',
          'The SQLite NULL value: no value or an unknown value.',
        ),
        dataType(
          'integer',
          '1',
          'Eine ganze Zahl ohne Nachkommastellen.',
          'A whole number without decimal places.',
        ),
        dataType(
          'real',
          '1.0',
          'Eine Flie\u00dfkommazahl mit Nachkommastellen.',
          'A floating-point number with decimal places.',
        ),
        dataType(
          'text',
          'Text',
          'Eine SQLite-Zeichenkette. Anf\u00fchrungszeichen werden beim Kompilieren sicher gesetzt.',
          'A SQLite string. Quotes are added safely during compilation.',
        ),
        dataType(
          'blob',
          '00',
          'Bin\u00e4rdaten als gerade Folge hexadezimaler Zeichen.',
          'Binary data as an even-length sequence of hexadecimal characters.',
        ),
      ],
      SqlPaletteCategory.dml => <_PaletteItem>[
        native(BlockType.sqlInsert),
        native(BlockType.sqlInsertOrReplace),
        native(BlockType.sqlUpsert),
        native(BlockType.sqlUpdate),
        native(BlockType.sqlDelete),
      ],
      SqlPaletteCategory.ddl => <_PaletteItem>[
        native(BlockType.sqlCreateTable),
        native(BlockType.sqlCreateIndex),
        native(BlockType.sqlDropIndex),
        native(BlockType.sqlCreateView),
        native(BlockType.sqlDropView),
        native(BlockType.sqlCreateTrigger),
        native(BlockType.sqlDropTrigger),
        native(BlockType.sqlCreateVirtualTable),
        native(BlockType.sqlAlterTable),
        // SQLite has no TRUNCATE; this block executes as DELETE FROM.
        native(BlockType.sqlTruncate),
        native(BlockType.sqlDropTable),
      ],
      SqlPaletteCategory.txn => <_PaletteItem>[
        native(BlockType.sqlBeginTransaction),
        native(BlockType.sqlSavepoint),
        native(BlockType.sqlRollbackToSavepoint),
        native(BlockType.sqlReleaseSavepoint),
        native(BlockType.sqlCommit),
        native(BlockType.sqlEndTransaction),
        native(BlockType.sqlRollback),
      ],
      SqlPaletteCategory.database => <_PaletteItem>[
        native(BlockType.sqlPragma),
        native(BlockType.sqlAttachDatabase),
        native(BlockType.sqlDetachDatabase),
        native(BlockType.sqlVacuum),
        native(BlockType.sqlReindex),
        native(BlockType.sqlAnalyze),
      ],
      SqlPaletteCategory.plugins =>
        widget.pluginEntries
            .map(
              (entry) => _PaletteItem(
                key: entry.block.qualifiedId,
                type: entry.blockType,
                label: entry.block.uiTemplateFor(widget.localeCode),
                description: entry.descriptionFor(widget.localeCode),
                color: Color(entry.block.colorValue),
                defaults: entry.defaults,
              ),
            )
            .toList(growable: false),
    };
  }

  List<_PaletteItem> _allSearchableBlocks() {
    final seen = <String>{};
    final all = <_PaletteItem>[];
    for (final category in SqlPaletteCategory.values) {
      if (category == SqlPaletteCategory.plugins &&
          widget.pluginEntries.isEmpty) {
        continue;
      }
      for (final block in _blocksForCategory(category)) {
        if (seen.add(block.key)) all.add(block);
      }
    }
    return all;
  }

  String _commandHelp(BlockType type, String localeCode) {
    final de = localeCode == 'de';
    switch (type) {
      case BlockType.eventGreenFlag:
        return de
            ? 'Startet die SQLite-Abfragekette im Workspace.'
            : 'Starts the SQLite query chain in the workspace.';
      case BlockType.motionMove:
        return de
            ? 'Legacy-Block: bewegt ein Objekt (nicht SQLite-spezifisch).'
            : 'Legacy block: moves an object (not SQLite specific).';
      case BlockType.motionTurn:
        return de
            ? 'Legacy-Block: dreht ein Objekt (nicht SQLite-spezifisch).'
            : 'Legacy block: rotates an object (not SQLite specific).';
      case BlockType.controlRepeat:
        return de
            ? 'Legacy-Block: wiederholt enthaltene Blöcke mehrfach.'
            : 'Legacy block: repeats nested blocks multiple times.';
      case BlockType.controlForever:
        return de
            ? 'Legacy-Block: führt enthaltene Blöcke endlos aus.'
            : 'Legacy block: runs nested blocks forever.';
      case BlockType.operatorAdd:
        return de
            ? 'Legacy-Operator für einfache Rechenoperationen.'
            : 'Legacy operator for basic arithmetic.';
      case BlockType.variableSet:
        return de
            ? 'Legacy-Block: setzt einen Variablenwert.'
            : 'Legacy block: sets a variable value.';
      case BlockType.sqlSelect:
        return de
            ? 'Ruft Daten aus einer Datenbank ab. Du wählst Spalten und eine Tabelle aus.'
            : 'Retrieves data from a database. Choose columns and a source table.';
      case BlockType.sqlColumn:
        return de
            ? 'Definiert eine einzelne Spalte oder Ausdruck.'
            : 'Defines a single column or expression.';
      case BlockType.sqlText:
        return de
            ? 'Erzeugt einen Textwert, der in runde Eingabefelder eingesetzt werden kann.'
            : 'Creates a text value that can be inserted into rounded input slots.';
      case BlockType.sqlAlias:
        return de
            ? 'Gibt einer Spalte, einem Aggregat oder einem anderen Ergebnisausdruck mit AS einen lesbaren Namen.'
            : 'Gives a column, aggregate, or other result expression a readable name using AS.';
      case BlockType.sqlFunction:
        return de
            ? 'Ruft eine offizielle SQLite-Kern-, Datums-/Zeit- oder Aggregatfunktion auf. Die Funktionsauswahl enthält passende Argumentvorlagen.'
            : 'Calls an official SQLite core, date/time, or aggregate function with argument templates.';
      case BlockType.sqlFrom:
        return de
            ? 'Legt fest, aus welcher Tabelle gelesen wird.'
            : 'Defines which table to read from.';
      case BlockType.sqlWhere:
        return de
            ? 'Filtert Zeilen anhand einer Bedingung, z. B. nur Kunden mit Alter > 30.'
            : 'Filters rows by a condition, for example customers with age > 30.';
      case BlockType.sqlAnd:
        return de
            ? 'Verknüpft einen weiteren Filter mit UND.'
            : 'Adds another filter joined with AND.';
      case BlockType.sqlOr:
        return de
            ? 'Verknüpft einen alternativen Filter mit ODER.'
            : 'Adds an alternative filter joined with OR.';
      case BlockType.sqlOrderBy:
        return de
            ? 'Sortiert die Ergebnisliste nach einer Spalte auf- oder absteigend.'
            : 'Sorts the result set by a column in ascending or descending order.';
      case BlockType.sqlLimit:
        return de
            ? 'Begrenzt die Ergebniszahl und kann vorherige Zeilen überspringen.'
            : 'Limits the result count and can skip preceding rows.';
      case BlockType.sqlJoin:
        return joinStrings(localeCode).joinPaletteDescription;
      case BlockType.sqlInnerJoin:
        return de
            ? 'Gibt nur Zeilen zurück, bei denen beide Tabellen passende Werte haben.'
            : 'Returns only rows where both tables have matching values.';
      case BlockType.sqlLeftJoin:
        return de
            ? 'Gibt alle Zeilen der linken Tabelle zurück und ergänzt passende Zeilen der rechten Tabelle.'
            : 'Returns all rows from the left table and matching rows from the right table.';
      case BlockType.sqlRightJoin:
        return de
            ? 'Gibt alle Zeilen der rechten Tabelle zurück und ergänzt passende Zeilen der linken Tabelle.'
            : 'Returns all rows from the right table and matching rows from the left table.';
      case BlockType.sqlFullJoin:
        return de
            ? 'Gibt alle Zeilen beider Tabellen zurück, wenn auf einer Seite ein Treffer existiert.'
            : 'Returns all rows when there is a match in either table.';
      case BlockType.sqlCrossJoin:
        return de
            ? 'Kombiniert jede Zeile der ersten Tabelle mit jeder Zeile der zweiten Tabelle.'
            : 'Combines every row from the first table with every row from the second table.';
      case BlockType.sqlSelfJoin:
        return de
            ? 'Verknüpft eine Tabelle mit sich selbst, z. B. für Hierarchien oder Vergleiche.'
            : 'Joins a table with itself, useful for hierarchies or comparisons.';
      case BlockType.sqlNaturalJoin:
        return de
            ? 'Verknüpft Tabellen automatisch über Spalten mit gleichem Namen.'
            : 'Automatically joins tables through columns with the same name.';
      case BlockType.sqlGroupBy:
        return de
            ? 'Gruppiert Zeilen nach Spaltenwerten und wird oft mit COUNT, SUM oder AVG genutzt.'
            : 'Groups rows by column values and is often used with COUNT, SUM, or AVG.';
      case BlockType.sqlHaving:
        return de
            ? 'Filtert gruppierte Ergebnisse nach einer Bedingung, also nach GROUP BY.'
            : 'Filters grouped results by a condition after GROUP BY.';
      case BlockType.sqlUnion:
        return de
            ? 'Vereint Ergebnisse aus zwei Abfragen (Duplikate entfernt).'
            : 'Combines results of two queries (deduplicated).';
      case BlockType.sqlIntersect:
        return de
            ? 'Behält nur Treffer, die in beiden Abfragen vorkommen.'
            : 'Keeps only rows present in both queries.';
      case BlockType.sqlExcept:
        return de
            ? 'Entfernt Treffer der zweiten Abfrage aus der ersten.'
            : 'Removes rows of the second query from the first.';
      case BlockType.sqlSubqueryIn:
        return de
            ? 'Prüft, ob ein Wert in den Ergebnissen einer Unterabfrage vorkommt.'
            : 'Checks whether a value matches any value returned by a subquery.';
      case BlockType.sqlSubqueryAny:
        return de
            ? 'Vergleicht einen Wert mit irgendeinem Ergebnis einer Unterabfrage.'
            : 'Compares a value to any value returned by a subquery.';
      case BlockType.sqlSubqueryAll:
        return de
            ? 'Vergleicht einen Wert mit allen Ergebnissen einer Unterabfrage.'
            : 'Compares a value to all values returned by a subquery.';
      case BlockType.sqlCount:
        return de
            ? 'Zählt Zeilen oder nicht-leere Werte.'
            : 'Counts rows or non-null values.';
      case BlockType.sqlSum:
        return de
            ? 'Bildet die Summe numerischer Werte.'
            : 'Calculates the sum of numeric values.';
      case BlockType.sqlAvg:
        return de
            ? 'Berechnet den Durchschnitt numerischer Werte.'
            : 'Calculates the average of numeric values.';
      case BlockType.sqlMin:
        return de
            ? 'Gibt den kleinsten Wert zurück.'
            : 'Returns the smallest value.';
      case BlockType.sqlMax:
        return de
            ? 'Gibt den größten Wert zurück.'
            : 'Returns the largest value.';
      case BlockType.sqlConcat:
        return de
            ? 'Verkettet Texte zu einem String.'
            : 'Concatenates text values into one string.';
      case BlockType.sqlSubstring:
        return de
            ? 'Schneidet einen Textausschnitt aus einem String.'
            : 'Extracts a substring from text.';
      case BlockType.sqlLength:
        return de
            ? 'Gibt die Länge eines Textes zurück.'
            : 'Returns the length of a string.';
      case BlockType.sqlUpper:
        return de
            ? 'Wandelt Text in Großbuchstaben um.'
            : 'Converts text to uppercase.';
      case BlockType.sqlLower:
        return de
            ? 'Wandelt Text in Kleinbuchstaben um.'
            : 'Converts text to lowercase.';
      case BlockType.sqlTrim:
        return de
            ? 'Entfernt Leerzeichen am Anfang und Ende.'
            : 'Removes leading and trailing spaces.';
      case BlockType.sqlLeft:
        return de
            ? 'Liest die linken Zeichen eines Textes.'
            : 'Returns left-most characters of a string.';
      case BlockType.sqlRight:
        return de
            ? 'Liest die rechten Zeichen eines Textes.'
            : 'Returns right-most characters of a string.';
      case BlockType.sqlReplace:
        return de
            ? 'Ersetzt Textteile durch andere Werte.'
            : 'Replaces parts of a text value.';
      case BlockType.sqlCurrentDate:
        return de ? 'Liefert das aktuelle Datum.' : 'Returns the current date.';
      case BlockType.sqlCurrentTime:
        return de
            ? 'Liefert die aktuelle Uhrzeit.'
            : 'Returns the current time.';
      case BlockType.sqlCurrentTimestamp:
        return de
            ? 'Liefert aktuelles Datum und aktuelle Uhrzeit als Zeitstempel.'
            : 'Returns the current date and time as a timestamp.';
      case BlockType.sqlDatePart:
        return de
            ? 'Liest einen Teil eines Datums (z. B. Jahr/Monat).'
            : 'Extracts a date part (e.g. year/month).';
      case BlockType.sqlDateAdd:
        return de ? 'Addiert Zeit auf ein Datum.' : 'Adds time to a date.';
      case BlockType.sqlDateSub:
        return de
            ? 'Zieht Zeit von einem Datum ab.'
            : 'Subtracts time from a date.';
      case BlockType.sqlExtract:
        return de
            ? 'Extrahiert Datum-/Zeit-Komponenten aus einem Wert.'
            : 'Extracts date/time components from a value.';
      case BlockType.sqlToChar:
        return de ? 'Formatiert Werte als Text.' : 'Formats values as text.';
      case BlockType.sqlTimestampDiff:
        return de
            ? 'Berechnet Differenz zwischen zwei Zeitstempeln.'
            : 'Calculates difference between two timestamps.';
      case BlockType.sqlDateDiff:
        return de
            ? 'Berechnet Differenz zwischen zwei Datumswerten.'
            : 'Calculates difference between two dates.';
      case BlockType.sqlCase:
        return de
            ? 'Mehrfach-Bedingung: wenn/dann/sonst.'
            : 'Multi-branch condition: when/then/else.';
      case BlockType.sqlIf:
        return de
            ? 'Einfache Bedingung mit zwei Ergebnissen.'
            : 'Simple condition with two outcomes.';
      case BlockType.sqlCoalesce:
        return de
            ? 'Nimmt den ersten nicht-leeren Wert.'
            : 'Returns the first non-null value.';
      case BlockType.sqlNullIf:
        return de
            ? 'Gibt NULL zurück, wenn zwei Werte gleich sind.'
            : 'Returns NULL when two values are equal.';
      case BlockType.sqlInsert:
        return de
            ? 'Fügt neue Datensätze in eine Tabelle ein.'
            : 'Adds new records to a table.';
      case BlockType.sqlInsertOrReplace:
        return de
            ? 'Fügt Datensätze ein und ersetzt bei einem Schlüsselkonflikt den bestehenden Datensatz.'
            : 'Inserts records and replaces an existing record on a key conflict.';
      case BlockType.sqlUpsert:
        return de
            ? 'Fügt Datensätze ein oder aktualisiert gezielt Spalten bei einem Konflikt.'
            : 'Inserts records or updates selected columns on a conflict.';
      case BlockType.sqlUpdate:
        return de
            ? 'Ändert bestehende Datensätze in einer Tabelle.'
            : 'Modifies existing records in a table.';
      case BlockType.sqlDelete:
        return de
            ? 'Entfernt Datensätze aus einer Tabelle, optional per Bedingung.'
            : 'Removes records from a table, optionally with a condition.';
      case BlockType.sqlCreateTable:
        return de
            ? 'Erstellt eine Tabelle mit Spalten-, CHECK- und Fremdschlüsseldefinitionen.'
            : 'Creates a table with column, CHECK, and foreign-key definitions.';
      case BlockType.sqlCreateIndex:
        return de
            ? 'Erstellt einen optional eindeutigen Index über eine oder mehrere Spalten.'
            : 'Creates an optionally unique index over one or more columns.';
      case BlockType.sqlDropIndex:
        return de
            ? 'Entfernt einen bestehenden Datenbankindex.'
            : 'Drops an existing database index.';
      case BlockType.sqlCreateView:
        return de
            ? 'Erstellt eine gespeicherte Sicht auf das Ergebnis einer SELECT-Abfrage.'
            : 'Creates a stored view over the result of a SELECT query.';
      case BlockType.sqlDropView:
        return de
            ? 'Entfernt eine bestehende Datenbanksicht.'
            : 'Drops an existing database view.';
      case BlockType.sqlCreateTrigger:
        return de
            ? 'Führt bei INSERT, UPDATE oder DELETE automatisch SQLite-Anweisungen aus.'
            : 'Automatically runs SQLite statements on INSERT, UPDATE, or DELETE.';
      case BlockType.sqlDropTrigger:
        return de
            ? 'Entfernt eine bestehende Datenbank-Automatik.'
            : 'Drops an existing database trigger.';
      case BlockType.sqlCreateVirtualTable:
        return de
            ? 'Erstellt eine virtuelle FTS5- oder R*Tree-Tabelle.'
            : 'Creates a virtual FTS5 or R*Tree table.';
      case BlockType.sqlAlterTable:
        return de
            ? 'Fügt Spalten hinzu, löscht sie oder ändert Spalten in einer bestehenden Tabelle.'
            : 'Adds, deletes, or modifies columns in an existing table.';
      case BlockType.sqlTruncate:
        return de
            ? 'Löscht alle Daten in einer Tabelle, behält aber die Tabelle selbst.'
            : 'Deletes all data inside a table while keeping the table itself.';
      case BlockType.sqlDropTable:
        return de
            ? 'Löscht eine bestehende Tabelle dauerhaft aus der Datenbank.'
            : 'Drops an existing table from the database.';
      case BlockType.sqlGrant:
        return de
            ? 'Gibt Benutzern oder Rollen bestimmte Rechte, z. B. SELECT oder INSERT.'
            : 'Gives specific privileges to users or roles, such as SELECT or INSERT.';
      case BlockType.sqlRevoke:
        return de
            ? 'Entzieht Rechte, die Benutzern oder Rollen vorher gegeben wurden.'
            : 'Takes away privileges previously granted to users or roles.';
      case BlockType.sqlCommit:
        return de
            ? 'Übernimmt alle Änderungen des aktuellen Snapshots dauerhaft.'
            : 'Permanently keeps all changes in the current snapshot.';
      case BlockType.sqlBeginTransaction:
        return de
            ? 'Startet einen geschützten Snapshot für die folgenden Änderungsschritte.'
            : 'Starts a protected snapshot for the following mutation steps.';
      case BlockType.sqlEndTransaction:
        return de
            ? 'Beendet den Snapshot und übernimmt seine Änderungen wie COMMIT.'
            : 'Ends the snapshot and keeps its changes like COMMIT.';
      case BlockType.sqlRollback:
        return de
            ? 'Verwirft den Snapshot und stellt den vorherigen Zustand wieder her.'
            : 'Discards the snapshot and restores the previous state.';
      case BlockType.sqlSavepoint:
        return de
            ? 'Setzt einen Zwischenstand innerhalb einer Transaktion.'
            : 'Creates a checkpoint inside a transaction.';
      case BlockType.sqlRollbackToSavepoint:
        return de
            ? 'Springt auf einen gesetzten Zwischenstand zurück.'
            : 'Rolls back to a defined transaction checkpoint.';
      case BlockType.sqlReleaseSavepoint:
        return de
            ? 'Gibt einen Wiederherstellungspunkt frei, ohne seine Änderungen zu verwerfen.'
            : 'Releases a restore point without discarding its changes.';
      case BlockType.sqlSetTransaction:
        return de
            ? 'Setzt Eigenschaften der aktuellen Transaktion.'
            : 'Sets properties of the current transaction.';
      case BlockType.sqlPragma:
        return de
            ? 'Konfiguriert SQLite oder liest Engine- und Tabelleninformationen aus.'
            : 'Configures SQLite or reads engine and table information.';
      case BlockType.sqlAttachDatabase:
        return de
            ? 'Bindet eine weitere SQLite-Datei unter einem Schemanamen ein.'
            : 'Attaches another SQLite file under a schema name.';
      case BlockType.sqlDetachDatabase:
        return de
            ? 'Trennt eine zuvor eingebundene SQLite-Datenbank.'
            : 'Detaches a previously attached SQLite database.';
      case BlockType.sqlVacuum:
        return de
            ? 'Defragmentiert die Datenbankdatei und gibt freien Speicherplatz zurück.'
            : 'Defragments the database file and reclaims unused space.';
      case BlockType.sqlReindex:
        return de
            ? 'Baut alle oder ausgewählte SQLite-Indizes neu auf.'
            : 'Rebuilds all or selected SQLite indexes.';
      case BlockType.sqlAnalyze:
        return de
            ? 'Aktualisiert Statistiken für die SQLite-Abfrageplanung.'
            : 'Refreshes statistics used by SQLite query planning.';
      case BlockType.sqlExplain:
        return de
            ? 'Zeigt Bytecode oder den verständlicheren Ausführungsplan einer verbundenen Abfrage.'
            : 'Shows bytecode or the more readable query plan for a connected query.';
      case BlockType.sqlWith:
        return de
            ? 'Definiert ein temporäres oder rekursives Zwischenergebnis für die folgende Abfrage.'
            : 'Defines a temporary or recursive result for the following query.';
      case BlockType.sqlValues:
        return de
            ? 'Erzeugt eine eigenständige Tabelle aus angegebenen Wertzeilen.'
            : 'Creates a standalone table from the supplied value rows.';
      case BlockType.sqlLoop:
        return de
            ? 'Führt enthaltene SQLite-Blöcke wiederholt aus.'
            : 'Repeats execution of nested SQLite blocks.';
    }
  }

  Future<void> _showCommandHelp(
    BuildContext context,
    String label,
    String description,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
        content: Text(description),
        actions: [
          ClipRRect(
            borderRadius: BorderRadius.circular(NodeQlDesign.radiusMedium),
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    NodeQlDesign.radiusMedium,
                  ),
                ),
              ),
              child: Text(widget.catalog.text('common.ok')),
            ),
          ),
        ],
      ),
    );
  }

  String _categoryTitle(SqlPaletteCategory category, String localeCode) {
    return switch (category) {
      SqlPaletteCategory.queryLanguage => widget.catalog.text(
        'palette.category.queryLanguage',
      ),
      SqlPaletteCategory.dataTypes => widget.catalog.text(
        'palette.category.dataTypes',
      ),
      SqlPaletteCategory.dml => widget.catalog.text('palette.category.dml'),
      SqlPaletteCategory.ddl => widget.catalog.text('palette.category.ddl'),
      SqlPaletteCategory.txn => widget.catalog.text('palette.category.txn'),
      SqlPaletteCategory.database => widget.catalog.text(
        'palette.category.database',
      ),
      SqlPaletteCategory.plugins => widget.catalog.text(
        'palette.category.plugins',
      ),
    };
  }

  BlockNode _templateNode(BlockType type, Map<String, dynamic>? defaults) {
    final node = switch (type) {
      BlockType.sqlSelect =>
        OperatorBlock(id: 'tpl_sel', position: Offset.zero, operatorType: type)
          ..inputs.addAll(<String, dynamic>{
            'columns': '*',
            'table': 'table_name',
            'separate_from': false,
          }),
      BlockType.eventGreenFlag => EventBlock(
        id: 'tpl_evt',
        position: Offset.zero,
      ),
      BlockType.sqlColumn => OperatorBlock(
        id: 'tpl_column',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{'column': '*'},
      ),
      BlockType.sqlText => OperatorBlock(
        id: 'tpl_text',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{'text': 'Text'},
      ),
      BlockType.sqlAlias => OperatorBlock(
        id: 'tpl_alias',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{'value': 'id', 'alias': 'alias'},
      ),
      BlockType.sqlFunction => OperatorBlock(
        id: 'tpl_function',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{
          'function': 'datetime',
          'args': <String>['unix_timestamp', "'unixepoch'"],
        },
      ),
      BlockType.sqlCount => OperatorBlock(
        id: 'tpl_count',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{'expr': '*'},
      ),
      BlockType.sqlSum ||
      BlockType.sqlAvg ||
      BlockType.sqlMin ||
      BlockType.sqlMax => OperatorBlock(
        id: 'tpl_aggregate',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{'expr': 'amount'},
      ),
      BlockType.sqlWhere || BlockType.sqlAnd || BlockType.sqlOr => MotionBlock(
        id: 'tpl_mot',
        position: Offset.zero,
        motionType: type,
        inputs: <String, dynamic>{'column': 'id', 'operator': '=', 'value': ''},
      ),
      BlockType.sqlOrderBy => MotionBlock(
        id: 'tpl_order',
        position: Offset.zero,
        motionType: type,
        inputs: <String, dynamic>{'column': 'id', 'order': 'ASC'},
      ),
      BlockType.sqlLimit => OperatorBlock(
        id: 'tpl_limit',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{'count': '5', 'offset': ''},
      ),
      BlockType.sqlUnion => OperatorBlock(
        id: 'tpl_union',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{'set_mode': '', 'sql': 'SELECT 1'},
      ),
      BlockType.sqlInsert => OperatorBlock(
        id: 'tpl_insert',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{
          'table': 'table_name',
          'columns': 'column_name',
          'values': "('value')",
        },
      ),
      BlockType.sqlCreateTable => OperatorBlock(
        id: 'tpl_create_table',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{
          'if_not_exists': '',
          'table': 'new_table',
          'definition': 'id INTEGER PRIMARY KEY, name TEXT NOT NULL',
        },
      ),
      BlockType.sqlCreateIndex => OperatorBlock(
        id: 'tpl_create_index',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{
          'unique': '',
          'if_not_exists': '',
          'name': 'index_name',
          'table': 'table_name',
          'columns': 'column_name',
        },
      ),
      BlockType.sqlDropTable => OperatorBlock(
        id: 'tpl_drop_table',
        position: Offset.zero,
        operatorType: type,
        inputs: <String, dynamic>{
          'if_exists': 'IF EXISTS',
          'table': 'table_name',
        },
      ),
      BlockType.sqlLoop => ControlBlock(
        id: 'tpl_ctl',
        position: Offset.zero,
        controlType: type,
      ),
      _ => OperatorBlock(
        id: 'tpl_op',
        position: Offset.zero,
        operatorType: type,
      ),
    };
    if (defaults != null) node.inputs.addAll(defaults);
    return node;
  }

  Color _colorForType(BlockType type) {
    return _sqlColorForType(type);
  }
}

class _PaletteCard extends StatelessWidget {
  const _PaletteCard({
    required this.paletteKey,
    required this.type,
    required this.label,
    required this.description,
    required this.color,
    required this.node,
    required this.languageCode,
    required this.mode,
    required this.width,
    this.guided = false,
    this.guidedLabel,
    required this.onAdd,
    required this.onHelp,
  });

  final String paletteKey;
  final BlockType type;
  final String label;
  final String description;
  final Color color;
  final BlockNode node;
  final String languageCode;
  final SqlAbstractionMode mode;
  final double width;
  final bool guided;
  final String? guidedLabel;
  final VoidCallback onAdd;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    final workbenchColors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final isJoin = isJoinType(node.type);
    final blockHeight = isJoin ? 64.0 : baseHeightForBlock(node);
    final previewWidth = _palettePreviewWidth(label, width);
    final strings = joinStrings(languageCode);
    final Widget block = isJoin
        ? IgnorePointer(
            child: SizedBox(
              width: JoinNodeContent.width,
              height: JoinNodeContent.height,
              child: Stack(
                children: [
                  BlockShape(
                    node: node,
                    color: color,
                    width: JoinNodeContent.width,
                    height: JoinNodeContent.height,
                    label: '',
                    showLabel: false,
                  ),
                  Positioned.fill(
                    child: JoinNodeContent(
                      node: node,
                      sourceTable: '…',
                      languageCode: languageCode,
                      mode: mode,
                      slotBuilder: (key, width) => Container(
                        width: width,
                        height: key == 'table' ? 26 : 30,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .55),
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          key == 'table'
                              ? strings.joinChooseTable
                              : key == 'operator'
                              ? '='
                              : strings.joinChooseColumn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : BlockShape(
            node: node,
            color: color,
            width: previewWidth,
            height: blockHeight,
            label: label,
          );
    final addsToWorkspace = !_isReporterDragData(
      _PaletteDragData(type, node.inputs),
    );

    return Draggable<_PaletteDragData>(
      key: ValueKey<String>('palette-draggable-$paletteKey'),
      data: _PaletteDragData(type, node.inputs),
      feedback: Material(color: Colors.transparent, child: block),
      child: Semantics(
        button: addsToWorkspace,
        label: '$label. $description',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            // Expression/value nodes only make sense inside compatible input
            // slots. A click used to create an orphaned reporter that could
            // not snap into the slot afterwards; keep it drag-only instead.
            onTap: addsToWorkspace ? onAdd : null,
            borderRadius: BorderRadius.circular(surfaceStyle.radiusMedium),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              width: width,
              padding: const EdgeInsets.all(NodeQlDesign.space2),
              decoration: surfaceStyle.surfaceDecoration(
                color: guided
                    ? const Color(0xFF7C3AED).withValues(alpha: 0.18)
                    : workbenchColors.panel,
                borderColor: guided
                    ? const Color(0xFFB9FF39)
                    : workbenchColors.border,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (guided) ...[
                    Container(
                      key: ValueKey<String>('guided-palette-$type'),
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFB9FF39),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'JETZT: ${guidedLabel ?? label}',
                        style: const TextStyle(
                          color: Color(0xFF171126),
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .4,
                        ),
                      ),
                    ),
                  ],
                  Stack(
                    children: [
                      SizedBox(
                        width: width,
                        height: blockHeight,
                        child: FittedBox(
                          alignment: AlignmentDirectional.centerStart,
                          fit: BoxFit.scaleDown,
                          child: block,
                        ),
                      ),
                      PositionedDirectional(
                        end: 6,
                        top: 6,
                        child: Tooltip(
                          message: description,
                          child: InkWell(
                            onTap: onHelp,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.6),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: const Text(
                                '?',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 11,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _palettePreviewWidth(String label, double cardWidth) {
    const style = TextStyle(
      color: Colors.white,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    );
    final maxLineWidth = label
        .split('\n')
        .map((line) => _measureSingleLineText(line, style))
        .fold<double>(0, math.max);
    final contentPadding = blockVisualKindForType(type) == BlockVisualKind.join
        ? 72.0
        : 58.0;
    return math
        .max(cardWidth, maxLineWidth + contentPadding)
        .clamp(cardWidth, cardWidth * 1.35);
  }
}

const _workspaceTabsHeight = 52.0;

class _WorkspaceTabsBar extends ConsumerStatefulWidget {
  const _WorkspaceTabsBar({required this.catalog, this.onWorkspaceSelected});

  final TranslationCatalog catalog;
  final VoidCallback? onWorkspaceSelected;

  @override
  ConsumerState<_WorkspaceTabsBar> createState() => _WorkspaceTabsBarState();
}

class _WorkspaceTabsBarState extends ConsumerState<_WorkspaceTabsBar> {
  static const _swipeDistance = 36.0;
  static const _scrollGestureGap = Duration(milliseconds: 160);

  final _tabKeys = <String, GlobalKey>{};
  Timer? _scrollGestureEnd;
  double _scrollDistance = 0;
  bool _scrollSwitchedTab = false;
  double _touchDistance = 0;
  Offset _trackpadPan = Offset.zero;
  bool _trackpadIsPan = true;

  @override
  void initState() {
    super.initState();
    _revealActiveTab();
  }

  @override
  void dispose() {
    _scrollGestureEnd?.cancel();
    super.dispose();
  }

  void _revealActiveTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final id = ref.read(workspaceTabsProvider).activeTabId;
      final tabContext = _tabKeys[id]?.currentContext;
      final tab = tabContext?.findRenderObject();
      if (tabContext == null || tab == null) return;
      final scroll = Scrollable.of(tabContext).position;
      final viewport = RenderAbstractViewport.of(tab);
      final start = viewport.getOffsetToReveal(tab, 0).offset;
      final end = viewport.getOffsetToReveal(tab, 1).offset;
      // Keep fully visible tabs in place. Align oversized tabs at the start.
      final target = scroll.pixels.clamp(math.min(start, end), start);
      final offset = target.clamp(
        scroll.minScrollExtent,
        scroll.maxScrollExtent,
      );
      if (offset != scroll.pixels) scroll.jumpTo(offset.toDouble());
    });
  }

  void _switchTab({required bool backwards}) {
    if (ref.read(workspaceProvider).draggingId != null) return;
    if (ref
        .read(workspaceTabsProvider.notifier)
        .cycleTab(backwards: backwards)) {
      widget.onWorkspaceSelected?.call();
    }
  }

  void _switchForHorizontalScroll(double delta) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    _switchTab(backwards: (delta < 0) == ltr);
  }

  void _finishSwipe(Offset movement) {
    if (movement.dx.abs() >= _swipeDistance &&
        movement.dx.abs() > movement.dy.abs()) {
      _switchForHorizontalScroll(-movement.dx);
    }
  }

  void _handleScroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta == Offset.zero) {
      return;
    }
    final delta = event.scrollDelta;
    final horizontal = delta.dx.abs() > delta.dy.abs();
    if (!horizontal && event.kind == PointerDeviceKind.trackpad) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!horizontal) {
        _switchTab(backwards: delta.dy < 0);
        return;
      }

      // Desktop trackpads can also report a series of horizontal scroll events.
      // Treat the series, including momentum, as a single swipe.
      _scrollGestureEnd?.cancel();
      _scrollGestureEnd = Timer(_scrollGestureGap, () {
        _scrollDistance = 0;
        _scrollSwitchedTab = false;
      });
      if (_scrollSwitchedTab) return;
      _scrollDistance += delta.dx;
      if (_scrollDistance.abs() >= _swipeDistance) {
        _scrollSwitchedTab = true;
        _switchForHorizontalScroll(_scrollDistance);
      }
    });
  }

  Future<void> _renameTab(
    BuildContext context,
    WorkspaceTab tab,
    WorkspaceTabsController controller,
  ) async {
    final renamed = await showDialog<String>(
      context: context,
      builder: (_) => _RenameWorkspaceTabDialog(
        catalog: widget.catalog,
        initialName: tab.name,
      ),
    );
    if (renamed != null) controller.renameTab(tab.id, renamed);
  }

  Future<void> _deleteTab(
    BuildContext context,
    WorkspaceTab tab,
    WorkspaceTabsController controller,
  ) async {
    final catalog = widget.catalog;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(catalog.text('tabs.deleteTitle')),
        content: Text(
          catalog.text('tabs.deleteMessage', <String, Object?>{
            'name': tab.name,
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(catalog.text('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('workspace-tab-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: Text(catalog.text('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed == true) controller.deleteTab(tab.id);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    final exam = _ExamNodePolicy.maybeOf(context) != null;
    ref.listen(
      workspaceTabsProvider.select((state) => state.activeTabId),
      (_, _) => _revealActiveTab(),
    );
    final tabsState = ref.watch(workspaceTabsProvider);
    final controller = ref.read(workspaceTabsProvider.notifier);
    final tabIds = tabsState.tabs.map((tab) => tab.id).toSet();
    _tabKeys.removeWhere((id, _) => !tabIds.contains(id));
    final colors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final tabActionRadius = surfaceStyle.innerRadius(
      outerRadius: surfaceStyle.radiusSmall,
      gap: 4,
    );
    final tabBar = Container(
      key: const ValueKey<String>('workspace-tabs-bar'),
      height: _workspaceTabsHeight,
      padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(
          bottom: BorderSide(
            color: colors.border,
            width: surfaceStyle.borderWidth,
          ),
        ),
      ),
      child: Row(
        children: [
          if (!exam)
            PopupMenuButton<WorkspaceExecutionMode>(
              key: const ValueKey<String>('workspace-execution-mode'),
              tooltip:
                  '${catalog.text('tabs.executionMode')}\n'
                  '${catalog.text(tabsState.executionMode == WorkspaceExecutionMode.allTabs ? 'tabs.runAll' : 'tabs.runCurrent')}',
              initialValue: tabsState.executionMode,
              onSelected: (mode) {
                controller.setExecutionMode(mode);
                widget.onWorkspaceSelected?.call();
              },
              itemBuilder: (context) => [
                for (final mode in WorkspaceExecutionMode.values)
                  CheckedPopupMenuItem<WorkspaceExecutionMode>(
                    key: ValueKey<String>('workspace-execution-${mode.name}'),
                    value: mode,
                    checked: tabsState.executionMode == mode,
                    child: Text(
                      catalog.text(
                        mode == WorkspaceExecutionMode.allTabs
                            ? 'tabs.runAll'
                            : 'tabs.runCurrent',
                      ),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      tabsState.executionMode == WorkspaceExecutionMode.allTabs
                          ? Icons.low_priority_rounded
                          : Icons.play_arrow_rounded,
                      size: 20,
                      color: colors.muted,
                    ),
                    Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 18,
                      color: colors.muted,
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              // Tabs have variable widths. Keep their layouts available so a
              // shortcut can reveal even the last tab when wrapping backwards.
              scrollCacheExtent: ScrollCacheExtent.pixels(
                tabsState.tabs.length * 320.0,
              ),
              buildDefaultDragHandles: false,
              itemCount: tabsState.tabs.length,
              onReorderItem: controller.reorderTabs,
              proxyDecorator: (child, _, animation) => AnimatedBuilder(
                animation: animation,
                builder: (context, _) => Material(
                  color: Colors.transparent,
                  elevation: 6 * animation.value,
                  child: child,
                ),
              ),
              itemBuilder: (context, index) {
                final tab = tabsState.tabs[index];
                final selected = tab.id == tabsState.activeTabId;
                final canDelete = tabsState.tabs.length > 1;
                return Padding(
                  key: ValueKey<String>('workspace-tab-${tab.id}'),
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: Material(
                    key: _tabKeys.putIfAbsent(tab.id, GlobalKey.new),
                    color: selected
                        ? Theme.of(context).colorScheme.primary
                        : colors.panelElevated,
                    borderRadius: BorderRadius.circular(
                      surfaceStyle.radiusSmall,
                    ),
                    child: InkWell(
                      onTap: () {
                        controller.selectTab(tab.id);
                        widget.onWorkspaceSelected?.call();
                      },
                      borderRadius: BorderRadius.circular(
                        surfaceStyle.radiusSmall,
                      ),
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 116),
                        padding: const EdgeInsetsDirectional.only(
                          start: 10,
                          end: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            surfaceStyle.radiusSmall,
                          ),
                          border: Border.all(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : colors.border,
                            width: surfaceStyle.borderWidth,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 20,
                              height: 20,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: selected
                                    ? Colors.white.withValues(alpha: .2)
                                    : colors.workspace,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${index + 1}',
                                style: TextStyle(
                                  color: selected ? Colors.white : colors.muted,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: Text(
                                tab.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selected
                                      ? Colors.white
                                      : Theme.of(context).colorScheme.onSurface,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Tooltip(
                              message: catalog.text('tabs.rename'),
                              child: NodeQlBrutalPressable(
                                radius: tabActionRadius,
                                child: IconButton(
                                  key: ValueKey<String>(
                                    'workspace-tab-rename-${tab.id}',
                                  ),
                                  onPressed: () => unawaited(
                                    _renameTab(context, tab, controller),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 15,
                                  color: surfaceStyle.isBrutalist
                                      ? null
                                      : selected
                                      ? Colors.white70
                                      : colors.muted,
                                  style: surfaceStyle.isBrutalist
                                      ? IconButton.styleFrom(
                                          fixedSize: const Size.square(32),
                                          minimumSize: const Size.square(32),
                                          maximumSize: const Size.square(32),
                                          padding: EdgeInsets.zero,
                                          foregroundColor:
                                              NodeQlNeoBrutalism.ink,
                                          backgroundColor: selected
                                              ? NodeQlNeoBrutalism.yellow
                                              : NodeQlNeoBrutalism.mint,
                                          side: BorderSide(
                                            color: NodeQlNeoBrutalism.ink,
                                            width: surfaceStyle.borderWidth,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              tabActionRadius,
                                            ),
                                          ),
                                        )
                                      : null,
                                  icon: const Icon(Icons.edit_rounded),
                                ),
                              ),
                            ),
                            Tooltip(
                              message: catalog.text(
                                canDelete
                                    ? 'tabs.delete'
                                    : 'tabs.deleteLastDisabled',
                              ),
                              child: NodeQlBrutalPressable(
                                enabled: canDelete,
                                radius: tabActionRadius,
                                child: IconButton(
                                  key: ValueKey<String>(
                                    'workspace-tab-delete-${tab.id}',
                                  ),
                                  onPressed: canDelete
                                      ? () => unawaited(
                                          _deleteTab(context, tab, controller),
                                        )
                                      : null,
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 15,
                                  color: surfaceStyle.isBrutalist
                                      ? null
                                      : selected
                                      ? Colors.white70
                                      : colors.muted,
                                  style: surfaceStyle.isBrutalist
                                      ? IconButton.styleFrom(
                                          fixedSize: const Size.square(32),
                                          minimumSize: const Size.square(32),
                                          maximumSize: const Size.square(32),
                                          padding: EdgeInsets.zero,
                                          foregroundColor:
                                              NodeQlNeoBrutalism.ink,
                                          backgroundColor:
                                              NodeQlNeoBrutalism.pink,
                                          disabledForegroundColor:
                                              NodeQlNeoBrutalism.mutedInk
                                                  .withValues(alpha: 0.55),
                                          disabledBackgroundColor:
                                              NodeQlNeoBrutalism.paper,
                                          side: BorderSide(
                                            color: NodeQlNeoBrutalism.ink,
                                            width: surfaceStyle.borderWidth,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              tabActionRadius,
                                            ),
                                          ),
                                        )
                                      : null,
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Tooltip(
                              message: catalog.text('tabs.dragToReorder'),
                              child: ReorderableDragStartListener(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.all(7),
                                  child: Icon(
                                    Icons.drag_indicator_rounded,
                                    size: 17,
                                    color: selected
                                        ? Colors.white70
                                        : colors.muted,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          IconButton(
            key: const ValueKey<String>('workspace-tab-add'),
            onPressed:
                exam &&
                    tabsState.tabs.length >=
                        WorkspaceTabsController.maxProjectTabs
                ? null
                : () {
                    controller.addTab(
                      name: catalog.text('tabs.defaultName', {
                        'number': '${tabsState.tabs.length + 1}',
                      }),
                    );
                    widget.onWorkspaceSelected?.call();
                  },
            tooltip: catalog.text('tabs.add'),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
    return Listener(
      onPointerSignal: _handleScroll,
      onPointerPanZoomStart: (_) {
        _trackpadPan = Offset.zero;
        _trackpadIsPan = true;
      },
      onPointerPanZoomUpdate: (event) {
        _trackpadPan = event.pan;
        if ((event.scale - 1).abs() > 0.02 || event.rotation.abs() > 0.02) {
          _trackpadIsPan = false;
        }
      },
      onPointerPanZoomEnd: (_) {
        if (_trackpadIsPan) _finishSwipe(_trackpadPan);
      },
      child: GestureDetector(
        supportedDevices: const {PointerDeviceKind.touch},
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) => _touchDistance = 0,
        onHorizontalDragUpdate: (details) => _touchDistance += details.delta.dx,
        onHorizontalDragEnd: (_) => _finishSwipe(Offset(_touchDistance, 0)),
        child: tabBar,
      ),
    );
  }
}

class _RenameWorkspaceTabDialog extends StatefulWidget {
  const _RenameWorkspaceTabDialog({
    required this.catalog,
    required this.initialName,
  });

  final TranslationCatalog catalog;
  final String initialName;

  @override
  State<_RenameWorkspaceTabDialog> createState() =>
      _RenameWorkspaceTabDialogState();
}

class _RenameWorkspaceTabDialogState extends State<_RenameWorkspaceTabDialog> {
  late final TextEditingController _controller;
  late String _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.initialName;
    _controller = TextEditingController(text: _draft);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(String value) {
    if (value.trim().isNotEmpty) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.catalog.text('tabs.renameTitle')),
    content: TextField(
      key: const ValueKey<String>('workspace-tab-rename-field'),
      controller: _controller,
      autofocus: true,
      maxLength: 80,
      contextMenuBuilder: _nodeInputContextMenu,
      enableIMEPersonalizedLearning: _ExamNodePolicy.maybeOf(context) == null,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(labelText: widget.catalog.text('tabs.name')),
      onChanged: (value) => setState(() => _draft = value),
      onSubmitted: _submit,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(widget.catalog.text('common.cancel')),
      ),
      FilledButton(
        key: const ValueKey<String>('workspace-tab-rename-submit'),
        onPressed: _draft.trim().isEmpty ? null : () => _submit(_draft),
        child: Text(widget.catalog.text('tabs.rename')),
      ),
    ],
  );
}

const _workshopFocusColor = Color(0xFFB9FF39);
typedef _WorkshopInputFocus = ({String nodeId, String input});

class _WorkspaceCanvas extends ConsumerWidget {
  const _WorkspaceCanvas({
    super.key,
    required this.focusNode,
    required this.transform,
    required this.paletteWidth,
    required this.diagnostics,
    required this.onSaveProject,
    this.showColumnLinkManager = true,
    this.columnLinkManagerTopInset = 0,
    this.learningPathCallouts = const <LearningPathNodeCallout>[],
    this.learningPathNodeIds = const <String, String>{},
    this.learningPathHighlights = const <String>{},
    this.learningPathInputHighlight,
    this.onPaletteNodeAdded,
    this.onReporterAdded,
  });

  final FocusNode focusNode;
  final TransformationController transform;
  final double paletteWidth;
  final Map<String, _SimpleNodeDiagnostic> diagnostics;
  final Future<void> Function() onSaveProject;
  final bool showColumnLinkManager;
  final double columnLinkManagerTopInset;
  final List<LearningPathNodeCallout> learningPathCallouts;
  final Map<String, String> learningPathNodeIds;
  final Set<String> learningPathHighlights;
  final _WorkshopInputFocus? learningPathInputHighlight;
  final ValueChanged<BlockNode>? onPaletteNodeAdded;
  final _ReporterAddedCallback? onReporterAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exam = _ExamNodePolicy.maybeOf(context);
    final controller = ref.read(workspaceProvider.notifier);
    void refreshRenderedLayout(Object? _, Object? _) {
      // Node sizes depend on the translated label and the chosen SQL mode.
      // Reconnect the chain after this frame has replaced the stored metrics.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) controller.applyRenderMetricsToLayout();
      });
    }

    if (exam == null) {
      ref.listen(
        translationControllerProvider.select(
          (state) => (state.locale, state.installed, state.catalog.direction),
        ),
        refreshRenderedLayout,
      );
    }
    ref.listen(sqlModeProvider, refreshRenderedLayout);
    // Structural edits rebuild the list of block elements. Pointer movement is
    // intentionally excluded here: each block subscribes to its own visual
    // state below, so a drag does not rebuild and re-measure every node.
    ref.watch(workspaceProvider.select((state) => state.revision));
    final columnLinkMode = ref.watch(
      workspaceProvider.select((state) => state.columnLinkMode),
    );
    final selectedColumnLinkTargetId = ref.watch(
      workspaceProvider.select((state) => state.selectedColumnLinkTargetId),
    );
    final selectedColumnLink = selectedColumnLinkTargetId == null
        ? null
        : controller.selectedColumnLink();
    final ropeColors = _RopeHighlightColors.of(context);
    final blocks = controller.allBlocks();

    return DragTarget<_PaletteDragData>(
      // A value/reporter belongs in an inline slot. Reject it here so the
      // workspace-wide target cannot steal a drop intended for that slot.
      onWillAcceptWithDetails: (details) => !_isReporterDragData(details.data),
      onAcceptWithDetails: (details) {
        if (_isReporterDragData(details.data)) return;
        final rb = context.findRenderObject() as RenderBox;
        final local = rb.globalToLocal(details.offset);
        final node = controller.addTemplate(
          details.data.type,
          _toWorld(local),
          defaults: details.data.defaults,
        );
        onPaletteNodeAdded?.call(node);
      },
      builder: (context, _, _) => Focus(
        autofocus: true,
        focusNode: focusNode,
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          final keyboard = HardwareKeyboard.instance;
          final cmdOrCtrl = keyboard.isMetaPressed || keyboard.isControlPressed;
          if (cmdOrCtrl &&
              !keyboard.isShiftPressed &&
              !keyboard.isAltPressed &&
              (event.logicalKey == LogicalKeyboardKey.keyC ||
                  event.logicalKey == LogicalKeyboardKey.keyV)) {
            final focusContext = FocusManager.instance.primaryFocus?.context;
            if (focusContext?.widget is EditableText ||
                focusContext?.findAncestorWidgetOfExactType<EditableText>() !=
                    null) {
              return KeyEventResult.ignored;
            }
            // These shortcuts use the workspace controller's in-memory clipboard.
            if (event.logicalKey == LogicalKeyboardKey.keyC) {
              controller.copySelected();
            } else {
              controller.pasteCopiedNodes();
            }
            return KeyEventResult.handled;
          }
          if (cmdOrCtrl &&
              !keyboard.isShiftPressed &&
              event.logicalKey == LogicalKeyboardKey.keyS) {
            unawaited(onSaveProject());
            return KeyEventResult.handled;
          }
          if (cmdOrCtrl && event.logicalKey == LogicalKeyboardKey.keyZ) {
            final redo = keyboard.isShiftPressed;
            if (redo) {
              ref.read(workspaceProvider.notifier).redo();
            } else {
              ref.read(workspaceProvider.notifier).undo();
            }
            return KeyEventResult.handled;
          }
          if (cmdOrCtrl && event.logicalKey == LogicalKeyboardKey.keyY) {
            ref.read(workspaceProvider.notifier).redo();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.escape &&
              ref.read(workspaceProvider).columnLinkMode) {
            ref.read(workspaceProvider.notifier).setColumnLinkMode(false);
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.escape &&
              ref.read(workspaceProvider).selectedColumnLinkTargetId != null) {
            ref.read(workspaceProvider.notifier).clearColumnLinkSelection();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.delete ||
              event.logicalKey == LogicalKeyboardKey.backspace) {
            if (ref.read(workspaceProvider).selectedColumnLinkTargetId !=
                null) {
              ref.read(workspaceProvider.notifier).deleteSelectedColumnLink();
              return KeyEventResult.handled;
            }
            _handleDeleteWithRootConfirmation(context, ref);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            _PointerWorkspaceLayer(
              columnLinkMode: columnLinkMode,
              transform: transform,
              paletteWidth: paletteWidth,
              focusNode: focusNode,
              child: Container(
                color: NodeQlWorkbenchColors.of(context).workspace,
                child: ClipRect(
                  child: _WorkspaceViewportTransform(
                    transform: transform,
                    child: RepaintBoundary(
                      child: Stack(
                        alignment: Alignment.topLeft,
                        clipBehavior: Clip.none,
                        children: [
                          RepaintBoundary(
                            child: _WorkspaceColumnLinks(
                              sourceColor: ropeColors.source,
                              targetColor: ropeColors.target,
                              haloColor: ropeColors.halo,
                            ),
                          ),
                          for (final block in blocks)
                            _WorkspaceBlock(
                              key: ValueKey<String>(block.id),
                              node: block,
                              diagnostic: diagnostics[block.id],
                              columnLinkEndpointColor:
                                  selectedColumnLink?.source.id == block.id
                                  ? ropeColors.source
                                  : selectedColumnLink?.target.id == block.id
                                  ? ropeColors.target
                                  : null,
                              columnLinkEndpointHaloColor: ropeColors.halo,
                              learningPathHighlights: learningPathHighlights,
                              learningPathInputHighlight:
                                  learningPathInputHighlight,
                              onReporterAdded: onReporterAdded,
                            ),
                          for (
                            var index = 0;
                            index < learningPathCallouts.length;
                            index++
                          )
                            if (learningPathNodeIds[learningPathCallouts[index]
                                    .targetRef]
                                case final targetId?)
                              _LearningPathCanvasCallout(
                                sequence: index + 1,
                                targetId: targetId,
                                callout: learningPathCallouts[index],
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showColumnLinkManager && selectedColumnLink != null)
              Positioned.fill(
                top: columnLinkManagerTopInset,
                child: Consumer(
                  builder: (context, ref, child) {
                    final viewport = ref.watch(
                      workspaceProvider.select(
                        (state) => (pan: state.pan, scale: state.scale),
                      ),
                    );
                    final source = selectedColumnLink.source;
                    final target = selectedColumnLink.target;
                    final nodes = Rect.fromPoints(
                      Offset(
                        source.position.dx + controller.nodeWidth(source),
                        math.min(source.position.dy, target.position.dy),
                      ),
                      Offset(
                        target.position.dx,
                        math.max(
                          source.position.dy + controller.blockHeight(source),
                          target.position.dy + controller.blockHeight(target),
                        ),
                      ),
                    );
                    final anchor = Rect.fromPoints(
                      nodes.topLeft * viewport.scale + viewport.pan,
                      nodes.bottomRight * viewport.scale + viewport.pan,
                    ).translate(0, -columnLinkManagerTopInset);
                    return CustomSingleChildLayout(
                      delegate: _ColumnLinkManagerLayout(anchor),
                      child: child,
                    );
                  },
                  child: SingleChildScrollView(
                    child: _ColumnLinkManagerCard(
                      link: selectedColumnLink,
                      catalog:
                          exam?.catalog ??
                          ref.watch(translationControllerProvider).catalog,
                      mode: ref.watch(sqlModeProvider),
                      sourceColor: ropeColors.source,
                      targetColor: ropeColors.target,
                      onClose: controller.clearColumnLinkSelection,
                      onDelete: controller.deleteSelectedColumnLink,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Offset _toWorld(Offset local) {
    final matrix = transform.value.clone()..invert();
    return MatrixUtils.transformPoint(matrix, local);
  }
}

/// Rebuilds only the transform when the viewport moves or zooms. The canvas
/// subtree is passed as AnimatedBuilder's child, keeping expensive node layout
/// work out of the high-frequency pan path.
class _WorkspaceViewportTransform extends ConsumerWidget {
  const _WorkspaceViewportTransform({
    required this.transform,
    required this.child,
  });

  final TransformationController transform;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewport = ref.watch(
      workspaceProvider.select((state) => (pan: state.pan, scale: state.scale)),
    );
    final next = Matrix4.identity()
      ..translateByDouble(viewport.pan.dx, viewport.pan.dy, 0, 1)
      ..scaleByDouble(viewport.scale, viewport.scale, viewport.scale, 1);
    if (transform.value != next) transform.value = next;

    return AnimatedBuilder(
      animation: transform,
      child: child,
      builder: (context, child) => Transform(
        transform: transform.value,
        alignment: Alignment.topLeft,
        child: child,
      ),
    );
  }
}

/// Keeps link painting reactive without rebuilding individual block widgets.
class _WorkspaceColumnLinks extends ConsumerWidget {
  const _WorkspaceColumnLinks({
    required this.sourceColor,
    required this.targetColor,
    required this.haloColor,
  });

  final Color sourceColor;
  final Color targetColor;
  final Color haloColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final controller = ref.read(workspaceProvider.notifier);
    return CustomPaint(
      size: const Size(4000, 4000),
      painter: _ColumnLinksPainter(
        links: controller.columnLinks(),
        source: workspace.columnLinkSourceId == null
            ? null
            : controller.findById(workspace.columnLinkSourceId!),
        pointer: workspace.columnLinkPointer,
        validTarget: workspace.columnLinkTargetId != null,
        selectedTargetId: workspace.selectedColumnLinkTargetId,
        nodeWidth: controller.nodeWidth,
        nodeHeight: controller.blockHeight,
        color: Theme.of(context).colorScheme.primary,
        sourceColor: sourceColor,
        targetColor: targetColor,
        haloColor: haloColor,
      ),
    );
  }
}

class _WorkspaceBlock extends ConsumerWidget {
  const _WorkspaceBlock({
    super.key,
    required this.node,
    required this.diagnostic,
    required this.columnLinkEndpointColor,
    required this.columnLinkEndpointHaloColor,
    required this.learningPathHighlights,
    required this.learningPathInputHighlight,
    this.onReporterAdded,
  });

  final BlockNode node;
  final _SimpleNodeDiagnostic? diagnostic;
  final Color? columnLinkEndpointColor;
  final Color columnLinkEndpointHaloColor;
  final Set<String> learningPathHighlights;
  final _WorkshopInputFocus? learningPathInputHighlight;
  final _ReporterAddedCallback? onReporterAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visual = ref.watch(
      workspaceProvider.select((state) {
        final highlighted = state.highlightTargetId == node.id;
        return (
          position: node.position,
          highlighted: highlighted,
          rejected: state.rejectedTargetId == node.id,
          innerHighlighted:
              highlighted &&
              (state.highlightZone == SnapZone.innerTop ||
                  state.highlightZone == SnapZone.innerBottom),
          selected:
              state.selectedBlockIds.contains(node.id) ||
              state.columnLinkSourceId == node.id ||
              state.columnLinkTargetId == node.id,
        );
      }),
    );
    return Positioned(
      left: visual.position.dx,
      top: visual.position.dy,
      child: RepaintBoundary(
        child: _NodeView(
          node: node,
          diagnostic: diagnostic,
          highlighted: visual.highlighted,
          rejected: visual.rejected,
          innerHighlighted: visual.innerHighlighted,
          selected: visual.selected,
          columnLinkEndpointColor: columnLinkEndpointColor,
          columnLinkEndpointHaloColor: columnLinkEndpointHaloColor,
          learningPathHighlights: learningPathHighlights,
          learningPathInputHighlight: learningPathInputHighlight,
          onReporterAdded: onReporterAdded,
        ),
      ),
    );
  }
}

class _LearningPathCanvasCallout extends ConsumerWidget {
  const _LearningPathCanvasCallout({
    required this.sequence,
    required this.targetId,
    required this.callout,
  });

  final int sequence;
  final String targetId;
  final LearningPathNodeCallout callout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(workspaceProvider);
    final controller = ref.read(workspaceProvider.notifier);
    final node =
        controller.findById(targetId) ??
        controller
            .allBlocks()
            .where(
              (block) =>
                  embeddedReporters(block).any((node) => node.id == targetId),
            )
            .firstOrNull;
    if (node == null) return const SizedBox.shrink();
    final colors = NodeQlWorkbenchColors.of(context);
    final nodeWidth = controller.nodeWidth(node);
    const cardWidth = 276.0;
    const connectorWidth = 34.0;
    final rightSide = callout.side == LearningPathCalloutSide.right;
    final left = rightSide
        ? node.position.dx + nodeWidth
        : math.max(0.0, node.position.dx - cardWidth - connectorWidth);
    final verticalOffset = ((sequence - 1) % 3) * 12.0;
    return Positioned(
      left: left,
      top: node.position.dy + verticalOffset,
      child: IgnorePointer(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (rightSide)
              Container(
                width: connectorWidth,
                height: 2,
                margin: const EdgeInsets.only(top: 24),
                color: Theme.of(context).colorScheme.primary,
              ),
            Container(
              key: ValueKey('learning-path-callout-${callout.id}'),
              width: cardWidth,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.panelElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 1.5,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 12,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    child: Text(
                      '$sequence',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          callout.title,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          callout.body,
                          style: TextStyle(
                            color: colors.muted,
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!rightSide)
              Container(
                width: connectorWidth,
                height: 2,
                margin: const EdgeInsets.only(top: 24),
                color: Theme.of(context).colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}

class _ColumnLinkManagerLayout extends SingleChildLayoutDelegate {
  const _ColumnLinkManagerLayout(this.anchor);

  static const _margin = 8.0;
  final Rect anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(_margin));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = anchor.center.dx - childSize.width / 2;
    final below = anchor.bottom + _margin;
    final above = anchor.top - _margin - childSize.height;
    final maxLeft = math.max(_margin, size.width - childSize.width - _margin);
    final maxTop = math.max(_margin, size.height - childSize.height - _margin);
    final top = below > maxTop && above >= _margin ? above : below;
    return Offset(left.clamp(_margin, maxLeft), top.clamp(_margin, maxTop));
  }

  @override
  bool shouldRelayout(_ColumnLinkManagerLayout oldDelegate) =>
      anchor != oldDelegate.anchor;
}

class _ColumnLinkManagerCard extends StatelessWidget {
  const _ColumnLinkManagerCard({
    required this.link,
    required this.catalog,
    required this.mode,
    required this.sourceColor,
    required this.targetColor,
    required this.onClose,
    required this.onDelete,
  });

  final WorkspaceColumnLink link;
  final TranslationCatalog catalog;
  final SqlAbstractionMode mode;
  final Color sourceColor;
  final Color targetColor;
  final VoidCallback onClose;
  final VoidCallback onDelete;

  String _label(BlockNode node) => sqlLabelFor(
    node.type,
    mode,
    node.inputs,
    catalog.locale,
  ).replaceAll('\n', ' ');

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    return Material(
      key: const ValueKey<String>('column-link-manager'),
      color: Colors.transparent,
      child: Container(
        width: 310,
        padding: const EdgeInsets.all(12),
        decoration: surfaceStyle.surfaceDecoration(
          color: colors.panelElevated,
          borderColor: colors.border,
          radius: surfaceStyle.radiusMedium,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cable_rounded,
                  size: 19,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    catalog.text('workspace.rope.title'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('column-link-manager-close'),
                  onPressed: onClose,
                  tooltip: catalog.text('common.close'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _ColumnLinkEndpointLabel(
              color: sourceColor,
              label: catalog.text('workspace.rope.source'),
            ),
            Text(
              _label(link.source),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            _ColumnLinkEndpointLabel(
              color: targetColor,
              label: catalog.text('workspace.rope.target'),
            ),
            Text(
              _label(link.target),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey<String>('column-link-delete'),
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text(catalog.text('workspace.rope.delete')),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColumnLinkEndpointLabel extends StatelessWidget {
  const _ColumnLinkEndpointLabel({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _ColumnLinksPainter extends CustomPainter {
  const _ColumnLinksPainter({
    required this.links,
    required this.source,
    required this.pointer,
    required this.validTarget,
    required this.selectedTargetId,
    required this.nodeWidth,
    required this.nodeHeight,
    required this.color,
    required this.sourceColor,
    required this.targetColor,
    required this.haloColor,
  });

  final List<WorkspaceColumnLink> links;
  final BlockNode? source;
  final Offset? pointer;
  final bool validTarget;
  final String? selectedTargetId;
  final double Function(BlockNode) nodeWidth;
  final double Function(BlockNode) nodeHeight;
  final Color color;
  final Color sourceColor;
  final Color targetColor;
  final Color haloColor;

  @override
  void paint(Canvas canvas, Size size) {
    for (final link in links) {
      final selected = link.target.id == selectedTargetId;
      if (selected) {
        _drawConnection(
          canvas,
          _sourcePoint(link.source),
          _targetPoint(link.target),
          haloColor,
          strokeWidth: 11,
        );
      }
      _drawConnection(
        canvas,
        _sourcePoint(link.source),
        _targetPoint(link.target),
        selected ? sourceColor : color.withValues(alpha: .72),
        strokeWidth: selected ? 5 : 3,
        gradientColors: selected ? <Color>[sourceColor, targetColor] : null,
      );
    }
    final activeSource = source;
    final activePointer = pointer;
    if (activeSource != null && activePointer != null) {
      _drawConnection(
        canvas,
        _sourcePoint(activeSource),
        activePointer,
        validTarget ? const Color(0xFF22C55E) : color,
      );
    }
  }

  Offset _sourcePoint(BlockNode node) => Offset(
    node.position.dx + nodeWidth(node),
    node.position.dy + nodeHeight(node) / 2,
  );

  Offset _targetPoint(BlockNode node) =>
      Offset(node.position.dx, node.position.dy + nodeHeight(node) / 2);

  void _drawConnection(
    Canvas canvas,
    Offset start,
    Offset end,
    Color paintColor, {
    double strokeWidth = 3,
    List<Color>? gradientColors,
  }) {
    final horizontal = math.max(56.0, (end.dx - start.dx).abs() * .45);
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(
        start.dx + horizontal,
        start.dy,
        end.dx - horizontal,
        end.dy,
        end.dx,
        end.dy,
      );
    final paint = Paint()
      ..color = paintColor
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    if (gradientColors != null) {
      final shaderColors = start.dx <= end.dx
          ? gradientColors
          : gradientColors.reversed.toList(growable: false);
      paint.shader = LinearGradient(
        colors: shaderColors,
      ).createShader(Rect.fromPoints(start, end).inflate(1));
    }
    canvas.drawPath(path, paint);
    canvas.drawCircle(
      start,
      4.5,
      Paint()..color = gradientColors?.first ?? paintColor,
    );
    canvas.drawCircle(
      end,
      4.5,
      Paint()..color = gradientColors?.last ?? paintColor,
    );
  }

  @override
  bool shouldRepaint(covariant _ColumnLinksPainter oldDelegate) => true;
}

Future<void> _handleDeleteWithRootConfirmation(
  BuildContext context,
  WidgetRef ref,
) async {
  final catalog =
      _ExamNodePolicy.maybeOf(context)?.catalog ??
      ref.read(translationControllerProvider).catalog;
  final workspace = ref.read(workspaceProvider);
  final selectedIds = workspace.selectedBlockIds.isNotEmpty
      ? workspace.selectedBlockIds
      : (workspace.selectedBlockId == null
            ? const <String>{}
            : <String>{workspace.selectedBlockId!});
  if (selectedIds.isEmpty) return;
  final selectedRoots = workspace.roots
      .where((r) => selectedIds.contains(r.id))
      .toList(growable: false);
  final isRootEvent = selectedRoots.any(
    (r) => r.type == BlockType.eventGreenFlag,
  );

  if (!isRootEvent) {
    ref.read(workspaceProvider.notifier).deleteSelected();
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(catalog.text('workspace.deleteRoot.title')),
      content: Text(catalog.text('workspace.deleteRoot.message')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(catalog.text('common.no')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(catalog.text('common.yes')),
        ),
      ],
    ),
  );

  if (confirmed == true) {
    ref.read(workspaceProvider.notifier).deleteSelected();
  }
}

double _lineOffsetForNode(BlockVisualKind visualKind, double lineTop) {
  if (visualKind != BlockVisualKind.join) return 0;
  return lineTop >= _inlineLineHeight
      ? _joinSecondLineOffset
      : _joinFirstLineOffset;
}

double _inlineCenterOffsetForNode({
  required BlockVisualKind visualKind,
  required double height,
  required _InlineNodeLayout layout,
}) {
  if (visualKind == BlockVisualKind.join) return 0;
  if (layout.textRuns.isEmpty && layout.slots.isEmpty) return 0;

  var minTop = double.infinity;
  var maxBottom = 0.0;
  for (final run in layout.textRuns) {
    minTop = math.min(minTop, run.offset.dy);
    maxBottom = math.max(maxBottom, run.offset.dy + 20);
  }
  for (final slot in layout.slots) {
    minTop = math.min(minTop, slot.rect.top);
    maxBottom = math.max(maxBottom, slot.rect.bottom);
  }
  if (!minTop.isFinite) return 0;

  final contentHeight = maxBottom - minTop;
  final centeredTop = (height - contentHeight) / 2;
  return centeredTop - 9 - minTop;
}

class _PointerWorkspaceLayer extends ConsumerStatefulWidget {
  const _PointerWorkspaceLayer({
    required this.columnLinkMode,
    required this.transform,
    required this.paletteWidth,
    required this.focusNode,
    required this.child,
  });

  final bool columnLinkMode;
  final TransformationController transform;
  final double paletteWidth;
  final FocusNode focusNode;
  final Widget child;

  @override
  ConsumerState<_PointerWorkspaceLayer> createState() =>
      _PointerWorkspaceLayerState();
}

class _PointerWorkspaceLayerState
    extends ConsumerState<_PointerWorkspaceLayer> {
  bool _rightPanning = false;
  bool _secondaryPending = false;
  bool _leftDraggingBlock = false;
  bool _leftMoved = false;
  bool _primaryPending = false;
  bool _primaryDownOnColumnLink = false;
  Offset? _primaryDownWorld;
  Offset? _primaryDownLocal;
  Offset? _secondaryDownWorld;
  bool _marqueeSelecting = false;
  Rect? _marqueeRectLocal;
  double? _panZoomStartScale;
  double? _scaleGestureStartScale;
  Offset _pendingDragDelta = Offset.zero;
  Offset _pendingPanDelta = Offset.zero;
  Offset? _pendingColumnLinkPointer;
  Rect? _pendingMarqueeRect;
  bool _dragUpdateScheduled = false;
  bool _panUpdateScheduled = false;
  bool _columnLinkUpdateScheduled = false;
  bool _marqueeUpdateScheduled = false;

  /// macOS can report many more pointer samples than the display can draw.
  /// Coalescing them preserves the final position while limiting state changes
  /// and widget work to one update per frame.
  void _queueDragUpdate(Offset delta) {
    _pendingDragDelta += delta;
    if (_dragUpdateScheduled) return;
    _dragUpdateScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _dragUpdateScheduled = false;
      _flushDragUpdate();
    });
  }

  void _flushDragUpdate() {
    final delta = _pendingDragDelta;
    _pendingDragDelta = Offset.zero;
    if (!mounted || delta == Offset.zero) return;
    final scale = ref.read(workspaceProvider).scale;
    ref.read(workspaceProvider.notifier).updateDrag(delta / scale);
  }

  void _queuePanUpdate(Offset delta) {
    _pendingPanDelta += delta;
    if (_panUpdateScheduled) return;
    _panUpdateScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _panUpdateScheduled = false;
      _flushPanUpdate();
    });
  }

  void _flushPanUpdate() {
    final delta = _pendingPanDelta;
    _pendingPanDelta = Offset.zero;
    if (!mounted || delta == Offset.zero) return;
    ref.read(workspaceProvider.notifier).panBy(delta);
  }

  void _queueColumnLinkUpdate(Offset pointer) {
    _pendingColumnLinkPointer = pointer;
    if (_columnLinkUpdateScheduled) return;
    _columnLinkUpdateScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _columnLinkUpdateScheduled = false;
      _flushColumnLinkUpdate();
    });
  }

  void _flushColumnLinkUpdate() {
    final pointer = _pendingColumnLinkPointer;
    _pendingColumnLinkPointer = null;
    if (!mounted || pointer == null) return;
    ref.read(workspaceProvider.notifier).updateColumnLink(pointer);
  }

  void _queueMarqueeUpdate(Rect rect) {
    _pendingMarqueeRect = rect;
    if (_marqueeUpdateScheduled) return;
    _marqueeUpdateScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _marqueeUpdateScheduled = false;
      final pending = _pendingMarqueeRect;
      _pendingMarqueeRect = null;
      if (!mounted || pending == null) return;
      setState(() => _marqueeRectLocal = pending);
    });
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.read(workspaceProvider.notifier);

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {
          if (event.kind == PointerDeviceKind.trackpad) {
            _queuePanUpdate(-event.scrollDelta);
            return;
          }
          final workspace = ref.read(workspaceProvider);
          final factor = (1 - event.scrollDelta.dy * 0.001).clamp(0.8, 1.2);
          engine.zoomAt(event.localPosition, workspace.scale * factor);
        });
      },
      onPointerPanZoomStart: (event) {
        widget.focusNode.requestFocus();
        _panZoomStartScale = ref.read(workspaceProvider).scale;
      },
      onPointerPanZoomUpdate: (event) {
        final startScale =
            _panZoomStartScale ?? ref.read(workspaceProvider).scale;
        engine.zoomAt(event.localPosition, startScale * event.scale);
        if (event.panDelta.distanceSquared > 0) {
          engine.panBy(event.panDelta);
        }
      },
      onPointerPanZoomEnd: (_) {
        _panZoomStartScale = null;
      },
      onPointerDown: (event) {
        widget.focusNode.requestFocus();
        final world = _toWorld(event.localPosition);
        final workspace = ref.read(workspaceProvider);
        if (workspace.columnLinkMode &&
            (event.buttons & kPrimaryMouseButton) != 0) {
          _primaryPending = false;
          _primaryDownOnColumnLink = false;
          _leftDraggingBlock = false;
          _marqueeSelecting = false;
          engine.beginColumnLink(world);
          return;
        }
        if (event.kind == PointerDeviceKind.mouse &&
            (event.buttons & kSecondaryMouseButton) != 0) {
          _secondaryPending = true;
          _secondaryDownWorld = world;
          _rightPanning = false;
          _primaryPending = false;
          _primaryDownOnColumnLink = false;
          return;
        }

        if (event.kind == PointerDeviceKind.mouse &&
            (event.buttons & kMiddleMouseButton) != 0) {
          _rightPanning = true;
          _secondaryPending = false;
          _primaryPending = false;
          _primaryDownOnColumnLink = false;
          return;
        }

        if (event.kind == PointerDeviceKind.mouse &&
            (event.buttons & kPrimaryMouseButton) != 0) {
          _primaryPending = true;
          _primaryDownWorld = world;
          _primaryDownLocal = event.localPosition;
          _primaryDownOnColumnLink = engine.columnLinkAt(world) != null;
          _leftDraggingBlock = false;
          _leftMoved = false;
        }
      },
      onPointerMove: (event) {
        final workspace = ref.read(workspaceProvider);
        if (workspace.columnLinkMode && workspace.columnLinkSourceId != null) {
          _queueColumnLinkUpdate(_toWorld(event.localPosition));
          return;
        }
        if (_secondaryPending &&
            !_rightPanning &&
            event.delta.distanceSquared > 9) {
          _rightPanning = true;
          _secondaryPending = false;
        }
        if (_rightPanning) {
          _queuePanUpdate(event.delta);
          return;
        }
        if (_primaryPending &&
            !_leftDraggingBlock &&
            !_primaryDownOnColumnLink &&
            event.delta.distanceSquared > 9) {
          final downWorld = _primaryDownWorld ?? _toWorld(event.localPosition);
          final hitAtStart = engine.hitNodeAt(downWorld);
          if (hitAtStart != null) {
            engine.startDrag(downWorld);
            _leftDraggingBlock = ref.read(workspaceProvider).draggingId != null;
            _leftMoved = _leftDraggingBlock;
          } else {
            _marqueeSelecting = true;
            final start = _primaryDownLocal ?? event.localPosition;
            _marqueeRectLocal = Rect.fromPoints(start, event.localPosition);
          }
          _primaryPending = false;
        }
        if (_leftDraggingBlock) {
          if (event.delta.distanceSquared > 0) _leftMoved = true;
          _queueDragUpdate(event.delta);
        } else if (_marqueeSelecting) {
          final start = _primaryDownLocal ?? event.localPosition;
          _queueMarqueeUpdate(Rect.fromPoints(start, event.localPosition));
        }
      },
      onPointerUp: (event) {
        final workspace = ref.read(workspaceProvider);
        if (workspace.columnLinkMode) {
          if (workspace.columnLinkSourceId != null) {
            _flushColumnLinkUpdate();
            engine.finishColumnLink(_toWorld(event.localPosition));
          } else {
            engine.cancelColumnLink();
          }
          _primaryPending = false;
          _primaryDownOnColumnLink = false;
          _leftDraggingBlock = false;
          _marqueeSelecting = false;
          return;
        }
        if (_rightPanning) {
          _flushPanUpdate();
          _rightPanning = false;
          _secondaryPending = false;
          _secondaryDownWorld = null;
          return;
        }
        if (_secondaryPending) {
          if (_ExamNodePolicy.maybeOf(context) != null) {
            _secondaryPending = false;
            _secondaryDownWorld = null;
            return;
          }
          final world = _secondaryDownWorld ?? _toWorld(event.localPosition);
          final link = engine.columnLinkAt(world);
          if (link != null) {
            engine.selectColumnLink(link.target.id);
            unawaited(_showColumnLinkContextMenu(event.position));
            _secondaryPending = false;
            _secondaryDownWorld = null;
            return;
          }
          final node = engine.hitNodeAt(world);
          if (node != null) {
            if (!workspace.selectedBlockIds.contains(node.id)) {
              engine.selectAtWithMode(world);
            }
            unawaited(_showNodeContextMenu(event.position, world));
          } else {
            unawaited(
              _showNodeContextMenu(event.position, world, emptySpace: true),
            );
          }
          _secondaryPending = false;
          _secondaryDownWorld = null;
          return;
        }
        if (_leftDraggingBlock) {
          _flushDragUpdate();
          final deleteByPalette = event.position.dx <= widget.paletteWidth;
          engine.endDrag(deleteDragged: deleteByPalette);
          _leftDraggingBlock = false;
          if (!_leftMoved) {
            engine.selectAt(_toWorld(event.localPosition));
          }
          _leftMoved = false;
          _primaryPending = false;
          _primaryDownOnColumnLink = false;
          _primaryDownWorld = null;
          _primaryDownLocal = null;
          return;
        }
        if (_marqueeSelecting) {
          final pendingMarquee = _pendingMarqueeRect;
          _pendingMarqueeRect = null;
          if (pendingMarquee != null) _marqueeRectLocal = pendingMarquee;
          final rect = _marqueeRectLocal;
          if (rect != null && rect.width > 4 && rect.height > 4) {
            final worldA = _toWorld(rect.topLeft);
            final worldB = _toWorld(rect.bottomRight);
            final worldRect = Rect.fromPoints(worldA, worldB);
            final append = HardwareKeyboard.instance.isShiftPressed;
            engine.selectInRect(worldRect, append: append);
          }
          setState(() {
            _marqueeSelecting = false;
            _marqueeRectLocal = null;
          });
          _primaryPending = false;
          _primaryDownOnColumnLink = false;
          _primaryDownWorld = null;
          _primaryDownLocal = null;
          return;
        }
        if (_primaryPending) {
          final append = HardwareKeyboard.instance.isShiftPressed;
          final world = _toWorld(event.localPosition);
          if (!engine.selectColumnLinkAt(world)) {
            engine.selectAtWithMode(world, append: append);
          }
          if (_ExamNodePolicy.maybeOf(context) != null) {
            // The palette search can release focus after the pointer-down event.
            widget.focusNode.requestFocus();
          }
          _primaryPending = false;
          _primaryDownOnColumnLink = false;
          _primaryDownWorld = null;
          _primaryDownLocal = null;
        }
      },
      child: MouseRegion(
        cursor: widget.columnLinkMode
            ? SystemMouseCursors.precise
            : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (details) {
            // Trackpad gestures are already handled by onPointerPanZoom.
            if (details.kind == PointerDeviceKind.trackpad) return;
            widget.focusNode.requestFocus();
            _scaleGestureStartScale = ref.read(workspaceProvider).scale;
          },
          onScaleUpdate: (details) {
            final startScale = _scaleGestureStartScale;
            if (startScale == null) return;

            final pointerCount = details.pointerCount;
            final isZooming =
                pointerCount > 1 || (details.scale - 1).abs() > 0.001;
            if (!isZooming) return;

            engine.zoomAt(details.localFocalPoint, startScale * details.scale);
            if (details.focalPointDelta.distanceSquared > 0) {
              engine.panBy(details.focalPointDelta);
            }
          },
          onScaleEnd: (_) {
            _scaleGestureStartScale = null;
          },
          child: Stack(
            children: [
              widget.child,
              if (_marqueeRectLocal != null)
                Positioned.fromRect(
                  rect: _marqueeRectLocal!,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0x334C97FF),
                        border: Border.all(
                          color: const Color(0xFF4C97FF),
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showNodeContextMenu(
    Offset globalPosition,
    Offset worldPosition, {
    bool emptySpace = false,
  }) async {
    final catalog = ref.read(translationControllerProvider).catalog;
    final engine = ref.read(workspaceProvider.notifier);
    final selectedId = emptySpace ? null : engine.hitNodeAt(worldPosition)?.id;
    final hasColumnSource =
        selectedId != null && engine.columnSourceForNode(selectedId) != null;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
      Offset.zero & overlay.size,
    );
    final action = await showMenu<String>(
      context: context,
      position: position,
      color: NodeQlWorkbenchColors.of(context).panelElevated,
      items: [
        if (!emptySpace)
          PopupMenuItem<String>(
            value: 'copy',
            child: Text(catalog.text('workspace.copy')),
          ),
        PopupMenuItem<String>(
          value: 'paste',
          enabled: engine.canPasteNodes,
          child: Text(catalog.text('workspace.paste')),
        ),
        if (hasColumnSource)
          PopupMenuItem<String>(
            value: 'disconnect-column-source',
            child: Text(catalog.text('workspace.disconnectColumns')),
          ),
        if (!emptySpace)
          PopupMenuItem<String>(
            value: 'delete',
            child: Text(catalog.text('workspace.delete')),
          ),
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'copy') {
      engine.copySelected();
      widget.focusNode.requestFocus();
      return;
    }
    if (action == 'paste') {
      engine.pasteCopiedNodes(position: worldPosition);
      widget.focusNode.requestFocus();
      return;
    }
    if (action == 'disconnect-column-source' && selectedId != null) {
      engine.disconnectColumnSource(selectedId);
      return;
    }
    if (action != 'delete') return;
    await _handleDeleteWithRootConfirmation(context, ref);
  }

  Future<void> _showColumnLinkContextMenu(Offset globalPosition) async {
    final catalog = ref.read(translationControllerProvider).catalog;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
      Offset.zero & overlay.size,
    );
    final action = await showMenu<String>(
      context: context,
      position: position,
      color: NodeQlWorkbenchColors.of(context).panelElevated,
      items: [
        PopupMenuItem<String>(
          value: 'delete',
          child: Row(
            children: [
              const Icon(Icons.delete_outline_rounded, size: 18),
              const SizedBox(width: 8),
              Text(catalog.text('workspace.rope.delete')),
            ],
          ),
        ),
      ],
    );
    if (!mounted || action != 'delete') return;
    ref.read(workspaceProvider.notifier).deleteSelectedColumnLink();
  }

  Offset _toWorld(Offset local) {
    final matrix = widget.transform.value.clone()..invert();
    return MatrixUtils.transformPoint(matrix, local);
  }
}

class _NodeView extends ConsumerWidget {
  const _NodeView({
    required this.node,
    required this.diagnostic,
    required this.highlighted,
    required this.rejected,
    required this.innerHighlighted,
    required this.selected,
    required this.columnLinkEndpointColor,
    required this.columnLinkEndpointHaloColor,
    this.learningPathHighlights = const <String>{},
    this.learningPathInputHighlight,
    this.onReporterAdded,
  });

  final BlockNode node;
  final _SimpleNodeDiagnostic? diagnostic;
  final bool highlighted;
  final bool rejected;
  final bool innerHighlighted;
  final bool selected;
  final Color? columnLinkEndpointColor;
  final Color columnLinkEndpointHaloColor;
  final Set<String> learningPathHighlights;
  final _WorkshopInputFocus? learningPathInputHighlight;
  final _ReporterAddedCallback? onReporterAdded;

  Color? get _outlineColor =>
      columnLinkEndpointColor ??
      (learningPathHighlights.contains(node.id) ? _workshopFocusColor : null);

  Color? get _outlineHaloColor => columnLinkEndpointColor != null
      ? columnLinkEndpointHaloColor
      : _outlineColor?.withValues(alpha: .35);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.read(workspaceProvider.notifier);
    final mode = ref.watch(sqlModeProvider);
    var runtime = ref.watch(sqlRuntimeProvider);
    final exam = _ExamNodePolicy.maybeOf(context);
    if (engine.tabQueries case final queries?) {
      final schemas = examSchemas(engine.allBlocks(), {
        for (final schema in runtime.schemas) schema.name: schema.columns,
      }, queries());
      runtime = SqlRuntimeState(
        schemas: [
          for (final table in schemas.entries)
            TableSchema(name: table.key, columns: table.value),
        ],
      );
    }
    final catalog =
        exam?.catalog ?? ref.watch(translationControllerProvider).catalog;
    final localeCode =
        exam?.catalog.locale ??
        ref.watch(translationControllerProvider).locale.languageCode;
    final pluginBlock = pluginBlockForNode(
      node,
      kIsWeb || exam != null
          ? const PluginPaletteState()
          : ref.watch(pluginPaletteProvider),
    );
    final color = pluginBlock == null
        ? _colorForNodeType(node.type)
        : Color(pluginBlock.colorValue);
    final endpointColor = _outlineColor;

    final pluginShape = pluginBlock?.shape.name;
    final visualKind = blockVisualKind(node, pluginShape: pluginShape);
    final template = _ExamNodePolicy.maybeOf(context) == null
        ? _templateForNode(node, mode, localeCode, pluginBlock)
        : _examTemplate(
            node,
            _templateForNode(node, mode, localeCode, pluginBlock),
          );
    final effectiveDiagnostic =
        diagnostic ??
        (rejected ? _dragRejectedDiagnostic(catalog, mode) : null);
    if (pluginBlock == null && isJoinType(node.type)) {
      return _buildJoinBlock(
        context: context,
        engine: engine,
        runtime: runtime,
        localeCode: localeCode,
        mode: mode,
        diagnostic: effectiveDiagnostic,
      );
    }
    final measuredWidth =
        _computeBlockWidth(
          node: node,
          template: template,
          values: node.inputs,
          mode: mode,
          localeCode: localeCode,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ) +
        (visualKind == BlockVisualKind.trigger ? 34 : 0);
    final blockWidth = measuredWidth.clamp(
      WorkspaceController.blockWidth,
      1100.0,
    );
    final contentLeft = switch (visualKind) {
      BlockVisualKind.trigger => 49.0,
      BlockVisualKind.join => 26.0,
      BlockVisualKind.pluginStatement ||
      BlockVisualKind.pluginValue ||
      BlockVisualKind.pluginContainer => 28.0,
      _ => 14.0,
    };
    final inlineLayout = _computeInlineLayout(
      node: node,
      template: template,
      values: node.inputs,
      maxWidth: blockWidth - contentLeft - 12,
      mode: mode,
      localeCode: localeCode,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    );
    final usesInlineOverlay = inlineLayout.slots.isNotEmpty;
    final maskedLabel = _labelMaskWithSlotSpacing(
      node: node,
      template: template,
      values: node.inputs,
      mode: mode,
      localeCode: localeCode,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    );
    final computedHeight = _heightForNodeContent(
      baseHeight: engine.blockHeight(node),
      template: template,
      slotRects: inlineLayout.slots,
      textRuns: inlineLayout.textRuns,
      isJoin: visualKind == BlockVisualKind.join,
    );
    final inlineCenterOffset = _inlineCenterOffsetForNode(
      visualKind: visualKind,
      height: computedHeight,
      layout: inlineLayout,
    );
    engine.setRenderMetrics(node, width: blockWidth, height: computedHeight);

    final blockContent = Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox(
          width: blockWidth,
          height: computedHeight,
          child: Stack(
            children: [
              GestureDetector(
                onDoubleTap: () => _editInput(context, node, engine),
                child: BlockShape(
                  node: node,
                  color: color,
                  width: blockWidth,
                  height: computedHeight,
                  label: usesInlineOverlay ? '' : maskedLabel,
                  pluginShape: pluginShape,
                  isHighlighted: highlighted,
                  isErrorHighlighted: effectiveDiagnostic != null,
                  isSelected: selected || endpointColor != null,
                  selectedOutlineColor: endpointColor,
                  selectedOutlineHaloColor: _outlineHaloColor,
                  showInnerHighlight: innerHighlighted,
                  showLabel: !usesInlineOverlay,
                ),
              ),
              if (usesInlineOverlay)
                ...inlineLayout.textRuns.map(
                  (run) => Positioned(
                    left: contentLeft + run.offset.dx,
                    top:
                        9 +
                        inlineCenterOffset +
                        run.offset.dy +
                        _lineOffsetForNode(visualKind, run.offset.dy),
                    child: Text(
                      run.text,
                      textDirection: TextDirection.ltr,
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                      softWrap: false,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ...inlineLayout.slots.map(
                (slot) => Positioned(
                  left: contentLeft + slot.rect.left,
                  top:
                      9 +
                      inlineCenterOffset +
                      slot.rect.top +
                      _lineOffsetForNode(visualKind, slot.rect.top),
                  child: _buildInlineSlot(
                    context: context,
                    slot: slot,
                    engine: engine,
                    runtime: runtime,
                    localeCode: localeCode,
                    mode: mode,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (effectiveDiagnostic != null)
          Positioned(
            left: blockWidth + 10,
            top: 4,
            width: 280,
            child: _NodeDiagnosticBadge(diagnostic: effectiveDiagnostic),
          ),
      ],
    );

    final animatedBlockContent = AnimatedScale(
      scale: highlighted || rejected || selected || endpointColor != null
          ? 1.012
          : 1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOutCubic,
      child: blockContent,
    );

    if (node.type == BlockType.sqlHaving) {
      return DragTarget<_PaletteDragData>(
        onWillAcceptWithDetails: (details) => slotAcceptsReporterType(
          'aggregate',
          'aggregate',
          details.data.type,
        ),
        onAcceptWithDetails: (details) {
          final inserted = engine.setReporterInput(
            node,
            'aggregate',
            details.data.type,
            defaults: details.data.defaults,
          );
          if (inserted != null) {
            onReporterAdded?.call(node, 'aggregate', inserted, inserted);
          }
        },
        builder: (context, candidates, _) => AnimatedScale(
          scale: candidates.isEmpty ? 1 : 1.02,
          duration: const Duration(milliseconds: 100),
          child: animatedBlockContent,
        ),
      );
    }

    return animatedBlockContent;
  }

  Widget _buildJoinBlock({
    required BuildContext context,
    required WorkspaceController engine,
    required SqlRuntimeState runtime,
    required String localeCode,
    required SqlAbstractionMode mode,
    required _SimpleNodeDiagnostic? diagnostic,
  }) {
    engine.setRenderMetrics(
      node,
      width: JoinNodeContent.width,
      height: JoinNodeContent.height,
    );
    final sourceTables = engine.sourceTablesBeforeNode(node.id);
    Widget slot(String key, double width) {
      final reporter = reporterForInput(node, key);
      var display = reporter == null
          ? '${node.inputs[key] ?? ''}'
          : _reporterLabelForSlot(reporter, localeCode, mode, key);
      final aliasSlot = engine.inputGuard != null;
      if (!aliasSlot &&
          key == 'table' &&
          display.isNotEmpty &&
          display != 'table_name') {
        display = _selectSourceWithAlias(node, display);
        if (joinTypeForNode(node) == 'SELF' && !display.contains(' ')) {
          display = '$display AS t2';
        }
      }
      final strings = joinStrings(localeCode);
      if (key == 'table_alias' && display.isEmpty) display = 'AS';
      final isPlaceholder = display.isEmpty || display == 'table_name';
      return Tooltip(
        message: isPlaceholder
            ? (key == 'table'
                  ? strings.joinChooseTable
                  : strings.joinChooseColumn)
            : display,
        child: _buildInlineSlot(
          context: context,
          slot: _InlineSlotRect(
            rawKey: key,
            inputKey: key,
            display: isPlaceholder
                ? (key == 'table'
                      ? strings.joinChooseTable
                      : strings.joinChooseColumn)
                : display,
            isUnselected: isPlaceholder,
            reporter: reporter,
            rect: Rect.fromLTWH(0, 0, width, key == 'table' ? 26 : 30),
          ),
          engine: engine,
          runtime: runtime,
          localeCode: localeCode,
          mode: mode,
        ),
      );
    }

    return AnimatedScale(
      scale: highlighted || rejected || selected || _outlineColor != null
          ? 1.012
          : 1,
      duration: const Duration(milliseconds: 90),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            width: JoinNodeContent.width,
            height: JoinNodeContent.height,
            child: Stack(
              children: [
                BlockShape(
                  node: node,
                  color: ScratchPalette.sqlJoin,
                  width: JoinNodeContent.width,
                  height: JoinNodeContent.height,
                  label: '',
                  showLabel: false,
                  isHighlighted: highlighted,
                  isErrorHighlighted: diagnostic != null,
                  isSelected: selected || _outlineColor != null,
                  selectedOutlineColor: _outlineColor,
                  selectedOutlineHaloColor: _outlineHaloColor,
                  showInnerHighlight: innerHighlighted,
                ),
                Positioned.fill(
                  child: JoinNodeContent(
                    node: node,
                    showAlias: engine.inputGuard != null,
                    sourceTable: sourceTables.isEmpty
                        ? null
                        : sourceTables.join(' + '),
                    languageCode: localeCode,
                    mode: mode,
                    slotBuilder: slot,
                    onChooseKind: node.type == BlockType.sqlJoin
                        ? () async {
                            final picked = await showDialog<String>(
                              context: context,
                              builder: (_) => JoinKindDialog(
                                selected: joinTypeForNode(node),
                                languageCode: localeCode,
                              ),
                            );
                            if (picked != null &&
                                picked != joinTypeForNode(node) &&
                                engine.findAnyNodeById(node.id) == node) {
                              engine.updateInput(node, 'join_type', picked);
                            }
                          }
                        : null,
                  ),
                ),
              ],
            ),
          ),
          if (diagnostic != null)
            Positioned(
              left: JoinNodeContent.width + 10,
              top: 4,
              width: 280,
              child: _NodeDiagnosticBadge(diagnostic: diagnostic),
            ),
        ],
      ),
    );
  }

  Widget _buildInlineSlot({
    required BuildContext context,
    required _InlineSlotRect slot,
    required WorkspaceController engine,
    required SqlRuntimeState runtime,
    required String localeCode,
    required SqlAbstractionMode mode,
  }) {
    final acceptsDataType = slotAcceptsReporterType(
      slot.rawKey,
      slot.inputKey,
      BlockType.sqlText,
    );
    return DragTarget<_PaletteDragData>(
      onWillAcceptWithDetails: (details) => slotAcceptsReporterType(
        slot.rawKey,
        slot.inputKey,
        details.data.type,
      ),
      onAcceptWithDetails: (details) {
        final reporter = slot.reporter;
        final nestedKey = reporter == null
            ? null
            : primaryReporterInputKey(reporter.type);
        final inserted = slot.inputKey == 'aggregate'
            ? engine.setReporterInput(
                node,
                slot.inputKey,
                details.data.type,
                defaults: details.data.defaults,
              )
            : reporter != null && nestedKey != null
            ? engine.setNestedReporterInput(
                node,
                slot.inputKey,
                reporter,
                nestedKey,
                details.data.type,
                defaults: details.data.defaults,
              )
            : engine.setReporterInput(
                node,
                slot.inputKey,
                details.data.type,
                defaults: details.data.defaults,
              );
        if (inserted != null) {
          onReporterAdded?.call(
            node,
            slot.inputKey,
            inserted,
            reporter ?? inserted,
          );
        }
      },
      builder: (context, candidates, _) {
        final highlighted = candidates.isNotEmpty;
        final reporter = slot.reporter;
        final inputFocus = learningPathInputHighlight;
        final guideSlot =
            (inputFocus?.nodeId == node.id &&
                inputFocus?.input == slot.inputKey) ||
            (reporter != null &&
                learningPathHighlights.isNotEmpty &&
                (learningPathHighlights.contains(reporter.id) ||
                    embeddedReporters(
                      reporter,
                    ).any((node) => learningPathHighlights.contains(node.id))));
        final requiresReporter =
            slot.reporter == null &&
            requiresReporterInput(node.type, slot.inputKey);
        return GestureDetector(
          key: ValueKey<String>('inline-slot-${node.id}-${slot.inputKey}'),
          onTap: requiresReporter && engine.inputGuard == null
              ? null
              : () async {
                  if (requiresReporter) {
                    final operator = '${node.inputs['operator'] ?? ''}'
                        .toUpperCase();
                    final built = await _buildExpression(
                      context,
                      node,
                      engine,
                      runtime,
                      localeCode,
                      subqueries: true,
                      separators: operator.endsWith('IN')
                          ? const [',']
                          : operator.endsWith('BETWEEN')
                          ? const ['AND']
                          : const [],
                    );
                    if (built != null) {
                      engine.updateInput(node, slot.inputKey, built);
                    }
                    return;
                  }
                  if (slot.reporter != null) {
                    await _editReporterSlot(
                      context: context,
                      node: node,
                      slot: slot,
                      engine: engine,
                      runtime: runtime,
                      localeCode: localeCode,
                    );
                    return;
                  }
                  final rb = context.findRenderObject() as RenderBox;
                  final anchor = rb.localToGlobal(
                    Offset(slot.rect.width / 2, slot.rect.height),
                  );
                  await _editSlot(
                    context: context,
                    slotKey: slot.inputKey,
                    rawToken: slot.rawKey,
                    anchorGlobal: anchor,
                    node: node,
                    engine: engine,
                    runtime: runtime,
                    localeCode: localeCode,
                  );
                },
          onLongPress: slot.reporter == null
              ? null
              : () => engine.removeReporterInput(node, slot.inputKey),
          child: slot.reporter == null
              ? Container(
                  width: slot.rect.width,
                  height: slot.rect.height,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: highlighted
                        ? const Color(0xFF38BDF8)
                        : acceptsDataType && slot.isUnselected
                        ? _sqlColorForType(BlockType.sqlText)
                        : Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: guideSlot
                          ? _workshopFocusColor
                          : highlighted
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.55),
                      width: highlighted || guideSlot ? 2 : 1,
                    ),
                  ),
                  child: Text(
                    slot.display,
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                )
              : AnimatedScale(
                  scale: highlighted ? 1.05 : 1,
                  duration: const Duration(milliseconds: 100),
                  child: BlockShape(
                    node: slot.reporter!,
                    color: _colorForNodeType(slot.reporter!.type),
                    width: slot.rect.width,
                    height: slot.rect.height,
                    label: _reporterLabelForSlot(
                      slot.reporter!,
                      localeCode,
                      mode,
                      slot.inputKey,
                    ),
                    isHighlighted: highlighted,
                    isSelected: guideSlot,
                    selectedOutlineColor: guideSlot
                        ? _workshopFocusColor
                        : null,
                  ),
                ),
        );
      },
    );
  }

  /// Exam filters additionally offer NOT and parentheses.
  String _examTemplate(BlockNode node, String template) => switch (node.type) {
    BlockType.sqlWhere ||
    BlockType.sqlAnd ||
    BlockType.sqlOr ||
    BlockType.sqlHaving => '[open] $template [close]',
    // The second query is the SELECT node below, not typed SQL.
    BlockType.sqlUnion ||
    BlockType.sqlIntersect ||
    BlockType.sqlExcept => template.replaceAll(' [sql]', ''),
    BlockType.sqlWith => 'WITH [name] AS [query_tab]',
    BlockType.sqlSelect => '$template AS [table_alias]',
    _ => template,
  };

  String _templateForNode(
    BlockNode node,
    SqlAbstractionMode mode,
    String localeCode,
    NodeQlPluginBlock? pluginBlock,
  ) {
    if (pluginBlock != null) return pluginBlock.uiTemplateFor(localeCode);
    return sqlLabelFor(node.type, mode, node.inputs, localeCode);
  }

  String _reporterLabel(
    BlockNode reporter,
    String localeCode,
    SqlAbstractionMode mode,
  ) {
    if (reporter.type == BlockType.sqlColumn) {
      final column = '${reporter.inputs['column'] ?? '*'}';
      if (mode == SqlAbstractionMode.simple && column.trim() == '*') {
        return simpleAllColumnsLabel(localeCode);
      }
      return column;
    }
    if (reporter.type == BlockType.sqlText) {
      final value = '${reporter.inputs['text'] ?? ''}';
      return switch ('${reporter.inputs['literal_type'] ?? 'text'}') {
        'null' => 'NULL',
        'integer' => value,
        'real' => value,
        'blob' => "X'$value'",
        _ => '"$value"',
      };
    }
    final nestedKey = primaryReporterInputKey(reporter.type);
    final nested = nestedKey == null
        ? null
        : reporterForInput(reporter, nestedKey);
    final value = nested == null
        ? '${reporter.inputs[nestedKey] ?? reporter.inputs['expr'] ?? reporter.inputs['column'] ?? '*'}'
        : _reporterLabel(nested, localeCode, mode);
    return switch (reporter.type) {
      BlockType.sqlAlias => '$value AS ${reporter.inputs['alias'] ?? 'alias'}',
      BlockType.sqlCount => 'COUNT($value)',
      BlockType.sqlSum => 'SUM($value)',
      BlockType.sqlAvg => 'AVG($value)',
      BlockType.sqlMin => 'MIN($value)',
      BlockType.sqlMax => 'MAX($value)',
      BlockType.sqlLength => 'LENGTH($value)',
      BlockType.sqlUpper => 'UPPER($value)',
      BlockType.sqlLower => 'LOWER($value)',
      BlockType.sqlTrim => 'TRIM($value)',
      _ => sqlLabelFor(
        reporter.type,
        SqlAbstractionMode.advanced,
        reporter.inputs,
        localeCode,
      ),
    };
  }

  String _reporterLabelForSlot(
    BlockNode reporter,
    String localeCode,
    SqlAbstractionMode mode,
    String? inputKey,
  ) {
    if (inputKey == 'aggregate') {
      return switch (reporter.type) {
        BlockType.sqlCount => 'COUNT',
        BlockType.sqlSum => 'SUM',
        BlockType.sqlAvg => 'AVG',
        BlockType.sqlMin => 'MIN',
        BlockType.sqlMax => 'MAX',
        _ => _reporterLabel(reporter, localeCode, mode),
      };
    }
    return _reporterLabel(reporter, localeCode, mode);
  }

  Future<void> _editReporterSlot({
    required BuildContext context,
    required BlockNode node,
    required _InlineSlotRect slot,
    required WorkspaceController engine,
    required SqlRuntimeState runtime,
    required String localeCode,
  }) async {
    final reporter = slot.reporter;
    if (reporter == null) return;
    final catalog = _nodeEditorCatalog(context);
    final nestedKey = primaryReporterInputKey(reporter.type);
    final nestedReporter = nestedKey == null
        ? null
        : reporterForInput(reporter, nestedKey);

    if (reporter.type == BlockType.sqlAlias) {
      final expressionController = TextEditingController(
        text: nestedReporter == null
            ? '${reporter.inputs['value'] ?? 'id'}'
            : _reporterLabel(
                nestedReporter,
                localeCode,
                SqlAbstractionMode.advanced,
              ),
      );
      final aliasController = TextEditingController(
        text: '${reporter.inputs['alias'] ?? 'alias'}',
      );
      final result = await showDialog<Map<String, String>>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(localeCode == 'de' ? 'Alias bearbeiten' : 'Edit alias'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                contextMenuBuilder: _nodeInputContextMenu,
                controller: expressionController,
                enabled: nestedReporter == null,
                decoration: InputDecoration(
                  labelText: catalog.text('editor.value'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                contextMenuBuilder: _nodeInputContextMenu,
                controller: aliasController,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Alias'),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () =>
                  Navigator.of(context).pop(<String, String>{'remove': 'true'}),
              icon: const Icon(Icons.remove_circle_outline),
              label: Text(catalog.text('editor.removeReporter')),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(catalog.text('common.cancel')),
            ),
            FilledButton(
              key: const ValueKey<String>('alias-reporter-submit'),
              onPressed: () => Navigator.of(context).pop(<String, String>{
                'value': expressionController.text,
                'alias': aliasController.text,
              }),
              style: _nodeQlFilledButtonCornerStyle(context),
              child: Text(catalog.text('common.ok')),
            ),
          ],
        ),
      );
      if (result?['remove'] == 'true') {
        engine.removeReporterInput(node, slot.inputKey);
        return;
      }
      if (result != null) {
        if (nestedReporter == null) {
          reporter.inputs['value'] = result['value']?.trim() ?? '';
        }
        engine.updateReporterInput(
          node,
          slot.inputKey,
          reporter,
          'alias',
          result['alias']?.trim() ?? '',
          alsoEdited: nestedReporter == null ? const {'value'} : const {},
        );
      }
      return;
    }

    if (reporter.type == BlockType.sqlFunction) {
      final result = await _showSqliteFunctionDialog(
        context: context,
        functionNode: reporter,
        localeCode: localeCode,
      );
      if (result != null) {
        engine.updateSqliteFunctionReporterInput(
          node,
          slot.inputKey,
          reporter,
          function: result.function,
          arguments: result.arguments,
        );
      }
      return;
    }

    if (reporter.type == BlockType.sqlColumn ||
        nestedReporter?.type == BlockType.sqlColumn) {
      final columnReporter = nestedReporter ?? reporter;
      final allowMultiple = nestedReporter == null;
      final linkedSource = engine.columnSourceForNode(node.id);
      final selectedTable = linkedSource == null
          ? '${node.inputs['table'] ?? engine.contextTableForNode(node.id) ?? ''}'
          : engine.contextTableForNode(node.id) ?? '';
      final columns = _availableColumns(node, runtime, engine);
      final selectedColumns = '${columnReporter.inputs['column'] ?? '*'}'
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty && value != '*')
          .toSet();
      var selectAll = '${columnReporter.inputs['column'] ?? '*'}'.trim() == '*';
      final result = await showDialog<_ColumnReporterEditResult>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              catalog.text('editor.chooseColumn', {'table': selectedTable}),
            ),
            content: SizedBox(
              width: 360,
              height: 320,
              child: columns.isEmpty
                  ? Center(child: Text(catalog.text('editor.noSchemaOptions')))
                  : ListView(
                      children: [
                        CheckboxListTile(
                          value: selectAll,
                          secondary: const Icon(Icons.select_all),
                          title: Text(simpleAllColumnsLabel(localeCode)),
                          onChanged: (selected) {
                            setDialogState(() {
                              selectAll = selected == true;
                              if (selectAll) selectedColumns.clear();
                            });
                          },
                        ),
                        const Divider(height: 1),
                        for (final column in columns)
                          CheckboxListTile(
                            value: selectedColumns.contains(column),
                            secondary: const Icon(Icons.view_column_outlined),
                            title: Text(column),
                            onChanged: selectAll
                                ? null
                                : (selected) {
                                    setDialogState(() {
                                      if (!allowMultiple) {
                                        selectedColumns.clear();
                                      }
                                      if (selected == true) {
                                        selectAll = false;
                                        selectedColumns.add(column);
                                      } else {
                                        selectedColumns.remove(column);
                                      }
                                    });
                                  },
                          ),
                      ],
                    ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () => Navigator.of(
                  context,
                ).pop(const _ColumnReporterEditResult(removeReporter: true)),
                icon: const Icon(Icons.remove_circle_outline),
                label: Text(catalog.text('editor.removeReporter')),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(catalog.text('common.cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(
                  _ColumnReporterEditResult(
                    value: selectAll || selectedColumns.isEmpty
                        ? '*'
                        : selectedColumns.join(', '),
                  ),
                ),
                child: Text(catalog.text('common.ok')),
              ),
            ],
          ),
        ),
      );
      if (result?.removeReporter == true) {
        if (nestedReporter != null && nestedKey != null) {
          engine.removeNestedReporterInput(
            node,
            slot.inputKey,
            reporter,
            nestedKey,
          );
        } else {
          engine.removeReporterInput(node, slot.inputKey);
        }
        return;
      }
      final picked = result?.value;
      if (picked != null) {
        if (nestedReporter != null && nestedKey != null) {
          engine.updateNestedReporterInput(
            node,
            slot.inputKey,
            reporter,
            nestedKey,
            nestedReporter,
            'column',
            picked,
          );
        } else {
          engine.updateReporterInput(
            node,
            slot.inputKey,
            columnReporter,
            'column',
            picked,
          );
        }
      }
      return;
    }

    if (reporter.type == BlockType.sqlText ||
        nestedReporter?.type == BlockType.sqlText) {
      final textReporter = nestedReporter ?? reporter;
      final controller = TextEditingController(
        text: '${textReporter.inputs['text'] ?? ''}',
      );
      final text = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            textReporter.inputs['literal_type'] == null ||
                    textReporter.inputs['literal_type'] == 'text'
                ? catalog.text('editor.textValue')
                : catalog.text('editor.value'),
          ),
          content: TextField(
            contextMenuBuilder: _nodeInputContextMenu,
            controller: controller,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
          ),
          actions: [
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop('__REMOVE_REPORTER__'),
              icon: const Icon(Icons.remove_circle_outline),
              label: Text(catalog.text('editor.removeReporter')),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(catalog.text('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: Text(catalog.text('common.ok')),
            ),
          ],
        ),
      );
      if (text == '__REMOVE_REPORTER__') {
        engine.removeReporterInput(node, slot.inputKey);
        return;
      }
      if (text != null) {
        if (nestedReporter != null && nestedKey != null) {
          engine.updateNestedReporterInput(
            node,
            slot.inputKey,
            reporter,
            nestedKey,
            nestedReporter,
            'text',
            text,
          );
        } else {
          engine.updateReporterInput(
            node,
            slot.inputKey,
            textReporter,
            'text',
            text,
          );
        }
      }
    }
  }

  Color _colorForNodeType(BlockType type) {
    return _sqlColorForType(type);
  }

  String _labelMaskWithSlotSpacing({
    required BlockNode node,
    required String template,
    required Map<String, dynamic> values,
    required SqlAbstractionMode mode,
    required String localeCode,
    required TextStyle style,
  }) {
    final pattern = RegExp(r'(\[[^\]]+\]|\{[^}]+\})');
    final buffer = StringBuffer();
    var cursor = 0;
    final spaceWidth = _measureText(' ', style);
    final safeSpaceWidth = spaceWidth <= 0 ? 4.0 : spaceWidth;

    for (final m in pattern.allMatches(template)) {
      final before = template.substring(cursor, m.start);
      buffer.write(before);
      final token = m.group(0)!;
      final rawKey = token.substring(1, token.length - 1).trim();
      final inputKey = sqlInputKey(rawKey);
      final leadingGap = _slotLeadingGap(before, inputKey);
      if (leadingGap > 0) {
        buffer.write(' ' * (leadingGap / safeSpaceWidth).ceil());
      }
      final display = _slotDisplay(
        values[inputKey] ?? _functionArgumentValue(values, inputKey),
        rawKey,
        localeCode,
        mode,
      );
      final reporter = reporterForInput(node, inputKey);
      final slotWidth = _slotWidthForContent(
        display,
        reporter,
        style,
        localeCode,
        mode,
        inputKey: inputKey,
      );
      final reservedChars =
          (_reservedInlineSlotWidth(slotWidth, inputKey) / safeSpaceWidth)
              .ceil();
      buffer.write(' ' * reservedChars);
      cursor = m.end;
    }

    buffer.write(template.substring(cursor));
    return buffer.toString();
  }

  _InlineNodeLayout _computeInlineLayout({
    required BlockNode node,
    required String template,
    required Map<String, dynamic> values,
    required double maxWidth,
    required SqlAbstractionMode mode,
    required String localeCode,
    required TextStyle style,
  }) {
    final pattern = RegExp(r'(\[[^\]]+\]|\{[^}]+\})');
    final textRuns = <_InlineTextRun>[];
    final slots = <_InlineSlotRect>[];
    var x = 0.0;
    var y = 0.0;
    var cursor = 0;

    void appendText(String text) {
      if (text.isEmpty) return;
      final lines = text.split('\n');
      for (var index = 0; index < lines.length; index += 1) {
        final line = lines[index];
        if (line.isNotEmpty) {
          textRuns.add(_InlineTextRun(text: line, offset: Offset(x, y)));
          x += _measureText(line, style);
        }
        if (index < lines.length - 1) {
          y += _inlineLineHeight;
          x = 0;
        }
      }
    }

    for (final m in pattern.allMatches(template)) {
      final before = template.substring(cursor, m.start);
      appendText(before);

      final token = m.group(0)!;
      final rawKey = token.substring(1, token.length - 1).trim();
      final inputKey = sqlInputKey(rawKey);
      x += _slotLeadingGap(before, inputKey);
      final value =
          values[inputKey] ?? _functionArgumentValue(values, inputKey);
      final display = _slotDisplay(value, rawKey, localeCode, mode);
      final reporter = reporterForInput(node, inputKey);
      final slotWidth = _slotWidthForContent(
        display,
        reporter,
        style,
        localeCode,
        mode,
        inputKey: inputKey,
      );
      final slotHeight = reporter == null ? 20.0 : 34.0;
      if (x < maxWidth) {
        slots.add(
          _InlineSlotRect(
            rawKey: rawKey,
            inputKey: inputKey,
            display: display,
            isUnselected: switch (value) {
              null => true,
              String text => text.trim().isEmpty,
              List items => items.isEmpty,
              _ => false,
            },
            reporter: reporter,
            rect: Rect.fromLTWH(
              x,
              y - (reporter == null ? 0 : 7),
              slotWidth,
              slotHeight,
            ),
          ),
        );
      }
      x += _reservedInlineSlotWidth(slotWidth, inputKey);
      cursor = m.end;
    }
    appendText(template.substring(cursor));
    return _InlineNodeLayout(textRuns: textRuns, slots: slots);
  }

  double _computeBlockWidth({
    required BlockNode node,
    required String template,
    required Map<String, dynamic> values,
    required SqlAbstractionMode mode,
    required String localeCode,
    required TextStyle style,
  }) {
    final pattern = RegExp(r'(\[[^\]]+\]|\{[^}]+\})');
    var lineWidth = 0.0;
    var maxLineWidth = 0.0;
    var cursor = 0;
    for (final m in pattern.allMatches(template)) {
      final before = template.substring(cursor, m.start);
      final lines = before.split('\n');
      if (lines.length > 1) {
        lineWidth += _measureText(lines.first, style);
        if (lineWidth > maxLineWidth) maxLineWidth = lineWidth;
        for (final middle in lines.skip(1).take(lines.length - 2)) {
          final middleWidth = _measureText(middle, style);
          if (middleWidth > maxLineWidth) maxLineWidth = middleWidth;
        }
        lineWidth = _measureText(lines.last, style);
      } else {
        lineWidth += _measureText(before, style);
      }
      final token = m.group(0)!;
      final rawKey = token.substring(1, token.length - 1).trim();
      final inputKey = sqlInputKey(rawKey);
      final display = _slotDisplay(
        values[inputKey] ?? _functionArgumentValue(values, inputKey),
        rawKey,
        localeCode,
        mode,
      );
      lineWidth +=
          _slotLeadingGap(before, inputKey) +
          _reservedInlineSlotWidth(
            _slotWidthForContent(
              display,
              reporterForInput(node, inputKey),
              style,
              localeCode,
              mode,
              inputKey: inputKey,
            ),
            inputKey,
          );
      cursor = m.end;
    }
    final trailing = template.substring(cursor);
    final trailingLines = trailing.split('\n');
    if (trailingLines.length > 1) {
      lineWidth += _measureText(trailingLines.first, style);
      if (lineWidth > maxLineWidth) maxLineWidth = lineWidth;
      for (final line in trailingLines.skip(1)) {
        final trailingWidth = _measureText(line, style);
        if (trailingWidth > maxLineWidth) maxLineWidth = trailingWidth;
      }
    } else {
      lineWidth += _measureText(trailing, style);
      if (lineWidth > maxLineWidth) maxLineWidth = lineWidth;
    }
    return maxLineWidth + (template.contains('\n') ? 52 : 28);
  }

  double _heightForNodeContent({
    required double baseHeight,
    required String template,
    required List<_InlineSlotRect> slotRects,
    required List<_InlineTextRun> textRuns,
    required bool isJoin,
  }) {
    final lineCount = template.split('\n').length;
    final labelHeight = 18.0 + (lineCount * (isJoin ? 24.0 : 21.0));
    final slotBottom = slotRects.fold<double>(
      0,
      (maxBottom, slot) => math.max(
        maxBottom,
        9 +
            slot.rect.bottom +
            12 +
            (isJoin && slot.rect.top >= _inlineLineHeight
                ? _joinSecondLineOffset
                : 0),
      ),
    );

    final textBottom = textRuns.fold<double>(
      0,
      (maxBottom, run) => math.max(
        maxBottom,
        9 +
            run.offset.dy +
            20 +
            (isJoin && run.offset.dy >= _inlineLineHeight
                ? _joinSecondLineOffset
                : 0),
      ),
    );
    return math.max(
      baseHeight,
      math.max(labelHeight, math.max(slotBottom, textBottom)),
    );
  }

  double _slotWidthForDisplay(String display, TextStyle style) {
    return (_measureText(display, style.copyWith(fontSize: 12)) + 18).clamp(
      54.0,
      520.0,
    );
  }

  double _slotWidthForContent(
    String display,
    BlockNode? reporter,
    TextStyle style,
    String localeCode,
    SqlAbstractionMode mode, {
    String? inputKey,
  }) {
    if (reporter == null) return _slotWidthForDisplay(display, style);
    final label = _reporterLabelForSlot(reporter, localeCode, mode, inputKey);
    return (_measureText(label, style) + 40).clamp(82.0, 520.0);
  }

  double _reservedInlineSlotWidth(double slotWidth, String inputKey) {
    final safetyGap = switch (inputKey) {
      'columns' ||
      'column' ||
      'column_name' ||
      'where_column' ||
      'left_column' ||
      'right_column' ||
      'condition_column' => 14.0,
      'aggregate' || 'operator' => 10.0,
      _ => 8.0,
    };
    return slotWidth + _slotGap() + safetyGap;
  }

  double _measureText(String text, TextStyle style) {
    return _measureSingleLineText(text, style);
  }

  String _slotDisplay(
    dynamic value,
    String rawKey,
    String localeCode,
    SqlAbstractionMode mode,
  ) {
    final text = value is List
        ? value.map((item) => '$item').join(', ')
        : '${value ?? ''}'.trim();
    final rawLower = rawKey.toLowerCase();
    final normalized = text.toLowerCase();
    final inputKey = sqlInputKey(rawKey);
    if (text.startsWith('@query:')) return _queryLabel(text);
    if (text.isEmpty) {
      if (inputKey == 'query_tab') return '?';
      if (inputKey == 'table_alias') return '·';
      if (inputKey == 'select_mode') return 'ALL';
      if (inputKey == 'set_mode') return '—';
      if (inputKey == 'negation') return '—';
      if (inputKey == 'open' || inputKey == 'close') return '·';
      if (inputKey == 'if_not_exists' ||
          inputKey == 'if_exists' ||
          inputKey == 'unique' ||
          inputKey == 'temporary' ||
          inputKey == 'recursive') {
        return '—';
      }
      return '';
    }
    if (normalized == rawLower) return '';
    if (normalized == 'table_name' ||
        normalized == 'column' ||
        normalized == 'spalte' ||
        normalized == 'column_name' ||
        normalized == 'spaltenname' ||
        normalized == 'columns') {
      final defaultDisplay = _slotDefaultDisplay(rawKey);
      if (mode == SqlAbstractionMode.simple &&
          inputKey == 'columns' &&
          defaultDisplay == '*') {
        return simpleAllColumnsLabel(localeCode);
      }
      return defaultDisplay;
    }
    if (inputKey == 'order') {
      return _localizedOrderLabel(_normalizeOrderValue(text), localeCode);
    }
    if (inputKey == 'join_type') {
      return _normalizeJoinValue(text);
    }
    if (inputKey == 'operator') {
      return _normalizeOperatorValue(text);
    }
    if (inputKey == 'aggregate') {
      return _normalizeAggregateValue(text);
    }
    if (inputKey == 'select_mode') {
      return text.toUpperCase() == 'DISTINCT' ? 'DISTINCT' : 'ALL';
    }
    if (inputKey == 'set_mode') {
      return text.toUpperCase() == 'ALL' ? 'ALL' : '—';
    }
    if (inputKey == 'negation') {
      return text.toUpperCase() == 'NOT' ? 'NOT' : '—';
    }
    if (inputKey == 'if_not_exists') {
      return text.toUpperCase() == 'IF NOT EXISTS' ? 'IF NOT EXISTS' : '—';
    }
    if (inputKey == 'if_exists') {
      return text.toUpperCase() == 'IF EXISTS' ? 'IF EXISTS' : '—';
    }
    if (inputKey == 'unique') {
      return text.toUpperCase() == 'UNIQUE' ? 'UNIQUE' : '—';
    }
    if (inputKey == 'temporary') {
      return text.toUpperCase() == 'TEMP' ? 'TEMP' : '—';
    }
    if (inputKey == 'recursive') {
      return text.toUpperCase() == 'RECURSIVE' ? 'RECURSIVE' : '—';
    }
    if (inputKey == 'columns') {
      if (mode == SqlAbstractionMode.simple && text == '*') {
        return simpleAllColumnsLabel(localeCode);
      }
      return _compactColumnSelectionDisplay(text);
    }
    return text;
  }

  String? _functionArgumentValue(Map<String, dynamic> values, String rawKey) {
    final match = RegExp(r'^arg(\d+)$').firstMatch(rawKey);
    final arguments = values['args'];
    if (match == null || arguments is! List) return null;
    final index = int.parse(match.group(1)!);
    if (index >= arguments.length) return null;
    return '${arguments[index]}';
  }

  String _compactColumnSelectionDisplay(String value) {
    final selected = _selectedColumns(value);
    if (selected.length <= _maxVisibleColumnSelections) return value;
    final visible = selected.take(_maxVisibleColumnSelections).join(', ');
    return '$visible, ...';
  }

  String _slotDefaultDisplay(String rawKey) {
    switch (rawKey) {
      case 'columns':
      case 'Spalten':
        return '*';
      case 'alias':
      case 'Alias':
        return 'alias';
      case 'column':
      case 'Spalte':
      case 'column_name':
      case 'Spaltenname':
      case 'where_column':
      case 'Filter_Spalte':
      case 'left_column':
      case 'linke_Spalte':
      case 'right_column':
      case 'rechte_Spalte':
      case 'condition_column':
      case 'Bedingungs_Spalte':
        return 'id';
      case 'operator':
        return '=';
      case 'aggregate':
        return 'COUNT';
      case 'select_mode':
        return 'ALL';
      case 'set_mode':
        return '—';
      case 'negation':
      case 'if_not_exists':
      case 'if_exists':
      case 'unique':
      case 'temporary':
      case 'recursive':
        return '—';
      case 'count':
        return '5';
      case 'offset':
        return '0';
      case 'value':
      case 'pragma_value':
      case 'where_value':
      case 'condition_value':
        return '';
      case 'table':
      case 'table_name':
        return '';
      case 'column_definitions':
      case 'Spaltendefinitionen':
        return 'id INTEGER PRIMARY KEY';
      case 'ASC|DESC':
      case 'aufsteigend|absteigend':
      case 'ascending|descending':
        return 'ASC';
      default:
        return '';
    }
  }

  double _slotGap() => 14.0;

  double _slotLeadingGap(String precedingText, String inputKey) {
    if (inputKey == 'table' && precedingText.trim().isNotEmpty) {
      return 12.0;
    }
    return 0.0;
  }

  String? _inputKey(BlockNode node) {
    if (node.type == BlockType.sqlWhere) return 'predicate';
    if (node.type == BlockType.sqlOrderBy) return 'expr';
    if (node.type == BlockType.sqlGroupBy) return 'expr';
    if (node.type == BlockType.sqlHaving) return 'value';
    if (node.type == BlockType.sqlFrom ||
        node.type == BlockType.sqlJoin ||
        node.type == BlockType.sqlInsert ||
        node.type == BlockType.sqlInsertOrReplace ||
        node.type == BlockType.sqlUpsert ||
        node.type == BlockType.sqlUpdate ||
        node.type == BlockType.sqlDelete ||
        node.type == BlockType.sqlCreateTable ||
        node.type == BlockType.sqlCreateIndex ||
        node.type == BlockType.sqlCreateTrigger ||
        node.type == BlockType.sqlCreateVirtualTable ||
        node.type == BlockType.sqlDropTable ||
        node.type == BlockType.sqlSelect) {
      return 'table';
    }
    return null;
  }

  Future<void> _editInput(
    BuildContext context,
    BlockNode node,
    WorkspaceController engine,
  ) async {
    final catalog = _nodeEditorCatalog(context);
    final key = _inputKey(node);
    if (key == null) return;

    final controller = TextEditingController(text: '${node.inputs[key] ?? 10}');
    final parsed = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        content: TextField(
          contextMenuBuilder: _nodeInputContextMenu,
          controller: controller,
          keyboardType: TextInputType.number,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(catalog.text('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('block-input-submit'),
            onPressed: () => Navigator.pop(context, controller.text),
            style: _nodeQlFilledButtonCornerStyle(context),
            child: Text(catalog.text('common.ok')),
          ),
        ],
      ),
    );
    if (parsed != null) {
      engine.updateInput(node, key, parsed);
    }
  }

  static const _expressionOption = 'ƒ(x) …';

  /// The other tabs as subquery choices: stored reference and name.
  List<(String, String)> _otherTabs(WorkspaceController engine) => [
    for (final (id, name)
        in engine.otherTabs?.call() ?? const <(String, String)>[])
      (examQueryReference(id, name), name),
  ];

  /// `⟨Query 2⟩` for a stored subquery reference.
  String _queryLabel(String reference) =>
      '⟨${reference.split(':').skip(2).join(':')}⟩';

  Future<String?> _buildExpression(
    BuildContext context,
    BlockNode node,
    WorkspaceController engine,
    SqlRuntimeState runtime,
    String localeCode, {
    List<String> separators = const [],
    bool subqueries = false,
  }) {
    final guard = engine.inputGuard!;
    bool isExpression(String source) => guard('column', source) != null;
    return showExamExpressionDialog(
      context: context,
      columns: _availableColumns(node, runtime, engine),
      functions: examFunctions.keys.toList(growable: false),
      localeCode: localeCode,
      contextMenuBuilder: _nodeInputContextMenu,
      separators: separators,
      queries: subqueries ? _otherTabs(engine) : const [],
      isValid: (source) {
        if (source.isEmpty) return false;
        if (separators.contains(',')) {
          return splitSqlProjectionList(source).every(isExpression);
        }
        if (separators.contains('AND')) {
          return splitSqlRange(source, isExpression);
        }
        return isExpression(source);
      },
    );
  }

  Future<void> _editSlot({
    required BuildContext context,
    required String slotKey,
    required String rawToken,
    required Offset anchorGlobal,
    required BlockNode node,
    required WorkspaceController engine,
    required SqlRuntimeState runtime,
    required String localeCode,
  }) async {
    final catalog = _nodeEditorCatalog(context);
    final mappedKey = sqlInputKey(slotKey);
    if (node.type == BlockType.sqlFunction && mappedKey == 'function') {
      await _editSqliteFunctionNode(
        context: context,
        node: node,
        engine: engine,
        localeCode: localeCode,
      );
      return;
    }
    if (mappedKey == 'columns') {
      final linkedSource = engine.columnSourceForNode(node.id);
      final joined = _joinedSelectOptions(node, runtime);
      final selectedTable = linkedSource == null
          ? '${node.inputs['table'] ?? engine.contextTableForNode(node.id) ?? ''}'
          : engine.contextTableForNode(node.id) ?? '';
      final picked = await _pickColumnsDialog(
        context: context,
        columns: joined?.columns ?? _availableColumns(node, runtime, engine),
        baseColumnReferences: joined?.baseReferences ?? const {},
        currentValue: '${node.inputs[mappedKey] ?? '*'}',
        selectedTable: selectedTable,
        hasJoins: joined != null,
        localeCode: localeCode,
        aggregates: engine.inputGuard != null,
        buildExpression: engine.inputGuard == null
            ? null
            : () =>
                  _buildExpression(context, node, engine, runtime, localeCode),
        distinct: '${node.inputs['distinct'] ?? ''}' == 'true',
        onDistinct: engine.inputGuard == null
            ? null
            : (distinct) =>
                  engine.updateInput(node, 'distinct', distinct ? 'true' : ''),
      );
      if (picked != null) {
        engine.updateInput(node, mappedKey, picked);
      }
      return;
    }
    final options = _inlineOptionsForToken(
      rawToken: rawToken,
      mappedKey: mappedKey,
      node: node,
      runtime: runtime,
      engine: engine,
      localeCode: localeCode,
    );
    if (_isDropdownToken(rawToken, mappedKey)) {
      final picked = await _pickInlineOptionOverlay(
        context: context,
        nodeId: node.id,
        options: options,
        anchorGlobal: anchorGlobal,
        localeCode: localeCode,
        header: _inlineOptionHeader(
          mappedKey: mappedKey,
          node: node,
          engine: engine,
          localeCode: localeCode,
        ),
      );
      if (picked == _expressionOption && context.mounted) {
        final built = await _buildExpression(
          context,
          node,
          engine,
          runtime,
          localeCode,
        );
        if (built != null) {
          engine.updateInput(node, mappedKey, built);
        }
        return;
      }
      if (picked != null) {
        if (mappedKey == 'open' || mappedKey == 'close') {
          engine.updateInput(node, mappedKey, picked == '·' ? '' : picked);
        } else if (mappedKey == 'columns') {
          final current = '${node.inputs[mappedKey] ?? ''}';
          if (picked.startsWith('__REMOVE__:')) {
            final column = picked.substring('__REMOVE__:'.length);
            final reduced = _removeSelectedColumn(current, column);
            engine.updateInput(node, mappedKey, reduced);
          } else {
            final merged = _mergeSelectedColumns(current, picked);
            engine.updateInput(node, mappedKey, merged);
          }
        } else {
          engine.updateInput(
            node,
            mappedKey,
            _normalizeInputValue(mappedKey, picked),
          );
        }
      }
      return;
    }

    final controller = TextEditingController(
      text: '${node.inputs[mappedKey] ?? ''}',
    );
    final multiline =
        mappedKey == 'on' ||
        mappedKey == 'definition' ||
        mappedKey == 'values' ||
        mappedKey == 'sql' ||
        mappedKey == 'body' ||
        mappedKey == 'assignments' ||
        mappedKey == 'statement';
    final parsed = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        content: TextField(
          contextMenuBuilder: _nodeInputContextMenu,
          controller: controller,
          keyboardType: multiline ? TextInputType.multiline : null,
          minLines: multiline ? 4 : 1,
          maxLines: multiline ? 14 : 1,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(catalog.text('common.cancel')),
          ),
          FilledButton(
            key: mappedKey == 'table_alias'
                ? const ValueKey<String>('table-alias-submit')
                : null,
            onPressed: () => Navigator.pop(context, controller.text),
            style: _nodeQlFilledButtonCornerStyle(context),
            child: Text(catalog.text('common.ok')),
          ),
        ],
      ),
    );
    if (parsed != null) {
      final previous = _tableQualifier(node);
      engine.updateInput(
        node,
        mappedKey,
        _normalizeInputValue(mappedKey, parsed),
      );
      if (mappedKey == 'table_alias' && engine.inputGuard != null) {
        _renameQualifier(node, engine, previous, _tableQualifier(node));
      }
    }
  }

  /// The name the columns of a SELECT or JOIN table are qualified with.
  String _tableQualifier(BlockNode node) {
    final alias = '${node.inputs['table_alias'] ?? ''}'.trim();
    return alias.isNotEmpty ? alias : '${node.inputs['table'] ?? ''}'.trim();
  }

  /// Columns picked before an alias was set follow the new name.
  void _renameQualifier(
    BlockNode node,
    WorkspaceController engine,
    String from,
    String to,
  ) {
    if (from.isEmpty || to.isEmpty || from == to) return;
    final reference = RegExp(
      '(?<![\\w."\'])${RegExp.escape(from)}\\.',
      unicode: true,
    );
    final query = _queryOf(node, engine);
    for (BlockNode? next = query; next != null; next = next.next) {
      if (next != query && next.type == BlockType.sqlSelect) break;
      for (final key in const [
        'columns',
        'column',
        'expr',
        'left_column',
        'right_column',
      ]) {
        final value = next.inputs[key];
        if (value is! String || !value.contains(reference)) continue;
        engine.updateInput(next, key, value.replaceAll(reference, '$to.'));
      }
    }
  }

  Future<void> _editSqliteFunctionNode({
    required BuildContext context,
    required BlockNode node,
    required WorkspaceController engine,
    required String localeCode,
  }) async {
    final result = await _showSqliteFunctionDialog(
      context: context,
      functionNode: node,
      localeCode: localeCode,
    );
    if (result == null) return;
    engine.updateSqliteFunction(
      node,
      function: result.function,
      arguments: result.arguments,
    );
  }

  Future<_SqliteFunctionEditResult?> _showSqliteFunctionDialog({
    required BuildContext context,
    required BlockNode functionNode,
    required String localeCode,
  }) async {
    final current =
        sqliteFunctionByName('${functionNode.inputs['function'] ?? ''}') ??
        sqliteFunctionCatalog.firstWhere((item) => item.name == 'datetime');
    var selectedName = current.name;
    final args = functionNode.inputs['args'] is List
        ? List<String>.from(
            (functionNode.inputs['args'] as List).map((value) => '$value'),
          )
        : List<String>.from(current.templateArguments);
    final argsController = TextEditingController(text: args.join(', '));
    final result = await showDialog<_SqliteFunctionEditResult>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final signature = sqliteFunctionByName(selectedName)!;
          return AlertDialog(
            title: Text(
              localeCode == 'de' ? 'SQLite-Funktion' : 'SQLite function',
            ),
            content: SizedBox(
              width: 430,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedName,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: localeCode == 'de' ? 'Funktion' : 'Function',
                    ),
                    items: sqliteFunctionCatalog
                        .map(
                          (item) => DropdownMenuItem<String>(
                            value: item.name,
                            child: Text(
                              '${item.name}${item.versionOrBuildDependent ? ' • optional' : ''}',
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (value) {
                      if (value == null) return;
                      final next = sqliteFunctionByName(value)!;
                      setDialogState(() {
                        selectedName = value;
                        argsController.text = next.templateArguments.join(', ');
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    contextMenuBuilder: _nodeInputContextMenu,
                    controller: argsController,
                    decoration: InputDecoration(
                      labelText: localeCode == 'de'
                          ? 'Argumente (durch Komma)'
                          : 'Arguments (comma separated)',
                      helperText: signature.argumentHints.isEmpty
                          ? (localeCode == 'de'
                                ? 'Keine Argumente'
                                : 'No arguments')
                          : signature.argumentHints.join(', '),
                    ),
                  ),
                  if (signature.versionOrBuildDependent) ...[
                    const SizedBox(height: 8),
                    Text(
                      localeCode == 'de'
                          ? 'Diese Funktion ist je nach SQLite-Version oder Build möglicherweise nicht verfügbar.'
                          : 'This function can depend on the SQLite version or build.',
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  translationCatalogOf(dialogContext).text('common.cancel'),
                ),
              ),
              FilledButton(
                key: const ValueKey<String>('sqlite-function-submit'),
                onPressed: () => Navigator.of(dialogContext).pop(
                  _SqliteFunctionEditResult(
                    function: selectedName,
                    arguments: argsController.text
                        .split(',')
                        .map((value) => value.trim())
                        .where((value) => value.isNotEmpty)
                        .toList(growable: false),
                  ),
                ),
                style: _nodeQlFilledButtonCornerStyle(dialogContext),
                child: Text(
                  translationCatalogOf(dialogContext).text('common.ok'),
                ),
              ),
            ],
          );
        },
      ),
    );
    argsController.dispose();
    return result;
  }

  bool _isDropdownToken(String rawToken, String mappedKey) {
    final dropdownRaw = <String>{
      'table',
      'table_name',
      'column',
      'Spalte',
      'column_name',
      'Spaltenname',
      'where_column',
      'Filter_Spalte',
      'left_column',
      'linke_Spalte',
      'right_column',
      'rechte_Spalte',
      'condition_column',
      'Bedingungs_Spalte',
      'columns',
      'Spalten',
      'aggregate',
      'operator',
      'JOIN_TYPE',
      'datatype',
      'ASC|DESC',
      'aufsteigend|absteigend',
      'ascending|descending',
      'privilege',
      'select_mode',
      'set_mode',
      'negation',
      'if_not_exists',
      'if_exists',
      'unique',
      'temporary',
      'recursive',
      'behavior',
      'action',
      'timing',
      'event',
      'module',
      'pragma',
      'pragma_value',
      'explain_mode',
      'alter_action',
      'open',
      'close',
      'query_tab',
    };
    final dropdownMapped = <String>{
      'table',
      'column',
      'Spalte',
      'column_name',
      'Spaltenname',
      'where_column',
      'Filter_Spalte',
      'left_column',
      'linke_Spalte',
      'right_column',
      'rechte_Spalte',
      'condition_column',
      'Bedingungs_Spalte',
      'columns',
      'Spalten',
      'aggregate',
      'operator',
      'join_type',
      'datatype',
      'order',
      'privilege',
      'select_mode',
      'set_mode',
      'negation',
      'if_not_exists',
      'if_exists',
      'unique',
      'temporary',
      'recursive',
      'behavior',
      'action',
      'timing',
      'event',
      'module',
      'pragma',
      'mode',
      'alter_action',
    };
    return dropdownRaw.contains(rawToken) || dropdownMapped.contains(mappedKey);
  }

  List<String> _inlineOptionsForToken({
    required String rawToken,
    required String mappedKey,
    required BlockNode node,
    required SqlRuntimeState runtime,
    required WorkspaceController engine,
    required String localeCode,
  }) {
    if ((mappedKey == 'table' || rawToken == 'table_name') &&
        runtime.schemas.isNotEmpty) {
      return runtime.schemas.map((s) => s.name).toList(growable: false);
    }

    if (mappedKey == 'columns' ||
        mappedKey == 'column' ||
        mappedKey == 'column_name' ||
        mappedKey == 'where_column' ||
        mappedKey == 'left_column' ||
        mappedKey == 'right_column' ||
        mappedKey == 'condition_column') {
      final cols = _availableColumnsForKey(node, mappedKey, runtime, engine);
      if (mappedKey == 'columns') {
        final currentRaw = '${node.inputs['columns'] ?? '*'}';
        final selected = _selectedColumns(currentRaw);
        final options = <String>['*', ...cols];
        for (final s in selected) {
          options.add('__REMOVE__:$s');
        }
        return options;
      }
      // A slot can display a useful default (such as `id`) before a schema is
      // attached. Keep that current value selectable as well: otherwise the
      // dropdown only contains `*`, so reopening the displayed `id` leaves a
      // modal overlay in front of all following slots with no matching choice.
      final current = '${node.inputs[mappedKey] ?? ''}'.trim();
      final options = <String>[
        if (current.isNotEmpty) current,
        '*',
        ...cols,
        if (node.type == BlockType.sqlOrderBy && engine.inputGuard != null)
          ...examSelectAliases(engine.allBlocks()),
        if (engine.inputGuard != null && !isJoinType(node.type))
          _expressionOption,
      ];
      return _distinctInlineOptions(
        isJoinType(node.type)
            ? options.where((value) => value != '*')
            : options,
      );
    }

    if (mappedKey == 'join_type') {
      return const <String>[
        'INNER',
        'LEFT',
        'RIGHT',
        'FULL',
        'CROSS',
        'NATURAL',
        'SELF',
      ];
    }

    if (mappedKey == 'aggregate') {
      return const <String>['COUNT', 'SUM', 'AVG', 'MIN', 'MAX'];
    }

    if (mappedKey == 'operator') {
      if (isJoinType(node.type)) {
        return const ['=', '!=', '<>', '>', '>=', '<', '<='];
      }
      return <String>[
        '=',
        '!=',
        '<>',
        '>',
        '>=',
        '<',
        '<=',
        'LIKE',
        'NOT LIKE',
        'IN',
        'NOT IN',
        'BETWEEN',
        'NOT BETWEEN',
        'IS NULL',
        'IS NOT NULL',
        if (engine.inputGuard != null) ...const ['EXISTS', 'NOT EXISTS'],
      ];
    }

    if (mappedKey == 'query_tab') {
      return [for (final (reference, _) in _otherTabs(engine)) reference];
    }

    if (mappedKey == 'open') {
      return const <String>['·', '(', '((', 'NOT', 'NOT (', 'NOT (('];
    }

    if (mappedKey == 'close') {
      return const <String>['·', ')', '))'];
    }

    if (mappedKey == 'select_mode') {
      return const <String>['ALL', 'DISTINCT'];
    }

    if (mappedKey == 'set_mode') {
      return const <String>['NONE', 'ALL'];
    }

    if (mappedKey == 'behavior') {
      return const <String>['DEFERRED', 'IMMEDIATE', 'EXCLUSIVE'];
    }

    if (mappedKey == 'action') {
      return const <String>['DO UPDATE', 'DO NOTHING'];
    }

    if (mappedKey == 'alter_action') {
      return const <String>[
        'ADD COLUMN',
        'RENAME COLUMN',
        'DROP COLUMN',
        'RENAME TO',
      ];
    }

    if (mappedKey == 'timing') {
      return const <String>['BEFORE', 'AFTER', 'INSTEAD OF'];
    }

    if (mappedKey == 'event') {
      return const <String>['INSERT', 'UPDATE', 'DELETE'];
    }

    if (mappedKey == 'module') {
      return const <String>['FTS5', 'RTREE'];
    }

    if (mappedKey == 'pragma') {
      return const <String>[
        'foreign_keys',
        'table_info',
        'database_list',
        'journal_mode',
      ];
    }

    if (node.type == BlockType.sqlPragma && mappedKey == 'value') {
      return switch ('${node.inputs['pragma'] ?? 'foreign_keys'}') {
        'foreign_keys' => const <String>['ON', 'OFF'],
        'table_info' =>
          runtime.schemas.map((schema) => schema.name).toList(growable: false),
        'journal_mode' => const <String>[
          'DELETE',
          'TRUNCATE',
          'PERSIST',
          'MEMORY',
          'WAL',
          'OFF',
        ],
        _ => const <String>['NONE'],
      };
    }

    if (mappedKey == 'mode') {
      return const <String>['EXPLAIN QUERY PLAN', 'EXPLAIN'];
    }

    if (mappedKey == 'negation') {
      return const <String>['NONE', 'NOT'];
    }

    if (mappedKey == 'if_not_exists') {
      return const <String>['NONE', 'IF NOT EXISTS'];
    }

    if (mappedKey == 'if_exists') {
      return const <String>['NONE', 'IF EXISTS'];
    }

    if (mappedKey == 'unique') {
      return const <String>['NONE', 'UNIQUE'];
    }

    if (mappedKey == 'datatype') {
      return const <String>[
        'TEXT',
        'INTEGER',
        'REAL',
        'BLOB',
        'NUMERIC',
        'BOOLEAN',
        'DATE',
        'DATETIME',
      ];
    }

    if (mappedKey == 'order') {
      return const <String>['ASC', 'DESC'];
    }

    if (mappedKey == 'privilege') {
      return const <String>['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'ALL'];
    }

    return const <String>[];
  }

  List<String> _distinctInlineOptions(Iterable<String> values) {
    final seen = <String>{};
    return values
        .where((value) => value.isNotEmpty && seen.add(value.toLowerCase()))
        .toList(growable: false);
  }

  String? _inlineOptionHeader({
    required String mappedKey,
    required BlockNode node,
    required WorkspaceController engine,
    required String localeCode,
  }) {
    final strings = joinStrings(localeCode);
    if (mappedKey == 'left_column') {
      final table = engine.sourceTablesBeforeNode(node.id).join(' + ');
      return '${strings.joinExistingData}: $table';
    }
    if (mappedKey == 'right_column') {
      final table = '${node.inputs['table'] ?? ''}'.trim();
      return '${strings.joinNewTable}: $table';
    }
    return null;
  }

  List<String> _availableColumns(
    BlockNode node,
    SqlRuntimeState runtime,
    WorkspaceController engine,
  ) {
    // Exam answers cannot be typed, so every clause of a joined query has to
    // list the columns of all its tables.
    final query = engine.inputGuard == null ? node : _queryOf(node, engine);
    final joined = _joinedSelectOptions(query, runtime);
    if (joined != null) return joined.columns;
    final linkedSource = engine.columnSourceForNode(node.id);
    if (linkedSource != null) {
      final linkedColumns = engine.outputColumnsForNode(linkedSource.id);
      if (linkedColumns.isNotEmpty) return linkedColumns;
      return _qualifiedColumnsForTable(
        runtime,
        engine.contextTableForNode(node.id),
      );
    }
    final configuredTable = '${node.inputs['table'] ?? ''}'.trim();
    final selectedTable = linkedSource == null
        ? (configuredTable.isEmpty || configuredTable == 'table_name'
              ? engine.contextTableForNode(node.id) ?? ''
              : configuredTable)
        : engine.contextTableForNode(node.id) ?? '';
    final schema = runtime.schemas.where((s) => s.name == selectedTable);
    return schema.isEmpty
        ? runtime.schemas
              .expand((s) => s.columns)
              .toSet()
              .toList(growable: false)
        : schema.first.columns;
  }

  /// The SELECT node whose chain contains [node], or [node] itself.
  BlockNode _queryOf(BlockNode node, WorkspaceController engine) {
    var query = node;
    for (final block in engine.allBlocks()) {
      if (block.type != BlockType.sqlSelect) continue;
      // The closest SELECT above wins: UNION adds a second one to a chain.
      for (var next = block.next; next != null; next = next.next) {
        if (next.type == BlockType.sqlSelect) break;
        if (next.id == node.id) query = block;
      }
    }
    return query;
  }

  ({List<String> columns, Map<String, String> baseReferences})?
  _joinedSelectOptions(BlockNode select, SqlRuntimeState runtime) {
    final joins = selectJoinNodes(select).toList(growable: false);
    if (joins.isEmpty) return null;

    final baseReferences = _projectionColumnReferences(
      selectSourceNode(select),
      runtime,
    );
    return (
      columns: <String>{
        ...baseReferences.values,
        for (final join in joins)
          ..._projectionColumnReferences(join, runtime).values,
      }.toList(growable: false),
      baseReferences: baseReferences,
    );
  }

  Map<String, String> _projectionColumnReferences(
    BlockNode source,
    SqlRuntimeState runtime,
  ) {
    final input = '${source.inputs['table'] ?? ''}'.trim();
    final reference = _projectionTablePattern.firstMatch(input);
    if (reference == null) return const {};
    final table = reference.group(1)!;
    final name = switch (table[0]) {
      '"' => table.substring(1, table.length - 1).replaceAll('""', '"'),
      '`' => table.substring(1, table.length - 1).replaceAll('``', '`'),
      '[' => table.substring(1, table.length - 1),
      _ => table,
    };
    final schema = runtime.schemas
        .where((schema) => schema.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (schema == null) return const {};

    final alias = '${source.inputs['table_alias'] ?? ''}'.trim();
    final qualifier = alias.isNotEmpty
        ? _projectionIdentifier(alias)
        : reference.group(2) ??
              (joinTypeForNode(source) == 'SELF' ? 't2' : table);
    return {
      for (final column in schema.columns)
        column.toLowerCase(): '$qualifier.${_projectionIdentifier(column)}',
    };
  }

  static const _sqlIdentifierToken =
      r'(?:"(?:[^"]|"")*"|`(?:[^`]|``)*`|\[[^\]]+\]|[A-Za-z_][A-Za-z0-9_$]*)';
  static final _projectionTablePattern = RegExp(
    '^(?:$_sqlIdentifierToken\\s*\\.\\s*)?($_sqlIdentifierToken)(?:\\s+(?:AS\\s+)?($_sqlIdentifierToken))?\$',
    caseSensitive: false,
  );

  String _projectionIdentifier(String value) =>
      RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(value)
      ? value
      : '"${value.replaceAll('"', '""')}"';

  String _selectSourceWithAlias(BlockNode node, String source) {
    final alias = '${node.inputs['table_alias'] ?? ''}'.trim();
    if (alias.isEmpty || source.trim().isEmpty) return source;
    if (RegExp(r'\s+AS\s+', caseSensitive: false).hasMatch(source)) {
      return source;
    }
    return '$source AS $alias';
  }

  List<String> _availableColumnsForKey(
    BlockNode node,
    String mappedKey,
    SqlRuntimeState runtime,
    WorkspaceController engine,
  ) {
    if (engine.inputGuard != null &&
        isJoinType(node.type) &&
        (mappedKey == 'left_column' || mappedKey == 'right_column')) {
      return <String>{
        for (final table in engine.sourceTablesBeforeNode(node.id))
          ..._qualifiedColumnsForTable(runtime, table),
        if ('${node.inputs['table'] ?? ''}'.trim().isNotEmpty)
          ..._qualifiedColumnsForTable(
            runtime,
            _selectSourceWithAlias(node, '${node.inputs['table']}'),
          ),
      }.toList(growable: false);
    }
    final linkedSource = engine.columnSourceForNode(node.id);
    if (mappedKey != 'right_column' && linkedSource != null) {
      final linkedColumns = engine.outputColumnsForNode(linkedSource.id);
      if (linkedColumns.isNotEmpty) return linkedColumns;
    }
    if (mappedKey == 'left_column') {
      final tables = engine.sourceTablesBeforeNode(node.id);
      if (tables.isEmpty) return const [];
      return tables
          .expand((table) => _qualifiedColumnsForTable(runtime, table))
          .toList(growable: false);
    }
    if (mappedKey == 'right_column') {
      final table = '${node.inputs['table'] ?? ''}'.trim();
      final source = _selectSourceWithAlias(node, table);
      return _qualifiedColumnsForTable(
        runtime,
        joinTypeForNode(node) == 'SELF' &&
                source == table &&
                !table.contains(' ')
            ? '$table AS t2'
            : source,
      );
    }
    return _availableColumns(node, runtime, engine);
  }

  List<String> _qualifiedColumnsForTable(
    SqlRuntimeState runtime,
    String? tableInput,
  ) {
    final table = tableInput?.trim() ?? '';
    if (table.isEmpty || table == 'table_name') {
      return runtime.schemas
          .expand(
            (schema) =>
                schema.columns.map((column) => '${schema.name}.$column'),
          )
          .toSet()
          .toList(growable: false);
    }
    final schemaName = _schemaNameFromTableInput(table);
    final qualifier = _columnQualifierFromTableInput(table);
    final schema = runtime.schemas.where((s) => s.name == schemaName);
    if (schema.isEmpty) {
      return runtime.schemas
          .expand((s) => s.columns.map((column) => '${s.name}.$column'))
          .toSet()
          .toList(growable: false);
    }
    return schema.first.columns
        .map((column) => '$qualifier.$column')
        .toList(growable: false);
  }

  String _schemaNameFromTableInput(String tableInput) {
    final parts = tableInput.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? tableInput.trim() : parts.first;
  }

  String _columnQualifierFromTableInput(String tableInput) {
    final parts = tableInput.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2 && parts[parts.length - 2].toLowerCase() == 'as') {
      return parts.last;
    }
    if (parts.length >= 2) return parts.last;
    return _schemaNameFromTableInput(tableInput);
  }

  Future<String?> _pickColumnsDialog({
    required BuildContext context,
    required List<String> columns,
    required Map<String, String> baseColumnReferences,
    required String currentValue,
    required String selectedTable,
    required bool hasJoins,
    required String localeCode,
    bool aggregates = false,
    Future<String?> Function()? buildExpression,
    bool distinct = false,
    ValueChanged<bool>? onDistinct,
  }) {
    final catalog = _nodeEditorCatalog(context);
    var selectAll = currentValue.trim() == '*';
    var distinctRows = distinct;
    var countRows = false;
    var countRowsAlias = '';
    final aggregated = <String, String>{};
    final selectedColumns = <String>{};
    final aliases = <String, String>{};
    final dateTimeColumns = <String>{};
    for (final projection in _selectedColumns(currentValue)) {
      final parts = _projectionParts(projection);
      var projected = parts.expression;
      String? aggregate;
      if (aggregates) {
        if (projected.toUpperCase() == 'COUNT(*)') {
          countRows = true;
          countRowsAlias = parts.alias;
          continue;
        }
        final call = RegExp(
          '^(${examAggregates.join('|')})\\((.+)\\)\$',
          caseSensitive: false,
        ).firstMatch(projected);
        final inner = call?.group(2)?.trim();
        // Other expressions, such as a second aggregate of the same column,
        // stay whole entries.
        if (call != null &&
            columns.contains(
              baseColumnReferences[inner!.toLowerCase()] ?? inner,
            ) &&
            !selectedColumns.contains(
              baseColumnReferences[inner.toLowerCase()] ?? inner,
            )) {
          aggregate = call.group(1)!.toUpperCase();
          projected = call.group(2)!.trim();
        }
      }
      final dateTimeMatch = RegExp(
        r"^datetime\(\s*(.+?)\s*,\s*'unixepoch'\s*\)$",
        caseSensitive: false,
      ).firstMatch(projected);
      final expression = dateTimeMatch?.group(1)?.trim() ?? projected;
      final column =
          baseColumnReferences[expression.toLowerCase()] ?? expression;
      if (column.isEmpty) continue;
      selectedColumns.add(column);
      aliases[column] = parts.alias;
      if (aggregate != null) aggregated[column] = aggregate;
      if (dateTimeMatch != null) dateTimeColumns.add(column);
    }
    final options = <String>{...columns, ...selectedColumns};

    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            hasJoins
                ? catalog.text('editor.chooseResultColumns')
                : catalog.text('editor.chooseColumn', {'table': selectedTable}),
          ),
          content: SizedBox(
            width: 440,
            height: 400,
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Text(
                    localeCode == 'de'
                        ? 'Wähle Spalten und vergebe bei Bedarf für jede ausgewählte Spalte einen eigenen Alias.'
                        : 'Select columns and, if needed, give every selected column its own alias.',
                  ),
                ),
                CheckboxListTile(
                  key: const ValueKey<String>('select-all-columns'),
                  value: selectAll,
                  secondary: const Icon(Icons.select_all),
                  title: Text(simpleAllColumnsLabel(localeCode)),
                  onChanged: (selected) {
                    setDialogState(() {
                      selectAll = selected == true;
                      if (selectAll) {
                        countRows = false;
                        aggregated.clear();
                        selectedColumns.clear();
                        aliases.clear();
                        dateTimeColumns.clear();
                      }
                    });
                  },
                ),
                if (aggregates) ...[
                  CheckboxListTile(
                    key: const ValueKey<String>('select-count-rows'),
                    value: countRows,
                    secondary: const Icon(Icons.functions_rounded),
                    title: const Text('COUNT(*)'),
                    onChanged: (selected) => setDialogState(() {
                      countRows = selected == true;
                      if (countRows) selectAll = false;
                    }),
                  ),
                  if (countRows)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
                      child: TextFormField(
                        contextMenuBuilder: _nodeInputContextMenu,
                        key: const ValueKey<String>('select-count-rows-alias'),
                        initialValue: countRowsAlias,
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.label_outline_rounded),
                          labelText: 'AS',
                        ),
                        onChanged: (alias) => countRowsAlias = alias.trim(),
                      ),
                    ),
                ],
                if (onDistinct != null)
                  CheckboxListTile(
                    key: const ValueKey<String>('select-distinct'),
                    value: distinctRows,
                    secondary: const Icon(Icons.filter_1_rounded),
                    title: const Text('DISTINCT'),
                    onChanged: (selected) =>
                        setDialogState(() => distinctRows = selected == true),
                  ),
                if (buildExpression != null)
                  ListTile(
                    key: const ValueKey<String>('select-add-expression'),
                    leading: const Icon(Icons.add_rounded),
                    title: Text(
                      localeCode == 'de'
                          ? 'Ausdruck hinzufügen ƒ(x)'
                          : 'Add expression ƒ(x)',
                    ),
                    onTap: () async {
                      final built = await buildExpression();
                      if (built == null || !context.mounted) return;
                      setDialogState(() {
                        selectAll = false;
                        options.add(built);
                        selectedColumns.add(built);
                      });
                    },
                  ),
                if (options.isNotEmpty) const Divider(height: 1),
                for (final column in options)
                  Column(
                    children: [
                      CheckboxListTile(
                        value: selectedColumns.contains(column),
                        title: Text(column),
                        secondary: Icon(
                          aliases[column]?.trim().isNotEmpty == true
                              ? Icons.label_rounded
                              : Icons.label_outline_rounded,
                        ),
                        onChanged: selectAll && !hasJoins
                            ? null
                            : (selected) {
                                setDialogState(() {
                                  if (selected == true) {
                                    selectAll = false;
                                    selectedColumns.add(column);
                                  } else {
                                    selectedColumns.remove(column);
                                    aliases.remove(column);
                                    aggregated.remove(column);
                                    dateTimeColumns.remove(column);
                                  }
                                });
                              },
                      ),
                      if (!selectAll && selectedColumns.contains(column))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
                          child: Column(
                            children: [
                              TextFormField(
                                contextMenuBuilder: _nodeInputContextMenu,
                                key: ValueKey<String>(
                                  'select-column-alias-$column',
                                ),
                                initialValue: aliases[column] ?? '',
                                decoration: InputDecoration(
                                  isDense: true,
                                  prefixIcon: const Icon(
                                    Icons.label_outline_rounded,
                                  ),
                                  labelText: localeCode == 'de'
                                      ? 'Alias für $column (optional)'
                                      : 'Alias for $column (optional)',
                                ),
                                onChanged: (alias) =>
                                    aliases[column] = alias.trim(),
                              ),
                              const SizedBox(height: 4),
                              if (aggregates && columns.contains(column))
                                DropdownButton<String>(
                                  key: ValueKey<String>(
                                    'select-column-aggregate-$column',
                                  ),
                                  isExpanded: true,
                                  value: aggregated[column] ?? '',
                                  items: [
                                    for (final name in ['', ...examAggregates])
                                      DropdownMenuItem(
                                        value: name,
                                        child: Text(name.isEmpty ? '—' : name),
                                      ),
                                  ],
                                  onChanged: (name) => setDialogState(() {
                                    if (name == null || name.isEmpty) {
                                      aggregated.remove(column);
                                    } else {
                                      aggregated[column] = name;
                                      dateTimeColumns.remove(column);
                                    }
                                  }),
                                ),
                              if (!aggregates || columns.contains(column))
                                CheckboxListTile(
                                  key: ValueKey<String>(
                                    'select-column-datetime-$column',
                                  ),
                                  contentPadding: EdgeInsets.zero,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  value: dateTimeColumns.contains(column),
                                  title: Text("datetime($column, 'unixepoch')"),
                                  subtitle: Text(
                                    localeCode == 'de'
                                        ? 'Unix-Zeitstempel in Datum und Uhrzeit umwandeln'
                                        : 'Convert a Unix timestamp to date and time',
                                  ),
                                  onChanged: (enabled) {
                                    setDialogState(() {
                                      if (enabled == true) {
                                        aggregated.remove(column);
                                        dateTimeColumns.add(column);
                                      } else {
                                        dateTimeColumns.remove(column);
                                      }
                                    });
                                  },
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                if (options.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(catalog.text('editor.noSchemaOptions')),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(catalog.text('common.cancel')),
            ),
            FilledButton(
              onPressed: selectAll || selectedColumns.isNotEmpty || countRows
                  ? () {
                      onDistinct?.call(distinctRows);
                      Navigator.of(context).pop(
                        selectAll
                            ? '*'
                            : [
                                // Exam answers cannot be retyped, so the order of
                                // ticking decides the column order there.
                                for (final column
                                    in aggregates
                                        ? selectedColumns
                                        : options.where(
                                            selectedColumns.contains,
                                          ))
                                  _projectionWithAlias(
                                    dateTimeColumns.contains(column)
                                        ? "datetime($column, 'unixepoch')"
                                        : aggregated[column] == null
                                        ? column
                                        : '${aggregated[column]}($column)',
                                    aliases[column],
                                  ),
                                if (countRows)
                                  _projectionWithAlias(
                                    'COUNT(*)',
                                    countRowsAlias,
                                  ),
                              ].join(', '),
                      );
                    }
                  : null,
              child: Text(catalog.text('common.ok')),
            ),
          ],
        ),
      ),
    );
  }

  _ProjectionParts _projectionParts(String value) {
    final match = RegExp(
      r'^(.+?)\s+AS\s+(?:"((?:[^"]|"")*)"|([A-Za-z_][A-Za-z0-9_]*))$',
      caseSensitive: false,
    ).firstMatch(value);
    if (match == null) return _ProjectionParts(value.trim(), '');
    return _ProjectionParts(
      match.group(1)!.trim(),
      (match.group(2) ?? match.group(3) ?? '').replaceAll('""', '"'),
    );
  }

  String _projectionWithAlias(String expression, String? rawAlias) {
    final alias = rawAlias?.trim() ?? '';
    if (alias.isEmpty) return expression;
    if (RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(alias)) {
      return '$expression AS $alias';
    }
    return '$expression AS "${alias.replaceAll('"', '""')}"';
  }

  Future<String?> _pickInlineOptionOverlay({
    required BuildContext context,
    required String nodeId,
    required List<String> options,
    required Offset anchorGlobal,
    required String localeCode,
    String? header,
  }) async {
    final catalog = _nodeEditorCatalog(context);
    final exam = _ExamNodePolicy.maybeOf(context);
    final completer = Completer<String?>();
    final textController = TextEditingController();
    OverlayEntry? entry;

    var isClosed = false;
    void close([String? value]) {
      if (isClosed) return;
      isClosed = true;
      final activeEntry = entry;
      entry = null;
      activeEntry?.remove();
      exam?.onInlineOption(null);
      if (!completer.isCompleted) completer.complete(value);
      textController.dispose();
    }

    final maxHeight = MediaQuery.of(context).size.height * 0.4;
    final overlayWidth = options.any(_isJoinOption) ? 340.0 : 240.0;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox;
    final anchor = overlayBox.globalToLocal(anchorGlobal);
    final workbenchColors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final foreground = Theme.of(context).colorScheme.onSurface;
    final container = ProviderScope.containerOf(context, listen: false);
    final openedRevision = container.read(workspaceProvider).revision;
    final themes = exam == null
        ? null
        : InheritedTheme.capture(from: context, to: overlay.context);
    entry = OverlayEntry(
      builder: (ctx) {
        final picker = Stack(
          children: [
            Consumer(
              builder: (context, ref, _) {
                final revision = ref.watch(
                  workspaceProvider.select((state) => state.revision),
                );
                if (revision != openedRevision ||
                    ref
                            .read(workspaceProvider.notifier)
                            .findAnyNodeById(nodeId) ==
                        null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => close());
                }
                return const SizedBox.shrink();
              },
            ),
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => close(),
              ),
            ),
            Positioned(
              left: _clampOverlayLeft(
                context,
                anchor.dx - overlayWidth / 2,
                overlayWidth,
              ),
              top: _clampOverlayTop(context, anchor.dy + 8, maxHeight),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  key: const ValueKey('inline-option-overlay'),
                  width: overlayWidth,
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  decoration: surfaceStyle.surfaceDecoration(
                    color: workbenchColors.panelElevated,
                    borderColor: workbenchColors.border,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (header != null)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: workbenchColors.panel,
                                  border: Border(
                                    bottom: BorderSide(
                                      color: workbenchColors.border,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  header,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: workbenchColors.muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            Flexible(
                              child: options.isEmpty
                                  ? Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          catalog.text(
                                            'editor.noSchemaOptions',
                                          ),
                                          style: TextStyle(
                                            color: workbenchColors.muted,
                                          ),
                                        ),
                                      ),
                                    )
                                  : ListView.builder(
                                      shrinkWrap: true,
                                      itemCount: options.length,
                                      itemBuilder: (_, i) => InkWell(
                                        onTap: () => close(options[i]),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                // Column name (or any non‑remove option)
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        options[i].startsWith(
                                                              '@query:',
                                                            )
                                                            ? _queryLabel(
                                                                options[i],
                                                              )
                                                            : _localizedOptionLabel(
                                                                options[i],
                                                                localeCode,
                                                              ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          color: foreground,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                      if (_localizedOptionSubtitle(
                                                            options[i],
                                                            localeCode,
                                                          )
                                                          case final subtitle?)
                                                        Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                top: 2,
                                                              ),
                                                          child: Text(
                                                            subtitle,
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color:
                                                                  workbenchColors
                                                                      .muted,
                                                              fontSize: 12,
                                                              height: 1.15,
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                // If this is a removal entry, show a small remove‑icon.
                                                if (options[i].startsWith(
                                                  '__REMOVE__:',
                                                ))
                                                  const Icon(
                                                    Icons.remove_circle,
                                                    size: 16,
                                                    color: Colors.redAccent,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      if (exam == null) ...[
                        Divider(height: 1, color: workbenchColors.border),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  contextMenuBuilder: _nodeInputContextMenu,
                                  controller: textController,
                                  style: TextStyle(color: foreground),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: catalog.text(
                                      'editor.customValue',
                                    ),
                                    hintStyle: TextStyle(
                                      color: workbenchColors.muted,
                                    ),
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                onPressed: () =>
                                    close(textController.text.trim()),
                                icon: Icon(Icons.check, color: foreground),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
        return themes == null
            ? picker
            : UncontrolledProviderScope(
                container: container,
                child: themes.wrap(picker),
              );
      },
    );

    overlay.insert(entry!);
    exam?.onInlineOption(() => close());
    return completer.future;
  }

  double _clampOverlayLeft(BuildContext context, double x, double width) {
    final screen = MediaQuery.of(context).size.width;
    return x.clamp(8.0, screen - width - 8.0).toDouble();
  }

  double _clampOverlayTop(BuildContext context, double y, double maxHeight) {
    final screen = MediaQuery.of(context).size.height;
    return y.clamp(8.0, screen - maxHeight - 8.0).toDouble();
  }

  String _localizedOptionLabel(String value, String localeCode) {
    // For removal entries we keep only the column name – the UI will add a remove‑icon.
    if (value.startsWith('__REMOVE__:')) {
      final col = value.substring('__REMOVE__:'.length);
      return col; // UI decides how to render the remove action.
    }
    if (value == '*') {
      return simpleAllColumnsLabel(localeCode);
    }
    if (value == 'ASC' || value == 'DESC') {
      return _localizedOrderLabel(value, localeCode);
    }
    const joins = <String>{
      'INNER',
      'LEFT',
      'RIGHT',
      'FULL',
      'CROSS',
      'NATURAL',
      'SELF',
    };
    if (joins.contains(value)) return _localizedJoinTitle(value, localeCode);
    return value;
  }

  bool _isJoinOption(String value) {
    const joins = <String>{
      'INNER',
      'LEFT',
      'RIGHT',
      'FULL',
      'CROSS',
      'NATURAL',
      'SELF',
    };
    return joins.contains(value);
  }

  String? _localizedOptionSubtitle(String value, String localeCode) {
    if (!_isJoinOption(value)) return null;
    return _localizedJoinSubtitle(value, localeCode);
  }

  String _localizedOrderLabel(String value, String localeCode) {
    final code = _normalizedLocaleCode(localeCode);
    if (value == 'ASC') {
      switch (code) {
        case 'de':
          return 'Aufsteigend';
        case 'es':
          return 'Ascendente';
        case 'fr':
          return 'Croissant';
        case 'it':
          return 'Crescente';
        case 'pt':
          return 'Ascendente';
        case 'tr':
          return 'Artan';
        case 'ja':
          return '昇順';
        case 'ko':
          return '오름차순';
        case 'zh':
          return '升序';
        case 'ar':
          return 'تصاعدي';
        default:
          return 'Ascending';
      }
    }
    switch (code) {
      case 'de':
        return 'Absteigend';
      case 'es':
        return 'Descendente';
      case 'fr':
        return 'Décroissant';
      case 'it':
        return 'Decrescente';
      case 'pt':
        return 'Descendente';
      case 'tr':
        return 'Azalan';
      case 'ja':
        return '降順';
      case 'ko':
        return '내림차순';
      case 'zh':
        return '降序';
      case 'ar':
        return 'تنازلي';
      default:
        return 'Descending';
    }
  }

  String _localizedJoinTitle(String value, String localeCode) {
    return switch (value) {
      'INNER' => 'Inner Join',
      'LEFT' => 'Left Join',
      'RIGHT' => 'Right Join',
      'FULL' => 'Full Join',
      'CROSS' => 'Cross Join',
      'NATURAL' => 'Natural Join',
      'SELF' => 'Self Join',
      _ => value,
    };
  }

  String _localizedJoinSubtitle(String value, String localeCode) {
    final code = _normalizedLocaleCode(localeCode);
    switch (value) {
      case 'INNER':
        return switch (code) {
          'de' => 'Nur Zeilen, die in beiden Tabellen passen.',
          'es' => 'Inner Join (coincidencias en ambas tablas)',
          'fr' => 'Inner Join (lignes présentes dans les deux tables)',
          _ => 'Only rows that match in both tables.',
        };
      case 'LEFT':
        return switch (code) {
          'de' => 'Alle bisherigen Zeilen bleiben, passende neue kommen dazu.',
          'es' => 'Left Join (todas filas izquierdas + coincidencias)',
          'fr' => 'Left Join (toutes lignes gauche + correspondances)',
          _ => 'Keep all previous rows and add matching new rows.',
        };
      case 'RIGHT':
        return switch (code) {
          'de' => 'Alle Zeilen der neuen Tabelle bleiben erhalten.',
          'es' => 'Right Join (todas filas derechas + coincidencias)',
          'fr' => 'Right Join (toutes lignes droite + correspondances)',
          _ => 'Keep all rows from the new table.',
        };
      case 'FULL':
        return switch (code) {
          'de' => 'Alle Zeilen aus beiden Tabellen bleiben erhalten.',
          'es' => 'Full Join (todas las filas de ambas tablas)',
          'fr' => 'Full Join (toutes les lignes des deux tables)',
          _ => 'Keep all rows from both tables.',
        };
      case 'CROSS':
        return switch (code) {
          'de' =>
            'Kombiniert jede Zeile mit jeder Zeile. Sehr viele Ergebnisse möglich.',
          'es' => 'Cross Join (combina cada fila con todas)',
          'fr' => 'Cross Join (chaque ligne combinée avec toutes)',
          _ => 'Combine every row with every row. Can create many results.',
        };
      case 'NATURAL':
        return switch (code) {
          'de' => 'Verbindet automatisch über gleich benannte Spalten.',
          'es' => 'Natural Join (automático por columnas iguales)',
          'fr' => 'Natural Join (automatique par colonnes identiques)',
          _ => 'Automatically joins columns with the same names.',
        };
      case 'SELF':
        return switch (code) {
          'de' => 'Vergleicht eine Tabelle mit sich selbst.',
          'es' => 'Self Join (unir tabla consigo misma)',
          'fr' => 'Self Join (joindre la table à elle-même)',
          _ => 'Compare a table with itself.',
        };
      default:
        return value;
    }
  }

  String _normalizeOrderValue(String input) {
    final v = input.trim().toLowerCase();
    if (v.isEmpty) return 'ASC';
    if (v == 'asc' ||
        v == 'ascending' ||
        v == 'aufsteigend' ||
        v == 'ascendente' ||
        v == 'croissant' ||
        v == 'crescente' ||
        v == 'artan' ||
        v == '昇順' ||
        v == '오름차순' ||
        v == '升序' ||
        v == 'تصاعدي') {
      return 'ASC';
    }
    if (v == 'desc' ||
        v == 'descending' ||
        v == 'absteigend' ||
        v == 'descendente' ||
        v == 'décroissant' ||
        v == 'decrescente' ||
        v == 'azalan' ||
        v == '降順' ||
        v == '내림차순' ||
        v == '降序' ||
        v == 'تنازلي') {
      return 'DESC';
    }
    return input.trim().toUpperCase();
  }

  String _normalizeJoinValue(String input) {
    final normalized = input.trim().toUpperCase();
    const known = <String>{
      'INNER',
      'LEFT',
      'RIGHT',
      'FULL',
      'CROSS',
      'NATURAL',
      'SELF',
    };
    if (known.contains(normalized)) {
      return normalized;
    }
    final v = input.toLowerCase();
    if (v.contains('inner')) {
      return 'INNER';
    }
    if (v.contains('left') || v.contains('links') || v.contains('izquier')) {
      return 'LEFT';
    }
    if (v.contains('right') || v.contains('rechts') || v.contains('derech')) {
      return 'RIGHT';
    }
    if (v.contains('full') || v.contains('voll') || v.contains('complet')) {
      return 'FULL';
    }
    if (v.contains('cross') || v.contains('kreuz')) {
      return 'CROSS';
    }
    if (v.contains('natural') || v.contains('natür') || v.contains('natuer')) {
      return 'NATURAL';
    }
    if (v.contains('self') || v.contains('sich selbst') || v.contains('même')) {
      return 'SELF';
    }
    return normalized;
  }

  String _normalizeAggregateValue(String input) {
    final normalized = input.trim().toUpperCase();
    const known = <String>{'COUNT', 'SUM', 'AVG', 'MIN', 'MAX'};
    return known.contains(normalized) ? normalized : 'COUNT';
  }

  String _normalizeOperatorValue(String input) {
    final normalized = input.trim().toUpperCase();
    const known = <String>{
      '=',
      '!=',
      '<>',
      '>',
      '>=',
      '<',
      '<=',
      'LIKE',
      'NOT LIKE',
      'IN',
      'NOT IN',
      'BETWEEN',
      'NOT BETWEEN',
      'IS NULL',
      'IS NOT NULL',
      'EXISTS',
      'NOT EXISTS',
    };
    if (known.contains(normalized)) return normalized;
    if (normalized == '=>') return '>=';
    if (normalized == '=<') return '<=';
    if (normalized == '==' || normalized == 'IST' || normalized == 'IS') {
      return '=';
    }
    return '=';
  }

  String _normalizeInputValue(String mappedKey, String value) {
    if (mappedKey == 'order') return _normalizeOrderValue(value);
    if (mappedKey == 'join_type') return _normalizeJoinValue(value);
    if (mappedKey == 'operator') return _normalizeOperatorValue(value);
    if (mappedKey == 'aggregate') return _normalizeAggregateValue(value);
    if (mappedKey == 'select_mode') {
      return value.trim().toUpperCase() == 'DISTINCT' ? 'DISTINCT' : 'ALL';
    }
    if (mappedKey == 'set_mode') {
      return value.trim().toUpperCase() == 'ALL' ? 'ALL' : '';
    }
    if (mappedKey == 'negation') {
      return value.trim().toUpperCase() == 'NOT' ? 'NOT' : '';
    }
    if (mappedKey == 'if_not_exists') {
      return value.trim().toUpperCase() == 'IF NOT EXISTS'
          ? 'IF NOT EXISTS'
          : '';
    }
    if (mappedKey == 'if_exists') {
      return value.trim().toUpperCase() == 'IF EXISTS' ? 'IF EXISTS' : '';
    }
    if (mappedKey == 'unique') {
      return value.trim().toUpperCase() == 'UNIQUE' ? 'UNIQUE' : '';
    }
    if (mappedKey == 'temporary') {
      return value.trim().toUpperCase() == 'TEMP' ? 'TEMP' : '';
    }
    if (mappedKey == 'recursive') {
      return value.trim().toUpperCase() == 'RECURSIVE' ? 'RECURSIVE' : '';
    }
    return value;
  }

  String _mergeSelectedColumns(String current, String picked) {
    final next = picked.trim();
    if (next.isEmpty) return current;
    if (next == '*') return '*';

    final existing = current
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != '*')
        .toList(growable: true);

    if (!existing.any((e) => e.toLowerCase() == next.toLowerCase())) {
      existing.add(next);
    }
    return existing.isEmpty ? next : existing.join(', ');
  }

  List<String> _selectedColumns(String source) {
    return splitSqlProjectionList(
      source,
    ).where((e) => e != '*').toList(growable: false);
  }

  String _removeSelectedColumn(String current, String removeColumn) {
    final keep = _selectedColumns(current)
        .where((c) => c.toLowerCase() != removeColumn.toLowerCase())
        .toList(growable: false);
    if (keep.isEmpty) return '*';
    return keep.join(', ');
  }

  String _normalizedLocaleCode(String localeCode) {
    return localeCode.toLowerCase();
  }
}

class _InlineSlotRect {
  const _InlineSlotRect({
    required this.rawKey,
    required this.inputKey,
    required this.display,
    required this.isUnselected,
    required this.reporter,
    required this.rect,
  });

  final String rawKey;
  final String inputKey;
  final String display;
  final bool isUnselected;
  final BlockNode? reporter;
  final Rect rect;
}

class _InlineTextRun {
  const _InlineTextRun({required this.text, required this.offset});

  final String text;
  final Offset offset;
}

class _InlineNodeLayout {
  const _InlineNodeLayout({required this.textRuns, required this.slots});

  final List<_InlineTextRun> textRuns;
  final List<_InlineSlotRect> slots;
}

class _ColumnReporterEditResult {
  const _ColumnReporterEditResult({this.value, this.removeReporter = false});

  final String? value;
  final bool removeReporter;
}

class _ProjectionParts {
  const _ProjectionParts(this.expression, this.alias);

  final String expression;
  final String alias;
}

class _SqliteFunctionEditResult {
  const _SqliteFunctionEditResult({
    required this.function,
    required this.arguments,
  });

  final String function;
  final List<String> arguments;
}

class _NodeDiagnosticBadge extends StatelessWidget {
  const _NodeDiagnosticBadge({required this.diagnostic});

  final _SimpleNodeDiagnostic diagnostic;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${diagnostic.title}\n${diagnostic.message}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF991B1B).withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: const Color(0xFFFCA5A5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.white,
              size: 15,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                diagnostic.message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SqlIdePane extends StatefulWidget {
  const _SqlIdePane({
    required this.controller,
    required this.runtime,
    required this.catalog,
    required this.executing,
    required this.onExecute,
    required this.onCreateNodes,
    required this.onClear,
    required this.onClose,
  });

  final SqlHighlightingController controller;
  final SqlRuntimeState runtime;
  final TranslationCatalog catalog;
  final bool executing;
  final VoidCallback onExecute;
  final VoidCallback onCreateNodes;
  final VoidCallback onClear;
  final VoidCallback onClose;

  @override
  State<_SqlIdePane> createState() => _SqlIdePaneState();
}

class _SqlIdePaneState extends State<_SqlIdePane> {
  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final canExecute =
        widget.runtime.dbPath != null &&
        widget.controller.text.trim().isNotEmpty &&
        !widget.executing;
    return Padding(
      key: const ValueKey<String>('sql-ide-pane'),
      padding: const EdgeInsets.all(NodeQlDesign.space3),
      child: Container(
        decoration: surfaceStyle.surfaceDecoration(
          color: colors.panel,
          borderColor: colors.border,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 68),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    colors.panelElevated,
                    colors.panelElevated.withValues(alpha: 0.72),
                  ],
                ),
                border: Border(bottom: BorderSide(color: colors.border)),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 840;
                  final actions = <Widget>[
                    FilledButton.icon(
                      key: const ValueKey<String>('run-custom-sql'),
                      onPressed: canExecute ? widget.onExecute : null,
                      style: _nodeQlFilledButtonCornerStyle(context),
                      icon: widget.executing
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.play_arrow_rounded, size: 18),
                      label: Text(
                        compact
                            ? widget.catalog.text('runtime.ideRun')
                            : '${widget.catalog.text('runtime.ideRun')}  ⌘↵',
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('create-nodes-from-sql'),
                      onPressed: widget.controller.text.trim().isEmpty
                          ? null
                          : widget.onCreateNodes,
                      icon: const Icon(Icons.account_tree_outlined, size: 18),
                      label: Text(
                        compact
                            ? 'Nodes'
                            : widget.catalog.text('runtime.ideCreateNodes'),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey<String>('clear-custom-sql'),
                      onPressed: widget.controller.text.isEmpty
                          ? null
                          : widget.onClear,
                      tooltip: widget.catalog.text('runtime.ideClear'),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                    IconButton(
                      key: const ValueKey<String>('close-sql-ide'),
                      onPressed: widget.onClose,
                      tooltip: widget.catalog.text('runtime.showNodeWorkspace'),
                      icon: const Icon(Icons.account_tree_outlined),
                    ),
                  ];
                  return Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: surfaceStyle.mediumBorderRadius,
                        ),
                        child: Icon(
                          Icons.terminal_rounded,
                          color: Theme.of(
                            context,
                          ).colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.catalog.text('runtime.ideTitle'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.runtime.dbPath == null
                                  ? widget.catalog.text('runtime.ideNoDatabase')
                                  : '${widget.catalog.text('runtime.ideTablesAvailable', <String, Object?>{'count': widget.runtime.schemas.length})} · ${widget.catalog.text('runtime.ideLocalExecution')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (compact)
                        PopupMenuButton<int>(
                          icon: const Icon(Icons.more_horiz_rounded),
                          onSelected: (value) {
                            if (value == 0) widget.onCreateNodes();
                            if (value == 1) widget.onClear();
                          },
                          itemBuilder: (_) => <PopupMenuEntry<int>>[
                            PopupMenuItem(
                              value: 0,
                              child: Text(
                                widget.catalog.text('runtime.ideCreateNodes'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 1,
                              child: Text(
                                widget.catalog.text('runtime.ideClear'),
                              ),
                            ),
                          ],
                        )
                      else
                        ...actions,
                      if (compact)
                        IconButton(
                          key: const ValueKey<String>('close-sql-ide'),
                          onPressed: widget.onClose,
                          tooltip: widget.catalog.text(
                            'runtime.showNodeWorkspace',
                          ),
                          icon: const Icon(Icons.account_tree_outlined),
                        ),
                    ],
                  );
                },
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final editor = SqlCodeEditor(
                    controller: widget.controller,
                    schemas: widget.runtime.schemas,
                    onChanged: (_) => setState(() {}),
                    onRun: canExecute ? widget.onExecute : null,
                    hintText: widget.catalog.text('runtime.customSqlHint'),
                    localModelLabel: widget.catalog.text(
                      'runtime.localCompletion',
                    ),
                    externalError:
                        widget.runtime.lastSql.trim() ==
                            widget.controller.text.trim()
                        ? widget.runtime.lastMessage
                        : null,
                  );
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: constraints.maxWidth < 840
                        ? editor
                        : Row(
                            children: [
                              Expanded(child: editor),
                              const SizedBox(width: 12),
                              _SqlSchemaRail(
                                schemas: widget.runtime.schemas,
                                catalog: widget.catalog,
                              ),
                            ],
                          ),
                  );
                },
              ),
            ),
            Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: colors.panelElevated,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 15,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      widget.catalog.text('runtime.ideKeyboardHelp'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  _SqlIdeStatusChip(
                    label: widget.runtime.dbPath == null
                        ? widget.catalog.text('runtime.ideNoDatabase')
                        : widget.catalog.text('runtime.ideReady'),
                    active: widget.runtime.dbPath != null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SqlSchemaRail extends StatelessWidget {
  const _SqlSchemaRail({required this.schemas, required this.catalog});

  final List<TableSchema> schemas;
  final TranslationCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    return SizedBox(
      width: 230,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.panelElevated,
          border: Border.all(color: colors.border),
          borderRadius: NodeQlSurfaceStyle.of(context).mediumBorderRadius,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.storage_rounded,
                    size: 17,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      catalog.text('runtime.ideSchema'),
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text(
                    '${schemas.length}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: schemas.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          catalog.text('runtime.ideNoDatabase'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(8),
                      itemCount: schemas.length,
                      itemBuilder: (context, index) {
                        final schema = schemas[index];
                        return Material(
                          type: MaterialType.transparency,
                          child: ExpansionTile(
                            dense: true,
                            leading: const Icon(
                              Icons.table_chart_outlined,
                              size: 17,
                            ),
                            title: Text(
                              schema.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            childrenPadding: const EdgeInsets.only(
                              left: 16,
                              right: 8,
                              bottom: 8,
                            ),
                            children: [
                              for (final column in schema.columns)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      column,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SqlIdeStatusChip extends StatelessWidget {
  const _SqlIdeStatusChip({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? const Color(0xFF22C55E)
        : Theme.of(context).colorScheme.outline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

enum _ResizeAxis { horizontal, vertical }

/// A narrow divider that moves only a lightweight ghost while dragging. The
/// expensive workspace resize happens once, after the pointer is released.
class _ThrottledResizeHandle extends StatefulWidget {
  const _ThrottledResizeHandle({
    required this.value,
    required this.resetValue,
    required this.onChanged,
    required this.axis,
    required this.deltaMultiplier,
    this.minValue,
    this.maxValue,
    this.highRefreshMode = true,
    this.reduceMotion = false,
  });

  final double value;
  final double resetValue;
  final ValueChanged<double> onChanged;
  final _ResizeAxis axis;
  final double deltaMultiplier;
  final double? minValue;
  final double? maxValue;
  final bool highRefreshMode;
  final bool reduceMotion;

  @override
  State<_ThrottledResizeHandle> createState() => _ThrottledResizeHandleState();
}

class _ThrottledResizeHandleState extends State<_ThrottledResizeHandle>
    with SingleTickerProviderStateMixin {
  double? _dragValue;
  double _dragOffset = 0;
  double _settlingOffset = 0;
  bool _hovering = false;
  double _pendingDragDelta = 0;
  bool _dragFrameScheduled = false;
  OverlayEntry? _ghostOverlay;
  Offset _overlayOrigin = Offset.zero;
  Size _overlayHandleSize = Size.zero;
  late final AnimationController _releaseController;

  @override
  void initState() {
    super.initState();
    _releaseController =
        AnimationController(vsync: this, duration: _releaseDuration)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed && mounted) {
              _removeGhostOverlay();
              setState(() => _settlingOffset = 0);
            }
          });
  }

  @override
  void didUpdateWidget(covariant _ThrottledResizeHandle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highRefreshMode != widget.highRefreshMode ||
        oldWidget.reduceMotion != widget.reduceMotion) {
      _releaseController.duration = _releaseDuration;
    }
  }

  Duration get _releaseDuration => Duration(
    milliseconds: widget.reduceMotion
        ? 0
        : (widget.highRefreshMode ? 240 : 300),
  );

  @override
  void dispose() {
    _removeGhostOverlay();
    _releaseController.dispose();
    super.dispose();
  }

  void _showGhostOverlay() {
    _removeGhostOverlay();
    final renderBox = context.findRenderObject();
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject();
    if (renderBox is! RenderBox || overlayBox is! RenderBox) return;
    _overlayOrigin = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    _overlayHandleSize = renderBox.size;
    _ghostOverlay = OverlayEntry(
      builder: (overlayContext) => AnimatedBuilder(
        animation: _releaseController,
        builder: (overlayContext, _) {
          final isDragging = _dragValue != null;
          final releaseProgress = Curves.easeOutCubic.transform(
            _releaseController.value,
          );
          return _ResizeGhostOverlay(
            origin: _overlayOrigin,
            handleSize: _overlayHandleSize,
            axis: widget.axis,
            offset: isDragging ? _dragOffset : _settlingOffset,
            opacity: isDragging ? 1 : 1 - releaseProgress,
            label: isDragging
                ? (widget.axis == _ResizeAxis.horizontal
                      ? '${_dragValue!.round()} px'
                      : '${(_dragValue! * 100).round()}%')
                : null,
          );
        },
      ),
    );
    overlay.insert(_ghostOverlay!);
  }

  void _removeGhostOverlay() {
    _ghostOverlay?.remove();
    _ghostOverlay = null;
  }

  void _startDrag() {
    _releaseController.stop();
    setState(() {
      _dragValue = widget.value;
      _dragOffset = 0;
      _settlingOffset = 0;
      _pendingDragDelta = 0;
    });
    if (!widget.reduceMotion) _showGhostOverlay();
  }

  void _updateDrag(double delta) {
    if (!widget.highRefreshMode) {
      _applyDragDelta(delta);
      return;
    }
    _pendingDragDelta += delta;
    if (_dragFrameScheduled) return;
    _dragFrameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _dragFrameScheduled = false;
      if (!mounted || _dragValue == null) return;
      final pending = _pendingDragDelta;
      _pendingDragDelta = 0;
      _applyDragDelta(pending);
    });
  }

  void _applyDragDelta(double delta) {
    final current = _dragValue ?? widget.value;
    final proposed = current + delta * widget.deltaMultiplier;
    final value = proposed
        .clamp(
          widget.minValue ?? double.negativeInfinity,
          widget.maxValue ?? double.infinity,
        )
        .toDouble();
    final appliedPhysicalDelta = widget.deltaMultiplier == 0
        ? 0.0
        : (value - current) / widget.deltaMultiplier;
    setState(() {
      _dragValue = value;
      _dragOffset += appliedPhysicalDelta;
    });
    _ghostOverlay?.markNeedsBuild();
  }

  void _endDrag() {
    if (_pendingDragDelta != 0) {
      final pending = _pendingDragDelta;
      _pendingDragDelta = 0;
      _applyDragDelta(pending);
    }
    final targetValue = _dragValue;
    setState(() {
      _dragValue = null;
      _settlingOffset = _dragOffset;
      _dragOffset = 0;
    });
    if (targetValue != null) widget.onChanged(targetValue);
    if (widget.reduceMotion) {
      _removeGhostOverlay();
      setState(() => _settlingOffset = 0);
      return;
    }
    _ghostOverlay?.markNeedsBuild();
    _releaseController.forward(from: 0);
  }

  void _cancelDrag() {
    _releaseController.stop();
    _removeGhostOverlay();
    setState(() {
      _dragValue = null;
      _dragOffset = 0;
      _settlingOffset = 0;
      _pendingDragDelta = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = switch (widget.axis) {
      _ResizeAxis.horizontal => true,
      _ResizeAxis.vertical => false,
    };
    final colors = NodeQlWorkbenchColors.of(context);
    final settling = !widget.reduceMotion && _settlingOffset != 0;
    final active = _hovering || _dragValue != null || settling;
    final accent = Theme.of(context).colorScheme.primary;
    final isDragging = _dragValue != null;
    return MouseRegion(
      cursor: horizontal
          ? SystemMouseCursors.resizeLeftRight
          : SystemMouseCursors.resizeUpDown,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => widget.onChanged(widget.resetValue),
        onHorizontalDragStart: horizontal ? (_) => _startDrag() : null,
        onHorizontalDragUpdate: horizontal
            ? (details) => _updateDrag(details.delta.dx)
            : null,
        onHorizontalDragEnd: horizontal ? (_) => _endDrag() : null,
        onHorizontalDragCancel: horizontal ? _cancelDrag : null,
        onVerticalDragStart: horizontal ? null : (_) => _startDrag(),
        onVerticalDragUpdate: horizontal
            ? null
            : (details) => _updateDrag(details.delta.dy),
        onVerticalDragEnd: horizontal ? null : (_) => _endDrag(),
        onVerticalDragCancel: horizontal ? null : _cancelDrag,
        child: RepaintBoundary(
          child: SizedBox(
            width: horizontal ? 6 : double.infinity,
            height: horizontal ? double.infinity : 6,
            child: AnimatedContainer(
              duration: widget.reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              color: active
                  ? accent.withValues(alpha: .10)
                  : Colors.transparent,
              child: AnimatedBuilder(
                animation: _releaseController,
                builder: (context, _) {
                  final releaseProgress = Curves.easeOutCubic.transform(
                    _releaseController.value,
                  );
                  final offset = widget.reduceMotion
                      ? 0.0
                      : (isDragging
                            ? _dragOffset
                            : _settlingOffset * (1 - releaseProgress));
                  final ghostOpacity = widget.reduceMotion
                      ? 0.0
                      : (isDragging ? 1.0 : 1 - releaseProgress);
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (!widget.reduceMotion && offset.abs() > 1)
                        Positioned(
                          left: horizontal ? math.min(3.0, 3.0 + offset) : 0,
                          right: horizontal ? null : 0,
                          top: horizontal ? 0 : math.min(3.0, 3.0 + offset),
                          bottom: horizontal ? 0 : null,
                          width: horizontal ? offset.abs() : null,
                          height: horizontal ? null : offset.abs(),
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: ghostOpacity,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: horizontal
                                        ? Alignment.centerLeft
                                        : Alignment.topCenter,
                                    end: horizontal
                                        ? Alignment.centerRight
                                        : Alignment.bottomCenter,
                                    colors: offset >= 0
                                        ? <Color>[
                                            accent.withValues(alpha: .05),
                                            accent.withValues(alpha: .18),
                                          ]
                                        : <Color>[
                                            accent.withValues(alpha: .18),
                                            accent.withValues(alpha: .05),
                                          ],
                                  ),
                                  border: Border.all(
                                    color: accent.withValues(alpha: .22),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Center(
                        child: Transform.translate(
                          offset: horizontal
                              ? Offset(offset, 0)
                              : Offset(0, offset),
                          child: Opacity(
                            opacity: isDragging
                                ? 1
                                : 1 - (releaseProgress * .35),
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                AnimatedContainer(
                                  duration: widget.reduceMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 130),
                                  curve: Curves.easeOutCubic,
                                  width: horizontal
                                      ? (active ? 3 : 1)
                                      : (active ? 42 : 26),
                                  height: horizontal
                                      ? (active ? 56 : 26)
                                      : (active ? 3 : 1),
                                  decoration: BoxDecoration(
                                    color: active ? accent : colors.border,
                                    borderRadius: BorderRadius.circular(999),
                                    boxShadow: active
                                        ? <BoxShadow>[
                                            BoxShadow(
                                              color: accent.withValues(
                                                alpha: .48,
                                              ),
                                              blurRadius: 14,
                                              spreadRadius: 1,
                                            ),
                                          ]
                                        : const <BoxShadow>[],
                                  ),
                                ),
                                if (isDragging && !widget.reduceMotion)
                                  Positioned(
                                    left: horizontal ? 10 : null,
                                    top: horizontal ? null : 10,
                                    child: _ResizeGhostBadge(
                                      label: horizontal
                                          ? '${_dragValue!.round()} px'
                                          : '${(_dragValue! * 100).round()}%',
                                      horizontal: horizontal,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResizeGhostBadge extends StatelessWidget {
  const _ResizeGhostBadge({required this.label, required this.horizontal});

  final String label;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Transform.translate(
      offset: horizontal ? const Offset(0, -1) : const Offset(-1, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.panelElevated.withValues(alpha: .96),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: accent.withValues(alpha: .72)),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: .34),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
            BoxShadow(color: accent.withValues(alpha: .22), blurRadius: 12),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: .2,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }
}

class _ResizeGhostOverlay extends StatelessWidget {
  const _ResizeGhostOverlay({
    required this.origin,
    required this.handleSize,
    required this.axis,
    required this.offset,
    required this.opacity,
    required this.label,
  });

  final Offset origin;
  final Size handleSize;
  final _ResizeAxis axis;
  final double offset;
  final double opacity;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final horizontal = switch (axis) {
      _ResizeAxis.horizontal => true,
      _ResizeAxis.vertical => false,
    };
    final accent = Theme.of(context).colorScheme.primary;
    final originEdge = horizontal
        ? origin.dx + handleSize.width / 2
        : origin.dy + handleSize.height / 2;
    final targetEdge = originEdge + offset;
    final areaStart = math.min(originEdge, targetEdge);
    final areaExtent = offset.abs();
    final safeOpacity = opacity.clamp(0.0, 1.0).toDouble();

    return IgnorePointer(
      child: Opacity(
        opacity: safeOpacity,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (areaExtent > 1)
              Positioned(
                left: horizontal ? areaStart : origin.dx,
                top: horizontal ? origin.dy : areaStart,
                width: horizontal ? areaExtent : handleSize.width,
                height: horizontal ? handleSize.height : areaExtent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: horizontal
                          ? Alignment.centerLeft
                          : Alignment.topCenter,
                      end: horizontal
                          ? Alignment.centerRight
                          : Alignment.bottomCenter,
                      colors: offset >= 0
                          ? <Color>[
                              accent.withValues(alpha: .06),
                              accent.withValues(alpha: .22),
                            ]
                          : <Color>[
                              accent.withValues(alpha: .22),
                              accent.withValues(alpha: .06),
                            ],
                    ),
                    border: Border.all(color: accent.withValues(alpha: .26)),
                  ),
                ),
              ),
            Positioned(
              left: horizontal ? targetEdge - 1.5 : origin.dx,
              top: horizontal ? origin.dy : targetEdge - 1.5,
              width: horizontal ? 3 : handleSize.width,
              height: horizontal ? handleSize.height : 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: .55),
                      blurRadius: 18,
                      spreadRadius: 2,
                    ),
                  ],
                ),
              ),
            ),
            if (label != null)
              Positioned(
                left: horizontal
                    ? targetEdge + (offset < 0 ? -72 : 10)
                    : origin.dx + handleSize.width / 2 - 28,
                top: horizontal
                    ? origin.dy + handleSize.height / 2 - 14
                    : targetEdge + (offset < 0 ? -38 : 10),
                child: _ResizeGhostBadge(label: label!, horizontal: horizontal),
              ),
          ],
        ),
      ),
    );
  }
}

String _runtimePanelLayoutLabel(
  RuntimePanelLayoutMode mode,
  String localeCode,
) {
  final german = localeCode.toLowerCase().startsWith('de');
  return switch (mode) {
    RuntimePanelLayoutMode.commandBottom =>
      german ? 'Command Output unten' : 'Command output at bottom',
    RuntimePanelLayoutMode.previewBottom =>
      german ? 'Output Preview unten' : 'Output preview at bottom',
    RuntimePanelLayoutMode.rightSplit =>
      german ? 'Seitlich: zwei Reihen' : 'Side panel: two rows',
  };
}

enum _RuntimePanel { command, preview }

/// Keeps the workspace visible beside and above the docked runtime panels.
(double sideWidth, double bottomHeight) _runtimeDockExtents({
  required Size size,
  required WorkbenchLayout layout,
}) {
  final width = math.max(1.0, size.width);
  final height = math.max(1.0, size.height);
  final maxSideWidth = math.max(1.0, width - 240.0);
  final minSideWidth = math.min(260.0, maxSideWidth);
  final sideWidth = layout.runtimeWidth
      .clamp(minSideWidth, math.min(720.0, maxSideWidth))
      .toDouble();
  final bottomHeight = (height * layout.commandOutputFraction)
      .clamp(math.min(180.0, height), height)
      .toDouble();
  return (sideWidth, bottomHeight);
}

class _FloatingRuntimeWindows extends ConsumerStatefulWidget {
  const _FloatingRuntimeWindows({
    required this.sql,
    required this.runtime,
    required this.mode,
    required this.localeCode,
    required this.catalog,
    required this.layout,
    required this.customMode,
    required this.onToggleCustomMode,
    this.showCustomModeToggle = true,
  });

  final String sql;
  final SqlRuntimeState runtime;
  final SqlAbstractionMode mode;
  final String localeCode;
  final TranslationCatalog catalog;
  final WorkbenchLayout layout;
  final bool customMode;
  final VoidCallback onToggleCustomMode;
  final bool showCustomModeToggle;

  @override
  ConsumerState<_FloatingRuntimeWindows> createState() =>
      _FloatingRuntimeWindowsState();
}

class _FloatingRuntimeWindowsState
    extends ConsumerState<_FloatingRuntimeWindows> {
  _RuntimePanel? _draggedPanel;
  Offset? _dragPointer;
  bool _dragFrameScheduled = false;
  double? _pendingRuntimeWidth;
  double? _pendingCommandOutputFraction;
  OverlayEntry? _resizeGhostOverlay;
  Offset _resizeGhostOrigin = Offset.zero;
  Size _resizeGhostHandleSize = Size.zero;
  _ResizeAxis? _resizeGhostAxis;
  double _resizeGhostOffset = 0;
  String? _resizeGhostLabel;

  @override
  void dispose() {
    _removeResizeGhost();
    super.dispose();
  }

  void _startDrag(_RuntimePanel panel, Offset pointer) {
    setState(() {
      _draggedPanel = panel;
      _dragPointer = pointer;
    });
  }

  void _updateDrag(Offset pointer) {
    if (_draggedPanel == null) return;
    _dragPointer = pointer;
    if (_dragFrameScheduled) return;
    _dragFrameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _dragFrameScheduled = false;
      if (mounted && _draggedPanel != null) setState(() {});
    });
  }

  void _endDrag(
    Map<RuntimePanelLayoutMode, (Rect, Rect)> layouts,
    WorkbenchLayoutController controller,
  ) {
    final panel = _draggedPanel;
    final pointer = _dragPointer;
    if (panel != null && pointer != null) {
      final nextMode = _nearestDockMode(panel, pointer, layouts);
      if (nextMode != null) controller.setRuntimePanelLayout(nextMode);
    }
    setState(() {
      _draggedPanel = null;
      _dragPointer = null;
    });
  }

  void _resizeRuntimeWidth({
    required Offset delta,
    required WorkbenchLayout layout,
    required Size bounds,
  }) {
    final maxWidth = math.max(1.0, bounds.width - 240.0);
    final minWidth = math.min(260.0, maxWidth);
    final current = _pendingRuntimeWidth ?? layout.runtimeWidth;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    _pendingRuntimeWidth = (current - delta.dx * direction)
        .clamp(minWidth, math.min(720.0, maxWidth))
        .toDouble();
    _updateResizeGhost(
      physicalDelta: (current - _pendingRuntimeWidth!) * direction,
      label: '${_pendingRuntimeWidth!.round()} px',
    );
  }

  void _resizeVerticalDock({
    required Offset delta,
    required WorkbenchLayout layout,
    required Size bounds,
    required bool stacked,
  }) {
    const gap = 8.0;
    final contentHeight = math.max(1.0, bounds.height);
    final usableHeight = stacked
        ? math.max(1.0, contentHeight - gap)
        : contentHeight;
    final current =
        _pendingCommandOutputFraction ?? layout.commandOutputFraction;
    _pendingCommandOutputFraction =
        (current + (stacked ? delta.dy : -delta.dy) / usableHeight)
            .clamp(.18, .78)
            .toDouble();
    _updateResizeGhost(
      physicalDelta:
          (stacked ? 1 : -1) *
          (_pendingCommandOutputFraction! - current) *
          usableHeight,
      label: '${(_pendingCommandOutputFraction! * 100).round()}%',
    );
  }

  void _startResizeGhost({required Rect rect, required _ResizeAxis axis}) {
    _removeResizeGhost();
    final renderBox = context.findRenderObject();
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject();
    if (renderBox is! RenderBox || overlayBox is! RenderBox) return;

    final localOrigin = axis == _ResizeAxis.horizontal
        ? Offset(
            Directionality.of(context) == TextDirection.rtl
                ? rect.right - 3
                : rect.left,
            rect.top,
          )
        : Offset(rect.left, rect.top);
    _resizeGhostOrigin = renderBox.localToGlobal(
      localOrigin,
      ancestor: overlayBox,
    );
    _resizeGhostHandleSize = axis == _ResizeAxis.horizontal
        ? Size(3, rect.height)
        : Size(rect.width, 3);
    _resizeGhostAxis = axis;
    _resizeGhostOffset = 0;
    _resizeGhostLabel = null;
    _resizeGhostOverlay = OverlayEntry(
      builder: (_) => _ResizeGhostOverlay(
        origin: _resizeGhostOrigin,
        handleSize: _resizeGhostHandleSize,
        axis: _resizeGhostAxis!,
        offset: _resizeGhostOffset,
        opacity: 1,
        label: _resizeGhostLabel,
      ),
    );
    overlay.insert(_resizeGhostOverlay!);
  }

  void _updateResizeGhost({
    required double physicalDelta,
    required String label,
  }) {
    if (_resizeGhostOverlay == null) return;
    _resizeGhostOffset += physicalDelta;
    _resizeGhostLabel = label;
    _resizeGhostOverlay!.markNeedsBuild();
  }

  void _removeResizeGhost() {
    _resizeGhostOverlay?.remove();
    _resizeGhostOverlay = null;
    _resizeGhostAxis = null;
  }

  void _endResize(WorkbenchLayoutController controller) {
    final runtimeWidth = _pendingRuntimeWidth;
    final outputFraction = _pendingCommandOutputFraction;
    _pendingRuntimeWidth = null;
    _pendingCommandOutputFraction = null;
    _removeResizeGhost();
    if (runtimeWidth != null) controller.setRuntimeWidth(runtimeWidth);
    if (outputFraction != null) {
      controller.setCommandOutputFraction(outputFraction);
    }
  }

  RuntimePanelLayoutMode? _nearestDockMode(
    _RuntimePanel panel,
    Offset pointer,
    Map<RuntimePanelLayoutMode, (Rect, Rect)> layouts,
  ) {
    RuntimePanelLayoutMode? bestMode;
    var bestDistance = double.infinity;
    for (final mode in _dropModesFor(panel)) {
      final panels = layouts[mode]!;
      final target = panel == _RuntimePanel.command ? panels.$1 : panels.$2;
      final distance = (target.center - pointer).distance;
      if (target.inflate(72).contains(pointer) && distance < bestDistance) {
        bestMode = mode;
        bestDistance = distance;
      }
    }
    return bestMode;
  }

  Iterable<RuntimePanelLayoutMode> _dropModesFor(_RuntimePanel panel) {
    return switch (panel) {
      _RuntimePanel.command => const [
        RuntimePanelLayoutMode.commandBottom,
        RuntimePanelLayoutMode.rightSplit,
      ],
      _RuntimePanel.preview => const [
        RuntimePanelLayoutMode.previewBottom,
        RuntimePanelLayoutMode.rightSplit,
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(workbenchLayoutProvider.notifier);

    return LayoutBuilder(
      builder: (context, constraints) {
        final layouts = <RuntimePanelLayoutMode, (Rect, Rect)>{
          for (final mode in RuntimePanelLayoutMode.values)
            mode: _panelRects(
              size: constraints.biggest,
              mode: mode,
              layout: widget.layout,
            ),
        };
        final panels = layouts[widget.layout.runtimePanelLayout]!;
        final commandRect = panels.$1;
        final previewRect = panels.$2;
        final activePanel = _draggedPanel;
        final activePointer = _dragPointer;
        final selectedMode = activePanel == null || activePointer == null
            ? null
            : _nearestDockMode(activePanel, activePointer, layouts);
        Offset toLocal(Offset globalPosition) {
          final box = context.findRenderObject()! as RenderBox;
          return box.globalToLocal(globalPosition);
        }

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            _SqlCommandOutputWindow(
              rect: commandRect,
              sql: widget.sql,
              catalog: widget.catalog,
              localeCode: widget.localeCode,
              customMode: widget.customMode,
              showCustomModeToggle: widget.showCustomModeToggle,
              runtimePanelLayout: widget.layout.runtimePanelLayout,
              onRuntimePanelLayoutChanged: controller.setRuntimePanelLayout,
              onToggleCustomMode: widget.onToggleCustomMode,
              onHeaderDragStart: (details) => _startDrag(
                _RuntimePanel.command,
                toLocal(details.globalPosition),
              ),
              onHeaderDragUpdate: (details) =>
                  _updateDrag(toLocal(details.globalPosition)),
              onHeaderDragEnd: () => _endDrag(layouts, controller),
              onTopResizeStart:
                  widget.layout.runtimePanelLayout ==
                      RuntimePanelLayoutMode.commandBottom
                  ? (_) => _startResizeGhost(
                      rect: commandRect,
                      axis: _ResizeAxis.vertical,
                    )
                  : null,
              onTopResizeUpdate:
                  widget.layout.runtimePanelLayout ==
                      RuntimePanelLayoutMode.commandBottom
                  ? (details) => _resizeVerticalDock(
                      delta: details.delta,
                      layout: widget.layout,
                      bounds: constraints.biggest,
                      stacked: false,
                    )
                  : null,
              onTopResizeEnd:
                  widget.layout.runtimePanelLayout ==
                      RuntimePanelLayoutMode.commandBottom
                  ? () => _endResize(controller)
                  : null,
              onLeftResizeUpdate:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.previewBottom
                  ? (details) => _resizeRuntimeWidth(
                      delta: details.delta,
                      layout: widget.layout,
                      bounds: constraints.biggest,
                    )
                  : null,
              onLeftResizeStart:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.previewBottom
                  ? (_) => _startResizeGhost(
                      rect: commandRect,
                      axis: _ResizeAxis.horizontal,
                    )
                  : null,
              onLeftResizeEnd:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.previewBottom
                  ? () => _endResize(controller)
                  : null,
            ),
            _OutputPreviewFloatingWindow(
              rect: previewRect,
              runtime: widget.runtime,
              mode: widget.mode,
              localeCode: widget.localeCode,
              catalog: widget.catalog,
              onHeaderDragStart: (details) => _startDrag(
                _RuntimePanel.preview,
                toLocal(details.globalPosition),
              ),
              onHeaderDragUpdate: (details) =>
                  _updateDrag(toLocal(details.globalPosition)),
              onHeaderDragEnd: () => _endDrag(layouts, controller),
              onTopResizeStart:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.previewBottom
                  ? (_) => _startResizeGhost(
                      rect: previewRect,
                      axis: _ResizeAxis.vertical,
                    )
                  : null,
              onTopResizeUpdate:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.previewBottom
                  ? (details) => _resizeVerticalDock(
                      delta: details.delta,
                      layout: widget.layout,
                      bounds: constraints.biggest,
                      stacked:
                          widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit,
                    )
                  : null,
              onTopResizeEnd:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.previewBottom
                  ? () => _endResize(controller)
                  : null,
              onLeftResizeUpdate:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.commandBottom
                  ? (details) => _resizeRuntimeWidth(
                      delta: details.delta,
                      layout: widget.layout,
                      bounds: constraints.biggest,
                    )
                  : null,
              onLeftResizeStart:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.commandBottom
                  ? (_) => _startResizeGhost(
                      rect: previewRect,
                      axis: _ResizeAxis.horizontal,
                    )
                  : null,
              onLeftResizeEnd:
                  widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.rightSplit ||
                      widget.layout.runtimePanelLayout ==
                          RuntimePanelLayoutMode.commandBottom
                  ? () => _endResize(controller)
                  : null,
            ),
            if (activePanel != null && activePointer != null) ...[
              for (final mode in _dropModesFor(activePanel))
                Positioned.fromRect(
                  rect: activePanel == _RuntimePanel.command
                      ? layouts[mode]!.$1
                      : layouts[mode]!.$2,
                  child: IgnorePointer(
                    child: _RuntimeDockGhost(
                      label: _runtimePanelLayoutLabel(mode, widget.localeCode),
                      highlighted: mode == selectedMode,
                    ),
                  ),
                ),
              Positioned.fromRect(
                rect: _dragGhostRect(
                  pointer: activePointer,
                  source: activePanel == _RuntimePanel.command
                      ? commandRect
                      : previewRect,
                  bounds: constraints.biggest,
                ),
                child: const IgnorePointer(child: _RuntimeDragGhost()),
              ),
            ],
          ],
        );
      },
    );
  }

  (Rect, Rect) _panelRects({
    required Size size,
    required RuntimePanelLayoutMode mode,
    required WorkbenchLayout layout,
  }) {
    const gap = 8.0;
    final width = math.max(1.0, size.width);
    final height = math.max(1.0, size.height);
    const contentTop = 0.0;
    final contentHeight = height;
    final dockExtents = _runtimeDockExtents(size: size, layout: layout);
    final bottomHeight = dockExtents.$2;
    final sideWidth = dockExtents.$1;

    final lowerTop = height - bottomHeight;
    final upperHeight = math.max(1.0, lowerTop - contentTop - gap);
    final upperRight = Rect.fromLTWH(
      width - sideWidth,
      contentTop,
      sideWidth,
      upperHeight,
    );
    final fullBottom = Rect.fromLTWH(0, lowerTop, width, bottomHeight);

    final panels = switch (mode) {
      RuntimePanelLayoutMode.commandBottom => (fullBottom, upperRight),
      RuntimePanelLayoutMode.previewBottom => (upperRight, fullBottom),
      RuntimePanelLayoutMode.rightSplit => () {
        final usableHeight = math.max(1.0, contentHeight - gap);
        final commandHeight = (usableHeight * layout.commandOutputFraction)
            .clamp(usableHeight * .18, usableHeight * .78)
            .toDouble();
        final previewHeight = math.max(1.0, usableHeight - commandHeight);
        return (
          Rect.fromLTWH(
            width - sideWidth,
            contentTop,
            sideWidth,
            commandHeight,
          ),
          Rect.fromLTWH(
            width - sideWidth,
            contentTop + commandHeight + gap,
            sideWidth,
            previewHeight,
          ),
        );
      }(),
    };
    if (Directionality.of(context) != TextDirection.rtl) return panels;
    Rect mirror(Rect rect) =>
        Rect.fromLTWH(width - rect.right, rect.top, rect.width, rect.height);
    return (mirror(panels.$1), mirror(panels.$2));
  }

  Rect _dragGhostRect({
    required Offset pointer,
    required Rect source,
    required Size bounds,
  }) {
    final width = math.min(source.width, bounds.width);
    final height = math.min(source.height, bounds.height);
    final left = (pointer.dx - width / 2)
        .clamp(0.0, math.max(0.0, bounds.width - width))
        .toDouble();
    final top = (pointer.dy - 19)
        .clamp(0.0, math.max(0.0, bounds.height - height))
        .toDouble();
    return Rect.fromLTWH(left, top, width, height);
  }
}

class _RuntimeDockGhost extends StatelessWidget {
  const _RuntimeDockGhost({required this.label, required this.highlighted});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: highlighted ? .22 : .07),
        border: Border.all(
          color: accent.withValues(alpha: highlighted ? .96 : .35),
          width: highlighted ? 2 : 1,
        ),
      ),
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _RuntimeDragGhost extends StatelessWidget {
  const _RuntimeDragGhost();

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Opacity(
      opacity: .48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: accent.withValues(alpha: .18),
          border: Border.all(color: accent, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .28),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
      ),
    );
  }
}

/// The dock edge mirrors the palette's resize affordance: it grows and glows
/// on hover, while the actual resize work remains in the lightweight overlay.
class _RuntimeWindowResizeHandle extends StatefulWidget {
  const _RuntimeWindowResizeHandle({
    required this.axis,
    required this.label,
    this.onStart,
    this.onUpdate,
    this.onEnd,
  });

  final _ResizeAxis axis;
  final String label;
  final GestureDragStartCallback? onStart;
  final GestureDragUpdateCallback? onUpdate;
  final VoidCallback? onEnd;

  @override
  State<_RuntimeWindowResizeHandle> createState() =>
      _RuntimeWindowResizeHandleState();
}

class _RuntimeWindowResizeHandleState
    extends State<_RuntimeWindowResizeHandle> {
  bool _hovering = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.axis == _ResizeAxis.horizontal;
    final active = _hovering || _dragging;
    final accent = Theme.of(context).colorScheme.primary;
    final colors = NodeQlWorkbenchColors.of(context);
    final indicator = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOutCubic,
      width: horizontal ? (active ? 4 : 3) : (active ? 54 : 34),
      height: horizontal ? (active ? 54 : 34) : (active ? 4 : 3),
      decoration: BoxDecoration(
        color: active ? accent : colors.border,
        boxShadow: active
            ? <BoxShadow>[
                BoxShadow(
                  color: accent.withValues(alpha: .5),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
              ]
            : const <BoxShadow>[],
      ),
    );

    return MouseRegion(
      cursor: horizontal
          ? SystemMouseCursors.resizeLeftRight
          : SystemMouseCursors.resizeUpDown,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) {
          setState(() => _dragging = true);
          widget.onStart?.call(details);
        },
        onPanUpdate: widget.onUpdate,
        onPanEnd: (_) {
          setState(() => _dragging = false);
          widget.onEnd?.call();
        },
        onPanCancel: () {
          setState(() => _dragging = false);
          widget.onEnd?.call();
        },
        child: Semantics(
          label: widget.label,
          child: SizedBox(
            width: horizontal ? 8 : double.infinity,
            height: horizontal ? double.infinity : 8,
            child: Align(
              alignment: horizontal
                  ? AlignmentDirectional.centerStart
                  : Alignment.topCenter,
              child: indicator,
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingRuntimeWindow extends StatelessWidget {
  const _FloatingRuntimeWindow({
    super.key,
    required this.rect,
    required this.icon,
    required this.title,
    required this.child,
    this.actions = const <Widget>[],
    this.onHeaderDragStart,
    this.onHeaderDragUpdate,
    this.onHeaderDragEnd,
    this.onHeaderDragCancel,
    this.onTopResizeStart,
    this.onTopResizeUpdate,
    this.onTopResizeEnd,
    this.onLeftResizeStart,
    this.onLeftResizeUpdate,
    this.onLeftResizeEnd,
  });

  final Rect rect;
  final IconData icon;
  final String title;
  final Widget child;
  final List<Widget> actions;
  final GestureDragStartCallback? onHeaderDragStart;
  final GestureDragUpdateCallback? onHeaderDragUpdate;
  final GestureDragEndCallback? onHeaderDragEnd;
  final VoidCallback? onHeaderDragCancel;
  final GestureDragStartCallback? onTopResizeStart;
  final GestureDragUpdateCallback? onTopResizeUpdate;
  final VoidCallback? onTopResizeEnd;
  final GestureDragStartCallback? onLeftResizeStart;
  final GestureDragUpdateCallback? onLeftResizeUpdate;
  final VoidCallback? onLeftResizeEnd;

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final surfaceStyle = NodeQlSurfaceStyle.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Positioned(
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: RepaintBoundary(
        child: Container(
          decoration: surfaceStyle.surfaceDecoration(
            color: colors.panel,
            borderColor: colors.border,
            radius: 0,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Column(
                children: [
                  MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: onHeaderDragStart,
                      onPanUpdate: onHeaderDragUpdate,
                      onPanEnd: onHeaderDragEnd,
                      onPanCancel: onHeaderDragCancel,
                      child: Container(
                        height: 38,
                        padding: const EdgeInsetsDirectional.only(
                          start: 12,
                          end: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.panelElevated,
                          border: Border(
                            bottom: BorderSide(color: colors.border),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(icon, size: 18, color: accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            ...actions,
                            const Icon(Icons.drag_indicator_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: RepaintBoundary(child: child)),
                ],
              ),
              if (onTopResizeUpdate != null)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _RuntimeWindowResizeHandle(
                    axis: _ResizeAxis.vertical,
                    label: 'Fensterhöhe anpassen',
                    onStart: onTopResizeStart,
                    onUpdate: onTopResizeUpdate,
                    onEnd: onTopResizeEnd,
                  ),
                ),
              if (onLeftResizeUpdate != null)
                PositionedDirectional(
                  top: 0,
                  start: 0,
                  bottom: 0,
                  child: _RuntimeWindowResizeHandle(
                    axis: _ResizeAxis.horizontal,
                    label: 'Fensterbreite anpassen',
                    onStart: onLeftResizeStart,
                    onUpdate: onLeftResizeUpdate,
                    onEnd: onLeftResizeEnd,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SqlCommandOutputWindow extends StatefulWidget {
  const _SqlCommandOutputWindow({
    required this.rect,
    required this.sql,
    required this.catalog,
    required this.localeCode,
    required this.customMode,
    required this.showCustomModeToggle,
    required this.runtimePanelLayout,
    required this.onRuntimePanelLayoutChanged,
    required this.onToggleCustomMode,
    required this.onHeaderDragStart,
    required this.onHeaderDragUpdate,
    required this.onHeaderDragEnd,
    this.onTopResizeStart,
    this.onTopResizeUpdate,
    this.onTopResizeEnd,
    this.onLeftResizeStart,
    this.onLeftResizeUpdate,
    this.onLeftResizeEnd,
  });

  final Rect rect;
  final String sql;
  final TranslationCatalog catalog;
  final String localeCode;
  final bool customMode;
  final bool showCustomModeToggle;
  final RuntimePanelLayoutMode runtimePanelLayout;
  final ValueChanged<RuntimePanelLayoutMode> onRuntimePanelLayoutChanged;
  final VoidCallback onToggleCustomMode;
  final GestureDragStartCallback onHeaderDragStart;
  final GestureDragUpdateCallback onHeaderDragUpdate;
  final VoidCallback onHeaderDragEnd;
  final GestureDragStartCallback? onTopResizeStart;
  final GestureDragUpdateCallback? onTopResizeUpdate;
  final VoidCallback? onTopResizeEnd;
  final GestureDragStartCallback? onLeftResizeStart;
  final GestureDragUpdateCallback? onLeftResizeUpdate;
  final VoidCallback? onLeftResizeEnd;

  @override
  State<_SqlCommandOutputWindow> createState() =>
      _SqlCommandOutputWindowState();
}

class _SqlCommandOutputWindowState extends State<_SqlCommandOutputWindow> {
  Future<void> _copySql() async {
    if (widget.sql.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: widget.sql.trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(widget.catalog.text('runtime.copied'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final exam = _ExamNodePolicy.maybeOf(context) != null;
    final commandText = Text(
      widget.sql.isEmpty
          ? widget.catalog.text('runtime.sqlOutput')
          : widget.sql,
      textDirection: widget.sql.isEmpty ? null : TextDirection.ltr,
      style: TextStyle(
        fontFamily: 'monospace',
        color: colors.sqlText,
        height: 1.35,
      ),
    );
    return _FloatingRuntimeWindow(
      key: const ValueKey<String>('sqlite-command-output-window'),
      rect: widget.rect,
      icon: Icons.terminal_rounded,
      title: widget.catalog.text('runtime.sqlCommandOutput'),
      onHeaderDragStart: widget.onHeaderDragStart,
      onHeaderDragUpdate: widget.onHeaderDragUpdate,
      onHeaderDragEnd: (_) => widget.onHeaderDragEnd(),
      onHeaderDragCancel: widget.onHeaderDragEnd,
      onTopResizeStart: widget.onTopResizeStart,
      onTopResizeUpdate: widget.onTopResizeUpdate,
      onTopResizeEnd: widget.onTopResizeEnd,
      onLeftResizeStart: widget.onLeftResizeStart,
      onLeftResizeUpdate: widget.onLeftResizeUpdate,
      onLeftResizeEnd: widget.onLeftResizeEnd,
      actions: [
        if (!exam && widget.showCustomModeToggle)
          IconButton(
            key: const ValueKey<String>('toggle-custom-sql'),
            onPressed: widget.onToggleCustomMode,
            tooltip: widget.catalog.text(
              widget.customMode
                  ? 'runtime.showNodeWorkspace'
                  : 'runtime.customSql',
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 38, height: 38),
            icon: Icon(
              widget.customMode
                  ? Icons.account_tree_outlined
                  : Icons.edit_note_rounded,
              size: 20,
            ),
          ),
        if (!exam)
          IconButton(
            key: const ValueKey<String>('copy-sql-command'),
            onPressed: widget.sql.trim().isEmpty ? null : _copySql,
            tooltip: widget.catalog.text('runtime.copySql'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 38, height: 38),
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
      ],
      child: ColoredBox(
        color: colors.panel,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: exam ? commandText : SelectionArea(child: commandText),
        ),
      ),
    );
  }
}

class _OutputPreviewFloatingWindow extends StatefulWidget {
  const _OutputPreviewFloatingWindow({
    required this.rect,
    required this.runtime,
    required this.mode,
    required this.localeCode,
    required this.catalog,
    required this.onHeaderDragStart,
    required this.onHeaderDragUpdate,
    required this.onHeaderDragEnd,
    this.onTopResizeStart,
    this.onTopResizeUpdate,
    this.onTopResizeEnd,
    this.onLeftResizeStart,
    this.onLeftResizeUpdate,
    this.onLeftResizeEnd,
  });

  final Rect rect;
  final SqlRuntimeState runtime;
  final SqlAbstractionMode mode;
  final String localeCode;
  final TranslationCatalog catalog;
  final GestureDragStartCallback onHeaderDragStart;
  final GestureDragUpdateCallback onHeaderDragUpdate;
  final VoidCallback onHeaderDragEnd;
  final GestureDragStartCallback? onTopResizeStart;
  final GestureDragUpdateCallback? onTopResizeUpdate;
  final VoidCallback? onTopResizeEnd;
  final GestureDragStartCallback? onLeftResizeStart;
  final GestureDragUpdateCallback? onLeftResizeUpdate;
  final VoidCallback? onLeftResizeEnd;

  @override
  State<_OutputPreviewFloatingWindow> createState() =>
      _OutputPreviewFloatingWindowState();
}

class _OutputPreviewFloatingWindowState
    extends State<_OutputPreviewFloatingWindow> {
  bool get _hasRows => widget.runtime.lastRows.isNotEmpty;

  String _actionText(String action) {
    final german = widget.localeCode.toLowerCase().startsWith('de');
    return switch (action) {
      'fullscreen' =>
        german ? 'Tabelle im Vollbild öffnen' : 'Open table fullscreen',
      'export' => german ? 'Ergebnis exportieren' : 'Export result',
      'copy' =>
        german ? 'TSV in Zwischenablage kopieren' : 'Copy TSV to clipboard',
      'exported' => german ? 'Ergebnis exportiert' : 'Result exported',
      'copied' =>
        german
            ? 'Ergebnis in Zwischenablage kopiert'
            : 'Result copied to clipboard',
      _ => action,
    };
  }

  Future<void> _export(SqlResultExportFormat format) async {
    if (!_hasRows) return;
    final extension = sqlResultExportExtension(format);
    final content = encodeSqlResultRows(widget.runtime.lastRows, format);
    final savedFile = await FilePicker.saveFile(
      dialogTitle: _actionText('export'),
      fileName: 'nodeql-result.$extension',
      bytes: Uint8List.fromList(utf8.encode(content)),
    );
    if (savedFile == null && !kIsWeb) return;
    final path = kIsWeb ? 'nodeql-result.$extension' : savedFile!.toFilePath();
    if (!kIsWeb) await fileAt(path).writeAsString(content, flush: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${_actionText('exported')}: $path')),
    );
  }

  Future<void> _copyAsTsv() async {
    if (!_hasRows) return;
    await Clipboard.setData(
      ClipboardData(
        text: encodeSqlResultRows(
          widget.runtime.lastRows,
          SqlResultExportFormat.tsv,
        ),
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(_actionText('copied'))));
  }

  Future<void> _showFullscreen() async {
    if (!_hasRows) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: _FullscreenResultPreview(
          rows: widget.runtime.lastRows,
          title: widget.catalog.text('runtime.outputPreview'),
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _FloatingRuntimeWindow(
    key: const ValueKey<String>('full-output-preview'),
    rect: widget.rect,
    icon: Icons.table_rows_rounded,
    title: widget.catalog.text('runtime.outputPreview'),
    onHeaderDragStart: widget.onHeaderDragStart,
    onHeaderDragUpdate: widget.onHeaderDragUpdate,
    onHeaderDragEnd: (_) => widget.onHeaderDragEnd(),
    onHeaderDragCancel: widget.onHeaderDragEnd,
    onTopResizeStart: widget.onTopResizeStart,
    onTopResizeUpdate: widget.onTopResizeUpdate,
    onTopResizeEnd: widget.onTopResizeEnd,
    onLeftResizeStart: widget.onLeftResizeStart,
    onLeftResizeUpdate: widget.onLeftResizeUpdate,
    onLeftResizeEnd: widget.onLeftResizeEnd,
    actions: [
      IconButton(
        key: const ValueKey<String>('preview-fullscreen'),
        onPressed: _hasRows ? _showFullscreen : null,
        tooltip: _actionText('fullscreen'),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
        icon: const Icon(Icons.fullscreen_rounded, size: 20),
      ),
      if (_ExamNodePolicy.maybeOf(context) == null)
        SizedBox(
          width: 38,
          height: 38,
          child: PopupMenuButton<String>(
            key: const ValueKey<String>('preview-export-menu'),
            enabled: _hasRows,
            tooltip: _actionText('export'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 264, maxWidth: 360),
            icon: const Icon(Icons.ios_share_rounded, size: 19),
            onSelected: (value) {
              switch (value) {
                case 'csv':
                  _export(SqlResultExportFormat.csv);
                case 'json':
                  _export(SqlResultExportFormat.json);
                case 'tsv':
                  _export(SqlResultExportFormat.tsv);
                case 'copy-tsv':
                  _copyAsTsv();
              }
            },
            itemBuilder: (context) => <PopupMenuEntry<String>>[
              for (final format in SqlResultExportFormat.values)
                PopupMenuItem<String>(
                  value: format.name,
                  child: Text('Export ${sqlResultExportLabel(format)}'),
                ),
              PopupMenuItem<String>(
                value: 'copy-tsv',
                child: Text(_actionText('copy')),
              ),
            ],
          ),
        ),
    ],
    child: _SqlResultTable(
      runtime: widget.runtime,
      mode: widget.mode,
      catalog: widget.catalog,
    ),
  );
}

class _SqlResultTable extends StatefulWidget {
  const _SqlResultTable({
    required this.runtime,
    required this.mode,
    required this.catalog,
  });

  final SqlRuntimeState runtime;
  final SqlAbstractionMode mode;
  final TranslationCatalog catalog;

  @override
  State<_SqlResultTable> createState() => _SqlResultTableState();
}

class _SqlResultTableState extends State<_SqlResultTable> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _vertical = ScrollController();

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = NodeQlWorkbenchColors.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    if (widget.runtime.lastRows.isEmpty) {
      final message = widget.runtime.lastMessage == null
          ? widget.catalog.text('runtime.noResults')
          : _friendlyVisibleRuntimeMessage(
              catalog: widget.catalog,
              mode: widget.mode,
              message: widget.runtime.lastMessage!,
            );
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.topLeft,
          child: Text(message, style: TextStyle(color: colorScheme.onSurface)),
        ),
      );
    }
    return ScrollConfiguration(
      behavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
          PointerDeviceKind.unknown,
        },
      ),
      child: Scrollbar(
        controller: _horizontal,
        thumbVisibility: true,
        trackVisibility: true,
        notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          controller: _horizontal,
          scrollDirection: Axis.horizontal,
          child: Scrollbar(
            controller: _vertical,
            thumbVisibility: true,
            trackVisibility: true,
            notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
            child: SingleChildScrollView(
              controller: _vertical,
              child: DataTable(
                headingTextStyle: TextStyle(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w700,
                ),
                dataTextStyle: TextStyle(color: colorScheme.onSurface),
                headingRowColor: WidgetStateProperty.all(colors.panelElevated),
                dataRowColor: WidgetStateProperty.all(colors.panel),
                columns: widget.runtime.lastRows.first.keys
                    .map((key) => DataColumn(label: Text(key)))
                    .toList(),
                rows: widget.runtime.lastRows
                    .map(
                      (row) => DataRow(
                        cells: row.values
                            .map((value) => DataCell(Text(value)))
                            .toList(),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FullscreenResultPreview extends StatefulWidget {
  const _FullscreenResultPreview({
    required this.rows,
    required this.title,
    required this.onClose,
  });

  final List<Map<String, String>> rows;
  final String title;
  final VoidCallback onClose;

  @override
  State<_FullscreenResultPreview> createState() =>
      _FullscreenResultPreviewState();
}

class _FullscreenResultPreviewState extends State<_FullscreenResultPreview> {
  final ScrollController _horizontalController = ScrollController();
  final ScrollController _verticalController = ScrollController();

  @override
  void dispose() {
    _horizontalController.dispose();
    _verticalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final columns = <String>[];
    for (final row in widget.rows) {
      for (final column in row.keys) {
        if (!columns.contains(column)) columns.add(column);
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        leading: IconButton(
          key: const ValueKey<String>('preview-fullscreen-close'),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: widget.onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Scrollbar(
          controller: _horizontalController,
          thumbVisibility: true,
          notificationPredicate: (notification) =>
              notification.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            controller: _horizontalController,
            scrollDirection: Axis.horizontal,
            child: Scrollbar(
              controller: _verticalController,
              thumbVisibility: true,
              notificationPredicate: (notification) =>
                  notification.metrics.axis == Axis.vertical,
              child: SingleChildScrollView(
                controller: _verticalController,
                child: DataTable(
                  headingTextStyle: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                  dataTextStyle: TextStyle(color: colorScheme.onSurface),
                  columns: [
                    for (final column in columns)
                      DataColumn(label: Text(column)),
                  ],
                  rows: [
                    for (final row in widget.rows)
                      DataRow(
                        cells: [
                          for (final column in columns)
                            DataCell(Text(row[column] ?? '')),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
