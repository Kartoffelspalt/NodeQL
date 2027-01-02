import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/features/workbench/presentation/engine/open_projects.dart';

String _project({
  double scale = 1,
  double childX = 10,
  double rootX = 120,
  String tab = 'Query 1',
  String theme = 'dark',
  String? db,
}) {
  Map<String, dynamic> workspace() => {
    'roots': [
      {
        'id': 'root',
        'position': {'dx': rootX, 'dy': 120},
        'children': [
          {
            'id': 'child',
            'position': {'dx': childX, 'dy': 0},
          },
        ],
      },
    ],
    'scale': scale,
    'pan': {'dx': scale * 3, 'dy': 0},
  };
  return jsonEncode({
    'format': 'nodeql_project_v2',
    'workspace': workspace(),
    'tabs': {
      'activeTabId': 'query_1',
      'items': [
        {'id': 'query_1', 'name': tab, 'workspace': workspace()},
      ],
    },
    'runtime': {'dbPath': db},
    'ui': {'theme': theme},
  });
}

void main() {
  test('viewing a project does not count as changing it', () {
    final saved = projectFingerprint(_project());

    expect(projectFingerprint(_project(scale: 2)), saved);
    expect(projectFingerprint(_project(theme: 'light')), saved);
    // Child positions are recomputed by the layout after loading.
    expect(projectFingerprint(_project(childX: 44)), saved);
  });

  test('editing a project changes its fingerprint', () {
    final saved = projectFingerprint(_project());

    expect(projectFingerprint(_project(tab: 'Renamed')), isNot(saved));
    expect(projectFingerprint(_project(rootX: 300)), isNot(saved));
    expect(projectFingerprint(_project(db: '/a.sqlite')), isNot(saved));
  });

  test('sources that are not project files are compared as text', () {
    expect(projectFingerprint('abc'), projectFingerprint('abc'));
    expect(projectFingerprint('abc'), isNot(projectFingerprint('abd')));
  });
}
