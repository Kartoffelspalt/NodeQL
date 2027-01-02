import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'sql_runtime.dart';

/// Identifies the content of a serialized project, ignoring how it is viewed
/// (zoom, pan, theme, selected query) and positions the layout recomputes.
String projectFingerprint(String source) {
  Object? content = source;
  try {
    final project = jsonDecode(source) as Map<String, dynamic>;
    final tabs = project['tabs'] as Map<String, dynamic>?;
    content = <Object?>[
      if (tabs == null)
        _workspaceContent(project['workspace'])
      else ...[
        tabs['executionMode'],
        for (final tab in tabs['items'] as List<dynamic>)
          <Object?>[
            tab['id'],
            tab['name'],
            _workspaceContent(tab['workspace']),
          ],
      ],
      (project['runtime'] as Map<String, dynamic>?)?['dbPath'],
      project['settings'],
    ];
  } catch (_) {
    // Not a project envelope: compare the text itself.
  }
  return sha256.convert(utf8.encode(jsonEncode(content))).toString();
}

Object? _workspaceContent(Object? workspace) {
  if (workspace is! Map) return workspace;
  return <Object?>[
    for (final root in workspace['roots'] as List<dynamic>? ?? const [])
      <Object?>[root['position'], _withoutPositions(root)],
  ];
}

Object? _withoutPositions(Object? value) => switch (value) {
  Map() => <String, Object?>{
    for (final entry in value.entries)
      if (entry.key != 'position')
        '${entry.key}': _withoutPositions(entry.value),
  },
  List() => value.map(_withoutPositions).toList(),
  _ => value,
};

/// A session snapshot, kept in memory even when another project is active.
class OpenProject {
  OpenProject({
    required this.id,
    required this.name,
    required this.path,
    required this.bookmark,
    required this.source,
    required this.savedFingerprint,
    this.runtime,
    this.customSql = '',
    this.showSqlEditor = false,
  });

  final String id;
  final String name;
  final String? path;
  final String? bookmark;
  final String source;

  /// Fingerprint of the content the user last saved or opened.
  final String savedFingerprint;

  /// Null until the project was active in this app run.
  final SqlRuntimeState? runtime;
  final String customSql;
  final bool showSqlEditor;

  late final bool isDirty = projectFingerprint(source) != savedFingerprint;
}

final openProjectsProvider =
    StateNotifierProvider<OpenProjectsController, List<OpenProject>>(
      (_) => OpenProjectsController(),
    );

class OpenProjectsController extends StateNotifier<List<OpenProject>> {
  OpenProjectsController() : super(const []);

  OpenProject? find(String id) =>
      state.where((project) => project.id == id).firstOrNull;

  OpenProject? findByPath(String path) =>
      state.where((project) => project.path == path).firstOrNull;

  void remember(OpenProject project, {String? replacingId}) {
    final projects = [...state];
    final index = projects.indexWhere(
      (item) => item.id == (replacingId ?? project.id),
    );
    if (index < 0) {
      projects.add(project);
    } else {
      projects[index] = project;
    }
    state = List.unmodifiable(projects);
  }

  void replaceAll(List<OpenProject> projects) {
    state = List.unmodifiable(projects);
  }

  void close(String id) {
    state = List.unmodifiable(state.where((project) => project.id != id));
  }
}
