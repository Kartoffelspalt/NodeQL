import 'package:nodeql/features/workbench/presentation/engine/workspace_tabs.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_engine.dart';
import 'package:nodeql/features/workbench/presentation/workbench_page.dart';
import 'package:nodeql/localization/translation_catalog.dart';

const _attack = "titel FROM buecher WHERE id = 1 --";

void main() {
  String? snapshot;
  var activeSql = '';

  Future<void> open(
    WidgetTester tester, {
    String? workspaceJson,
    Map<String, List<String>> schemas = const {
      'buecher': ['id', 'titel'],
    },
  }) async {
    await tester.binding.setSurfaceSize(const Size(1350, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExamNodeWorkspace(
            catalog: const TranslationCatalog(
              locale: 'de',
              messages: {},
              englishMessages: {},
            ),
            schemas: schemas,
            initialWorkspaceJson: workspaceJson,
            enabled: true,
            onChanged: (workspace, _, currentQuery) {
              snapshot = workspace;
              activeSql = currentQuery;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  WorkspaceController controller(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('node-palette'))),
      ).read(workspaceProvider.notifier);

  Future<BlockNode> addNode(WidgetTester tester, BlockType type) async {
    // The palette builds lazily, so search for the node first.
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('node-palette')),
        matching: find.byType(TextField),
      ),
      type.name.substring('sql'.length).replaceAll('By', ' BY'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('palette-draggable-${type.name}')));
    await tester.pumpAndSettle();
    return controller(
      tester,
    ).allBlocks().lastWhere((block) => block.type == type);
  }

  Future<void> tapSlot(WidgetTester tester, BlockNode node, String key) async {
    await tester.tap(find.byKey(ValueKey('inline-slot-${node.id}-$key')));
    await tester.pumpAndSettle();
  }

  /// Dialog lists scroll, so bring the control into view before tapping it.
  Future<void> choose(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('node choices offer no typed SQL', (tester) async {
    await open(tester);
    final select = await addNode(tester, BlockType.sqlSelect);

    await tapSlot(tester, select, 'table');
    final picker = find.byKey(const ValueKey('inline-option-overlay'));
    expect(picker, findsOneWidget);
    expect(
      find.descendant(of: picker, matching: find.byType(TextField)),
      findsNothing,
    );
    await tester.tap(
      find.descendant(of: picker, matching: find.text('buecher')),
    );
    await tester.pumpAndSettle();

    final workspace = controller(tester);
    workspace.updateInput(select, 'columns', _attack);
    workspace.updateInput(select, 'table', 'sqlite_master');
    await tester.pumpAndSettle();
    expect(activeSql, 'SELECT * FROM buecher;');

    for (final type in ['VALUES']) {
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('node-palette')),
          matching: find.byType(TextField),
        ),
        type,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          ValueKey(
            'palette-draggable-sql${type[0]}${type.substring(1).toLowerCase()}',
          ),
        ),
        findsNothing,
      );
    }
  });

  testWidgets('aggregates and alias sorting are chosen, not typed', (
    tester,
  ) async {
    await open(tester);
    final select = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(select, 'table', 'buecher');
    await tester.pumpAndSettle();

    await tapSlot(tester, select, 'columns');
    await choose(tester, find.byKey(const ValueKey('select-all-columns')));
    await choose(tester, find.widgetWithText(CheckboxListTile, 'titel'));
    await choose(tester, find.byKey(const ValueKey('select-count-rows')));
    final countAlias = find.byKey(const ValueKey('select-count-rows-alias'));
    await tester.ensureVisible(countAlias);
    await tester.enterText(countAlias, 'anzahl');
    await choose(tester, find.widgetWithText(FilledButton, 'common.ok'));
    expect(activeSql, 'SELECT titel, COUNT(*) AS anzahl FROM buecher;');

    await tapSlot(tester, select, 'columns');
    final aggregate = find.byKey(
      const ValueKey('select-column-aggregate-titel'),
    );
    await tester.dragUntilVisible(
      aggregate,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(ListView),
      ),
      const Offset(0, -80),
    );
    await choose(tester, aggregate);
    await choose(tester, find.text('MAX').last);
    await choose(tester, find.widgetWithText(FilledButton, 'common.ok'));
    expect(activeSql, 'SELECT MAX(titel), COUNT(*) AS anzahl FROM buecher;');

    final order = await addNode(tester, BlockType.sqlOrderBy);
    await tapSlot(tester, order, 'column');
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('inline-option-overlay')),
        matching: find.text('anzahl'),
      ),
    );
    await tester.pumpAndSettle();
    expect(activeSql, contains('ORDER BY anzahl ASC'));

    // A second ORDER BY node snaps below the first and adds a sort column.
    final second = await addNode(tester, BlockType.sqlOrderBy);
    controller(tester).updateInput(second, 'column', 'titel');
    await tester.pumpAndSettle();
    expect(activeSql, contains('ORDER BY anzahl ASC, titel ASC'));
  });

  testWidgets('result columns follow the order they were ticked in', (
    tester,
  ) async {
    await open(tester);
    final select = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(select, 'table', 'buecher');
    await tester.pumpAndSettle();
    await tapSlot(tester, select, 'columns');
    await choose(tester, find.byKey(const ValueKey('select-all-columns')));
    await choose(tester, find.widgetWithText(CheckboxListTile, 'titel'));
    await choose(tester, find.widgetWithText(CheckboxListTile, 'id'));
    await choose(tester, find.widgetWithText(FilledButton, 'common.ok'));
    expect(activeSql, 'SELECT titel, id FROM buecher;');
  });

  testWidgets('clauses after a JOIN offer the columns of every table', (
    tester,
  ) async {
    await open(
      tester,
      schemas: const {
        'buecher': ['id', 'titel'],
        'ausleihen': ['id', 'buch_id'],
      },
    );
    final select = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(select, 'table', 'ausleihen');
    final join = await addNode(tester, BlockType.sqlJoin);
    controller(tester).updateInput(join, 'table', 'buecher');
    await tester.pumpAndSettle();
    final where = await addNode(tester, BlockType.sqlWhere);

    await tapSlot(tester, where, 'column');
    final picker = find.byKey(const ValueKey('inline-option-overlay'));
    for (final column in ['ausleihen.id', 'buecher.titel']) {
      expect(
        find.descendant(of: picker, matching: find.text(column)),
        findsOneWidget,
      );
    }
  });

  testWidgets('a stored workspace with typed SQL compiles without it', (
    tester,
  ) async {
    await open(tester);
    final select = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(select, 'table', 'buecher');
    await tester.pumpAndSettle();
    final stored = snapshot!.replaceAll(
      '"columns":"*"',
      '"columns":"$_attack"',
    );
    expect(stored, contains(_attack));
    expect(jsonDecode(stored), isA<Map<String, dynamic>>());

    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, workspaceJson: stored);
    expect(activeSql, 'SELECT * FROM buecher;');
  });

  testWidgets('expressions, DISTINCT, lists and NOT are built from buttons', (
    tester,
  ) async {
    await open(tester);
    final select = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(select, 'table', 'buecher');
    await tester.pumpAndSettle();

    Future<void> column(String name) async {
      await choose(tester, find.byKey(const ValueKey('expression-column')));
      await choose(tester, find.text(name).last);
    }

    Future<void> token(String token) =>
        choose(tester, find.byKey(ValueKey('expression-token-$token')));
    Future<void> value(String text) async {
      final field = find.byKey(const ValueKey('expression-value'));
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
      await choose(tester, find.byKey(const ValueKey('expression-add-value')));
    }

    Future<void> submit() =>
        choose(tester, find.byKey(const ValueKey('expression-submit')));

    await tapSlot(tester, select, 'columns');
    await choose(tester, find.byKey(const ValueKey('select-all-columns')));
    await choose(tester, find.byKey(const ValueKey('select-distinct')));
    await choose(tester, find.byKey(const ValueKey('select-add-expression')));
    await column('id');
    await token('*');
    await value('2');
    await submit();
    await choose(tester, find.widgetWithText(FilledButton, 'common.ok'));
    expect(activeSql, 'SELECT DISTINCT id * 2 FROM buecher;');

    final where = await addNode(tester, BlockType.sqlWhere);
    controller(tester).updateInput(where, 'column', 'titel');
    controller(tester).updateInput(where, 'operator', 'IN');
    await tester.pumpAndSettle();
    await tapSlot(tester, where, 'value');
    await value('A');
    await token(',');
    await value("B's");
    await submit();
    expect(activeSql, contains("WHERE titel IN ('A', 'B''s')"));

    await tapSlot(tester, where, 'open');
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('inline-option-overlay')),
        matching: find.text('NOT'),
      ),
    );
    await tester.pumpAndSettle();
    expect(activeSql, contains("WHERE NOT titel IN ('A', 'B''s')"));
  });

  testWidgets('UNION joins two SELECT node chains', (tester) async {
    await open(tester);
    final first = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(first, 'table', 'buecher');
    await addNode(tester, BlockType.sqlUnion);
    final second = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(second, 'table', 'buecher');
    await tester.pumpAndSettle();
    expect(activeSql, 'SELECT * FROM buecher UNION SELECT * FROM buecher;');
  });

  testWidgets('another tab is picked as subquery and WITH table', (
    tester,
  ) async {
    await open(tester);
    final inner = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(inner, 'table', 'buecher');
    controller(tester).updateInput(inner, 'columns', 'id AS nummer');
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkbenchPage)),
    );
    container.read(workspaceTabsProvider.notifier).addTab();
    await tester.pumpAndSettle();
    final outer = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(outer, 'table', 'buecher');
    final where = await addNode(tester, BlockType.sqlWhere);
    controller(tester).updateInput(where, 'column', 'id');
    controller(tester).updateInput(where, 'operator', 'IN');
    await tester.pumpAndSettle();
    await tapSlot(tester, where, 'value');
    await choose(tester, find.byKey(const ValueKey('expression-query')));
    await choose(tester, find.text('Query 1').last);
    expect(
      activeSql,
      'SELECT * FROM buecher WHERE id IN '
      '(SELECT id AS nummer FROM buecher);',
    );

    container.read(workspaceTabsProvider.notifier).addTab();
    await tester.pumpAndSettle();
    final cte = await addNode(tester, BlockType.sqlWith);
    controller(tester).updateInput(cte, 'name', 'auswahl');
    await tester.pumpAndSettle();
    await tapSlot(tester, cte, 'query_tab');
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('inline-option-overlay')),
        matching: find.text('⟨Query 1⟩'),
      ),
    );
    await tester.pumpAndSettle();
    final select = await addNode(tester, BlockType.sqlSelect);
    await tapSlot(tester, select, 'table');
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('inline-option-overlay')),
        matching: find.text('auswahl'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      activeSql,
      'WITH auswahl AS (SELECT id AS nummer FROM buecher) '
      'SELECT * FROM auswahl;',
    );
  });

  testWidgets('table aliases, either ON order and ascending sort', (
    tester,
  ) async {
    await open(
      tester,
      schemas: const {
        'buecher': ['id', 'titel'],
        'ausleihen': ['id', 'buch_id'],
      },
    );
    // Room for the long SELECT node beside the SQL panel.
    await tester.binding.setSurfaceSize(const Size(2200, 1000));
    await tester.pumpAndSettle();
    Future<void> alias(BlockNode node, String name) async {
      await tapSlot(tester, node, 'table_alias');
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        name,
      );
      await choose(tester, find.byKey(const ValueKey('table-alias-submit')));
    }

    Future<void> option(BlockNode node, String slot, String text) async {
      await tapSlot(tester, node, slot);
      final entry = find.descendant(
        of: find.byKey(const ValueKey('inline-option-overlay')),
        matching: find.text(text),
      );
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
    }

    final select = await addNode(tester, BlockType.sqlSelect);
    controller(tester).updateInput(select, 'table', 'buecher');
    final join = await addNode(tester, BlockType.sqlJoin);
    controller(tester).updateInput(join, 'table', 'ausleihen');
    await tester.pumpAndSettle();
    await option(join, 'left_column', 'ausleihen.buch_id');
    await option(join, 'right_column', 'buecher.id');
    // Set after picking the columns, which follow the new names.
    await alias(select, 'b');
    await alias(join, 'a');
    expect(
      activeSql,
      'SELECT * FROM buecher AS b INNER JOIN ausleihen AS a '
      'ON a.buch_id = b.id;',
    );

    final order = await addNode(tester, BlockType.sqlOrderBy);
    await option(order, 'column', 'b.titel');
    expect(activeSql, endsWith('ORDER BY b.titel ASC;'));
  });
}
