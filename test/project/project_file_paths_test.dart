import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/data/project/project_file_paths.dart';
import 'package:path/path.dart' as p;

void main() {
  test('bounds project source size before decoding', () {
    expect(
      ProjectFileLimits.allowsSourceSize(ProjectFileLimits.maxSourceBytes),
      isTrue,
    );
    expect(
      ProjectFileLimits.allowsSourceSize(ProjectFileLimits.maxSourceBytes + 1),
      isFalse,
    );
  });

  test('Windows project files store portable relative database paths', () {
    final windows = p.Context(style: p.Style.windows);
    final relative = ProjectFilePaths.relativeDatabasePath(
      r'C:\Projects\Demo\data\sample.db',
      r'C:\Projects\Demo\demo.nodeql',
      context: windows,
    );

    expect(relative, 'data/sample.db');
    expect(
      ProjectFilePaths.resolveDatabasePath(
        r'C:\Projects\Demo\data\sample.db',
        relative,
        r'C:\Projects\Demo\demo.nodeql',
        context: windows,
      ),
      r'C:\Projects\Demo\data\sample.db',
    );
  });

  test('Linux opens Windows relative paths after a project is moved', () {
    final posix = p.Context(style: p.Style.posix);
    expect(
      ProjectFilePaths.resolveDatabasePath(
        r'C:\Projects\Demo\data\sample.db',
        r'data\sample.db',
        '/home/user/Demo/demo.nodeql',
        context: posix,
      ),
      '/home/user/Demo/data/sample.db',
    );
    expect(
      ProjectFilePaths.relativeDatabasePath(
        '/home/user/elsewhere/sample.db',
        '/home/user/Demo/demo.nodeql',
        context: posix,
      ),
      isNull,
    );
  });

  test('only databases near the project or already known are trusted', () {
    final posix = p.Context(style: p.Style.posix);
    bool trusted(String database, {String? project}) =>
        ProjectFilePaths.isTrustedDatabasePath(
          database,
          projectPath: project,
          appDatabaseDirectory: '/support/nodeql_db',
          trustedPaths: const ['/data/known.db'],
          context: posix,
        );

    const project = '/home/u/Demo/demo.nodeql';
    expect(trusted('/home/u/Demo/data/a.db', project: project), isTrue);
    expect(trusted('/support/nodeql_db/a.db', project: project), isTrue);
    expect(trusted('/data/known.db', project: project), isTrue);
    expect(trusted('/home/u/private.db', project: project), isFalse);
    expect(trusted('/home/u/Demo/../private.db', project: project), isFalse);
    expect(trusted('a.db', project: project), isFalse);
    expect(trusted('/home/u/private.db'), isFalse);
    expect(
      ProjectFilePaths.isTrustedDatabasePath(
        r'\\server\share\a.db',
        projectPath: r'C:\Demo\demo.nodeql',
        context: p.Context(style: p.Style.windows),
      ),
      isFalse,
    );
  });

  test('a link inside the project folder is not trusted', () {
    final posix = p.Context(style: p.Style.posix);
    bool trusted(String database) => ProjectFilePaths.isTrustedDatabasePath(
      database,
      projectPath: '/home/u/Demo/demo.nodeql',
      isLink: const {'/home/u/Demo/data', '/home/u/Demo/a.db'}.contains,
      context: posix,
    );

    expect(trusted('/home/u/Demo/a.db'), isFalse);
    expect(trusted('/home/u/Demo/data/b.db'), isFalse);
    expect(trusted('/home/u/Demo/plain/b.db'), isTrue);
  });
}
