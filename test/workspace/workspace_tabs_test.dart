import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_engine.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_tabs.dart';

void main() {
  test('current-tab execution follows live edits and tab changes', () {
    final workspace = WorkspaceController()..resetWithRoot();
    addTearDown(workspace.dispose);
    final tabs = WorkspaceTabsController(
      workspace,
      initialWorkspaceJson: workspace.toJsonString(),
    );
    addTearDown(tabs.dispose);
    _addSelect(workspace, 'first_table');
    final firstId = tabs.state.activeTabId;
    tabs.setExecutionMode(WorkspaceExecutionMode.activeTab);
    tabs.addTab(name: 'Second');
    _addSelect(workspace, 'second_table');
    final secondId = tabs.state.activeTabId;
    String sql() =>
        const SqlCompiler().compileWorkspace(tabs.executionRoots()).sql;
    expect(sql(), 'SELECT * FROM second_table;');
    final select = workspace.allBlocks().firstWhere(
      (node) => node.type == BlockType.sqlSelect,
    );
    workspace.updateInput(select, 'table', 'edited_table');
    expect(sql(), 'SELECT * FROM edited_table;');
    tabs.renameTab(secondId, 'Edited');
    tabs.reorderTabs(0, 1);
    expect(sql(), 'SELECT * FROM edited_table;');
    tabs.selectTab(firstId);
    expect(sql(), 'SELECT * FROM first_table;');
    tabs.deleteTab(firstId);
    expect(sql(), 'SELECT * FROM edited_table;');
    expect(tabs.state.executionMode, WorkspaceExecutionMode.activeTab);
    tabs.addImportedWorkspace([
      EventBlock(id: 'imported', position: Offset.zero)
        ..next = OperatorBlock(
          id: 'import-select',
          position: Offset.zero,
          operatorType: BlockType.sqlSelect,
          inputs: {'table': 'imported_table', 'columns': '*'},
        ),
    ]);
    expect(sql(), 'SELECT * FROM imported_table;');
    tabs.setExecutionMode(WorkspaceExecutionMode.allTabs);
    expect(sql(), 'SELECT * FROM edited_table;\nSELECT * FROM imported_table;');
  });

  test(
    'project round-trip retains execution mode and supports older projects',
    () {
      final workspace = WorkspaceController()..resetWithRoot();
      addTearDown(workspace.dispose);
      final tabs = WorkspaceTabsController(
        workspace,
        initialWorkspaceJson: workspace.toJsonString(),
      );
      addTearDown(tabs.dispose);
      _addSelect(workspace, 'one');
      tabs.addTab(name: 'Two');
      _addSelect(workspace, 'two');
      tabs.setExecutionMode(WorkspaceExecutionMode.activeTab);
      final payload = tabs.toProjectJson();
      final restoredWorkspace = WorkspaceController()..resetWithRoot();
      addTearDown(restoredWorkspace.dispose);
      final restored = WorkspaceTabsController(
        restoredWorkspace,
        initialWorkspaceJson: restoredWorkspace.toJsonString(),
      );
      addTearDown(restored.dispose);
      expect(restored.loadFromProjectJson(payload), isTrue);
      expect(restored.state.executionMode, WorkspaceExecutionMode.activeTab);
      expect(
        const SqlCompiler().compileWorkspace(restored.executionRoots()).sql,
        'SELECT * FROM two;',
      );
      expect(restored.state.tabs, hasLength(2));
      for (final legacyMode in [null, 'futureMode']) {
        final legacy = Map<String, dynamic>.from(payload)
          ..remove('executionMode');
        if (legacyMode != null) legacy['executionMode'] = legacyMode;
        expect(restored.loadFromProjectJson(legacy), isTrue);
        expect(restored.state.executionMode, WorkspaceExecutionMode.allTabs);
        expect(
          const SqlCompiler().compileWorkspace(restored.executionRoots()).sql,
          'SELECT * FROM one;\nSELECT * FROM two;',
        );
      }
      restored.setExecutionMode(WorkspaceExecutionMode.activeTab);
      restored.resetToCurrentWorkspace();
      expect(restored.state.executionMode, WorkspaceExecutionMode.allTabs);
    },
  );

  test('tabs preserve independent workspaces and execute in visible order', () {
    final workspace = WorkspaceController()..resetWithRoot();
    final tabs = WorkspaceTabsController(
      workspace,
      initialWorkspaceJson: workspace.toJsonString(),
    );

    _addSelect(workspace, 'first_table');
    final firstTabId = tabs.state.activeTabId;
    tabs.addTab(name: 'Second query');
    _addSelect(workspace, 'second_table');

    expect(
      const SqlCompiler().compileWorkspace(tabs.executionRoots()).sql,
      'SELECT * FROM first_table;\nSELECT * FROM second_table;',
    );

    tabs.reorderTabs(0, 1);
    expect(
      const SqlCompiler().compileWorkspace(tabs.executionRoots()).sql,
      'SELECT * FROM second_table;\nSELECT * FROM first_table;',
    );

    tabs.selectTab(firstTabId);
    expect(
      workspace.allBlocks().any(
        (node) =>
            node.type == BlockType.sqlSelect &&
            node.inputs['table'] == 'first_table',
      ),
      isTrue,
    );
  });

  test('tab project payload restores order and active workspace', () {
    final workspace = WorkspaceController()..resetWithRoot();
    final tabs = WorkspaceTabsController(
      workspace,
      initialWorkspaceJson: workspace.toJsonString(),
    );
    _addSelect(workspace, 'one');
    tabs.renameTab(tabs.state.activeTabId, '  Revenue report  ');
    tabs.renameTab(tabs.state.activeTabId, '   ');
    tabs.addTab(name: 'Two');
    _addSelect(workspace, 'two');
    final payload = tabs.toProjectJson();

    final restoredWorkspace = WorkspaceController()..resetWithRoot();
    final restored = WorkspaceTabsController(
      restoredWorkspace,
      initialWorkspaceJson: restoredWorkspace.toJsonString(),
    );

    expect(restored.loadFromProjectJson(payload), isTrue);
    expect(restored.state.tabs.map((tab) => tab.name), <String>[
      'Revenue report',
      'Two',
    ]);
    expect(restored.state.activeTab.name, 'Two');
    expect(
      const SqlCompiler().compileWorkspace(restored.executionRoots()).sql,
      'SELECT * FROM one;\nSELECT * FROM two;',
    );
  });

  test('rejects project payloads with too many tabs', () {
    final workspace = WorkspaceController()..resetWithRoot();
    final tabs = WorkspaceTabsController(
      workspace,
      initialWorkspaceJson: workspace.toJsonString(),
    );
    final workspacePayload = jsonDecode(workspace.toJsonString());
    final payload = <String, dynamic>{
      'activeTabId': 'tab_0',
      'items': List<Map<String, dynamic>>.generate(
        WorkspaceTabsController.maxProjectTabs + 1,
        (index) => <String, dynamic>{
          'id': 'tab_$index',
          'name': 'Tab $index',
          'workspace': workspacePayload,
        },
      ),
    };

    expect(tabs.loadFromProjectJson(payload), isFalse);
    expect(tabs.state.tabs, hasLength(1));
  });

  test('imported nodes open in a separate tab without replacing the query', () {
    final workspace = WorkspaceController()..resetWithRoot();
    final tabs = WorkspaceTabsController(
      workspace,
      initialWorkspaceJson: workspace.toJsonString(),
    );
    _addSelect(workspace, 'original_table');
    final originalTabId = tabs.state.activeTabId;

    final importedRoot = EventBlock(
      id: 'import_root',
      position: const Offset(120, 120),
    );
    importedRoot.next = OperatorBlock(
      id: 'import_select',
      position: const Offset(120, 260),
      operatorType: BlockType.sqlSelect,
      inputs: <String, dynamic>{'columns': '*', 'table': 'imported_table'},
    );
    tabs.addImportedWorkspace(<BlockNode>[importedRoot], name: 'SQL import');

    expect(tabs.state.tabs, hasLength(2));
    expect(tabs.state.activeTab.name, 'SQL import');
    expect(
      const SqlCompiler().compileWorkspace(tabs.executionRoots()).sql,
      'SELECT * FROM original_table;\nSELECT * FROM imported_table;',
    );

    tabs.selectTab(originalTabId);
    expect(
      workspace.allBlocks().any(
        (node) => node.inputs['table'] == 'original_table',
      ),
      isTrue,
    );
  });

  test('deleting tabs selects a neighbor and protects the last workspace', () {
    final workspace = WorkspaceController()..resetWithRoot();
    final tabs = WorkspaceTabsController(
      workspace,
      initialWorkspaceJson: workspace.toJsonString(),
    );

    _addSelect(workspace, 'first_table');
    final firstTabId = tabs.state.activeTabId;
    tabs.addTab(name: 'Second query');
    _addSelect(workspace, 'second_table');
    final secondTabId = tabs.state.activeTabId;
    tabs.addTab(name: 'Third query');
    _addSelect(workspace, 'third_table');
    final thirdTabId = tabs.state.activeTabId;

    tabs.selectTab(secondTabId);
    expect(tabs.deleteTab(secondTabId), isTrue);
    expect(tabs.state.activeTabId, thirdTabId);
    expect(
      workspace.allBlocks().any(
        (node) => node.inputs['table'] == 'third_table',
      ),
      isTrue,
    );

    expect(tabs.deleteTab(thirdTabId), isTrue);
    expect(tabs.state.activeTabId, firstTabId);
    expect(tabs.state.tabs.map((tab) => tab.id), <String>[firstTabId]);
    expect(
      workspace.allBlocks().any(
        (node) => node.inputs['table'] == 'first_table',
      ),
      isTrue,
    );

    expect(tabs.deleteTab(firstTabId), isFalse);
    expect(tabs.deleteTab('missing'), isFalse);
    expect(tabs.state.tabs, hasLength(1));
  });
}

void _addSelect(WorkspaceController workspace, String table) {
  workspace.addTemplate(
    BlockType.sqlSelect,
    workspace.suggestedTemplatePosition(BlockType.sqlSelect),
    defaults: <String, dynamic>{'columns': '*', 'table': table},
  );
}
