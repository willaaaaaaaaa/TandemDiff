# Changelog

## Unreleased

## 0.2.1 (2027-01-02)

### Added

- Developer ID Hardened Runtime code signing, Apple notarization (`xcrun notarytool` via keychain profile or App Store Connect API Key), ticket stapling (`xcrun stapler`), Gatekeeper verification (`spctl`), and `--zip` release archive + `.sha256` generation in `script/build_and_run.sh` (keeping default local builds ad hoc signed unless `--sign-identity` / `CODESIGN_IDENTITY` is set, including optional `auto` local Developer ID selection).
- Least-privilege three-job Release workflow (`.github/workflows/release.yml`) supporting `workflow_dispatch` dry-run packaging, fail-closed `release` environment signing/notarization secrets with Stage 1 ad hoc fallback when unset, notarization-aware release notes and Homebrew Cask rendering, and optional automated `homebrew-tap` updates via `HOMEBREW_TAP_TOKEN`.

## 0.2.0 (2026-12-21)

### Added

- Browse a folder and open its text files with just one side selected. Add a second folder to compare the two trees.
- Copy an individual difference in either direction with the arrows beside its lines.
- In Folder Compare, point at the source side and click the toolbar copy arrow to preview the transfer.
- Command-click items on opposite sides of Folder Compare to compare two text files directly or set two folders as the comparison roots, even when their names differ.
- Settings **About** tab with app version details, repository, release, and issue links, manual **Check for Updates…**, opt-in automatic GitHub Releases update checks (throttled to 24 hours, off by default), and one-click Homebrew upgrade command copy.
- Homebrew Cask distribution support (`willaaaaaaaaa/tap/tandemdiff`) and `script/render_homebrew_cask.sh` generator.

### Changed

- `script/build_and_run.sh` now installs the app to `/Applications/TandemDiff.app`, removes the previous app bundle under this checkout’s `dist/`, and opens the installed app. `--build-only` still writes `dist/TandemDiff.app` for packaging, and `-h`/`--help` prints usage without building.
- Settings window now uses a native macOS preference toolbar with **General** and **About** tabs, paired with **About TandemDiff** and **Check for Updates…** entries in the app menu.

### Fixed

- Keep drafts when a window vetoes closing or the set of windows or tabs changes during Quit.
- Prevent late typing or input-method commits from editing the wrong file after the pane or its native editor changes. Opening a file now rechecks it after the unsaved-changes prompt.
- Keep folder scans stopped after unchanged notifications from the app’s own writes. Clearing the roots resets completion, and Refresh retries a failed file watcher.
- Reopen a named folder comparison in its surviving editor’s window and restore its write protection. If restoring protection would lock a draft, the app selects it so you can save first.
- Notify other comparisons when a save or copy installed a file but could not verify it. The affected item reports a failure and a text draft stays available.
- Convert an existing file to the encoding chosen in Save As when you select its original path.
- Keep text panes aligned when a line contains Unicode NEXT LINE, LINE SEPARATOR, or PARAGRAPH SEPARATOR. The editor shows inline markers and preserves the original text when copying or saving.
- Include one-sided file packages in the Unexamined filter and count an unreadable subtree once.
- Keep text differences up to date when you edit one pane while the other is saving.
- Preserve emoji and other supplementary Unicode characters when you undo or redo an edit and insert text at the restored caret.
- Release a file’s writable binding when its tab or window closes so you can edit it immediately after reopening it.
- Refresh affected folder tabs once for the files written by a save or batch copy. Previously, a save could trigger a duplicate comparison, and another open folder tab could restart its scan for each copied file.
- Save edited files even when macOS assigns a different provenance attribute to their replacements.
- Save the destination of a text transfer with Command-S immediately after applying the change.
- Open two text files selected with Command-click while Folder Compare scans the remaining items.
- In Folder Compare, name the source and destination folders once in the copy preview and show each row as a path relative to those roots.

## 0.1.0 (2026-11-22)

### Added

- Save a folder comparison and reopen it from Home with its paths, filters, and selected row restored.
- Compare two local APFS folders side by side. Filter files and folders separately, then preview which files a copy will create, replace, or skip.
- Compare two text files or pasted snippets side by side. Apply individual changes in either direction, undo edits, and save each file independently.
- Download a Universal macOS build from GitHub Releases.
