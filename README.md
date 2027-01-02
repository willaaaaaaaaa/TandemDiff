# TandemDiff

> Compare two local APFS folders or text files side by side, and bring across only the edits you want to keep.

**English** · [简体中文](README.zh-CN.md) · [Install](#install) · [Features](#features) · [Safety and privacy](#safety-and-privacy) · [Build from source](#build-from-source) · [Releases](https://github.com/willaaaaaaaaa/TandemDiff/releases) · [Changelog](CHANGELOG.md)

[![Latest release](https://img.shields.io/github/v/release/willaaaaaaaaa/TandemDiff?style=flat-square&color=175653)](https://github.com/willaaaaaaaaa/TandemDiff/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0a0a0c?style=flat-square)](docs/design/compatibility.md)
[![Universal Binary](https://img.shields.io/badge/arch-arm64_%7C_x86__64-1f2937?style=flat-square)](docs/design/compatibility.md)
[![Swift 5.10](https://img.shields.io/badge/Swift-5.10-f05138?style=flat-square)](Package.swift)
[![Zero Dependencies](https://img.shields.io/badge/dependencies-0-16a34a?style=flat-square)](Package.swift)
[![Homebrew](https://img.shields.io/badge/brew-willaaaaaaaaa%2Ftap%2Ftandemdiff-d97706?style=flat-square)](https://github.com/willaaaaaaaaa/homebrew-tap)
[![License: MIT](https://img.shields.io/badge/license-MIT-2563eb?style=flat-square)](LICENSE)

<p align="left"><img src="assets/TandemDiff.png" alt="TandemDiff app icon" width="84" /></p>

TandemDiff is a native macOS 14+ app written in Swift 5.10 with zero external Swift package dependencies for two-way comparison and selective editing of local APFS folders and text files. Find what changed on disk, inspect paired text files side by side with inline character highlights, copy individual difference blocks in either direction, and save each pane independently.

**Scope and non-goals.** TandemDiff focuses on two-way comparison and selective editing of local APFS folders and UTF-8 or BOM-tagged UTF-16 text files, plus whole-file copy for eligible text files. Binary diffing, archive inspection, directory mirroring or deletion, remote paths, network mounts, cloud-managed locations, and three-way merges are out of scope.

![TandemDiff Home with the Release review session selected and launchers for folder and text comparisons](assets/screenshots/home.png)

## Why TandemDiff

- **Byte-for-byte streaming comparison.** Folder Compare streams eligible text files on disk through EOF instead of trusting file size, modification time, or digests, without loading whole directory trees into editor memory.
- **Hunk-by-hunk selective transfer with independent saves.** Text Compare aligns logical lines deterministically, puts transfer arrows beside each changed block and alignment gap, keeps undo history per pane, and saves each side with its own encoding and line endings.
- **Preview-and-recheck folder copy with metadata preservation.** Every folder copy previews relative destination paths, creates, replacements, and skips before writing, rechecks source and destination state before staging atomic installs, and preserves destination POSIX permissions, flags, ACLs, and extended attributes.
- **Native AppKit editors with zero external dependencies.** SwiftUI hosts the workspace and folder table while native AppKit text views handle input-method composition, grapheme-boundary highlights, and files up to 16 MiB and 200,000 logical lines per side, built on Apple frameworks alone.
- **Local APFS trust boundary and quiet defaults.** Open, restore, and write paths stay strictly on local APFS volumes, rejecting symlinks, network mounts, and cloud-managed folders. TandemDiff makes zero background network requests unless you trigger an update check or opt in to automatic checks.

## Install

### Homebrew

Install and upgrade TandemDiff through the custom Homebrew Tap (`willaaaaaaaaa/homebrew-tap`):

```sh
brew install --cask willaaaaaaaaa/tap/tandemdiff
brew upgrade --cask willaaaaaaaaa/tap/tandemdiff
```

On Homebrew 7 or later, trust the third-party tap cask once with `brew trust --cask willaaaaaaaaa/tap/tandemdiff` if Homebrew prompts for explicit trust. The Cask downloads the Universal binary ZIP from GitHub Releases and verifies its SHA-256 digest. Tagged releases render and optionally sync `Casks/tandemdiff.rb` automatically through `.github/workflows/release.yml` (or manually via `./script/render_homebrew_cask.sh`). See [compatibility and distribution](docs/design/compatibility.md#homebrew-cask-distribution) for tap maintenance and official `Homebrew/homebrew-cask` requirements.

### Download from GitHub Releases

Requires macOS 14.0 (Sonoma) or later. The Universal binary includes Apple silicon (`arm64`) and Intel (`x86_64`) slices.

1. Download `TandemDiff-<version>-universal-macos.zip` and `TandemDiff-<version>-universal-macos.zip.sha256` from [GitHub Releases](https://github.com/willaaaaaaaaa/TandemDiff/releases) into the same folder.
2. Verify the SHA-256 checksum before extracting:

```sh
shasum -a 256 -c TandemDiff-<version>-universal-macos.zip.sha256
```

3. After `shasum` prints `OK`, unzip the archive, move `TandemDiff.app` to `/Applications`, and open it.

> **First launch.** Developer ID signed and Apple-notarized releases open directly without Gatekeeper developer warnings. For earlier ad hoc signed releases (such as `v0.2.0`) or unnotarized local builds, if macOS blocks the first launch because it cannot verify the developer, open **System Settings → Privacy & Security**, click **Open Anyway**, and confirm **Open**. If macOS says the app is damaged, contains malware, or will damage your computer, stop and do not open it. See [Apple's guide to safely opening apps](https://support.apple.com/en-us/102445).

### Build from source

The descriptions and screenshots on this page reflect the current source tree. For a packaged release, check its [release notes](https://github.com/willaaaaaaaaa/TandemDiff/releases/latest) for included changes. Building from source requires a Mac running macOS 14.0 or later with Xcode and the macOS SDK (Swift tools 5.10).

```sh
git clone https://github.com/willaaaaaaaaa/TandemDiff.git
cd TandemDiff
swift test
./script/build_and_run.sh
```

`./script/build_and_run.sh` builds the app, installs it as `/Applications/TandemDiff.app`, removes this checkout's previous `dist/TandemDiff.app`, and opens the installed app. To build a Universal (`arm64` and `x86_64`) release bundle at `dist/TandemDiff.app` without modifying `/Applications`, run:

```sh
./script/build_and_run.sh --universal --build-only
```

Run `./script/build_and_run.sh --help` to list all build, signing, notarization, archive (`--zip`), and run options without building. See [compatibility and distribution](docs/design/compatibility.md#verify-a-build) for local Developer ID signing and notarization commands.

## Features

### Folder comparison

- **One-sided browsing or two-sided tree alignment.** Enter a folder on either side to browse subdirectories and edit text files right away. Add the second folder to align relative paths with **Identical**, **Different**, **Left only**, **Right only**, **Not compared**, and **Type conflict** statuses.
- **Separate file and folder name filters.** Open **Name Filters** to exclude directories such as `build` under **Exclude folders** or patterns such as `*.log` under **Exclude files**, one pattern per line. The toolbar quick filter also accepts patterns such as `-agents/`, and **Show excluded items** reveals filtered entries read-only.
- **Cross-row pairing with Command-click.** Click an item on one side, then Command-click an item on the other, even when names or rows differ. Press Return, click **Open**, or choose **Compare Selected Files** while a scan is still running, or choose **Set as Base Folders on Both Sides** once the scan completes.
- **Previewed directional file copy.** Select rows, point at the source side, and click the toolbar **Copy** arrow, or choose a direction from the adjacent menu. TandemDiff previews every destination path and skipped entry relative to the two roots before writing.
- **Controlled scans and refresh.** Click **Stop** to keep visible rows on screen while holding copy until a complete scan finishes. Late notifications from unchanged files saved by TandemDiff leave stopped scans in place, and **Refresh** retries an unavailable file watcher.

![Baseline and Release folders side by side, with identical, different, left-only, and right-only entries](assets/screenshots/folders.png)

### Text comparison and selective editing

- **Deterministic alignment with overview and character details.** Open any changed text row from Folder Compare to inspect aligned lines, a left-side difference overview map, and a bottom character-level diff for the selected line.
- **Per-block transfer and independent pane saves.** Click the arrow beside a changed block to copy it across, or click beside an alignment gap to remove matching lines on the opposite side. Focus moves to the destination pane so Command-S saves immediately, and each pane keeps its own undo history and Save button.
- **Encoding conversion and explicit Unicode line separators.** TandemDiff supports UTF-8 (with or without BOM) and BOM-tagged UTF-16LE or UTF-16BE. Choose **File → Save Active File As…** on the same path to convert a file's encoding in place. Unicode U+0085 (NEXT LINE), U+2028 (LINE SEPARATOR), and U+2029 (PARAGRAPH SEPARATOR) render inline as `␤`, `↵`, and `¶` while preserving the original scalars when copied or saved.
- **Focused views and scratchpad sessions.** Filter by **All**, **Differences**, or **Same**, adjust **Context** lines, hide minor case or whitespace changes without altering on-disk byte results, and press **Esc** to return to the selected folder row. Open a blank **Text Compare** session from Home to paste and compare snippets directly.

![Two versions of site.toml with inline highlights, an added setting, and arrows for copying each difference](assets/screenshots/files.png)

### Saved sessions and native settings

- **Reusable Home sessions.** Drop two folders or two text files onto Home, confirm left and right order, and save named sessions with their paths, filters, folder expansion, and row selection. Reopening a named folder comparison returns to its surviving child editor window and preserves write protection rules.
- **Native macOS Settings window and bilingual UI.** Open **TandemDiff → Settings…** for a native preference toolbar with **General** and **About** tabs. Switch between English and Simplified Chinese or System, Light, and Dark appearances live without restarting.
- **Manual and opt-in update checks.** Choose **TandemDiff → Check for Updates…** or open **Settings → About** to check GitHub Releases on demand, view release notes, open the verified release download page, or copy `brew upgrade --cask willaaaaaaaaa/tap/tandemdiff`. Automatic 24-hour update checks stay off by default.

## Common workflows

| Workflow | Starting inputs | How TandemDiff handles it |
| --- | --- | --- |
| Release review against a baseline | Two local project trees with build outputs | Exclude directories such as `build` in **Name Filters**, inspect byte-verified differences, and copy approved text files after previewing relative paths. |
| Cherry-picking configuration or doc edits | Two diverging `.toml`, `.json`, or Markdown files | Open the pair from Folder Compare, transfer individual difference blocks with gutter arrows, edit directly, and press Command-S on the destination pane. |
| Pairing renamed files or subfolders | Two items with different names or rows across sides | Click one side and Command-click the opposite side to run **Compare Selected Files** or **Set as Base Folders on Both Sides**. |
| In-place text encoding conversion | A UTF-16 or BOM-tagged text file needing UTF-8 | Choose **File → Save Active File As…**, select the original path with the new encoding, and keep later saves on that encoding. |
| Comparing ad hoc text snippets | Two copied blocks with no files on disk | Open a blank **Text Compare** session from Home, paste into both panes, inspect character highlights, and save either pane if needed. |

## Safety and privacy

- **Zero telemetry and default-off update checks.** TandemDiff collects no analytics and sends zero background network traffic by default. External HTTPS requests occur only to `api.github.com/repos/willaaaaaaaaa/TandemDiff/releases/latest` when you trigger **Check for Updates…** or opt in to automatic checks (`autoCheckForUpdates`, default off, throttled to once every 24 hours). Release links are validated to HTTPS URLs under `github.com/willaaaaaaaaa/TandemDiff/`.
- **Strict local APFS boundary.** Open, restore, and write paths accept regular files and directories on local APFS volumes only. Symlinks, Finder aliases, file packages, archives, network mounts, and recognized cloud-managed locations are rejected or kept opaque without traversal.
- **Preview-and-recheck copy barrier.** Folder copy requires an approved preview listing destinations, replacements, and skips, and rechecks source and destination state before writing. Excluded items remain non-copyable and non-editable even when revealed for inspection.
- **Atomic staged writes and metadata preservation.** Each write stages in the destination directory and installs atomically, using exclusive creation for absent targets and preserving destination owner, group, mode, flags, ACLs, and app-writable extended attributes on overwrites. Failed saves retain unsaved text edits in memory, and post-install verification failures mark items **Unverified**.
- **Zero special macOS permissions required.** TandemDiff does not request Full Disk Access, Accessibility, Screen Recording, Keychain access, or root helpers. Saved session records live locally in macOS Application Support (`MarginDiff/sessions.json`).

## Supported platforms and verification

| Category | Status |
| --- | --- |
| Build target | macOS 14.0 (Sonoma) or later. Universal binary (`arm64` and `x86_64`), Swift 5.10, zero external dependencies. |
| Tested locally | Apple silicon (`arm64`), macOS 27.3 (26C62), Xcode 27.3 and Swift 6.4.4. |
| Automated CI | GitHub-hosted `macos-15` (Apple silicon) and `macos-26-intel` (Intel) run `swift test`; `macos-15` also builds and verifies the Universal app bundle. |
| Open runtime checks | Interactive GUI use on an Intel Mac and running TandemDiff on macOS 14. Reports from either environment are welcome. |
| Inputs | Local APFS folders and regular files. The text editor accepts UTF-8 and BOM-tagged UTF-16 up to 16 MiB and 200,000 logical lines per side. Paired binary files appear as **Not compared**. |
| Interface | English and Simplified Chinese, with System, Light, and Dark appearances under **TandemDiff → Settings…**. |

## Docs

- [Product and technical design](docs/design/product-design.md). Local APFS rules, scanning, alignment, writes, sessions, settings, and updates.
- [Acceptance checks](docs/design/acceptance.md). Reproducible fixtures, edge cases, and verification scenarios.
- [Visual style](docs/design/visual-style.md). Appearance tokens, controls, diff palette, and icon artwork.
- [Compatibility and distribution](docs/design/compatibility.md). Minimum OS, Universal build verification, GitHub Releases, and Homebrew Cask distribution.
- [Development guide](AGENTS.md). Source layout, invariants, and test and build commands.
- [Security policy](SECURITY.md). Private vulnerability reporting channel and scope.
- [Changelog](CHANGELOG.md). Versioned release history.

## Contributing

For a comparison bug, include the smallest pair of disposable sample files that reproduces it, the expected versus observed result, your macOS version, and your Mac's CPU architecture. Read [AGENTS.md](AGENTS.md) for source module ownership and required checks, [docs/design/product-design.md](docs/design/product-design.md) for comparison and write rules, and [docs/design/acceptance.md](docs/design/acceptance.md) for reproducible cases. Report suspected security vulnerabilities privately through [SECURITY.md](SECURITY.md).

## License

TandemDiff is released under the [MIT License](LICENSE), covering the source code and project-owned assets, including the [app icon](assets/TandemDiff.png) (generated for TandemDiff) and project-owned portions of the screenshots in `assets/screenshots/`.
