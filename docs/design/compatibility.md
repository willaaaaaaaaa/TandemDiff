# Compatibility and distribution

| | TandemDiff |
| --- | --- |
| Deployment target | macOS 14.0 or later |
| Local build | The build script defaults to a host debug build with ad hoc signing. Pass `--universal --build-only` for a release Universal (`arm64` and `x86_64`) bundle, `--zip` to create a ZIP + `.sha256` archive, and `--sign-identity` / `--notary-profile` (or API key env vars) for Developer ID signing and Apple notarization. |
| Local runtime check | Apple silicon (`arm64`), macOS 27.3 (26C62), Xcode 27.3 / Swift 6.4.4. Verified `swift test`, Universal bundle build (`strip -x`), ad hoc and Developer ID Hardened Runtime signing, Apple notarization, `stapler` ticket validation, `spctl --assess`, `codesign --verify --strict --deep`, `lipo`, `xcrun vtool`, and Homebrew Cask `ruby -c`. |
| GitHub-hosted CI | Defined in [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) for `macos-15` (Apple silicon) and `macos-26-intel` (Intel), and [`.github/workflows/release.yml`](../../.github/workflows/release.yml) for `vX.Y.Z` tag releases and `workflow_dispatch` dry-runs. [CI run](https://github.com/willaaaaaaaaa/TandemDiff/actions/runs/44920419448) |
| Open runtime checks | Interactive use on an Intel Mac, running TandemDiff on macOS 14, and the first live `vX.Y.Z` GitHub Actions release run with `release` environment secrets configured. Reports from any environment are welcome. |
| Input storage | Local APFS. Copy inputs out of network shares and cloud-managed folders before comparing them. |

The minimum OS comes from the [package manifest](../../Package.swift) and the app bundle. A Mac must run a compatible macOS version and have a CPU architecture included in the build. The project uses Apple frameworks and has no external Swift package dependencies.

## Verify a build

Run these commands from the checkout on a Mac with Xcode.

```sh
swift test
./script/build_and_run.sh --universal --build-only
app=dist/TandemDiff.app
bin="$app/Contents/MacOS/TandemDiff"
codesign --verify --strict --deep --verbose=2 "$app"
lipo -archs "$bin"
xcrun vtool -arch arm64 -show-build "$bin"
xcrun vtool -arch x86_64 -show-build "$bin"
```

The expected architectures are `arm64` and `x86_64`, with `minos 14.0` on both slices. Launch the bundle to check runtime behavior on the test Mac. When reporting a compatibility issue, include the source revision, macOS version, CPU, and the steps that reproduce it with disposable files. See the [acceptance checks](acceptance.md).

For a full local Stage 2 Developer ID signed, notarized, stapled, and archived Universal build:

```sh
./script/build_and_run.sh --universal --build-only --zip --require-notarization \
  --sign-identity "<Developer ID Application: ...>" \
  --notary-profile "<notarytool-keychain-profile>"
```

You can also pass `--sign-identity auto` (or `CODESIGN_IDENTITY=auto`) on a release Mac to auto-select a single unambiguous local `Developer ID Application` certificate, or supply App Store Connect API Key credentials through `NOTARY_API_KEY_PATH`, `NOTARY_API_KEY_ID`, and `NOTARY_API_ISSUER_ID`. Expected additional checks run automatically by the script: `xcrun notarytool submit --wait --timeout <duration> --output-format json` returns `status=Accepted`, `xcrun stapler staple` and `xcrun stapler validate` succeed, `spctl --assess --type execute --verbose=4` reports `accepted` (`source=Notarized Developer ID`), and `shasum -a 256 -c` validates the generated ZIP archive.

## Prepare release notes

1. Review the entries under [Unreleased](../../CHANGELOG.md#unreleased). Combine duplicates and keep one bullet per user-visible change. Use headings such as `Added`, `Changed`, and `Fixed` when they have entries.
2. Before tagging a release, check `APP_VERSION` (`CFBundleShortVersionString`) and `APP_BUILD` (`CFBundleVersion`) in the [build script](../../script/build_and_run.sh), and keep `AppMetadata.fallbackVersion` and `AppMetadata.fallbackBuild` in [`UpdateChecker.swift`](../../Sources/TandemDiff/UpdateChecker.swift) aligned. Confirm the built app’s `Contents/Info.plist` contains those values.
3. Rename the completed section to `X.Y.Z (YYYY-MM-DD)` using the app version and the release date. Keep released versions in descending order and use the matching `vX.Y.Z` tag.
4. Keep a fresh `Unreleased` heading at the top for the next change, then push the matching `vX.Y.Z` tag. The Release workflow builds from the tag and uses that section as the GitHub Release description.

## Distributing a binary

Tag pushes (`v[0-9]+.[0-9]+.[0-9]+*`) trigger the least-privilege [`.github/workflows/release.yml`](../../.github/workflows/release.yml) pipeline (`permissions: {}` at top level); `workflow_dispatch` supports non-publishing dry-run packaging and notarization verification without creating a GitHub Release:

1. **`build-macos` (`macos-15`, `timeout-minutes: 45`, `environment: release`, `permissions: contents: read`)**:
   - Validates SemVer version parity between the pushed `vX.Y.Z` tag and `APP_VERSION` in `script/build_and_run.sh`.
   - Verifies shell scripts with `bash -n` and runs `swift test`.
   - Evaluates the six Apple Developer ID / notarization secrets in the `release` environment (`APPLE_DEVELOPER_ID_CERT_P12_BASE64`, `APPLE_DEVELOPER_ID_CERT_PASSWORD`, `APPLE_CODESIGN_IDENTITY`, `APPLE_NOTARY_API_KEY_P8_BASE64`, `APPLE_NOTARY_API_KEY_ID`, `APPLE_NOTARY_API_ISSUER_ID`). Partial secret configurations (`1..5` of `6`) fail closed immediately so releases never silently downgrade to unsigned or unnotarized builds.
   - When all six secrets are present (Stage 2), imports the `.p12` certificate into an ephemeral runner keychain (`CODESIGN_KEYCHAIN`), writes the `.p8` App Store Connect API key under `umask 077`, runs `./script/build_and_run.sh --universal --build-only --zip --require-notarization --version "$VERSION"` so `TandemDiff.app` is signed with Hardened Runtime, notarized, stapled, and Gatekeeper-verified before zipping, and deletes the temporary keychain and credential files in an `if: always()` cleanup step.
   - When all six secrets are unset (Stage 1 fallback), runs `./script/build_and_run.sh --universal --build-only --zip --version "$VERSION"` with ad hoc signing.
   - Asserts `CFBundleShortVersionString` matches the release version and uploads `TandemDiff-<version>-universal-macos.zip` and `.sha256` as workflow artifacts alongside `version`, `sha256`, and `notarized` outputs.
2. **`publish-release` (`ubuntu-latest`, `timeout-minutes: 15`, tag pushes only, `permissions: contents: write`)**:
   - Downloads the verified macOS archive and checksum, re-verifies `sha256sum -c`, extracts the matching `## X.Y.Z (YYYY-MM-DD)` section from `CHANGELOG.md`, appends release disclosure matching `notarized` (`true` for notarized Developer ID builds vs `false` for ad hoc Stage 1 builds), and renders `Casks/tandemdiff.rb` (passing `--notarized` when `notarized == true`), validating Ruby syntax with `ruby -c` and uploading `homebrew-tap-rendered` as an artifact.
   - Fails fast if a published release or leftover draft already exists for that tag (never passes `--clobber` or replaces published assets), then creates an immutable GitHub Release.
3. **`update-homebrew-tap` (`ubuntu-latest`, `timeout-minutes: 15`, tag pushes only, `environment: release`, `permissions: contents: read`)**:
   - When `HOMEBREW_TAP_TOKEN` is configured in the `release` environment, clones `<owner>/homebrew-tap` into a temporary directory without persisting credentials, copies the rendered `Casks/tandemdiff.rb`, re-checks `ruby -c`, and commits and pushes to `main` if the Cask changed. When `HOMEBREW_TAP_TOKEN` is unset, logs a notice and exits `0` while keeping the `homebrew-tap-rendered` artifact available for manual tap sync.

### Code signing, Hardened Runtime, and notarization (`script/build_and_run.sh`)

- **Default ad hoc mode**: `./script/build_and_run.sh` clears extended attributes (`xattr -cr`), signs `TandemDiff.app` with `codesign --force --sign -`, and verifies with `codesign --verify --strict --deep --verbose=2`. Release builds (`--universal`) strip local symbols (`strip -x`) before signing and verify both `arm64` and `x86_64` slices (`lipo` and `xcrun vtool`).
- **Developer ID mode (`--sign-identity` / `CODESIGN_IDENTITY`)**: Passing a non-`-` signing identity (or `auto` on a machine with a single unambiguous `Developer ID Application` identity) signs `TandemDiff.app` with `--options runtime --timestamp` (plus optional `--keychain` / `CODESIGN_KEYCHAIN`). Because TandemDiff is pure AOT-compiled Swift 5.10 with zero external dependencies, `dlopen`, JIT, or dynamic plugin loading, it requires no Hardened Runtime exception entitlements (`com.apple.security.cs.*`).
- **Apple notarization and stapling**: Passing `--notary-profile <profile>` (or `NOTARY_KEYCHAIN_PROFILE`) or App Store Connect API Key environment variables (`NOTARY_API_KEY_PATH`, `NOTARY_API_KEY_ID`, `NOTARY_API_ISSUER_ID`) alongside a non-`-` signing identity triggers `xcrun notarytool submit --wait --timeout <duration> --output-format json` (printing Apple's detailed `notarytool log` on any non-`Accepted` result), `xcrun stapler staple`, `xcrun stapler validate`, and `spctl --assess --type execute --verbose=4` before moving the bundle into `dist/TandemDiff.app` (or `/Applications/TandemDiff.app`) and before generating optional `--zip` + `.sha256` archives. Passing `--require-notarization` (`REQUIRE_NOTARIZATION=1`) fails closed before compilation if Developer ID signing or notarization credentials are missing or incomplete. Passing `APPLE_ID` or `APPLE_APP_PASSWORD` environment variables is rejected so secrets are never exposed via process `argv`. [Apple’s notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)
- **Public repository privacy**: Never commit personal legal names, Apple Team IDs, `.p12`/`.p8` files, Key IDs, or Issuer IDs into tracked files; inject them solely through protected GitHub `release` environment secrets or local shell/keychain state. Keep release private keys confined to the primary release Mac, a password manager, and the GitHub `release` environment rather than distributing them to secondary development machines.

### First launch

- **Notarized Developer ID releases (Stage 2)**: Download `TandemDiff-<version>-universal-macos.zip` and `TandemDiff-<version>-universal-macos.zip.sha256` from the [official TandemDiff GitHub Releases page](https://github.com/willaaaaaaaaa/TandemDiff/releases) (or install via Homebrew), optionally verify `shasum -a 256 -c TandemDiff-<version>-universal-macos.zip.sha256`, unzip, move `TandemDiff.app` to `/Applications`, and open directly without Gatekeeper developer warnings.
- **Ad hoc signed builds (local development, Stage 1 fallback, or earlier ad hoc releases)**:
  1. Download the ZIP and its `.sha256` file from the [official TandemDiff GitHub Releases page](https://github.com/willaaaaaaaaa/TandemDiff/releases). Save both files in the same folder.
  2. From that folder, run `shasum -a 256 -c` followed by the `.sha256` filename. If the command reports `OK`, unzip the archive, move `TandemDiff.app` to `/Applications`, and double-click `TandemDiff.app`.
  3. If macOS blocks the app because it cannot verify the developer, continue only if you trust the download. Choose **System Settings → Privacy & Security → Open Anyway** if the option appears, then click **Open** to confirm.

If macOS says the app is damaged, contains malware, or will damage your computer, stop. [Apple’s guide to safely opening apps](https://support.apple.com/en-us/102445)

## Homebrew Cask distribution

TandemDiff distributes a macOS `.app` bundle rather than a standalone CLI executable, so Homebrew installs it as a Cask (`brew install --cask`) rather than a Formula.

### Artifact hosting

Each tagged release publishes `TandemDiff-<version>-universal-macos.zip` and its `.sha256` checksum on [GitHub Releases](https://github.com/willaaaaaaaaa/TandemDiff/releases) (`https://github.com/willaaaaaaaaa/TandemDiff/releases/download/v<version>/TandemDiff-<version>-universal-macos.zip`). GitHub Releases provides immutable tagged archives and checksums that Homebrew Cask downloads and verifies directly.

### Custom Homebrew Tap (Stage 1)

1. Store a fine-grained GitHub personal access token scoped solely to `Contents: Read and write` on `willaaaaaaaaa/homebrew-tap` as `HOMEBREW_TAP_TOKEN` inside the protected `release` environment of `willaaaaaaaaa/TandemDiff`. On each tagged release, the `update-homebrew-tap` job in [`.github/workflows/release.yml`](../../.github/workflows/release.yml) automatically renders `Casks/tandemdiff.rb` (passing `--notarized` when `build-macos` produced a notarized release so the ad hoc `caveats` block is omitted), checks `ruby -c`, and pushes to `main` when the Cask changed.
2. To render `Casks/tandemdiff.rb` manually (omit `--notarized` only for ad hoc Stage 1 builds):

```sh
./script/render_homebrew_cask.sh \
  --version <X.Y.Z> \
  --sha256 <hex> \
  --notarized \
  --output /path/to/homebrew-tap/Casks/tandemdiff.rb
```

3. Users install or upgrade TandemDiff with:

```sh
brew install --cask willaaaaaaaaa/tap/tandemdiff
brew upgrade --cask willaaaaaaaaa/tap/tandemdiff
```

On Homebrew 7 or later, trust the third-party tap cask once with `brew trust --cask willaaaaaaaaa/tap/tandemdiff` before installing or upgrading if Homebrew prompts for explicit trust.

### Official Homebrew/homebrew-cask (Stage 2)

Submitting `Casks/t/tandemdiff.rb` to official `Homebrew/homebrew-cask` so users can run `brew install --cask tandemdiff` requires two milestones:

- **Apple Developer ID signing and notarization.** Satisfied once the six `release` environment secrets are active in `.github/workflows/release.yml` and the release tag produces a notarized, stapled Universal archive rendered with `--notarized`.
- **Notability threshold.** Meet Homebrew's current notability and release-stability criteria for public repositories.
