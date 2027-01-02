# AGENTS.md

NodeQL is a local-first Flutter app for building, learning, and running SQLite
queries with visual nodes. It ships as a public desktop preview for macOS,
Windows x64, and Linux x64. The browser build is a separate preview.

## Code map

| Area | Where to start |
| --- | --- |
| App startup | `lib/main.dart` initializes SQLite and runs `NodeQlApp` in a Riverpod `ProviderScope`. `lib/core/app/nodeql_app.dart` configures `MaterialApp`, theme, and locale. `lib/ui/shell/workbench_shell.dart` hosts the workbench. |
| Workbench | `lib/features/workbench/presentation/` holds `workbench_page.dart`, the layout controller, and widgets. Its `engine/` directory holds workspace editing, tab state, SQL compilation and import, execution, the database browser, and result exports. |
| Nodes and docking | `lib/engine/block/` defines node kinds, JSON, reporter slots, and syntax. `lib/engine/workspace/` handles docking rules. |
| Projects | `lib/domain/models/` defines project data. `lib/data/persistence/` handles JSON storage, and `lib/data/project/` handles paths, upgrades, and defaults. |
| Workshops and onboarding | `lib/features/tutorial/` is the workshop player and catalog integration. Official workshops live in `assets/workshops/workshops.json`. The walkthrough runtime is in `lib/features/onboarding/`. |
| Plugins and updates | `lib/engine/plugins/` handles Plugin SDK manifests, repositories, and data sources. `lib/core/update/` handles GitHub release checks and desktop update handoff. |

## Workbench changes

- Use Riverpod controllers for state changes. Start with `workspaceProvider`
  for node editing, `workspaceTabsProvider` for query tabs and run scope, and
  `sqlRuntimeProvider` for database state and execution. Preserve tab-specific
  workspaces and the saved choice to run the active tab or all tabs.
- For a native SQL node, check its type and JSON in `block_node.dart`, placement
  and connectors in `block_syntax.dart`, palette and rendering in the workbench,
  and labels in `sql_labels.dart`. Verify compilation in both Simple and
  Advanced Mode. If the SQL can be imported, check `sql_to_nodes_compiler.dart`
  as well. See the [node change guide](docs/node-ui-and-logic.md).
- Preserve the read-only checks for automatic previews in
  `sql_auto_execution_guard.dart` and `sql_runtime.dart` when changing compiled
  SQL or execution. Check both automatic preview and explicit execution for
  affected queries.
- Keep existing project and node JSON readable. Give new fields compatible
  defaults and preserve stable IDs for persisted nodes, plugins, workshops,
  and workshop steps. Keep workshop exercises isolated from the active project.
- Preserve the declarative plugin model and repository validation, including
  manifest compatibility and SHA-256 checks. See the [Plugin SDK](docs/plugins/README.md).

## Localization

- Add runtime UI strings to `assets/translations/en.json` and use
  `TranslationCatalog` through `translationControllerProvider` or
  `translationCatalogOf(context)`. Development builds offer English and partial
  German. Installed language packs fall back to English for missing strings.
- For UI already using generated `AppLocalizations`, edit the relevant
  `lib/l10n/app_*.arb` files and run `flutter gen-l10n`. Keep the generated
  files under `lib/localization/generated/` in sync. `l10n.yaml` defines the
  generation settings.
- Keep placeholder names compatible with reviewed translations under
  `translations/` and check RTL when changing layout. Keep the language
  selector and the download button accessible together during onboarding.
  See the [localization guide](docs/localization/README.md).

## Browser and authoring tools

- Keep native file, isolate, FFI, and SQLite imports behind conditional platform
  adapters in `lib/core/platform/`. The web preview uses SQLite WASM and keeps
  projects, databases, and settings in memory for the current browser tab. Keep
  `assets/sqlite/sqlite3.wasm` in sync with the pinned `sqlite3` package and
  preserve the `test/assets` symlink for browser tests.
- Workshops, plugins, and the table browser use the desktop-feature notice on
  web. See the [web preview guide](docs/WEB_PREVIEW.md) for deployment flags.
- `tools/onboarding_studio` is a standalone Flutter tool for authoring
  walkthrough JSON. Run dependency, format, analysis, and test commands from
  that directory. See the [Onboarding Studio README](tools/onboarding_studio/README.md).
- Workshop Admin is the `tools/workshop_admin` Git submodule. It has its own
  dependency setup, CI, and releases. Keep the Admin entry point and editable
  workshop library out of the public app. See the [Workshop Admin guide](docs/admin-workshop-build.md).

## Development and verification

Use the Flutter SDK pinned by [CI](.github/workflows/ci.yml), currently `3.44.9`.
Use that SDK to regenerate the affected package's `pubspec.lock` when changing
dependencies, then repeat the enforced install. Run these checks from the root
as relevant to the change.

```bash
flutter pub get --enforce-lockfile
flutter gen-l10n
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze
flutter test
dart run tool/validate_translations.dart
```

- Run a focused suite with `flutter test test/workspace/` or a specific file
  such as `flutter test test/runtime/sql_runtime_test.dart`.
- Run the app with `flutter run -d macos`, `flutter run -d windows`, or
  `flutter run -d linux`. The optional `source tool/flutter_with_build_number.sh`
  wrapper increments `+BUILD` in `pubspec.yaml` before each `flutter run`.
- For shared or web code, run `flutter test --platform chrome test/platform/web_preview_test.dart`
  and `flutter build web --release`.
- For release tooling, run `python3 -m unittest discover -s test/tool -p '*_test.py'`.
  For BLA packaging checks, use Node.js 24 as in CI and run
  `npm ci --prefix tool/bla --ignore-scripts --no-audit --no-fund` followed by
  `npm test --prefix tool/bla`.

## Desktop releases

Follow the [release guide](docs/RELEASING.md) and the
[Desktop Release workflow](.github/workflows/release.yml). Release notes come
from the merged `dev` to `master` release PR. Keep both the SemVer release
version and the `+BUILD` number increasing. On macOS, the installed
`CFBundleVersion` and Sparkle `sparkle:version` use that build number.

Preserve unsigned packaging when signing credentials are absent and keep the
portable Windows ZIP and macOS DMG alongside the normal packages. Desktop
builds use Flutter obfuscation and BLA packaging checks. Keep signing keys,
credentials, and split debug symbols private. Release-time Gemini generation
ships only complete, validated language packs and can fall back to the built-in
catalogs and completed packs when generation fails.
