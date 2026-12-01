# Changelog

## Unreleased

### Added

- Browse a folder and open its text files with just one side selected. Add a second folder to compare the two trees.
- Copy an individual difference in either direction with the arrows beside its lines.
- In Folder Compare, point at the source side and click the toolbar copy arrow to preview the transfer.
- Command-click items on opposite sides of Folder Compare to compare two text files directly or set two folders as the comparison roots, even when their names differ.

### Changed

- `script/build_and_run.sh` now installs the app it builds to `/Applications/TandemDiff.app` and opens it from there, so the Mac keeps a single app copy instead of an extra one under `dist/`. `--build-only` still writes `dist/TandemDiff.app` for packaging.

### Fixed

- Start one comparison after TandemDiff saves or copies files. Before, a save started a second one for the file watcher and a folder copy started one more per copied file.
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
