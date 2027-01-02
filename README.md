# NodeQL

[![GitHub Release](https://img.shields.io/github/v/release/kartoffelspalt/nodeql?include_prereleases&style=flat-square)](CHANGELOG.md)
[![GitHub License](https://img.shields.io/github/license/kartoffelspalt/nodeql?style=flat-square)](LICENSE)
[![GitHub Sponsors](https://img.shields.io/github/sponsors/kartoffelspalt?style=flat-square)](https://github.sponsors/kartoffelspalt)

NodeQL is a local-first desktop application for learning, designing, and
running SQLite with visual blocks. Projects, settings, plugins, and databases
remain on the user's device.

> **Release status:** public preview. Linux x64, macOS, and Windows x64 are the
> supported release targets. Published binaries are currently unsigned; see
> [Releasing](docs/RELEASING.md) before describing a build as generally
> available.

A browser preview can also be built from source. See
[Web preview](docs/WEB_PREVIEW.md) for build instructions and session-storage
limitations.

Teachers can create and share guided SQLite exercises with the
[NodeQL Workshop Admin](https://kartoffelspalt.github.io/NodeQL-Workshop-Admin/).
The release page provides downloads and teaching materials.

## Demo

<p align="center">
  <img src="assets/gifs/NODEQLAPP.gif" alt="NodeQL Visual Scratch-Style Database Queries Demo" width="100%">
</p>

## App-Gallery

<table>
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/NodeQLApp.png">
        <img src="docs/screenshots/NodeQLApp.png" alt="NodeQL Dark Mode">
      </a>
      <br><strong>Dark Mode</strong>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/NodeQLAppWhite.png">
        <img src="docs/screenshots/NodeQLAppWhite.png" alt="NodeQL White Mode">
      </a>
      <br><strong>White Mode</strong>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <a href="docs/screenshots/NodeQLTableBrowser.png">
        <img src="docs/screenshots/NodeQLTableBrowser.png" alt="NodeQL interactive tutorial">
      </a>
      <br><strong>Table Browser</strong>
    </td>
    <td width="50%" align="center">
      <a href="docs/screenshots/NodeQLWorkshop.png">
        <img src="docs/screenshots/NodeQLWorkshop.png" alt="NodeQL plugin blocks">
      </a>
      <br><strong>Workshop</strong>
    </td>
  </tr>
</table>

Additional screenshots and contribution guidance are available in
[docs/screenshots](docs/screenshots/README.md).

## Features

- Visual SQLite blocks with snapping, editing, compilation, and execution.
- Copy nodes between query tabs with Cmd/Ctrl+C and Cmd/Ctrl+V or the
  right-click menu. Shift-click selects multiple nodes; embedded values and
  connections within the selection are preserved.
- Choose whether to run all workspace tabs in order or only the current tab
  using the selector beside the tabs. The choice is saved with the project.
- SQLite function catalog, including visual Unix timestamp to date/time
  conversion with `datetime(..., 'unixepoch')`.
- Per-column SELECT aliases, including multiple aliases in a single query and
  safer handling of same-named columns in joins.
- Fullscreen query results with CSV, JSON, and TSV export.
- A resizable, animated three-area workbench with live database preview.
- Fullscreen settings organized into Accessibility, Motion, Display, and
  Personalization.
- Interactive [NodeQL learning workshop](docs/sql-workshop.html) with twelve
  lessons, guided exercises, knowledge checks, and saved browser progress.
- Isolated workshop mode with sixteen practical workspace missions: a large
  toolbar button transforms the app into a dedicated learning area where
  learners drag and connect real nodes, see generated SQLite live, receive
  structural feedback, resume saved paths, and learn through Simple or
  Advanced Mode without changing the active project workspace.
- Local SQLite database access without a separate system CLI.
- Graphical table creation in the database browser's Simple Mode and direct
  `CREATE TABLE` editing in Advanced Mode.
- Open several projects at once in separate project tabs, including multiple
  files from one Open dialog. Switch projects without losing unsaved queries;
  each project keeps its own database and query tabs.
- Versioned JSON project files, recent projects, per-project autosave, and
  guided upgrades of supported legacy project files with automatic backups.
- Declarative Plugin SDK v2 with visual blocks, external data-source adapters,
  SHA-256-verified community repositories, validation, and compatibility checks.
- English fallback with installable, validated community language packages.
- Offline use after installation; no account, analytics, or cloud dependency.
- GitHub-based update checks, community translation contributions, and
  AI-generated language packs created during desktop releases.

## Privacy and security

NodeQL does not include analytics, advertising, account tracking, or automatic
crash reporting. The optional network behavior is documented in
[PRIVACY.md](PRIVACY.md). Vulnerabilities should be reported according to
[SECURITY.md](SECURITY.md), not through public issues.

Plugin API v2 is declarative. It does not execute third-party Dart code, native
libraries, scripts, or executables. Translation packages are restricted to
approved HTTPS hosts and verified by schema, size, metadata, placeholders, and
SHA-256.

## Example plugin repository

NodeQL can install community plugin catalogs from static HTTPS URLs. The
official example repository can be added in **Settings > Manage Plugins >
Repositories**:

```text
https://kartoffelspalt.github.io/nodeql-example-plugins/repository.catalog.json
```

The repository demonstrates the public catalog format and SDK example plugins.

## Development

Requirements:

- Flutter `3.44.9`
- Dart compatible with SDK `^3.9.0`
- Native Flutter desktop build dependencies for the target platform

```bash
flutter pub get
flutter gen-l10n
dart format lib test tool
flutter analyze
flutter test
dart run tool/validate_translations.dart
flutter run -d macos
```

Use `windows` or `linux` instead of `macos` on the corresponding platform.
On Linux, file dialogs require `zenity`, `kdialog`, or `qarma` on `PATH`.
The Debian package installs one of these as a dependency; install one
separately when using the tarball.

### Increment the build number before local runs

From the repository root, run the following once per shell session:

```bash
source tool/flutter_with_build_number.sh
```

Afterwards, use `flutter run -d macos` as usual. The wrapper increases only
the `+BUILD` part of `pubspec.yaml` before every `flutter run` invocation and
then forwards all arguments to Flutter. It does not affect `flutter test`,
`flutter build`, or other Flutter commands. The changed `pubspec.yaml` remains
an intentional local modification; commit or revert it as appropriate.

## Project structure

- `lib/core`: application bootstrap, themes, and update checks
- `lib/localization`: runtime catalogs, cache, validation, and locale state
- `lib/domain`: project and block models
- `lib/data`: JSON persistence and defaults
- `lib/engine`: runtime, block, workspace, stage, and extension contracts
- `lib/features`: workbench presentation and feature state
- `docs/plugins`: external plugin SDK and schema documentation
- `docs/localization`: translation contribution and package documentation
- `test`: unit and widget tests

## Community

- [Contributing](CONTRIBUTING.md)
- [Interactive learning workshop](docs/sql-workshop.html)
- [Plugin SDK](docs/plugins/README.md)
- [Translation guide](docs/localization/README.md)
- [AI agent guide](docs/ai/README.md)
- [Offline exam mode and school deployment](docs/EXAM_MODE.md)
- [Release process](docs/RELEASING.md)
- [Changelog](CHANGELOG.md)
- [Trademark policy](TRADEMARKS.md)

NodeQL source code is available under the [MIT License](LICENSE). Runtime
translation contributions are provided under CC BY 4.0. The NodeQL name and
logo are not licensed under the MIT License; see [TRADEMARKS.md](TRADEMARKS.md).

## Sponsoring & Support

NodeQL is developed as an independent open-source project. If NodeQL saves you time, helps you learn SQL, or is used in your workflow, consider supporting its development:

- **GitHub Sponsors:** [Sponsor this project](https://github.sponsors/kartoffelspalt)
- **Star the Repository:** Help others discover NodeQL by giving it a ⭐ on GitHub!

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=kartoffelspalt/nodeql&type=Date)](https://star-history.com/#kartoffelspalt/nodeql&Date)
