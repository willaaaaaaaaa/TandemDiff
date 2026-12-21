# Compatibility and distribution

| | TandemDiff |
| --- | --- |
| Deployment target | macOS 14.0 or later |
| Local build | The build script defaults to a debug app for the build Mac. Pass `--universal --build-only` for a release build containing arm64 and x86_64. |
| Local runtime check | Apple silicon (arm64), macOS 27.3 (26C62), Xcode 27.3 / Swift 6.4.4 |
| GitHub-hosted CI | The Swift test suite passed on Apple silicon (macOS 15) and Intel (macOS 26). The Apple silicon job also built the Universal app and checked its signature and both CPU architectures. [CI run](https://github.com/willaaaaaaaaa/TandemDiff/actions/runs/44920419448) |
| Open runtime checks | Interactive use on an Intel Mac and running TandemDiff on macOS 14. Reports from either environment are welcome. |
| Input storage | Local APFS. Copy inputs out of network shares and cloud-managed folders before comparing them. |

The minimum OS comes from the [package manifest](../../Package.swift) and the app bundle. A Mac must run a compatible macOS version and have a CPU architecture included in the build. The project uses Apple frameworks and has no external Swift package dependencies.

## Verify a build

Run these commands from the checkout on a Mac with Xcode.

```sh
swift test
./script/build_and_run.sh --universal --build-only
app=dist/TandemDiff.app
bin="$app/Contents/MacOS/TandemDiff"
codesign --verify --strict --verbose=2 "$app"
lipo -archs "$bin"
xcrun vtool -arch arm64 -show-build "$bin"
xcrun vtool -arch x86_64 -show-build "$bin"
```

The expected architectures are `arm64` and `x86_64`, with `minos 14.0` on both slices. Launch the bundle to check runtime behavior on the test Mac. When reporting a compatibility issue, include the source revision, macOS version, CPU, and the steps that reproduce it with disposable files. See the [acceptance checks](acceptance.md).

## Prepare release notes

1. Review the entries under [Unreleased](../../CHANGELOG.md#unreleased). Combine duplicates and keep one bullet per user-visible change. Use headings such as `Added`, `Changed`, and `Fixed` when they have entries.
2. Before tagging a release, check the app version (`CFBundleShortVersionString`) and build number (`CFBundleVersion`) in the [build script](../../script/build_and_run.sh). Confirm the built app’s `Contents/Info.plist` contains those values.
3. Rename the completed section to `X.Y.Z (YYYY-MM-DD)` using the app version and the release date. Keep released versions in descending order and use the matching `vX.Y.Z` tag.
4. Keep a fresh `Unreleased` heading at the top for the next change, then push the matching `vX.Y.Z` tag. The Release workflow builds from the tag and uses that section as the GitHub Release description.

## Distributing a binary

The build script ad hoc signs the local app. Pushing a `vX.Y.Z` tag runs the Release workflow, which runs `swift test`, builds the Universal app from the tagged source on a GitHub-hosted Apple silicon runner (macOS 15), verifies the signature, both CPU architectures, and `minos 14.0`, and publishes a ZIP of the app with its SHA-256 checksum to a new GitHub Release described by the changelog section for that version (failing fast rather than overwriting assets if the release tag already exists; if a previous run failed mid-upload and left an unpublished draft, delete that draft release in GitHub and re-run the workflow). Apple has not notarized the ad hoc signed release downloads. Signing with Developer ID and notarizing needs a signing identity in repository secrets. Until one is configured, releases stay ad hoc signed. [Apple’s notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

### First launch

1. Download the ZIP and its `.sha256` file from the [official TandemDiff GitHub Releases page](https://github.com/willaaaaaaaaa/TandemDiff/releases). Save both files in the same folder.
2. From that folder, run `shasum -a 256 -c` followed by the `.sha256` filename. If the command reports `OK`, unzip the archive and double-click `TandemDiff.app`.
3. If macOS blocks the app because it cannot verify the developer, continue only if you trust the download. Choose **System Settings → Privacy & Security → Open Anyway** if the option appears, then click **Open** to confirm.

If macOS says the app is damaged, contains malware, or will damage your computer, stop. [Apple’s guide to safely opening apps](https://support.apple.com/en-us/102445)

## Homebrew Cask distribution

TandemDiff distributes a macOS `.app` bundle rather than a standalone CLI executable, so Homebrew installs it as a Cask (`brew install --cask`) rather than a Formula.

### Artifact hosting

Each tagged release publishes `TandemDiff-<version>-universal-macos.zip` and its `.sha256` checksum on [GitHub Releases](https://github.com/willaaaaaaaaa/TandemDiff/releases) (`https://github.com/willaaaaaaaaa/TandemDiff/releases/download/v<version>/TandemDiff-<version>-universal-macos.zip`). GitHub Releases provides immutable tagged archives and checksums that Homebrew Cask downloads and verifies directly.

### Custom Homebrew Tap (Stage 1)

1. Publish the tagged GitHub Release and record the SHA-256 digest of `TandemDiff-<version>-universal-macos.zip`.
2. Render `Casks/tandemdiff.rb` for `willaaaaaaaaa/homebrew-tap` with [render_homebrew_cask.sh](../../script/render_homebrew_cask.sh):

```sh
./script/render_homebrew_cask.sh \
  --version <X.Y.Z> \
  --sha256 <hex> \
  --output /path/to/homebrew-tap/Casks/tandemdiff.rb
```

3. Commit and push `Casks/tandemdiff.rb` to `willaaaaaaaaa/homebrew-tap`. Users then install or upgrade TandemDiff with:

```sh
brew install --cask willaaaaaaaaa/tap/tandemdiff
brew upgrade --cask willaaaaaaaaa/tap/tandemdiff
```

On Homebrew 7 or later, trust the third-party tap cask once with `brew trust --cask willaaaaaaaaa/tap/tandemdiff` before installing or upgrading if Homebrew prompts for explicit trust. Because ad hoc signed releases omit Apple notarization, the default rendered Cask includes a first-launch caveat pointing to **System Settings → Privacy & Security → Open Anyway**.

### Official Homebrew/homebrew-cask (Stage 2)

Submitting `Casks/t/tandemdiff.rb` to official `Homebrew/homebrew-cask` so users can run `brew install --cask tandemdiff` requires two milestones:

- **Notability threshold.** Meet Homebrew's current notability and release-stability criteria for public repositories.
- **Apple Developer ID signing and notarization.** Official `Homebrew/homebrew-cask` requires notarized Gatekeeper-compatible apps on Apple silicon and rejects new ad hoc signed casks. Configure a `Developer ID Application` certificate and `notarytool` credentials in protected GitHub Release environment secrets, sign and staple `TandemDiff.app` before zipping, and render the Cask with `--notarized` to omit the ad hoc caveats block.
