# TandemDiff

[简体中文](README.zh-CN.md) · [Download](https://github.com/willaaaaaaaaa/TandemDiff/releases/latest) · [Build from source](#build-from-source) · [Changelog](CHANGELOG.md)

TandemDiff is a native Mac app for comparing two copies of a folder or text file. Find the files that changed, open a pair side by side, and bring across just the edits you want to keep. Comparisons run locally. TandemDiff focuses on two-way comparison of local APFS folders and text files; binary diffing, archive contents, directory mirroring or deletion, remote paths, and three-way merges are out of scope.

![TandemDiff Home with the Release review session selected and launchers for folder and text comparisons](assets/screenshots/home.png)

Drop two folders or two text files onto Home, then confirm which one goes on the left. If you compare the same pair regularly, save the session. The next time you open it, TandemDiff restores the paths, filters, and selected folder row.

## Find what changed in a folder

Enter a folder on either side to browse it, expand subfolders, and open text files. Add the second folder to compare matching paths. In this example, `drafts.md` exists only in the baseline, `coast-path.md` is new in the release, and the two copies of `site.toml` differ. For eligible text files, TandemDiff compares the bytes on disk, even when the size and modification time match.

![Baseline and Release folders side by side, with identical, different, left-only, and right-only entries](assets/screenshots/folders.png)

Click an item on one side, then Command-click an item on the other. The items can have different names or appear on different rows. For two text files, press Return, click **Open**, or choose **Compare Selected Files** from the right-click menu. You can open the pair while the folder scan continues. For two folders, choose **Set as Base Folders on Both Sides** from the right-click menu after the scan completes.

Open **Name Filters** to set file and folder rules separately. Enter `build` under **Exclude folders** to hide build directories, or `*.log` under **Exclude files** to hide log files. Enter one pattern per line, then choose **Apply**. To copy whole files, select the rows, move the pointer over the source side, then click the **Copy** arrow. The adjacent menu also lets you choose a direction. The preview lists the destinations and any files TandemDiff will skip before you confirm.

Press **Stop** to keep the rows already on screen. Copy becomes available again after a complete scan. A late notification from an unchanged file saved by TandemDiff leaves the scan stopped. If automatic refresh is unavailable, click **Refresh** to retry.

Reopening a named folder comparison brings forward its surviving text editor’s window. If the saved settings would lock a draft, save or discard it in the selected tab, then reopen the folder comparison.

## Keep one text change at a time

Open a changed file directly from the folder view. In the example below, the theme changes from `paper` to `linen`. The overview on the left marks the changes. Select a changed line to see its character differences at the bottom.

![Two versions of site.toml with inline highlights, an added setting, and arrows for copying each difference](assets/screenshots/files.png)

Click the arrow beside a difference to copy that block into the opposite pane. An arrow beside an empty block removes the corresponding lines from the other pane. You can undo the change or edit the text directly. Press Command-S to save the active pane. A transfer moves focus to its destination. You can also use the Save button beside either file path. By default, **Esc** takes you back to the selected folder row. To compare snippets, open a blank **Text Compare** session and paste into both panes.

Use **File → Save Active File As…** to change a file’s encoding. Choose the same path and the new encoding to convert the file in place. Later saves use the new encoding. The editor shows the Unicode characters NEXT LINE, LINE SEPARATOR, and PARAGRAPH SEPARATOR as `␤`, `↵`, and `¶`. Copying or saving keeps the original characters.

## Build from source

The instructions and screenshots above describe the current source. To use a packaged version, download the Universal app and check its [release notes](https://github.com/willaaaaaaaaa/TandemDiff/releases/latest) for the features in that version. To build from source, use a Mac with Xcode and the macOS SDK. The package declares Swift tools 5.10. Run this command from the root of the checkout.

```sh
./script/build_and_run.sh
```

The script builds the app, installs it as `/Applications/TandemDiff.app`, and opens it. The script also removes this checkout’s previous `dist/TandemDiff.app`. To run the tests or build a Universal app without launching it, use the following commands. `--build-only` writes `dist/TandemDiff.app` for packaging.

```sh
swift test
./script/build_and_run.sh --universal --build-only
```

| | Support |
| --- | --- |
| Build target | macOS 14.0 or later. The Universal build includes Apple silicon and Intel. |
| Tested locally | Apple M5, macOS 27.0.1, Xcode 27.2. |
| Automated tests | The Swift test suite passed on GitHub-hosted Apple silicon (macOS 15) and Intel (macOS 26) runners. |
| Still to verify | Interactive use on an Intel Mac and running TandemDiff on macOS 14. |
| Inputs | Local APFS folders. The editor accepts UTF-8 and BOM-tagged UTF-16, up to 16 MiB and 200,000 logical lines per side. Paired binary files are listed as **Not compared**. |
| Interface | English and Simplified Chinese, with light and dark appearances. Change either in **TandemDiff → Settings**. |

Local builds use an ad hoc signature. See [compatibility and distribution](docs/design/compatibility.md) for verification commands and binary release requirements.

## Contributing

For a comparison bug, include the smallest pair of sample files that shows it, the result you expected, your macOS version, and your Mac’s CPU. The [development guide](AGENTS.md) lists the source modules and the checks to run for each kind of change. The [design](docs/design/product-design.md) explains the comparison and write rules, and the [acceptance checks](docs/design/acceptance.md) include cases you can reproduce. To report a security issue privately, see [SECURITY.md](SECURITY.md).

## License

The [MIT License](LICENSE) covers the code and project-owned assets, including the [app icon](assets/TandemDiff.png) and the project-owned portions of the screenshots. The icon was generated for TandemDiff. The screenshots show the app running with sample files.
