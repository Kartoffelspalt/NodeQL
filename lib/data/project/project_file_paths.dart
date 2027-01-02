import 'package:path/path.dart' as p;

/// Bounds applied before a project file is decoded into a workspace.
class ProjectFileLimits {
  const ProjectFileLimits._();

  static const int maxSourceBytes = 4 * 1024 * 1024;

  static bool allowsSourceSize(int byteLength) =>
      byteLength >= 0 && byteLength <= maxSourceBytes;
}

/// Paths stored inside a project file use `/` on every desktop platform.
class ProjectFilePaths {
  const ProjectFilePaths._();

  static String? relativeDatabasePath(
    String databasePath,
    String projectPath, {
    p.Context? context,
  }) {
    final paths = context ?? p.context;
    final projectDirectory = paths.dirname(projectPath);
    if (!paths.isWithin(projectDirectory, databasePath)) return null;
    return paths
        .relative(databasePath, from: projectDirectory)
        .replaceAll('\\', '/');
  }

  static String? resolveDatabasePath(
    String? databasePath,
    String? relativePath,
    String? projectPath, {
    p.Context? context,
  }) {
    if (projectPath == null || relativePath == null || relativePath.isEmpty) {
      return databasePath;
    }
    final paths = context ?? p.context;
    final segments = relativePath.replaceAll('\\', '/').split('/');
    return paths.normalize(
      paths.joinAll([paths.dirname(projectPath), ...segments]),
    );
  }

  /// Whether a database named by a project file may be opened without asking.
  /// Anything else could be a private file or a network share that the author
  /// of the project wants NodeQL to touch.
  static bool isTrustedDatabasePath(
    String databasePath, {
    String? projectPath,
    String? appDatabaseDirectory,
    Iterable<String> trustedPaths = const [],
    bool Function(String path)? isLink,
    p.Context? context,
  }) {
    final paths = context ?? p.context;
    if (!paths.isAbsolute(databasePath)) return false;
    return trustedPaths.any((known) => paths.equals(known, databasePath)) ||
        (appDatabaseDirectory != null &&
            paths.isWithin(appDatabaseDirectory, databasePath)) ||
        (projectPath != null &&
            paths.isWithin(paths.dirname(projectPath), databasePath) &&
            !_passesLink(
              paths.dirname(projectPath),
              databasePath,
              isLink,
              paths,
            ));
  }

  /// A link shipped with a project could lead anywhere, so its folder only
  /// vouches for paths that contain none. Links are not followed here.
  static bool _passesLink(
    String directory,
    String target,
    bool Function(String path)? isLink,
    p.Context paths,
  ) {
    if (isLink == null) return false;
    var current = directory;
    for (final segment in paths.split(
      paths.relative(target, from: directory),
    )) {
      current = paths.join(current, segment);
      if (isLink(current)) return true;
    }
    return false;
  }
}
