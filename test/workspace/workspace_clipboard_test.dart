import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/engine/block/block_node.dart';
import 'package:nodeql/engine/block/block_reporters.dart';
import 'package:nodeql/features/workbench/presentation/engine/sql_compiler.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_engine.dart';
import 'package:nodeql/features/workbench/presentation/engine/workspace_tabs.dart';

void main() {
  test('copies selected nodes across queries as an independent snapshot', () {
    final workspace = WorkspaceController()..resetWithRoot();
    addTearDown(workspace.dispose);
    final tabs = WorkspaceTabsController(
      workspace,
      initialWorkspaceJson: workspace.toJsonString(),
    );
    addTearDown(tabs.dispose);
    final originalTab = tabs.state.activeTabId;
    final select = _add(workspace, BlockType.sqlSelect, {
      'table': 'customers',
      'columns': '*',
    });
    final where = _add(workspace, BlockType.sqlWhere, {
      'column': 'city',
      'operator': '=',
      columnSourceNodeInput: select.id,
    });
    final value = workspace.setReporterInput(
      where,
      'value',
      BlockType.sqlText,
      defaults: {'text': 'Berlin', 'literal_type': 'text'},
    );
    _select(workspace, [select, where]);
    final beforeCopy = workspace.toJsonString();
    expect(workspace.copySelected(), isTrue);
    expect(workspace.toJsonString(), beforeCopy);
    workspace.updateInput(select, 'table', 'orders');

    tabs.addTab(name: 'Target');
    final pasted = workspace.pasteCopiedNodes().single;
    final pastedWhere = pasted.next!;
    expect(workspace.state.roots.single.next, same(pasted));
    expect(pasted.id, isNot(select.id));
    expect(pasted.inputs['table'], 'customers');
    expect(pastedWhere.id, isNot(where.id));
    expect(pastedWhere.inputs[columnSourceNodeInput], pasted.id);
    expect(reporterForInput(pastedWhere, 'value')!.id, isNot(value!.id));
    expect(reporterForInput(pastedWhere, 'value')!.inputs['text'], 'Berlin');
    expect(workspace.state.selectedBlockIds, {pasted.id, pastedWhere.id});
    expect(
      const SqlCompiler().compileWorkspace(workspace.state.roots).sql,
      "SELECT * FROM customers WHERE city = 'Berlin';",
    );

    workspace.updateInput(pasted, 'table', 'products');
    tabs.selectTab(originalTab);
    expect(workspace.findById(select.id)!.inputs['table'], 'orders');
    expect(
      reporterForInput(workspace.findById(where.id)!, 'value')!.id,
      value.id,
    );
  });

  test(
    'copies only a selected block and removes links outside the selection',
    () {
      final workspace = WorkspaceController();
      addTearDown(workspace.dispose);
      final select = workspace.allBlocks().firstWhere(
        (node) => node.type == BlockType.sqlSelect,
      );
      final where = workspace.allBlocks().firstWhere(
        (node) => node.type == BlockType.sqlWhere,
      );
      where.inputs[columnSourceNodeInput] = select.id;
      _select(workspace, [where]);
      expect(workspace.copySelected(), isTrue);

      final pasted = workspace
          .pasteCopiedNodes(position: const Offset(700, 600))
          .single;
      expect(pasted.type, BlockType.sqlWhere);
      expect(pasted.next, isNull);
      expect(pasted.inputs.containsKey(columnSourceNodeInput), isFalse);
      expect(where.next, isNotNull);
      expect(where.inputs[columnSourceNodeInput], select.id);
      expect(workspace.state.selectedBlockIds, {pasted.id});
    },
  );

  test(
    'preserves connected selections and separates gaps without duplicates',
    () {
      final workspace = WorkspaceController();
      addTearDown(workspace.dispose);
      final blocks = workspace.allBlocks();
      _select(workspace, [blocks[1], blocks[2], blocks[4]]);
      expect(workspace.copySelected(), isTrue);
      final copied = workspace.pasteCopiedNodes(
        position: const Offset(700, 600),
      );
      expect(copied, hasLength(2));
      expect(copied.first.type, blocks[1].type);
      expect(copied.first.next!.type, blocks[2].type);
      expect(copied.first.next!.next, isNull);
      expect(copied.last.type, blocks[4].type);
      expect(copied.last.next, isNull);
      expect(workspace.state.selectedBlockIds, hasLength(3));
      final ids = workspace.allBlocks().map((node) => node.id);
      expect(ids.toSet().length, ids.length);
    },
  );

  test(
    'copies container contents and nested reporters with fresh IDs on each paste',
    () {
      final workspace = WorkspaceController()..resetWithRoot();
      addTearDown(workspace.dispose);
      final loop = _add(workspace, BlockType.sqlLoop);
      final child = OperatorBlock(
        id: 'child',
        position: Offset.zero,
        operatorType: BlockType.sqlSelect,
      );
      final inner = OperatorBlock(
        id: 'inner',
        position: Offset.zero,
        operatorType: BlockType.sqlColumn,
        inputs: {'column': 'name'},
      );
      final outer = OperatorBlock(
        id: 'outer',
        position: Offset.zero,
        operatorType: BlockType.sqlUpper,
      );
      setReporterForInput(outer, 'expr', inner);
      setReporterForInput(child, 'columns', outer);
      loop.children.add(child);
      _select(workspace, [loop, child]);
      expect(workspace.copySelected(), isTrue);

      final first = workspace
          .pasteCopiedNodes(position: const Offset(700, 600))
          .single;
      final second = workspace
          .pasteCopiedNodes(position: const Offset(1000, 600))
          .single;
      expect(first.children, hasLength(1));
      expect(second.children, hasLength(1));
      final firstIds = [
        first.id,
        first.children.single.id,
        ...embeddedReporters(first.children.single).map((node) => node.id),
      ];
      final secondIds = [
        second.id,
        second.children.single.id,
        ...embeddedReporters(second.children.single).map((node) => node.id),
      ];
      expect(firstIds, hasLength(4));
      expect({...firstIds, ...secondIds}, hasLength(8));
      expect(
        {
          ...firstIds,
          ...secondIds,
        }.intersection({loop.id, 'child', 'outer', 'inner'}),
        isEmpty,
      );
    },
  );

  test(
    'selecting the trigger copies the whole query and paste is one undo step',
    () {
      final workspace = WorkspaceController();
      addTearDown(workspace.dispose);
      final expectedSql = const SqlCompiler()
          .compileWorkspace(workspace.state.roots)
          .sql;
      final originalIds = workspace.allBlocks().map((node) => node.id).toSet();
      _select(workspace, [workspace.state.roots.single]);
      expect(workspace.copySelected(), isTrue);
      workspace.resetWithRoot(clearHistory: true);
      final targetBefore = workspace.toJsonString();
      final copied = workspace.pasteCopiedNodes(
        position: const Offset(500, 300),
      );
      expect(workspace.state.roots, hasLength(2));
      expect(const SqlCompiler().compileWorkspace(copied).sql, expectedSql);
      expect(
        workspace.state.selectedBlockIds.intersection(originalIds),
        isEmpty,
      );
      final afterPaste = workspace.toJsonString();
      workspace.undo();
      expect(jsonDecode(workspace.toJsonString()), jsonDecode(targetBefore));
      expect(workspace.canUndo, isFalse);
      expect(workspace.canPasteNodes, isTrue);
      workspace.redo();
      expect(workspace.toJsonString(), afterPaste);
    },
  );

  test('empty and toggled-off selections do not replace the clipboard', () {
    final workspace = WorkspaceController()..resetWithRoot();
    addTearDown(workspace.dispose);
    expect(workspace.canPasteNodes, isFalse);
    expect(workspace.copySelected(), isFalse);
    expect(workspace.pasteCopiedNodes(), isEmpty);
    final select = _add(workspace, BlockType.sqlSelect);
    _select(workspace, [select]);
    expect(workspace.copySelected(), isTrue);
    workspace.selectAtWithMode(
      select.position + const Offset(10, 10),
      append: true,
    );
    expect(workspace.state.selectedBlockIds, isEmpty);
    expect(workspace.state.selectedBlockId, isNull);
    expect(workspace.copySelected(), isFalse);
    _select(workspace, [workspace.state.roots.first]);
    workspace.selectAt(const Offset(2000, 2000));
    expect(workspace.state.selectedBlockId, isNull);
    expect(workspace.copySelected(), isFalse);
    _select(workspace, [select]);
    workspace.selectInRect(const Rect.fromLTWH(2000, 2000, 100, 100));
    expect(workspace.state.selectedBlockId, isNull);
    expect(workspace.copySelected(), isFalse);
    expect(workspace.pasteCopiedNodes().single.type, BlockType.sqlSelect);
  });
}

BlockNode _add(
  WorkspaceController workspace,
  BlockType type, [
  Map<String, dynamic>? inputs,
]) => workspace.addTemplate(
  type,
  workspace.suggestedTemplatePosition(type),
  defaults: inputs,
);

void _select(WorkspaceController workspace, List<BlockNode> nodes) {
  for (var i = 0; i < nodes.length; i++) {
    workspace.selectAtWithMode(
      nodes[i].position + const Offset(10, 10),
      append: i > 0,
    );
  }
}
