import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart';
import 'package:file_picker/file_picker.dart';
import 'package:nodeql/features/workbench/presentation/engine/open_projects.dart';
import 'package:nodeql/features/workbench/presentation/widgets/project_tabs_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nodeql/core/app/nodeql_app.dart';
import 'package:nodeql/core/theme/theme_controller.dart';
import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/engine/block/block_reporters.dart';
import 'package:nodeql/features/tutorial/tutorial_controller.dart';
import 'package:nodeql/features/tutorial/learning_path_authoring.dart';
import 'package:nodeql/features/tutorial/learning_path_timeline.dart';
import 'package:nodeql/features/onboarding/onboarding_launch_controller.dart';
import 'package:nodeql/features/onboarding/onboarding_flow.dart';
import 'package:nodeql/features/workbench/presentation/engine/plugin_registry.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_mode.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_runtime.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_engine.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_tabs.dart';
import 'package:nodeql/features/workbench/presentation/workbench_page.dart';
import 'package:nodeql/features/workbench/presentation/workbench_layout_controller.dart';
import 'package:nodeql/features/workbench/presentation/widgets/block_shape_painter.dart';
import 'package:nodeql/localization/translation_catalog.dart';
import 'package:nodeql/localization/translation_models.dart';
import 'package:nodeql/localization/translation_repository.dart';
import 'package:nodeql/localization/translation_controller.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  testWidgets('school workbench opens exam mode from its toolbar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1500, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('nodeql-school-ui-');
    addTearDown(() => directory.deleteSync(recursive: true));
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(pathProvider, null));

    final opened = Completer<void>();
    final entry = find.byKey(const ValueKey('open-exam-mode'));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            translationControllerProvider.overrideWith(
              (_) => _ReadyTranslationController(),
            ),
            pluginPaletteProvider.overrideWith(
              (_) => _ReadyPluginPaletteController(),
            ),
            onboardingLaunchProvider.overrideWith(
              (_) => _SeenOnboardingLaunchController(),
            ),
          ],
          child: NodeQlApp(
            showUpdateChecks: false,
            onOpenExam: () async => opened.complete(),
          ),
        ),
      );
      final deadline = Stopwatch()..start();
      while (tester.widget<IconButton>(entry).onPressed == null &&
          deadline.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
      expect(tester.widget<IconButton>(entry).onPressed, isNotNull);
      await tester.tap(entry);
      deadline.reset();
      while (!opened.isCompleted &&
          deadline.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    expect(opened.isCompleted, isTrue);
  });

  testWidgets('Simple mode shows an invalid sort on the Sort node', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('nodeql-sort-error-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final databasePath = '${directory.path}/sort.sqlite';
    final database = sqlite3.open(databasePath);
    database.execute('CREATE TABLE customers (name TEXT);');
    database.close();
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(pathProvider, null));
    final container = ProviderContainer(
      overrides: [
        translationControllerProvider.overrideWith(
          (_) => _ReadyTranslationController(),
        ),
        pluginPaletteProvider.overrideWith(
          (_) => _ReadyPluginPaletteController(),
        ),
        onboardingLaunchProvider.overrideWith(
          (_) => _SeenOnboardingLaunchController(),
        ),
        sqlModeProvider.overrideWith((_) => SqlModeController.session()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NodeQlApp()),
    );
    await tester.pumpAndSettle();

    final root = EventBlock(id: 'run-sort', position: const Offset(80, 60))
      ..next =
          (OperatorBlock(
              id: 'select-customers',
              position: const Offset(80, 110),
              operatorType: BlockType.sqlSelect,
              inputs: {'table': 'customers', 'columns': 'name', 'limit': '5'},
            )
            ..next = MotionBlock(
              id: 'invalid-sort',
              position: const Offset(80, 190),
              motionType: BlockType.sqlOrderBy,
              inputs: {'column': '2'},
            ));
    final tabs = container.read(workspaceTabsProvider.notifier);
    tabs.addImportedWorkspace([root], name: 'Customer sort');
    tabs.setExecutionMode(WorkspaceExecutionMode.activeTab);
    final query = const SqlCompiler().compileWorkspace(tabs.executionRoots());
    final runtime = container.read(sqlRuntimeProvider.notifier);

    Finder badgeFor(String id) => find.descendant(
      of: find.byKey(ValueKey(id)),
      matching: find.byIcon(Icons.error_outline_rounded),
    );

    await tester.runAsync(() async {
      await runtime.attachDatabasePath(databasePath);
      final result = await runtime.executeReadOnlyPreview(query.sql);
      expect(result.message, contains('ORDER BY term out of range'));
    });
    await tester.pump();
    expect(badgeFor('invalid-sort'), findsOneWidget);
    expect(badgeFor('select-customers'), findsNothing);

    await tester.runAsync(() => runtime.executeProgram(query.program));
    await tester.pump();
    expect(
      container.read(sqlRuntimeProvider).lastMessage,
      startsWith('Rolled back:'),
    );
    expect(badgeFor('invalid-sort'), findsOneWidget);
    expect(badgeFor('select-customers'), findsNothing);
  });

  testWidgets('official workshops preserve nodes, resume and repeat', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('nodeql-official-');
    addTearDown(() => directory.deleteSync(recursive: true));
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        null,
      ),
    );
    const path = AuthoredLearningPath(
      id: 'official-select',
      title: 'Official SELECT',
      description: 'Build a query and review it.',
      steps: [
        LearningPathStep(
          id: 'projection',
          title: 'Projection',
          instruction: 'Add SELECT.',
          nodes: [
            LearningPathNodeTemplate(
              ref: 'select',
              type: BlockType.sqlSelect,
              defaults: {'table': 'customers', 'columns': 'name'},
            ),
          ],
          highlights: ['select'],
          callouts: [
            LearningPathNodeCallout(
              id: 'table-hint',
              targetRef: 'select',
              title: 'Choose a table first',
              body: 'Use the customers practice table.',
            ),
          ],
          requirements: [
            LearningPathRequirement(
              action: LearningPathAction.enterInput,
              nodeRef: 'select',
              input: 'table',
              value: 'customers',
            ),
          ],
        ),
        LearningPathStep(
          id: 'filter',
          title: 'Filter',
          instruction: 'Add WHERE.',
          nodes: [
            LearningPathNodeTemplate(ref: 'where', type: BlockType.sqlWhere),
            LearningPathNodeTemplate(
              ref: 'filterValue',
              type: BlockType.sqlText,
              defaults: <String, dynamic>{
                'literal_type': 'text',
                'text': 'Berlin',
              },
            ),
          ],
        ),
        LearningPathStep(
          id: 'review',
          title: 'Review',
          instruction: 'Review the same SELECT.',
          mode: LearningPathMode.advanced,
          nodes: [
            LearningPathNodeTemplate(ref: 'select', type: BlockType.sqlSelect),
          ],
        ),
        LearningPathStep(
          id: 'summary',
          title: 'Summary',
          instruction: 'Review your progress.',
          requirements: [
            LearningPathRequirement(action: LearningPathAction.runQuery),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _WorkshopTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
          tutorialControllerProvider.overrideWith(
            (_) => TutorialController(
              storageFile: () async =>
                  throw const FileSystemException('in-memory widget test'),
            ),
          ),
          learningPathLibraryProvider.overrideWith(
            (_) => LearningPathLibraryController(
              enableLocalDrafts: false,
              bundledPaths: () async => const [path],
            ),
          ),
        ],
        child: const NodeQlApp(),
      ),
    );
    await tester.pumpAndSettle();
    final root = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('open-workshop'))),
    );
    await tester.runAsync(() async {
      await root.read(tutorialControllerProvider.notifier).initialize();
      await root.read(learningPathLibraryProvider.notifier).initialize();
    });

    Future<void> chooseWorkshop() async {
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('workshop-choose-path')),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('NodeQL Workshops'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('tutorial-lesson-selectAndSimpleFilters')),
        findsNothing,
      );
      final card = find.byKey(
        const ValueKey('authored-learning-path-official-select'),
      );
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LearningPathTimelinePanel), findsOneWidget);
    }

    Future<void> insert(BlockType type) async {
      final marker = find.byKey(ValueKey('guided-palette-$type'));
      await tester.ensureVisible(marker);
      await tester.tap(marker);
      await tester.pumpAndSettle();
    }

    Future<void> advance() async {
      await tester.tap(find.byKey(const ValueKey('guided-learning-continue')));
      await tester.pumpAndSettle();
    }

    LearningPathTimelinePanel timeline() =>
        tester.widget<LearningPathTimelinePanel>(
          find.byType(LearningPathTimelinePanel),
        );

    await tester.tap(find.byKey(const ValueKey('open-workshop')));
    await tester.pumpAndSettle();
    await chooseWorkshop();
    final workshop = ProviderScope.containerOf(
      tester.element(find.byType(LearningPathTimelinePanel)),
    );
    final workspace = workshop.read(workspaceProvider.notifier);
    await insert(BlockType.sqlSelect);
    final selectId = root
        .read(tutorialControllerProvider)
        .workshopProgressFor(path.id)
        .nodeIds['select']!;
    final select = workspace.findById(selectId)!;
    expect(find.text('Choose a table first'), findsOneWidget);
    final continueButton = find.byKey(
      const ValueKey('guided-learning-continue'),
    );
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
    expect(
      find.byKey(const ValueKey('learning-path-pending-action')),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<BlockShape>(find.byType(BlockShape))
          .any(
            (shape) =>
                shape.node.id == selectId && shape.selectedOutlineColor != null,
          ),
      isTrue,
    );
    workspace.updateInput(select, 'columns', 'id');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
    workspace.updateInput(select, 'table', 'orders');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
    workspace.updateInput(select, 'table', 'customers');
    await tester.pumpAndSettle();
    final staleContinue = tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('guided-learning-continue')),
        )
        .onPressed!;
    await advance();
    expect(timeline().stepIndex, 1);
    expect(timeline().completedStepIds, {'projection'});
    expect(find.text('Add now: Filter rows'), findsOneWidget);
    expect(workspace.findById(selectId)?.type, BlockType.sqlSelect);
    staleContinue();
    await tester.pumpAndSettle();
    expect(timeline().stepIndex, 1);
    tester
        .widget<SegmentedButton<SqlAbstractionMode>>(
          find.byKey(const ValueKey('workshop-sql-mode')),
        )
        .onSelectionChanged!({SqlAbstractionMode.advanced});
    await tester.pumpAndSettle();
    expect(timeline().mode, SqlAbstractionMode.advanced);
    expect(find.text('Add now: WHERE'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('workshop-mode-exit')));
    await tester.pumpAndSettle();
    final saved = root
        .read(tutorialControllerProvider)
        .workshopProgressFor(path.id);
    expect(saved.currentStepId, 'filter');
    expect(saved.abstractionMode, 'advanced');

    await tester.tap(find.byKey(const ValueKey('open-workshop')));
    await tester.pumpAndSettle();
    await chooseWorkshop();
    expect(timeline().stepIndex, 1);
    expect(timeline().mode, SqlAbstractionMode.advanced);
    final resumed = ProviderScope.containerOf(
      tester.element(find.byType(LearningPathTimelinePanel)),
    );
    expect(
      resumed.read(workspaceProvider.notifier).findById(selectId)?.type,
      BlockType.sqlSelect,
    );
    await insert(BlockType.sqlWhere);
    expect(find.text('WHERE added'), findsOneWidget);
    tester
        .widget<SegmentedButton<SqlAbstractionMode>>(
          find.byKey(const ValueKey('workshop-sql-mode')),
        )
        .onSelectionChanged!({SqlAbstractionMode.simple});
    await tester.pumpAndSettle();
    expect(find.text('Filter rows added'), findsOneWidget);
    expect(
      find.textContaining('“Filter rows” is called “WHERE” in SQLite.'),
      findsWidgets,
    );
    await advance();
    expect(timeline().stepIndex, 1);
    final whereId = root
        .read(tutorialControllerProvider)
        .workshopProgressFor(path.id)
        .nodeIds['where']!;
    final textValue = find.byKey(
      const ValueKey<String>('palette-draggable-sqlite.datatype.text'),
    );
    final valueSlot = find.byKey(
      ValueKey<String>('inline-slot-$whereId-value'),
    );
    await tester.ensureVisible(textValue);
    expect(valueSlot, findsOneWidget);
    await tester.drag(
      textValue,
      tester.getCenter(valueSlot) - tester.getCenter(textValue),
    );
    await tester.pumpAndSettle();
    expect(
      resumed
          .read(workspaceProvider.notifier)
          .findAnyNodeById(
            root
                .read(tutorialControllerProvider)
                .workshopProgressFor(path.id)
                .nodeIds['filterValue']!,
          )
          ?.type,
      BlockType.sqlText,
    );
    await advance();
    expect(timeline().stepIndex, 2);
    expect(
      find.byKey(const ValueKey('guided-palette-BlockType.sqlSelect')),
      findsNothing,
    );
    expect(
      resumed.read(workspaceProvider.notifier).findById(selectId)?.type,
      BlockType.sqlSelect,
    );
    final resumedWorkspace = resumed.read(workspaceProvider.notifier);
    resumedWorkspace.purgeSelectedNode(selectId);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('guided-learning-continue')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('guided-palette-BlockType.sqlSelect')),
      findsOneWidget,
    );
    await insert(BlockType.sqlSelect);
    await advance();
    expect(timeline().stepIndex, 3);
    final finish = find.byKey(const ValueKey('learning-path-continue'));
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);
    resumedWorkspace.resetWithRoot();
    resumedWorkspace.addTemplate(
      BlockType.sqlSelect,
      resumedWorkspace.suggestedTemplatePosition(BlockType.sqlSelect),
      defaults: {'table': 'customers', 'columns': 'name'},
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final result = Completer<String>.sync();
      final subscription = resumed.listen(sqlRuntimeProvider, (_, state) {
        if (state.lastMessage case final message?) {
          if (!result.isCompleted) result.complete(message);
        }
      });
      try {
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('workshop-run-sqlite')),
            )
            .onPressed!();
        expect(
          await result.future.timeout(const Duration(seconds: 5)),
          startsWith('OK'),
        );
        await Future<void>.delayed(Duration.zero);
      } finally {
        subscription.close();
      }
    });
    await tester.pumpAndSettle();
    await tester.tap(finish);
    await tester.pumpAndSettle();
    expect(find.byType(LearningPathTimelinePanel), findsNothing);
    expect(
      root
          .read(tutorialControllerProvider)
          .workshopProgressFor(path.id)
          .isCompleteFor(path.steps.map((step) => step.id)),
      isTrue,
    );
    await chooseWorkshop();
    expect(timeline().stepIndex, 0);
    expect(timeline().completedStepIds, isEmpty);
    expect(resumed.read(workspaceProvider.notifier).findById(selectId), isNull);
    expect(
      find.byKey(const ValueKey('guided-palette-BlockType.sqlSelect')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('toolbar transforms the app into an isolated workshop mode', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer(
      overrides: [
        translationControllerProvider.overrideWith(
          (_) => _ReadyTranslationController(),
        ),
        pluginPaletteProvider.overrideWith(
          (_) => _ReadyPluginPaletteController(),
        ),
        onboardingLaunchProvider.overrideWith(
          (_) => _SeenOnboardingLaunchController(),
        ),
        sqlModeProvider.overrideWith(
          (_) => SqlModeController.session(
            initialMode: SqlAbstractionMode.advanced,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NodeQlApp()),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 20));
    final normalWorkspace = container
        .read(workspaceTabsProvider.notifier)
        .toProjectJson();
    final mainWorkspaceController = container.read(workspaceProvider.notifier);
    final mainTabsController = container.read(workspaceTabsProvider.notifier);
    final mainRuntimeController = container.read(sqlRuntimeProvider.notifier);
    final normalCanUndo = mainWorkspaceController.canUndo;
    final normalCanRedo = mainWorkspaceController.canRedo;

    expect(find.byKey(const ValueKey('open-workshop')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('run-sqlite')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open-workshop')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('workshop-choose-path')), findsOneWidget);
    expect(find.byKey(const ValueKey('workshop-run-sqlite')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('run-sqlite')), findsNothing);
    expect(find.text('SQLite-Command Output'), findsOneWidget);
    expect(find.text('Query 1'), findsNothing);
    expect(find.text('1 · Choose a learning path'), findsOneWidget);
    expect(find.text('2 · Drag and connect nodes'), findsOneWidget);
    expect(find.text('3 · Check your solution'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('workspace-tab-add')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('workshop-language-selector')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('toggle-custom-sql')),
      findsNothing,
    );
    expect(find.byType(TextField), findsOneWidget);
    final workshopContainer = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('workshop-choose-path'))),
    );
    final workshopWorkspaceController = workshopContainer.read(
      workspaceProvider.notifier,
    );
    expect(workshopWorkspaceController, isNot(same(mainWorkspaceController)));
    expect(
      workshopContainer.read(workspaceTabsProvider.notifier),
      isNot(same(mainTabsController)),
    );
    expect(
      workshopContainer.read(sqlRuntimeProvider.notifier),
      isNot(same(mainRuntimeController)),
    );
    expect(workshopContainer.read(sqlRuntimeProvider).schemas, hasLength(3));
    final workshopDatabasePath = workshopContainer
        .read(sqlRuntimeProvider)
        .dbPath!;
    expect(File(workshopDatabasePath).existsSync(), isTrue);
    expect(container.read(sqlRuntimeProvider).schemas, isEmpty);
    expect(container.read(sqlRuntimeProvider).dbPath, isNull);
    expect(workshopContainer.read(sqlModeProvider), SqlAbstractionMode.simple);
    expect(container.read(sqlModeProvider), SqlAbstractionMode.advanced);
    final workshopMode = tester.widget<SegmentedButton<SqlAbstractionMode>>(
      find.byKey(const ValueKey('workshop-sql-mode')),
    );
    expect(
      workshopMode.style?.backgroundColor?.resolve({WidgetState.selected}),
      Theme.of(
        tester.element(find.byKey(const ValueKey('workshop-sql-mode'))),
      ).colorScheme.primaryContainer,
    );
    workshopMode.onSelectionChanged!({SqlAbstractionMode.advanced});
    await tester.pump();
    expect(
      workshopContainer.read(sqlModeProvider),
      SqlAbstractionMode.advanced,
    );
    expect(container.read(sqlModeProvider), SqlAbstractionMode.advanced);

    workshopWorkspaceController.addTemplate(
      BlockType.sqlWhere,
      const Offset(420, 300),
    );
    await tester.pump();
    expect(
      container.read(workspaceTabsProvider.notifier).toProjectJson(),
      normalWorkspace,
    );
    expect(mainWorkspaceController.canUndo, normalCanUndo);
    expect(mainWorkspaceController.canRedo, normalCanRedo);

    await tester.tap(find.byKey(const ValueKey('workshop-mode-exit')));
    await tester.pumpAndSettle();

    expect(File(workshopDatabasePath).existsSync(), isFalse);

    expect(find.byKey(const ValueKey('open-workshop')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('run-sqlite')), findsOneWidget);
    expect(find.text('SQLite-Command Output'), findsOneWidget);
    expect(container.read(sqlModeProvider), SqlAbstractionMode.advanced);
    expect(
      container.read(workspaceTabsProvider.notifier).toProjectJson(),
      normalWorkspace,
    );
    expect(mainWorkspaceController.canUndo, normalCanUndo);
    expect(mainWorkspaceController.canRedo, normalCanRedo);

    await tester.tap(find.byKey(const ValueKey('open-workshop')));
    await tester.pumpAndSettle();
    final reopenedContainer = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('workshop-choose-path'))),
    );
    final reopenedWorkspace = reopenedContainer.read(
      workspaceProvider.notifier,
    );
    expect(reopenedWorkspace, isNot(same(workshopWorkspaceController)));
    expect(
      reopenedWorkspace.allBlocks().where(
        (node) => node.type == BlockType.sqlWhere,
      ),
      isEmpty,
    );
  });

  testWidgets('the active project stays visible in the top bar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(960, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('nodeql-menu-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final firstPath = '${directory.path}/first.nodeql';
    final secondPath = '${directory.path}/second.nodeql';
    final project = jsonEncode({
      'format': 'nodeql_project_v2',
      'version': 2,
      'workspace': {'roots': []},
      'settings': {'autosaveEnabled': false},
    });
    File(firstPath).writeAsStringSync(project);
    File(secondPath).writeAsStringSync(project);
    File('${directory.path}/nodeql_projects.json').writeAsStringSync(
      jsonEncode({
        'activeProjectId': 'first',
        'projects': [
          {'id': 'first', 'name': 'Vertrieb & Umsatz_2026', 'path': firstPath},
          {'id': 'second', 'name': 'Inventur Süd', 'path': secondPath},
        ],
      }),
    );

    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    const menu = MethodChannel('nodeql/menu');
    final messenger = tester.binding.defaultBinaryMessenger;
    late Completer<MethodCall> menuUpdate;
    messenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    messenger.setMockMethodCallHandler(menu, (call) async {
      if (!menuUpdate.isCompleted) menuUpdate.complete(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(pathProvider, null);
      messenger.setMockMethodCallHandler(menu, null);
    });

    await tester.runAsync(() async {
      menuUpdate = Completer<MethodCall>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            translationControllerProvider.overrideWith(
              (_) => _ReadyTranslationController(),
            ),
            pluginPaletteProvider.overrideWith(
              (_) => _ReadyPluginPaletteController(),
            ),
            onboardingLaunchProvider.overrideWith(
              (_) => _SeenOnboardingLaunchController(),
            ),
          ],
          child: const NodeQlApp(),
        ),
      );
      await menuUpdate.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    final firstName = find.text('Vertrieb & Umsatz_2026').first;
    expect(firstName.hitTestable(), findsOneWidget);
    final initialPosition = tester.getTopLeft(firstName);
    expect(initialPosition.dy, lessThan(68));

    final toolbarScroll = find.ancestor(
      of: find.byKey(const ValueKey<String>('run-sqlite')),
      matching: find.byType(SingleChildScrollView),
    );
    await tester.drag(toolbarScroll, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(
            find.descendant(
              of: toolbarScroll,
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels,
      greaterThan(0),
    );
    expect(firstName.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(firstName), initialPosition);

    await tester.runAsync(() async {
      menuUpdate = Completer<MethodCall>();
      await messenger
          .handlePlatformMessage(
            menu.name,
            menu.codec.encodeMethodCall(
              const MethodCall('recentProject', {'id': 'second'}),
            ),
            null,
          )
          .timeout(const Duration(seconds: 5));
      await menuUpdate.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    final secondName = find.text('Inventur Süd');
    expect(find.byKey(const ValueKey('project-tab-first')), findsOneWidget);
    expect(secondName.hitTestable(), findsNWidgets(2));

    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-workshop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workshop-mode-exit')), findsOneWidget);
    expect(secondName.hitTestable(), findsOneWidget);
  });

  for (final approve in [false, true]) {
    testWidgets(
      'a database outside the project needs approval (approve: $approve)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1500, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final directory = Directory.systemTemp.createTempSync('nodeql-trust-');
        addTearDown(() => directory.deleteSync(recursive: true));
        Directory('${directory.path}/project').createSync();
        Directory('${directory.path}/support').createSync();
        final projectPath = '${directory.path}/project/foreign.nodeql';
        final databasePath = '${directory.path}/private.sqlite';
        sqlite3.open(databasePath)
          ..execute('CREATE TABLE secrets (id INTEGER);')
          ..close();
        File(projectPath).writeAsStringSync(
          jsonEncode({
            'format': 'nodeql_project_v2',
            'version': 2,
            'workspace': {'roots': []},
            'runtime': {'dbPath': databasePath},
            'settings': {'autosaveEnabled': false},
          }),
        );
        final registry = File('${directory.path}/support/nodeql_projects.json')
          ..writeAsStringSync(
            jsonEncode({
              'activeProjectId': 'foreign',
              'projects': [
                {'id': 'foreign', 'name': 'Foreign', 'path': projectPath},
              ],
            }),
          );
        const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          pathProvider,
          (_) async => '${directory.path}/support',
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(pathProvider, null),
        );
        final container = ProviderContainer(
          overrides: [
            translationControllerProvider.overrideWith(
              (_) => _ReadyTranslationController(),
            ),
            pluginPaletteProvider.overrideWith(
              (_) => _ReadyPluginPaletteController(),
            ),
            onboardingLaunchProvider.overrideWith(
              (_) => _SeenOnboardingLaunchController(),
            ),
          ],
        );
        addTearDown(container.dispose);
        Future<void> pumpUntil(bool Function() done) async {
          final deadline = Stopwatch()..start();
          while (!done() && deadline.elapsed < const Duration(seconds: 5)) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
          }
          expect(done(), isTrue);
        }

        final confirm = find.byKey(const ValueKey('security-confirm'));
        await tester.runAsync(() async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const NodeQlApp(showUpdateChecks: false),
            ),
          );
          await pumpUntil(() => confirm.evaluate().isNotEmpty);
        });
        await tester.pumpAndSettle();
        // Nothing is connected while the question is open.
        expect(container.read(sqlRuntimeProvider).dbPath, isNull);
        await tester.runAsync(() async {
          await tester.tap(
            approve ? confirm : find.byKey(const ValueKey('security-cancel')),
          );
          await pumpUntil(
            () => container
                .read(openProjectsProvider)
                .any((project) => project.id == 'foreign'),
          );
        });
        if (approve) {
          // The approval is remembered for the next start.
          await tester.runAsync(
            () => pumpUntil(
              () => registry.readAsStringSync().contains('trustedDatabases'),
            ),
          );
        }
        await tester.pumpAndSettle();
        expect(
          container.read(sqlRuntimeProvider).dbPath,
          approve ? databasePath : isNull,
        );
        // Declining must not remove the reference from the user's project.
        expect(
          container.read(openProjectsProvider).single.source,
          contains(databasePath),
        );
      },
    );
  }

  testWidgets(
    'opens multiple project tabs and preserves unsaved work per project',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1500, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final directory = Directory.systemTemp.createTempSync(
        'nodeql-project-tabs-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final firstPath = '${directory.path}/first.nodeql';
      final secondPath = '${directory.path}/second.nodeql';
      final thirdPath = '${directory.path}/third.nodeql';
      final firstDb = '${directory.path}/first.sqlite';
      final secondDb = '${directory.path}/second.sqlite';
      for (final (path, table) in [
        (firstDb, 'customers'),
        (secondDb, 'products'),
      ]) {
        final db = sqlite3.open(path);
        db.execute('CREATE TABLE $table (id INTEGER);');
        db.close();
      }
      String project(String? dbPath) => jsonEncode({
        'format': 'nodeql_project_v2',
        'version': 2,
        'workspace': {'roots': []},
        'runtime': {'dbPath': dbPath},
        'settings': {'autosaveEnabled': false},
      });
      File(firstPath).writeAsStringSync(project(firstDb));
      File(secondPath).writeAsStringSync(project(secondDb));
      final originalThird = project(null);
      File(thirdPath).writeAsStringSync(originalThird);
      File('${directory.path}/nodeql_projects.json').writeAsStringSync(
        jsonEncode({
          'activeProjectId': 'first',
          'projects': [
            {'id': 'first', 'name': 'First', 'path': firstPath},
          ],
        }),
      );
      const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
      const menu = MethodChannel('nodeql/menu');
      final messenger = tester.binding.defaultBinaryMessenger;
      final initialized = Completer<void>();
      messenger.setMockMethodCallHandler(
        pathProvider,
        (_) async => directory.path,
      );
      messenger.setMockMethodCallHandler(menu, (_) async {
        if (!initialized.isCompleted) initialized.complete();
        return null;
      });
      var selectedPaths = [
        secondPath,
        '${directory.path}/missing.nodeql',
        thirdPath,
        secondPath,
      ];
      final previousPicker = FilePickerPlatform.instance;
      final picker = _ProjectFilePicker(() => selectedPaths);
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = previousPicker);
      addTearDown(() {
        messenger.setMockMethodCallHandler(pathProvider, null);
        messenger.setMockMethodCallHandler(menu, null);
      });
      final container = ProviderContainer(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
      );
      addTearDown(container.dispose);
      Future<void> runAction(Future<void> Function() action) async {
        await tester.runAsync(() async {
          await action().timeout(const Duration(seconds: 5));
          final deadline = Stopwatch()..start();
          do {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
            if (tester
                    .widget<IconButton>(
                      find.byKey(const ValueKey('open-projects')),
                    )
                    .onPressed !=
                null) {
              return;
            }
          } while (deadline.elapsed < const Duration(seconds: 5));
          fail('Project action did not finish.');
        });
        await tester.pumpAndSettle();
      }

      await runAction(() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const NodeQlApp(showUpdateChecks: false),
          ),
        );
      });
      expect(container.read(sqlRuntimeProvider).dbPath, firstDb);
      final tabs = container.read(workspaceTabsProvider.notifier);
      tabs.renameTab(
        container.read(workspaceTabsProvider).activeTabId,
        'Unsaved first query',
      );
      await tester.pumpAndSettle();
      await runAction(() async {
        await tester.tap(find.byKey(const ValueKey('open-projects')));
        while (container.read(openProjectsProvider).length < 3) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(picker.calls, 1);
      expect(container.read(openProjectsProvider).length, 3);
      // The duplicate selection is ignored, so the final unique file stays active.
      final third = container
          .read(openProjectsProvider.notifier)
          .findByPath(thirdPath)!;
      final second = container
          .read(openProjectsProvider.notifier)
          .findByPath(secondPath)!;
      // third.nodeql was the last unique file opened and has no database.
      expect(container.read(sqlRuntimeProvider).dbPath, isNull);
      tabs.renameTab(
        container.read(workspaceTabsProvider).activeTabId,
        'Unsaved third query',
      );
      tabs.addTab(name: 'Third extra query');
      tabs.setExecutionMode(WorkspaceExecutionMode.activeTab);
      await tester.pumpAndSettle();
      await runAction(() async {
        await tester.tap(find.byKey(ValueKey('project-tab-${second.id}')));
        while (container.read(sqlRuntimeProvider).dbPath != secondDb) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(
        container.read(sqlRuntimeProvider).schemas.single.name,
        'products',
      );
      expect(container.read(workspaceTabsProvider).tabs.length, 1);
      await runAction(() async {
        await tester.tap(find.byKey(const ValueKey('project-tab-first')));
        while (container.read(sqlRuntimeProvider).dbPath != firstDb) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(
        container.read(workspaceTabsProvider).activeTab.name,
        'Unsaved first query',
      );
      expect(
        container.read(sqlRuntimeProvider).schemas.single.name,
        'customers',
      );
      // Opening an existing file selects its in-memory work instead of reloading it.
      selectedPaths = [thirdPath];
      await runAction(() async {
        await tester.tap(find.byKey(const ValueKey('open-projects')));
        while (container.read(workspaceTabsProvider).tabs.length != 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(container.read(openProjectsProvider).length, 3);
      expect(
        container.read(workspaceTabsProvider).executionMode,
        WorkspaceExecutionMode.activeTab,
      );
      expect(
        container.read(workspaceTabsProvider).tabs.first.name,
        'Unsaved third query',
      );
      expect(File(thirdPath).readAsStringSync(), originalThird);
      await tester.tap(find.byKey(ValueKey('close-project-${third.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(openProjectsProvider).length, 3);
      await tester.tap(find.byKey(ValueKey('close-project-${third.id}')));
      await tester.pumpAndSettle();
      await runAction(() async {
        await tester.tap(find.text('Save and close'));
        while (container.read(openProjectsProvider).length != 2) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(container.read(sqlRuntimeProvider).dbPath, secondDb);
      final saved = jsonDecode(File(thirdPath).readAsStringSync()) as Map;
      expect((saved['tabs']['items'] as List).length, 2);
      expect(saved['tabs']['executionMode'], 'activeTab');
      expect(File(firstPath).readAsStringSync(), project(firstDb));
      // The strip stays usable on narrow windows.
      await tester.binding.setSurfaceSize(const Size(960, 800));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('open-projects')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      final projects = container.read(openProjectsProvider);
      for (final direction in TextDirection.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 260,
                  child: ProjectTabsBar(
                    projects: projects,
                    activeProjectId: second.id,
                    catalog: container
                        .read(translationControllerProvider)
                        .catalog,
                    enabled: true,
                    onSelect: (_) {},
                    onClose: (_) {},
                    onOpen: () {},
                    onNew: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('open-projects')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('project session', () {
    late Directory directory;
    late String firstPath;
    late String secondPath;

    String source(String tabName) => jsonEncode({
      'format': 'nodeql_project_v2',
      'version': 2,
      'workspace': {'roots': []},
      'tabs': {
        'activeTabId': 'query_1',
        'items': [
          {
            'id': 'query_1',
            'name': tabName,
            'workspace': {'roots': []},
          },
        ],
      },
      'runtime': {'dbPath': null},
    });

    void setUpProjects() {
      directory = Directory.systemTemp.createTempSync('nodeql-session-');
      addTearDown(() => directory.deleteSync(recursive: true));
      firstPath = '${directory.path}/first.nodeql';
      secondPath = '${directory.path}/second.nodeql';
      File(firstPath).writeAsStringSync(source('First query'));
      File(secondPath).writeAsStringSync(source('Second query'));
      File('${directory.path}/nodeql_projects.json').writeAsStringSync(
        jsonEncode({
          'activeProjectId': 'first',
          'projects': [
            {'id': 'first', 'name': 'First', 'path': firstPath},
          ],
        }),
      );
    }

    /// Runs [action] with real file I/O and waits out the autosave debounce.
    Future<void> act(
      WidgetTester tester, [
      Future<void> Function()? action,
    ]) async {
      await tester.runAsync(() async {
        await action?.call();
        for (var i = 0; i < 14; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await tester.pump(const Duration(milliseconds: 60));
        }
      });
      await tester.pumpAndSettle();
    }

    Future<ProviderContainer> start(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1500, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
      const menu = MethodChannel('nodeql/menu');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        pathProvider,
        (_) async => directory.path,
      );
      messenger.setMockMethodCallHandler(menu, (_) async => null);
      addTearDown(() {
        messenger.setMockMethodCallHandler(pathProvider, null);
        messenger.setMockMethodCallHandler(menu, null);
      });
      final previousPicker = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _ProjectFilePicker(() => [secondPath]);
      addTearDown(() => FilePickerPlatform.instance = previousPicker);
      final container = ProviderContainer(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await act(
        tester,
        () => tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const NodeQlApp(showUpdateChecks: false),
          ),
        ),
      );
      return container;
    }

    Future<void> shutDown(WidgetTester tester) async {
      await act(tester, () => tester.pumpWidget(const SizedBox.shrink()));
    }

    Future<void> openSecond(WidgetTester tester) async {
      await act(
        tester,
        () => tester.tap(find.byKey(const ValueKey('open-projects'))),
      );
    }

    Future<void> rename(
      WidgetTester tester,
      ProviderContainer container,
      String name,
    ) async {
      await act(tester, () async {
        container
            .read(workspaceTabsProvider.notifier)
            .renameTab(container.read(workspaceTabsProvider).activeTabId, name);
      });
    }

    String activeTabName(ProviderContainer container) =>
        container.read(workspaceTabsProvider).activeTab.name;

    Future<AppExitResponse> requestExit(
      WidgetTester tester, {
      String? answer,
    }) async {
      late Future<AppExitResponse> response;
      await act(tester, () async {
        response = tester.binding.handleRequestAppExit();
      });
      if (answer != null) {
        await act(tester, () => tester.tap(find.text(answer)));
      }
      return response;
    }

    Finder marker(String id) => find.byKey(ValueKey('dirty-project-$id'));

    testWidgets('marks unsaved projects until they are saved', (tester) async {
      setUpProjects();
      final container = await start(tester);
      expect(marker('first'), findsNothing);

      await rename(tester, container, 'Edited');
      expect(marker('first'), findsOneWidget);

      await act(tester, () async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      });
      expect(marker('first'), findsNothing);
      expect(File(firstPath).readAsStringSync(), contains('Edited'));
      await shutDown(tester);
    });

    testWidgets('restores all tabs and unsaved work after a restart', (
      tester,
    ) async {
      setUpProjects();
      final container = await start(tester);
      await rename(tester, container, 'Unsaved first');
      await openSecond(tester);
      await shutDown(tester);

      final restarted = await start(tester);
      expect(restarted.read(openProjectsProvider).map((p) => p.name), [
        'First',
        'second',
      ]);
      expect(activeTabName(restarted), 'Second query');
      expect(marker('first'), findsOneWidget);
      await act(
        tester,
        () => tester.tap(find.byKey(const ValueKey('project-tab-first'))),
      );
      expect(activeTabName(restarted), 'Unsaved first');
      expect(File(firstPath).readAsStringSync(), source('First query'));
      await shutDown(tester);
    });

    testWidgets('quits without asking when everything is saved', (
      tester,
    ) async {
      setUpProjects();
      await start(tester);
      expect(await requestExit(tester), AppExitResponse.exit);
      expect(find.byType(AlertDialog), findsNothing);
      await shutDown(tester);
    });

    testWidgets('cancelling the quit dialog keeps the app open', (
      tester,
    ) async {
      setUpProjects();
      final container = await start(tester);
      await rename(tester, container, 'Edited');
      expect(
        await requestExit(tester, answer: 'Cancel'),
        AppExitResponse.cancel,
      );
      expect(marker('first'), findsOneWidget);
      expect(File(firstPath).readAsStringSync(), source('First query'));
      await shutDown(tester);
    });

    testWidgets('save all writes every unsaved project before quitting', (
      tester,
    ) async {
      setUpProjects();
      final container = await start(tester);
      await rename(tester, container, 'Edited first');
      await openSecond(tester);
      await rename(tester, container, 'Edited second');

      expect(
        await requestExit(tester, answer: 'Save all'),
        AppExitResponse.exit,
      );
      expect(File(firstPath).readAsStringSync(), contains('Edited first'));
      expect(File(secondPath).readAsStringSync(), contains('Edited second'));
      await shutDown(tester);
    });

    testWidgets('quitting without saving drops the changes', (tester) async {
      setUpProjects();
      final container = await start(tester);
      await rename(tester, container, 'Edited');
      expect(
        await requestExit(tester, answer: 'Quit without saving'),
        AppExitResponse.exit,
      );
      await shutDown(tester);

      final restarted = await start(tester);
      expect(activeTabName(restarted), 'First query');
      expect(marker('first'), findsNothing);
      await shutDown(tester);
    });
  });

  testWidgets('renders localized workspace shell', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('nodeql-shell-');
    addTearDown(() => directory.deleteSync(recursive: true));
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        null,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
        child: const NodeQlApp(),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 20));

    expect(find.byType(WorkbenchPage), findsOneWidget);
    expect(find.text('NodeQL'), findsOneWidget);
    expect(find.text('SQLite-Command Output'), findsOneWidget);
    expect(find.text('Query Language'), findsOneWidget);
    expect(find.text('Query 1'), findsOneWidget);
    final mainModeFinder = find.byKey(const ValueKey('workbench-sql-mode'));
    final mainMode = tester.widget<SegmentedButton<SqlAbstractionMode>>(
      mainModeFinder,
    );
    final mainModeContext = tester.element(mainModeFinder);
    expect(
      mainMode.style?.backgroundColor?.resolve({WidgetState.selected}),
      Theme.of(mainModeContext).colorScheme.primaryContainer,
    );
    expect(
      mainMode.style?.foregroundColor?.resolve({WidgetState.selected}),
      Theme.of(mainModeContext).colorScheme.onPrimaryContainer,
    );
    expect(
      mainMode.style?.backgroundColor?.resolve(<WidgetState>{}),
      NodeQlWorkbenchColors.of(mainModeContext).panel,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/appicon/iconv4dark.png',
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-rename-query_1')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('workspace-tab-rename-field')),
      'Customer report',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-rename-submit')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Customer report'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('workspace-tab-add')));
    await tester.pumpAndSettle();
    expect(find.text('Query 2'), findsOneWidget);

    final paletteSearch = find.byType(TextField).first;
    await tester.enterText(paletteSearch, 'sqlSubqueryIn');
    await tester.pump();
    expect(
      find.text(
        'Checks whether a value matches any value returned by a subquery.',
      ),
      findsOneWidget,
    );
    await tester.enterText(paletteSearch, 'sqlCreateIndex');
    await tester.pump();
    expect(
      find.text('Creates an optionally unique index over one or more columns.'),
      findsOneWidget,
    );
    await tester.enterText(paletteSearch, '');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.data_object));
    await tester.pumpAndSettle();
    expect(find.text('SQLite data types'), findsOneWidget);
    expect(
      find.text('The SQLite NULL value: no value or an unknown value.'),
      findsOneWidget,
    );

    final connectionTool = find.byKey(const ValueKey('column-link-tool'));
    expect(connectionTool, findsOneWidget);
    expect(tester.widget<IconButton>(connectionTool).isSelected, isFalse);
    await tester.tap(connectionTool);
    await tester.pump();
    expect(tester.widget<IconButton>(connectionTool).isSelected, isTrue);

    await tester.tap(connectionTool);
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkbenchPage)),
    );
    final browserButton = find.byKey(
      const ValueKey<String>('open-database-browser'),
    );
    expect(browserButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(browserButton).child, isA<Icon>());
    final browserTooltip = find.ancestor(
      of: browserButton,
      matching: find.byType(Tooltip),
    );
    expect(tester.widget<Tooltip>(browserTooltip).message, 'Table browser');
    expect(tester.widget<OutlinedButton>(browserButton).onPressed, isNull);
    final browserDirectory = Directory.systemTemp.createTempSync(
      'nodeql_dbb_shortcut',
    );
    addTearDown(() => browserDirectory.deleteSync(recursive: true));
    final browserDatabasePath =
        '${browserDirectory.path}${Platform.pathSeparator}shortcut.db';
    final browserDatabase = sqlite3.open(browserDatabasePath);
    browserDatabase.execute('''
      CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT);
      INSERT INTO notes (body) VALUES ('Shortcut works');
    ''');
    browserDatabase.close();
    await tester.runAsync(
      () => container
          .read(sqlRuntimeProvider.notifier)
          .attachDatabasePath(browserDatabasePath),
    );
    await tester.pump();
    expect(tester.widget<OutlinedButton>(browserButton).onPressed, isNotNull);
    await tester.tap(browserButton);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey<String>('database-browser-dialog')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('database-browser-close')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey<String>('database-browser-dialog')),
      findsNothing,
    );

    final customSqlButton = find.byKey(
      const ValueKey<String>('toggle-custom-sql'),
    );
    expect(tester.widget<IconButton>(customSqlButton).onPressed, isNotNull);
    expect(
      find.byKey(const ValueKey<String>('custom-sql-input')),
      findsNothing,
    );
    await tester.tap(customSqlButton);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('custom-sql-input')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('sql-ide-pane')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('node-palette')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('workspace-canvas')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('full-output-preview')),
      findsOneWidget,
    );
    expect(find.text('Output preview'), findsOneWidget);
    expect(browserButton, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('close-sql-ide')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('custom-sql-input')),
      findsNothing,
    );

    await tester.tap(paletteSearch);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('database-browser-dialog')),
      findsNothing,
    );

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey<String>('database-browser-dialog')),
      findsOneWidget,
    );
    final databaseBrowserClip = tester.widget<ClipRRect>(
      find.byKey(const ValueKey<String>('database-browser-surface-clip')),
    );
    expect(
      databaseBrowserClip.borderRadius,
      NodeQlSurfaceStyle.standard.largeBorderRadius,
    );
    final databaseBrowserDialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(databaseBrowserDialog.backgroundColor, Colors.transparent);
    expect(databaseBrowserDialog.elevation, 0);
    expect(databaseBrowserDialog.shadowColor, Colors.transparent);
    final databaseBrowserBackground = tester.widget<Material>(
      find.byKey(const ValueKey<String>('database-browser-surface-background')),
    );
    final databaseBrowserBackgroundColor = databaseBrowserBackground.color;
    expect(databaseBrowserBackgroundColor, isNotNull);
    expect(databaseBrowserBackgroundColor!.a, 1);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey<String>('database-browser-dialog')),
      findsNothing,
    );

    final workspaceController = container.read(workspaceProvider.notifier);
    final select = workspaceController.addTemplate(
      BlockType.sqlSelect,
      const Offset(120, 140),
      autoSnap: false,
    );
    final order = workspaceController.addTemplate(
      BlockType.sqlOrderBy,
      const Offset(480, 230),
      autoSnap: false,
    );
    expect(
      workspaceController.connectColumnSource(select.id, order.id),
      isTrue,
    );
    await tester.pump();
    final source = find.byWidgetPredicate(
      (widget) => widget is BlockShape && widget.node.id == select.id,
    );
    final target = find.byWidgetPredicate(
      (widget) => widget is BlockShape && widget.node.id == order.id,
    );
    final ropeMidpoint =
        (tester.getRect(source).centerRight +
            tester.getRect(target).centerLeft) /
        2;
    await tester.tapAt(ropeMidpoint, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final sourceShape = tester.widget<BlockShape>(source);
    final targetShape = tester.widget<BlockShape>(target);
    expect(sourceShape.isSelected, isTrue);
    expect(sourceShape.selectedOutlineColor, const Color(0xFF8ADFFF));
    expect(sourceShape.selectedOutlineHaloColor, const Color(0xD9FFFFFF));
    expect(targetShape.isSelected, isTrue);
    expect(targetShape.selectedOutlineColor, const Color(0xFFFFC078));
    expect(targetShape.selectedOutlineHaloColor, const Color(0xD9FFFFFF));
    final manager = find.byKey(const ValueKey<String>('column-link-manager'));
    expect(manager, findsOneWidget);
    final initialCard = tester.getRect(manager);
    expect(initialCard.top, greaterThan(tester.getRect(source).bottom));
    expect(initialCard.top, greaterThan(tester.getRect(target).bottom));
    expect(initialCard.center.dx, closeTo(ropeMidpoint.dx, 1));

    const pan = Offset(32, 24);
    workspaceController.panBy(pan);
    await tester.pump();
    expect(tester.getRect(manager), initialCard.shift(pan));

    workspaceController.setScale(1.2);
    await tester.pump();
    final zoomedCard = tester.getRect(manager);
    expect(zoomedCard.size, initialCard.size);
    expect(zoomedCard.top, greaterThan(tester.getRect(target).bottom));
    expect(zoomedCard.top, greaterThan(initialCard.top + pan.dy));

    workspaceController.setScale(1);
    workspaceController.panBy(-pan);
    await tester.pump();

    final canvas = tester.getRect(
      find.byKey(const ValueKey<String>('workspace-canvas')),
    );
    final down = Offset(0, canvas.bottom - tester.getRect(target).bottom - 16);
    workspaceController.panBy(down);
    await tester.pump();
    expect(
      tester.getRect(manager).bottom,
      lessThan(tester.getRect(source).top),
    );

    workspaceController.panBy(-down);
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('column-link-manager-close')),
    );
    await tester.pump();
    expect(manager, findsNothing);
    workspaceController.selectColumnLink(order.id);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('column-link-delete')));
    await tester.pump();
    expect(workspaceController.columnLinks(), isEmpty);

    expect(container.read(nodeQlThemeProvider).theme, NodeQlTheme.dark);

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    final settingsSurface = find.byKey(
      const ValueKey<String>('settings-dialog'),
    );
    expect(tester.getSize(settingsSurface).width, closeTo(1600, 1));
    expect(tester.getSize(settingsSurface).height, closeTo(1000, 1));
    expect(tester.getCenter(settingsSurface).dx, closeTo(800, 1));
    expect(tester.getTopLeft(settingsSurface), Offset.zero);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<NodeQlTheme> &&
            widget.value == NodeQlTheme.neoBrutalism,
      ),
      findsNothing,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final searchField = find.byType(TextField).first;
    await tester.tap(searchField);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.pump();
    expect(container.read(nodeQlThemeProvider).theme, NodeQlTheme.dark);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.pumpAndSettle();

    expect(container.read(nodeQlThemeProvider).theme, NodeQlTheme.dark);

    // The theme remains renderable for existing projects, but the NEO
    // keyboard entry point is intentionally unavailable to users.
    unawaited(
      container
          .read(nodeQlThemeProvider.notifier)
          .setTheme(NodeQlTheme.neoBrutalism),
    );
    await tester.pumpAndSettle();

    final activeTabId = container.read(workspaceTabsProvider).activeTabId;
    final brutalRenameButton = tester.widget<IconButton>(
      find.byKey(ValueKey<String>('workspace-tab-rename-$activeTabId')),
    );
    expect(
      brutalRenameButton.style?.fixedSize?.resolve(<WidgetState>{}),
      const Size.square(32),
    );
    expect(
      brutalRenameButton.style?.foregroundColor?.resolve(<WidgetState>{}),
      NodeQlNeoBrutalism.ink,
    );
    expect(
      brutalRenameButton.style?.backgroundColor?.resolve(<WidgetState>{}),
      NodeQlNeoBrutalism.yellow,
    );
    expect(
      brutalRenameButton.style?.side?.resolve(<WidgetState>{})?.width,
      NodeQlNeoBrutalism.borderWidth,
    );
    expect(
      brutalRenameButton.style?.shape?.resolve(<WidgetState>{}),
      isA<RoundedRectangleBorder>().having(
        (shape) => shape.borderRadius,
        'nested workspace tab action radius',
        BorderRadius.circular(
          NodeQlSurfaceStyle.neoBrutalism.innerRadius(
            outerRadius: NodeQlSurfaceStyle.neoBrutalism.radiusSmall,
            gap: 4,
          ),
        ),
      ),
    );

    expect(
      workspaceController.connectColumnSource(select.id, order.id),
      isTrue,
    );
    expect(workspaceController.selectColumnLink(order.id), isTrue);
    await tester.pump();
    final lightSourceShape = tester
        .widgetList<BlockShape>(find.byType(BlockShape))
        .firstWhere((shape) => shape.node.id == select.id);
    final lightTargetShape = tester
        .widgetList<BlockShape>(find.byType(BlockShape))
        .firstWhere((shape) => shape.node.id == order.id);
    expect(lightSourceShape.selectedOutlineColor, const Color(0xFF38BDF8));
    expect(lightSourceShape.selectedOutlineHaloColor, const Color(0xB8000000));
    expect(lightTargetShape.selectedOutlineColor, const Color(0xFFF97316));
    expect(lightTargetShape.selectedOutlineHaloColor, const Color(0xB8000000));
    workspaceController.deleteSelectedColumnLink();
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('run-sqlite')),
          )
          .style
          ?.shape
          ?.resolve(<WidgetState>{}),
      isA<RoundedRectangleBorder>().having(
        (shape) => shape.borderRadius,
        'borderRadius',
        BorderRadius.circular(NodeQlSurfaceStyle.neoBrutalism.radiusMedium),
      ),
    );

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.extension_outlined).first);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('settings-manage-plugins')),
          )
          .style
          ?.shape
          ?.resolve(<WidgetState>{}),
      isA<RoundedRectangleBorder>().having(
        (shape) => shape.borderRadius,
        'borderRadius',
        BorderRadius.circular(NodeQlSurfaceStyle.neoBrutalism.radiusMedium),
      ),
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('settings-manage-plugins')),
        matching: find.byType(ClipRRect),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Manage Plugins'));
    await tester.pumpAndSettle();
    expect(find.text('Plugins'), findsOneWidget);
    expect(find.byType(TabBar), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('install-plugin-manifest')),
          )
          .style
          ?.shape
          ?.resolve(<WidgetState>{}),
      isA<RoundedRectangleBorder>().having(
        (shape) => shape.borderRadius,
        'borderRadius',
        BorderRadius.circular(NodeQlSurfaceStyle.neoBrutalism.radiusMedium),
      ),
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.info_outline_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('About NodeQL and licenses'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/appicon/iconv4dark.png',
      ),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.school_outlined).first);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('settings-tutorial')),
          )
          .style
          ?.shape
          ?.resolve(<WidgetState>{}),
      isA<RoundedRectangleBorder>().having(
        (shape) => shape.borderRadius,
        'borderRadius',
        BorderRadius.circular(NodeQlSurfaceStyle.neoBrutalism.radiusMedium),
      ),
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('settings-tutorial')),
        matching: find.byType(ClipRRect),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Start interactive tutorial'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('workshop-choose-path')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('run-sqlite')), findsNothing);
  });

  testWidgets(
    'execution selector sends all tabs or only the current tab to SQLite',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final runtime = _RecordingSqlRuntimeController();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            translationControllerProvider.overrideWith(
              (_) => _ReadyTranslationController(),
            ),
            pluginPaletteProvider.overrideWith(
              (_) => _ReadyPluginPaletteController(),
            ),
            onboardingLaunchProvider.overrideWith(
              (_) => _SeenOnboardingLaunchController(),
            ),
            sqlRuntimeProvider.overrideWith((_) => runtime),
          ],
          child: const NodeQlApp(),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(WorkbenchPage)),
      );
      final workspace = container.read(workspaceProvider.notifier)
        ..resetWithRoot();
      final tabs = container.read(workspaceTabsProvider.notifier);
      workspace.addTemplate(
        BlockType.sqlSelect,
        workspace.suggestedTemplatePosition(BlockType.sqlSelect),
        defaults: {'table': 'first_table', 'columns': '*'},
      );
      tabs.addTab();
      workspace.addTemplate(
        BlockType.sqlSelect,
        workspace.suggestedTemplatePosition(BlockType.sqlSelect),
        defaults: {'table': 'second_table', 'columns': '*'},
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('run-sqlite')));
      await tester.pump();
      expect(
        runtime.executedSql.last,
        'SELECT * FROM first_table;\nSELECT * FROM second_table;',
      );
      final selector = find.byKey(
        const ValueKey<String>('workspace-execution-mode'),
      );
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('workspace-execution-activeTab')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PopupMenuButton<WorkspaceExecutionMode>>(selector)
            .initialValue,
        WorkspaceExecutionMode.activeTab,
      );
      await tester.tap(find.byKey(const ValueKey<String>('run-sqlite')));
      await tester.pump();
      expect(runtime.executedSql.last, 'SELECT * FROM second_table;');
      final firstTab = find.byKey(
        const ValueKey<String>('workspace-tab-query_1'),
      );
      await tester.tapAt(tester.getTopLeft(firstTab) + const Offset(25, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('run-sqlite')));
      await tester.pump();
      expect(runtime.executedSql.last, 'SELECT * FROM first_table;');
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('workspace-execution-allTabs')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('run-sqlite')));
      await tester.pump();
      expect(
        runtime.executedSql.last,
        'SELECT * FROM first_table;\nSELECT * FROM second_table;',
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final modifier in [
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.controlLeft,
  ]) {
    testWidgets('copies nodes between query tabs using ${modifier.keyLabel}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            translationControllerProvider.overrideWith(
              (_) => _ReadyTranslationController(),
            ),
            pluginPaletteProvider.overrideWith(
              (_) => _ReadyPluginPaletteController(),
            ),
            onboardingLaunchProvider.overrideWith(
              (_) => _SeenOnboardingLaunchController(),
            ),
          ],
          child: const NodeQlApp(),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(WorkbenchPage)),
      );
      final workspace = container.read(workspaceProvider.notifier)
        ..resetWithRoot();
      final select = workspace.addTemplate(
        BlockType.sqlSelect,
        workspace.suggestedTemplatePosition(BlockType.sqlSelect),
        defaults: {'columns': '*', 'table': 'customers'},
      );
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getTopLeft(find.byKey(ValueKey<String>(select.id))) +
            const Offset(10, 12),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(workspace.state.selectedBlockIds, {select.id});

      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(modifier);
      expect(workspace.canPasteNodes, isTrue);
      await tester.tap(find.byKey(const ValueKey<String>('workspace-tab-add')));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      final pasted = workspace.state.roots.single.next!;
      expect(pasted.inputs['table'], 'customers');
      expect(pasted.id, isNot(select.id));
      expect(workspace.state.selectedBlockIds, {pasted.id});

      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(workspace.state.roots.single.next, isNull);

      // Tab buttons must return keyboard focus to the canvas, including when
      // switching to an existing query rather than adding a new one.
      final sourceTab = find.byKey(
        const ValueKey<String>('workspace-tab-query_1'),
      );
      await tester.tapAt(tester.getTopLeft(sourceTab) + const Offset(25, 20));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(
        workspace.allBlocks().where((node) => node.type == BlockType.sqlSelect),
        hasLength(2),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('context menu copies a selection and pastes on empty canvas', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
        child: const NodeQlApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkbenchPage)),
    );
    final workspace = container.read(workspaceProvider.notifier)
      ..resetWithRoot();
    final select = workspace.addTemplate(
      BlockType.sqlSelect,
      workspace.suggestedTemplatePosition(BlockType.sqlSelect),
      defaults: {'table': 'customers'},
    );
    final where = workspace.addTemplate(
      BlockType.sqlWhere,
      workspace.suggestedTemplatePosition(BlockType.sqlWhere),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getTopLeft(find.byKey(ValueKey<String>(select.id))) +
          const Offset(10, 12),
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(
      tester.getTopLeft(find.byKey(ValueKey<String>(where.id))) +
          const Offset(10, 12),
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(workspace.state.selectedBlockIds, {select.id, where.id});
    await tester.tapAt(
      tester.getTopLeft(find.byKey(ValueKey<String>(select.id))) +
          const Offset(10, 12),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(workspace.state.selectedBlockIds, {select.id, where.id});
    await tester.tap(find.text('Copy nodes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('workspace-tab-add')));
    await tester.pumpAndSettle();
    workspace.zoomAt(Offset.zero, 0.8);
    workspace.panBy(const Offset(-25, 30));
    await tester.pump();
    final canvas = find.byKey(const ValueKey<String>('workspace-canvas'));
    const localPosition = Offset(460, 340);
    final expectedPosition =
        (localPosition - workspace.state.pan) / workspace.state.scale;
    await tester.tapAt(
      tester.getTopLeft(canvas) + localPosition,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste nodes'));
    await tester.pumpAndSettle();
    final copied = workspace.allBlocks().firstWhere(
      (node) => node.type == BlockType.sqlSelect,
    );
    expect(copied.position, expectedPosition);
    expect(copied.next!.type, BlockType.sqlWhere);
    expect(workspace.state.selectedBlockIds, {copied.id, copied.next!.id});

    // Text fields continue to use the system clipboard without pasting nodes.
    final activeTabId = container.read(workspaceTabsProvider).activeTabId;
    await tester.tap(
      find.byKey(ValueKey<String>('workspace-tab-rename-$activeTabId')),
    );
    await tester.pumpAndSettle();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.getData' => {'text': 'Copied name'},
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      },
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey<String>('workspace-tab-rename-field')),
          )
          .controller!
          .text,
      'Copied name',
    );
    expect(workspace.allBlocks(), hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('workspace tab navigation cycles and reveals the selected tab', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
        child: const NodeQlApp(),
      ),
    );
    await tester.pumpAndSettle();
    final bar = find.byKey(const ValueKey<String>('workspace-tabs-bar'));
    final container = ProviderScope.containerOf(tester.element(bar));
    final tabs = container.read(workspaceTabsProvider.notifier);
    final first = tabs.state.activeTabId;
    for (var i = 2; i <= 8; i++) {
      tabs.addTab(name: 'Workspace query $i');
    }
    tabs.selectTab(first);
    await tester.pumpAndSettle();
    final second = tabs.state.tabs[1].id;
    final last = tabs.state.tabs.last.id;
    final lastTab = find.byKey(ValueKey<String>('workspace-tab-$last'));
    expect(lastTab.hitTestable(), findsNothing);

    Future<void> keyboardSwitch({bool backwards = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (backwards) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      if (backwards) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await tester.showKeyboard(find.byType(TextField).first);
    await keyboardSwitch();
    expect(tabs.state.activeTabId, second);
    await keyboardSwitch(backwards: true);
    expect(tabs.state.activeTabId, first);
    await keyboardSwitch(backwards: true);
    expect(tabs.state.activeTabId, last);
    expect(lastTab.hitTestable(), findsOneWidget);
    await keyboardSwitch();
    expect(tabs.state.activeTabId, first);
    expect(
      find.byKey(ValueKey<String>('workspace-tab-$first')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets(
    'wheel, touch and trackpad gestures switch tabs over the tab bar',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            translationControllerProvider.overrideWith(
              (_) => _ReadyTranslationController(),
            ),
            pluginPaletteProvider.overrideWith(
              (_) => _ReadyPluginPaletteController(),
            ),
            onboardingLaunchProvider.overrideWith(
              (_) => _SeenOnboardingLaunchController(),
            ),
          ],
          child: const NodeQlApp(),
        ),
      );
      await tester.pumpAndSettle();
      final bar = find.byKey(const ValueKey<String>('workspace-tabs-bar'));
      final container = ProviderScope.containerOf(tester.element(bar));
      final tabs = container.read(workspaceTabsProvider.notifier);
      final first = tabs.state.activeTabId;
      tabs.addTab();
      final second = tabs.state.activeTabId;
      tabs.addTab();
      final third = tabs.state.activeTabId;
      tabs.selectTab(first);
      await tester.pumpAndSettle();
      final barCenter = tester.getCenter(bar);

      Future<void> scroll(
        Offset delta, {
        PointerDeviceKind kind = PointerDeviceKind.mouse,
      }) async {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            kind: kind,
            position: barCenter,
            scrollDelta: delta,
          ),
        );
        await tester.pump();
      }

      await scroll(const Offset(0, 20));
      expect(tabs.state.activeTabId, second);
      await scroll(const Offset(0, -20));
      expect(tabs.state.activeTabId, first);
      await tester.dragFrom(barCenter, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(tabs.state.activeTabId, second);
      await tester.dragFrom(barCenter, const Offset(100, 0));
      await tester.pumpAndSettle();
      expect(tabs.state.activeTabId, first);

      final trackpad = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await trackpad.panZoomStart(barCenter);
      await trackpad.panZoomUpdate(
        barCenter,
        pan: const Offset(100, 0),
        scale: 1.5,
      );
      await trackpad.panZoomEnd();
      expect(tabs.state.activeTabId, first);
      await trackpad.panZoomStart(barCenter);
      await trackpad.panZoomUpdate(barCenter, pan: const Offset(100, 10));
      await trackpad.panZoomEnd();
      await tester.pump();
      expect(tabs.state.activeTabId, third);

      // Horizontal scroll signals may arrive in bursts, including momentum.
      for (var i = 0; i < 4; i++) {
        await scroll(const Offset(20, 0), kind: PointerDeviceKind.trackpad);
      }
      expect(tabs.state.activeTabId, first);
      await tester.pump(const Duration(milliseconds: 200));
      await scroll(const Offset(-60, 0), kind: PointerDeviceKind.trackpad);
      expect(tabs.state.activeTabId, third);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('trackpad swipes move the workspace without zooming', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
        child: const NodeQlApp(),
      ),
    );
    await tester.pumpAndSettle();

    final canvas = find.byKey(const ValueKey<String>('workspace-canvas'));
    final container = ProviderScope.containerOf(tester.element(canvas));
    final focalPoint = tester.getCenter(canvas);
    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    container.read(workspaceProvider.notifier).setScale(1.25);
    await tester.pump();
    final initial = container.read(workspaceProvider);

    await trackpad.panZoomStart(focalPoint);
    for (final pan in [const Offset(80, 48), const Offset(-40, -60)]) {
      await trackpad.panZoomUpdate(focalPoint, pan: pan);
      await tester.pump();
      final workspace = container.read(workspaceProvider);
      expect(workspace.scale, initial.scale);
      expect(workspace.pan, initial.pan + pan);
    }
    await trackpad.panZoomEnd();

    const scroll = Offset(-25, 35);
    final beforeScroll = container.read(workspaceProvider);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.trackpad,
        position: focalPoint,
        scrollDelta: scroll,
      ),
    );
    await tester.pump();
    expect(container.read(workspaceProvider).scale, initial.scale);
    expect(container.read(workspaceProvider).pan, beforeScroll.pan - scroll);

    await trackpad.panZoomStart(focalPoint);
    await trackpad.panZoomUpdate(focalPoint, scale: 1.2);
    await trackpad.panZoomUpdate(focalPoint, scale: 1.4);
    await tester.pump();
    expect(container.read(workspaceProvider).scale, closeTo(1.75, 0.001));
    await trackpad.panZoomUpdate(focalPoint, scale: 1);
    await tester.pump();
    expect(container.read(workspaceProvider).scale, initial.scale);
    await trackpad.panZoomEnd();

    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: focalPoint,
        scrollDelta: const Offset(0, 120),
      ),
    );
    expect(container.read(workspaceProvider).scale, lessThan(initial.scale));
  });

  testWidgets('deletes a workspace tab after confirmation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
        child: const NodeQlApp(),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 20));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkbenchPage)),
    );
    final tabs = container.read(workspaceTabsProvider.notifier);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey<String>('workspace-tab-delete-query_1')),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey<String>('workspace-tab-add')));
    await tester.pumpAndSettle();
    final disposableId = tabs.state.activeTabId;
    expect(tabs.state.tabs, hasLength(2));
    expect(
      tester
          .widget<IconButton>(
            find.byKey(ValueKey<String>('workspace-tab-delete-$disposableId')),
          )
          .onPressed,
      isNotNull,
    );
    final deleteButton = find.byKey(
      ValueKey<String>('workspace-tab-delete-$disposableId'),
    );
    await tester.ensureVisible(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(find.text('Delete workspace?'), findsOneWidget);
    expect(
      find.text(
        'The workspace "Query 2" and all of its contents will be permanently deleted.',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-delete-confirm')),
    );
    await tester.pumpAndSettle();

    expect(tabs.state.tabs, hasLength(1));
    expect(tabs.state.activeTabId, 'query_1');
    expect(
      find.byKey(ValueKey<String>('workspace-tab-$disposableId')),
      findsNothing,
    );
  });

  testWidgets(
    'JOIN bridge edits scoped columns, changes outcome and undoes it',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = ProviderContainer(
        overrides: [
          translationControllerProvider.overrideWith(
            (_) => _ReadyTranslationController(locale: const Locale('de')),
          ),
          sqlModeProvider.overrideWith(
            (_) => SqlModeController.session(
              initialMode: SqlAbstractionMode.advanced,
            ),
          ),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
          sqlRuntimeProvider.overrideWith(
            (_) => SqlRuntimeController(
              initialState: const SqlRuntimeState(
                schemas: [
                  TableSchema(name: 'customers', columns: ['id', 'name']),
                  TableSchema(name: 'orders', columns: ['id', 'customer_id']),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final workspace = container.read(workspaceProvider.notifier)
        ..resetWithRoot();
      final select = workspace.addTemplate(
        BlockType.sqlSelect,
        const Offset(120, 178),
      );
      workspace.updateInput(select, 'table', 'customers');
      workspace.updateInput(select, 'table_alias', 'c');
      final join = workspace.addTemplate(
        BlockType.sqlJoin,
        const Offset(120, 234),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const NodeQlApp(),
        ),
      );
      await tester.pumpAndSettle();

      final search = find.byType(TextField).first;
      final paletteJoin = find.byKey(
        const ValueKey('palette-draggable-sqlJoin'),
      );
      await tester.enterText(search, 'join');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: paletteJoin, matching: find.text('JOIN')),
        findsOneWidget,
      );
      expect(find.text('JOIN'), findsNWidgets(2));

      await container
          .read(sqlModeProvider.notifier)
          .setMode(SqlAbstractionMode.simple);
      await tester.enterText(search, 'tabellen verbinden');
      await tester.pumpAndSettle();
      final simpleTitle = find.text('Tabellen verbinden');
      expect(
        find.descendant(of: paletteJoin, matching: simpleTitle),
        findsOneWidget,
      );
      expect(simpleTitle, findsNWidgets(2));
      expect(find.text('JOIN'), findsNothing);

      Future<void> choose(String key, String option) async {
        await tester.tap(find.byKey(ValueKey('inline-slot-${join.id}-$key')));
        await tester.pumpAndSettle();
        final overlay = find.byKey(const ValueKey('inline-option-overlay'));
        expect(overlay, findsOneWidget);
        await tester.tap(
          find.descendant(of: overlay, matching: find.text(option)),
        );
        await tester.pumpAndSettle();
      }

      await choose('table', 'orders');
      await choose('left_column', 'c.id');
      await choose('right_column', 'orders.customer_id');
      for (final (key, label) in [
        ('left_column', 'c.id'),
        ('right_column', 'orders.customer_id'),
      ]) {
        _expectSlotLabelCentered(
          tester,
          find.byKey(ValueKey('inline-slot-${join.id}-$key')),
          label,
        );
      }
      await tester.tap(find.byKey(ValueKey('join-outcome-${join.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Welche Zeilen sollen bleiben?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('join-kind-LEFT')));
      await tester.pumpAndSettle();
      expect(join.inputs['join_type'], 'LEFT');
      expect(
        const SqlCompiler().compileWorkspace(workspace.state.roots).sql,
        contains('LEFT JOIN orders ON c.id = orders.customer_id'),
      );
      workspace.undo();
      await tester.pumpAndSettle();
      expect(workspace.findAnyNodeById(join.id)!.inputs['join_type'], 'INNER');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('SELECT picker offers joined columns from the connected query', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer(
      overrides: [
        translationControllerProvider.overrideWith(
          (_) => _ReadyTranslationController(locale: const Locale('de')),
        ),
        sqlModeProvider.overrideWith(
          (_) =>
              SqlModeController.session(initialMode: SqlAbstractionMode.simple),
        ),
        pluginPaletteProvider.overrideWith(
          (_) => _ReadyPluginPaletteController(),
        ),
        onboardingLaunchProvider.overrideWith(
          (_) => _SeenOnboardingLaunchController(),
        ),
        sqlRuntimeProvider.overrideWith(
          (_) => SqlRuntimeController(
            initialState: const SqlRuntimeState(
              schemas: [
                TableSchema(name: 'Orders', columns: ['id', 'customer_id']),
                TableSchema(name: 'Customers', columns: ['id', 'company,name']),
                TableSchema(name: 'Unrelated', columns: ['other_id']),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final workspace = container.read(workspaceProvider.notifier)
      ..resetWithRoot();
    final select = workspace.addTemplate(
      BlockType.sqlSelect,
      workspace.suggestedTemplatePosition(BlockType.sqlSelect),
      defaults: {'table': 'Orders', 'columns': 'id'},
    );
    workspace.addTemplate(
      BlockType.sqlJoin,
      const Offset(700, 500),
      defaults: {'table': 'Unrelated'},
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NodeQlApp()),
    );
    await tester.pumpAndSettle();

    final columnsSlot = find.byKey(
      ValueKey('inline-slot-${select.id}-columns'),
    );
    Finder option(String label) => find.widgetWithText(CheckboxListTile, label);
    Future<void> openPicker() async {
      await tester.tap(columnsSlot);
      await tester.pumpAndSettle();
    }

    Future<void> showOption(Finder choice) async {
      await tester.scrollUntilVisible(
        choice,
        80,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
    }

    await openPicker();
    expect(tester.widget<CheckboxListTile>(option('id')).value, isTrue);
    expect(option('other_id'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final join = workspace.addTemplate(
      BlockType.sqlJoin,
      select.position + Offset(0, workspace.blockHeight(select)),
      defaults: {
        'table': 'Customers',
        'table_alias': 'c',
        'left_column': 'Orders.customer_id',
        'right_column': 'c.id',
      },
    );
    expect(select.next, same(join));
    await tester.pumpAndSettle();
    await openPicker();
    expect(tester.widget<CheckboxListTile>(option('Orders.id')).value, isTrue);
    final customerId = option('c.id');
    await showOption(customerId);
    expect(tester.widget<CheckboxListTile>(customerId).value, isFalse);
    expect(option('Unrelated.other_id'), findsNothing);
    final company = option('c."company,name"');
    await showOption(company);
    await tester.tap(company);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    _expectSlotLabelCentered(
      tester,
      columnsSlot,
      'Orders.id, c."company,name"',
    );

    final sql = const SqlCompiler().compileWorkspace(workspace.state.roots).sql;
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    db.execute('''
      CREATE TABLE Orders(id, customer_id);
      CREATE TABLE Customers(id, "company,name");
      INSERT INTO Orders VALUES (42, 8);
      INSERT INTO Customers VALUES (8, 'Acme');
    ''');
    final result = db.select(sql);
    expect(result.columnNames, ['id', 'company,name']);
    expect(result.single.values, [42, 'Acme']);

    await openPicker();
    await showOption(company);
    expect(tester.widget<CheckboxListTile>(company).value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closes schema options after workspace mutations', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer(
      overrides: [
        translationControllerProvider.overrideWith(
          (_) => _ReadyTranslationController(),
        ),
        pluginPaletteProvider.overrideWith(
          (_) => _ReadyPluginPaletteController(),
        ),
        onboardingLaunchProvider.overrideWith(
          (_) => _SeenOnboardingLaunchController(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NodeQlApp()),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 20));

    final workspace = container.read(workspaceProvider.notifier);
    final update = workspace.addTemplate(
      BlockType.sqlUpdate,
      const Offset(40, 260),
    );
    await tester.pumpAndSettle();

    final filterSlot = find.byKey(
      ValueKey<String>('inline-slot-${update.id}-where_column'),
    );
    final operatorSlot = find.byKey(
      ValueKey<String>('inline-slot-${update.id}-operator'),
    );
    expect(filterSlot, findsOneWidget);
    expect(operatorSlot, findsOneWidget);

    await tester.tap(filterSlot);
    await tester.pumpAndSettle();
    final firstOverlay = find.byKey(const ValueKey('inline-option-overlay'));
    expect(firstOverlay, findsOneWidget);
    await tester.tap(
      find.descendant(of: firstOverlay, matching: find.text('id')),
    );
    await tester.pumpAndSettle();
    expect(firstOverlay, findsNothing);

    await tester.tap(operatorSlot);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inline-option-overlay')), findsOneWidget);

    final select = workspace.addTemplate(
      BlockType.sqlSelect,
      const Offset(500, 260),
    );
    await tester.pumpAndSettle();

    expect(workspace.findAnyNodeById(select.id), isNotNull);
    expect(find.byKey(const ValueKey('inline-option-overlay')), findsNothing);
    expect(tester.takeException(), isNull);

    workspace.selectAt(update.position + const Offset(10, 10));
    workspace.deleteSelected();
    await tester.pumpAndSettle();

    expect(workspace.findAnyNodeById(update.id), isNull);
    expect(find.byKey(const ValueKey('inline-option-overlay')), findsNothing);
  });

  testWidgets('value palette nodes only drop into a compatible input slot', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer(
      overrides: [
        translationControllerProvider.overrideWith(
          (_) => _ReadyTranslationController(),
        ),
        pluginPaletteProvider.overrideWith(
          (_) => _ReadyPluginPaletteController(),
        ),
        onboardingLaunchProvider.overrideWith(
          (_) => _SeenOnboardingLaunchController(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NodeQlApp()),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 20));

    final workspace = container.read(workspaceProvider.notifier);
    final where = workspace.addTemplate(
      BlockType.sqlWhere,
      const Offset(360, 240),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('SQLite data types'));
    await tester.pumpAndSettle();
    final textValue = find.byKey(
      const ValueKey<String>('palette-draggable-sqlite.datatype.text'),
    );
    final valueSlot = find.byKey(
      ValueKey<String>('inline-slot-${where.id}-value'),
    );
    expect(textValue, findsOneWidget);
    expect(valueSlot, findsOneWidget);

    final dataTypeColor = tester
        .widget<BlockShape>(
          find.descendant(of: textValue, matching: find.byType(BlockShape)),
        )
        .color;
    Color? emptySlotColor(String input) {
      final field =
          tester
                  .widget<GestureDetector>(
                    find.byKey(
                      ValueKey<String>('inline-slot-${where.id}-$input'),
                    ),
                  )
                  .child
              as Container;
      return (field.decoration as BoxDecoration).color;
    }

    expect(emptySlotColor('value'), dataTypeColor);
    final regularSlotColor = emptySlotColor('operator');
    expect(regularSlotColor, isNot(dataTypeColor));
    expect(emptySlotColor('column'), regularSlotColor);

    workspace.updateInput(where, 'value', '42');
    await tester.pumpAndSettle();
    expect(emptySlotColor('value'), regularSlotColor);
    workspace.updateInput(where, 'value', '');
    await tester.pumpAndSettle();
    expect(emptySlotColor('value'), dataTypeColor);

    await tester.tap(textValue);
    await tester.pumpAndSettle();
    expect(reporterForInput(where, 'value'), isNull);
    expect(
      workspace.allBlocks().where((node) => node.type == BlockType.sqlText),
      isEmpty,
    );

    final dragOffset =
        tester.getCenter(valueSlot) - tester.getCenter(textValue);
    await tester.drag(textValue, dragOffset);
    await tester.pumpAndSettle();

    expect(reporterForInput(where, 'value')?.type, BlockType.sqlText);
    expect(
      workspace.allBlocks().where((node) => node.type == BlockType.sqlText),
      isEmpty,
    );
  });

  testWidgets(
    'RTL mirrors docks and palette while keeping canvas coordinates stable',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final directory = Directory.systemTemp.createTempSync('nodeql-rtl-');
      addTearDown(() => directory.deleteSync(recursive: true));
      const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        (_) async => directory.path,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          pathProvider,
          null,
        ),
      );
      final translations = _RtlTranslationController();
      final container = ProviderContainer(
        overrides: [
          translationControllerProvider.overrideWith((_) => translations),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const NodeQlApp(),
        ),
      );
      await tester.pumpAndSettle();
      final workspace = container.read(workspaceProvider.notifier);
      workspace.resetWithRoot();
      await tester.pumpAndSettle();
      final root = workspace.allBlocks().first;
      final position = root.position;
      final palette = find.byKey(const ValueKey('node-palette'));
      final canvas = find.byKey(const ValueKey('workspace-canvas'));
      final output = find.byKey(const ValueKey('sqlite-command-output-window'));
      for (final tag in ['ar', 'en', 'ar', 'en']) {
        await translations.setLocaleTag(tag);
        await tester.pumpAndSettle();
        final paletteRect = tester.getRect(palette);
        final canvasRect = tester.getRect(canvas);
        final outputRect = tester.getRect(output);
        if (tag == 'ar') {
          expect(outputRect.right, lessThanOrEqualTo(canvasRect.left + 1));
          expect(canvasRect.right, lessThanOrEqualTo(paletteRect.left));
        } else {
          expect(paletteRect.right, lessThanOrEqualTo(canvasRect.left));
          expect(canvasRect.right, lessThanOrEqualTo(outputRect.left + 1));
        }
        final block = find.byWidgetPredicate(
          (widget) => widget is BlockShape && widget.node.id == root.id,
        );
        final blockRect = tester.getRect(block);
        expect(blockRect.left, greaterThanOrEqualTo(canvasRect.left));
        expect(blockRect.left, lessThan(canvasRect.right));
        expect(root.position, position);
        expect(tester.takeException(), isNull);
      }
      await translations.setLocaleTag('ar');
      await tester.pumpAndSettle();
      final layouts = container.read(workbenchLayoutProvider.notifier);
      for (final mode in RuntimePanelLayoutMode.values) {
        layouts.setRuntimePanelLayout(mode);
        await tester.pumpAndSettle();
        final canvasRect = tester.getRect(canvas);
        final commandRect = tester.getRect(output);
        if (mode == RuntimePanelLayoutMode.commandBottom) {
          expect(commandRect.top, greaterThanOrEqualTo(canvasRect.bottom));
        } else {
          expect(commandRect.right, lessThanOrEqualTo(canvasRect.left + 1));
        }
      }
      layouts.setRuntimePanelLayout(RuntimePanelLayoutMode.rightSplit);
      await tester.pumpAndSettle();
      final paletteRect = tester.getRect(palette);
      await tester.dragFrom(
        Offset(paletteRect.left - 4, 500),
        const Offset(-40, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(palette).width, greaterThan(paletteRect.width));
      final outputRect = tester.getRect(output);
      await tester.dragFrom(
        Offset(outputRect.right - 4, outputRect.top + 100),
        const Offset(30, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(output).width, greaterThan(outputRect.width));
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.byKey(const ValueKey('settings-close'))).dx,
        lessThan(100),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('settings-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-workshop')));
      await tester.pumpAndSettle();
      final workshopCanvas = tester.getRect(
        find.byKey(const ValueKey('workshop-workspace-canvas')),
      );
      expect(
        tester.getRect(output).right,
        lessThanOrEqualTo(workshopCanvas.left + 1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('switches onboarding languages and opens a pending catalog', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('nodeql-onboarding-');
    addTearDown(() => directory.deleteSync(recursive: true));
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        null,
      ),
    );
    final settings = File('${directory.path}/locale.json');
    final repository = _OnboardingTranslationRepository();
    late TranslationController translations;
    await tester.runAsync(() async {
      translations = TranslationController(
        repository,
        settingsFile: () async => settings,
        appVersion: () async => '1.0.0',
      );
      while (translations.state.loading) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          translationControllerProvider.overrideWith((_) => translations),
          pluginPaletteProvider.overrideWith(
            (_) => _ReadyPluginPaletteController(),
          ),
          onboardingLaunchProvider.overrideWith(
            (_) => _SeenOnboardingLaunchController(),
          ),
        ],
        child: const NodeQlApp(),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 20));

    await tester.tap(find.byKey(const ValueKey<String>('open-onboarding')));
    await tester.pumpAndSettle();

    expect(find.text('Choose nodes'), findsOneWidget);
    final toolbarControls = find.byKey(
      const ValueKey('toolbar-language-controls'),
    );
    final walkthrough = find.byType(NodeQlOnboardingOverlay);
    expect(
      find.descendant(
        of: toolbarControls,
        matching: find.byKey(const ValueKey('toolbar-language-selector')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: walkthrough,
        matching: find.byType(DropdownButton<String>),
      ),
      findsNothing,
    );
    expect(
      tester.getRect(toolbarControls).bottom,
      lessThanOrEqualTo(tester.getRect(walkthrough).top),
    );
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pumpAndSettle();
    expect(find.text('Connect nodes'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toolbar-language-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deutsch').last);
    await tester.pumpAndSettle();
    expect(find.text('Nodes verbinden'), findsOneWidget);
    expect(find.text('Weiter'), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toolbar-language-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français').last);
    await tester.pumpAndSettle();
    expect(translations.state.locale.toLanguageTag(), 'fr');
    expect(find.text('Connecter les nœuds'), findsOneWidget);
    expect(find.text('Suivant'), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('toolbar-manage-languages')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(translations.state.syncing, isTrue);
    expect(find.text('English'), findsWidgets);
    repository.manifest.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.textContaining('offline'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Connecter les nœuds'), findsOneWidget);

    repository.manifest = Completer<TranslationManifest>()
      ..complete(
        TranslationManifest(
          generatedAt: DateTime.utc(2026, 11, 27),
          minimumAppVersion: '0.1.0',
          languages: [
            TranslationLanguage(
              locale: 'de',
              nativeName: 'Deutsch',
              direction: TranslationDirection.ltr,
              revision: 2,
              completion: 100,
              downloadUrl: Uri.https('kartoffelspalt.github.io', '/de.json'),
              sha256: '0' * 64,
              size: 100,
            ),
          ],
        ),
      );
    await tester.tap(find.byKey(const ValueKey('toolbar-manage-languages')));
    await tester.pumpAndSettle();
    expect(find.text('Deutsch'), findsOneWidget);
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(translations.state.installed['de']?.revision, 2);
    await tester.tap(find.text('Deutsch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schließen'));
    await tester.pumpAndSettle();
    expect(find.text('Abfragen verbinden'), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('onboarding-skip')));
    await tester.pumpAndSettle();
    expect(find.text('Abfragen verbinden'), findsNothing);
  });
}

class _ReadyPluginPaletteController extends PluginPaletteController {
  _ReadyPluginPaletteController()
    : super(httpClient: MockClient((_) async => http.Response('', 200)));

  @override
  Future<void> reload() async {
    state = const PluginPaletteState();
  }
}

class _SeenOnboardingLaunchController extends OnboardingLaunchController {
  _SeenOnboardingLaunchController() : super(initiallySeen: true);

  @override
  Future<void> initialize() async {}
}

class _WorkshopTranslationController extends _ReadyTranslationController {
  _WorkshopTranslationController() {
    final decoded =
        jsonDecode(File('assets/translations/en.json').readAsStringSync())
            as Map<String, dynamic>;
    final messages = (decoded['messages'] as Map<String, dynamic>).map(
      (key, value) => MapEntry(key, value as String),
    );
    state = TranslationState(
      loading: false,
      catalog: TranslationCatalog(
        locale: 'en',
        messages: messages,
        englishMessages: messages,
      ),
    );
  }
}

class _RecordingSqlRuntimeController extends SqlRuntimeController {
  final executedSql = <String>[];

  @override
  Future<void> executeProgram(
    SqliteProgram program, {
    bool allowOtherFiles = false,
  }) async {
    executedSql.add(const SqliteDialectRenderer().render(program).sql);
  }
}

void _expectSlotLabelCentered(WidgetTester tester, Finder slot, String label) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: slot, matching: find.text(label)),
  );
  final firstGlyph = paragraph
      .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 1))
      .single;
  final labelCenter = paragraph.localToGlobal(firstGlyph.toRect().center);
  expect(labelCenter.dy, closeTo(tester.getCenter(slot).dy, 0.5));
}

class _ReadyTranslationController extends TranslationController {
  _ReadyTranslationController({Locale locale = const Locale('en')})
    : super(
        _WidgetTestTranslationRepository(),
        appVersion: () async => '1.0.0',
      ) {
    const messages = {
      'app.name': 'NodeQL',
      'project.closeTitle': 'Close project',
      'project.closeMessage': 'Save changes to {name} before closing?',
      'project.closeCancel': 'Cancel',
      'project.closeDiscard': 'Close without saving',
      'project.closeSave': 'Save and close',
      'project.unsaved': 'Unsaved changes',
      'project.quitTitle': 'Quit NodeQL',
      'project.quitMessage': 'Unsaved changes in: {names}',
      'project.quitDiscard': 'Quit without saving',
      'project.quitSave': 'Save all',
      'toolbar.mountDatabase': 'Mount .db',
      'toolbar.browseDatabase': 'Table browser',
      'toolbar.runSql': 'Run SQLite',
      'toolbar.connectColumns': 'Connect column sources',
      'toolbar.simple': 'Simple',
      'toolbar.advanced': 'Advanced',
      'toolbar.settings': 'Settings',
      'toolbar.workshop': 'Workshop',
      'tutorial.window.title': 'NodeQL Workshop',
      'tutorial.window.subtitle':
          'Isolated learning area · real nodes · live SQLite',
      'tutorial.window.paths': 'Learning paths',
      'tutorial.window.close': 'Leave workshop',
      'tutorial.window.emptyTitle': 'Choose a learning path to begin',
      'tutorial.window.emptyBody':
          'This learning area is isolated from your projects.',
      'tutorial.window.guide.pick': '1 · Choose a learning path',
      'tutorial.window.guide.build': '2 · Drag and connect nodes',
      'tutorial.window.guide.check': '3 · Check your solution',
      'workspace.rope.title': 'Selected rope',
      'workspace.rope.source': 'Source',
      'workspace.rope.target': 'Target',
      'workspace.rope.delete': 'Delete rope',
      'workspace.copy': 'Copy nodes',
      'workspace.paste': 'Paste nodes',
      'settings.title': 'Settings',
      'settings.plugins': 'Manage Plugins',
      'settings.languages': 'Manage Languages',
      'settings.tutorial': 'Start interactive tutorial',
      'settings.about': 'About NodeQL and licenses',
      'plugins.title': 'Plugins',
      'plugins.installedTab': 'Installed',
      'plugins.repositoriesTab': 'Repositories',
      'plugins.reload': 'Reload',
      'plugins.install': 'Install',
      'common.close': 'Close',
      'tabs.add': 'Create query tab',
      'tabs.executionOrder': 'Query execution order',
      'tabs.executionMode': 'Choose which workspace tabs to run',
      'tabs.runAll': 'All tabs in order',
      'tabs.runCurrent': 'Current tab only',
      'tabs.dragToReorder': 'Drag to change execution order',
      'tabs.defaultName': 'Query {number}',
      'tabs.rename': 'Rename tab',
      'tabs.renameTitle': 'Rename query tab',
      'tabs.name': 'Tab name',
      'tabs.delete': 'Delete workspace',
      'tabs.deleteTitle': 'Delete workspace?',
      'tabs.deleteMessage':
          'The workspace "{name}" and all of its contents will be permanently deleted.',
      'tabs.deleteLastDisabled': 'The last workspace cannot be deleted.',
      'common.cancel': 'Cancel',
      'common.ok': 'OK',
      'common.delete': 'Delete',
      'palette.search': 'Search command',
      'palette.category.dql': 'Query data',
      'palette.category.queryLanguage': 'Query Language',
      'palette.category.dataTypes': 'SQLite data types',
      'palette.rail.queryLanguage': 'Query Language',
      'palette.rail.dataTypes': 'SQLite data types',
      'runtime.sqlOutput': '-- SQLite output --',
      'runtime.sqlCommandOutput': 'SQLite-Command Output',
      'runtime.customSql': 'Custom SQLite',
      'runtime.customSqlHint': 'Write SQLite directly',
      'runtime.localCompletion': 'Local smart completion',
      'runtime.ideTitle': 'SQLite editor',
      'runtime.ideSubtitle': 'Write and run SQLite with schema completion',
      'runtime.outputPreview': 'Output preview',
      'runtime.showNodeWorkspace': 'Show visual node workspace',
      'runtime.showGeneratedSql': 'Show generated SQLite',
      'runtime.runCustomSql': 'Run custom SQLite',
      'runtime.copySql': 'Copy SQLite',
      'runtime.noResults': 'No results',
    };
    state = TranslationState(
      locale: locale,
      loading: false,
      catalog: TranslationCatalog(
        locale: locale.languageCode,
        messages: messages,
        englishMessages: messages,
      ),
    );
  }

  @override
  Future<void> initialize() async {}
}

class _WidgetTestTranslationRepository implements TranslationRepository {
  @override
  Future<TranslationManifest> fetchManifest() async => TranslationManifest(
    generatedAt: DateTime.utc(2026, 6, 14),
    minimumAppVersion: '0.1.0',
    languages: const [],
  );

  @override
  Future<TranslationPackage> install(TranslationLanguage language) {
    throw UnimplementedError();
  }

  @override
  Future<List<TranslationPackage>> loadCachedPackages() async => const [];

  @override
  Future<Map<String, String>> loadEnglishMessages() async => const {};

  @override
  Future<void> remove(String locale) async {}
}

class _OnboardingTranslationRepository
    extends _WidgetTestTranslationRepository {
  var manifest = Completer<TranslationManifest>();

  @override
  Future<TranslationManifest> fetchManifest() => manifest.future;

  @override
  Future<TranslationPackage> install(TranslationLanguage language) async =>
      TranslationPackage(
        locale: language.locale,
        revision: language.revision,
        messages: const {'onboarding.workspace.title': 'Abfragen verbinden'},
      );

  @override
  Future<Map<String, String>> loadEnglishMessages() async =>
      Map<String, String>.from(
        (jsonDecode(File('assets/translations/en.json').readAsStringSync())
                as Map<String, dynamic>)['messages']
            as Map,
      );

  @override
  Future<List<TranslationPackage>> loadCachedPackages() async => const [
    TranslationPackage(
      locale: 'fr',
      revision: 1,
      messages: {
        'onboarding.workspace.title': 'Connecter les nœuds',
        'onboarding.next': 'Suivant',
      },
      isBundled: true,
    ),
  ];
}

class _RtlTranslationController extends _ReadyTranslationController {
  _RtlTranslationController() {
    _messages = Map<String, String>.from(
      (jsonDecode(File('assets/translations/en.json').readAsStringSync())
              as Map)['messages']
          as Map,
    );
    setLocaleTag('en');
  }

  late final Map<String, String> _messages;

  @override
  Future<void> setLocaleTag(String localeTag) async {
    final rtl = localeTag == 'ar';
    state = TranslationState(
      locale: Locale(localeTag),
      loading: false,
      installed: const {
        'ar': TranslationPackage(locale: 'ar', revision: 1, messages: {}),
      },
      catalog: TranslationCatalog(
        locale: localeTag,
        messages: rtl
            ? const {
                'toolbar.mountDatabase': 'تحميل قاعدة البيانات',
                'toolbar.workshop': 'ورشة عمل',
              }
            : _messages,
        englishMessages: _messages,
        direction: rtl ? TranslationDirection.rtl : TranslationDirection.ltr,
      ),
    );
  }
}

class _ProjectFilePicker extends FilePickerPlatform {
  _ProjectFilePicker(this.paths);

  final List<String> Function() paths;
  int calls = 0;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls++;
    expect(type, FileType.custom);
    expect(allowedExtensions, contains('nodeql'));
    return [for (final path in paths()) _ProjectPlatformFile(path)];
  }
}

final class _ProjectPlatformFile extends PlatformFile {
  _ProjectPlatformFile(String path) : uri = Uri.file(path);

  @override
  final Uri uri;

  @override
  String get name => uri.pathSegments.last;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
