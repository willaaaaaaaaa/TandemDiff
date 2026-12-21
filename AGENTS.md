# TandemDiff

Native macOS 14.0+ Swift app for two-way comparison and selective editing of local APFS folders and text files; binary diffing, archive inspection, directory mirroring or deletion, remote paths, and three-way merges are out of scope.

- **Stack and layout**: Swift 5.10 (`Package.swift`), Apple frameworks only (zero external Swift package dependencies). [`TandemDiffCore`](Sources/TandemDiffCore/) owns local APFS access, scanning, text codecs, alignment, and filesystem writes (tested in [`TandemDiffCoreTests`](Tests/TandemDiffCoreTests/)). [`TandemDiff`](Sources/TandemDiff/) owns SwiftUI/AppKit UI, sessions, settings, About/update checks, and workspace state (tested in [`TandemDiffAppTests`](Tests/TandemDiffAppTests/)). Bilingual UI labels live in [`AppSettings.swift`](Sources/TandemDiff/AppSettings.swift); core diagnostics live in [`DiagnosticText.swift`](Sources/TandemDiffCore/DiagnosticText.swift).
- **Entry and docs**: Root `AGENTS.md` (`CLAUDE.md -> AGENTS.md` symlink) is the sole instruction file; canonical owners override summaries. `README.md` (English) and `README.zh-CN.md` (Simplified Chinese human mirror) cover end users; `AGENTS.md`, `CHANGELOG.md`, `SECURITY.md`, and `docs/design/` are English-only.

## Business and access boundaries

### Never

- **Unapproved or stale writes**: Never copy folders without matching the user-approved preview and rechecking source and destination state before writing; never allow copying or editing excluded items even when revealed; never drop unsaved edits in either text pane when a save fails.
- **Legacy identifier traps**: Never rename `CFBundleIdentifier` (`org.margindiff.app` in [`script/build_and_run.sh`](script/build_and_run.sh)) or the Application Support session path (`MarginDiff/sessions.json` in [`Workspace.swift`](Sources/TandemDiff/Workspace.swift)); both intentionally preserve user preferences and saved sessions across app renames.
- **Release contract and immutability**: Never alter the `## X.Y.Z (YYYY-MM-DD)` heading format parsed by [`.github/workflows/release.yml`](.github/workflows/release.yml) or overwrite assets on an already-published release tag.
- **Secrets and unsafe test targets**: Never commit secrets, personal paths, or private keys; run manual filesystem write tests only against disposable files, never live user files.

### Ask first

- New features, new write operations (specify affected paths and user review flow), or changes to comparison, write, or session contracts (update [`docs/design/product-design.md`](docs/design/product-design.md) first).
- Raising the minimum macOS target, changing signing or notarization setup, or adding external dependencies.

## Task-to-owner routing

Read the matching owner before designing, editing, or reviewing:

| Scope or trigger | Owner |
| --- | --- |
| Local APFS policy, scanning, alignment, writes, sessions, settings, updates | [`docs/design/product-design.md`](docs/design/product-design.md) |
| Reproducible fixtures, edge cases, performance benchmarks | [`docs/design/acceptance.md`](docs/design/acceptance.md) |
| Appearance tokens, controls, diff colors, artwork | [`docs/design/visual-style.md`](docs/design/visual-style.md) |
| Minimum OS, Universal build checks, release notes, Homebrew Cask | [`docs/design/compatibility.md`](docs/design/compatibility.md) |

## Commands

Run from repository root (`./script/build_and_run.sh --help` prints flags without building):

| Task | Command |
| --- | --- |
| Targeted tests (core / app) | `swift test --filter TandemDiffCoreTests` · `swift test --filter TandemDiffAppTests` |
| Full test suite | `swift test` |
| Build, install to `/Applications/TandemDiff.app`, and launch | `./script/build_and_run.sh` |
| Universal release bundle (writes `dist/TandemDiff.app`, no install) | `./script/build_and_run.sh --universal --build-only` |
| Render Homebrew Cask definition (`--help` prints flags) | `./script/render_homebrew_cask.sh --version X.Y.Z --sha256 <hex>` |

- **Manual write verification**: Reproduce file-operation fixes on disposable files and verify resulting bytes on both sides; for blocked writes, also verify the destination kept its original contents or stayed absent.

## Definition of done

- **Parity**: Update affected tests, English and Simplified Chinese UI labels ([`AppSettings.swift`](Sources/TandemDiff/AppSettings.swift)), [`CHANGELOG.md`](CHANGELOG.md#unreleased) (for user-visible features, fixes, or platform support changes; omit internal refactors, test-only, or CI-only changes), [`README.md`](README.md) and [`README.zh-CN.md`](README.zh-CN.md) (plus screenshots under [`assets/screenshots/`](assets/screenshots/) when documented UI or workflows change), and [`docs/design/`](docs/design/) in the same change.
- **Verification evidence**: Run `swift test`; exercise UI changes via `./script/build_and_run.sh` in the freshly built app; verify packaging changes via `./script/build_and_run.sh --universal --build-only` and the signature, `lipo`, and `vtool` checks in [`docs/design/compatibility.md`](docs/design/compatibility.md#verify-a-build). Report offline tests, local app checks, and unverified environments separately.
