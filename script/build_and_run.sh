#!/usr/bin/env bash
set -euo pipefail

APP_NAME="TandemDiff"
BUNDLE_ID="org.margindiff.app"
APP_VERSION="0.2.1"
APP_BUILD="3"
MIN_MACOS="14.0"

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
SIGN_KEYCHAIN="${CODESIGN_KEYCHAIN:-}"
NOTARY_KEYCHAIN_PROFILE="${NOTARY_KEYCHAIN_PROFILE:-}"
NOTARY_API_KEY_PATH="${NOTARY_API_KEY_PATH:-}"
NOTARY_API_KEY_ID="${NOTARY_API_KEY_ID:-}"
NOTARY_API_ISSUER_ID="${NOTARY_API_ISSUER_ID:-}"
NOTARY_TIMEOUT="${NOTARY_TIMEOUT:-30m}"
REQUIRE_NOTARIZATION="${REQUIRE_NOTARIZATION:-0}"

usage() {
    cat <<'EOF'
Usage: ./script/build_and_run.sh [--universal] [--build-only|--verify|--debug|--logs] [--zip]
                                 [--version <X.Y.Z>] [--build-number <N>]
                                 [--sign-identity <id>] [--keychain <path>]
                                 [--notary-profile <name>] [--require-notarization]
       ./script/build_and_run.sh -h|--help

Build TandemDiff.app, sign it (ad hoc by default, or Hardened Runtime with Apple
timestamp when --sign-identity / CODESIGN_IDENTITY resolves to a non-"-" identity),
optionally submit for Apple notarization, staple, and Gatekeeper-assess via spctl,
optionally create a release ZIP + SHA-256 archive, and install/open it at
/Applications/TandemDiff.app unless --build-only is set.
Installing to /Applications/TandemDiff.app also removes this checkout's dist/TandemDiff.app.

Options:
  --universal               Build a release Universal binary (arm64 + x86_64) instead of a host debug build.
  --build-only              Write dist/TandemDiff.app without installing to /Applications or launching.
  --verify                  Install, launch, and check that the TandemDiff process is running.
  --debug                   Install and launch under lldb.
  --logs                    Install, launch, and stream TandemDiff unified logs.
  --zip                     Create dist/TandemDiff-<version>-<arch>-macos.zip and .sha256 after stapling.
  --version <X.Y.Z>         Override CFBundleShortVersionString (default: 0.2.1).
  --build-number <N>        Override CFBundleVersion (default: 3).
  --sign-identity <id>      Code-signing identity: "-" (default, ad hoc), "auto" (select a single
                            unambiguous local Developer ID Application certificate, else "-"),
                            or an explicit identity name or 40-hex SHA-1 hash.
  --keychain <path>         Optional keychain path passed to codesign --keychain (default: $CODESIGN_KEYCHAIN).
  --notary-profile <name>   notarytool keychain profile for Apple notarization & stapling.
  --require-notarization    Fail closed before compiling if Developer ID signing or notarization
                            credentials are missing or incomplete.
  -h, --help                Show this help message and exit.

Environment:
  CODESIGN_IDENTITY         Signing identity (overridden by --sign-identity; default: "-").
  CODESIGN_KEYCHAIN         Optional keychain path (overridden by --keychain).
  NOTARY_KEYCHAIN_PROFILE   Optional notarytool keychain profile (overridden by --notary-profile).
  NOTARY_API_KEY_PATH / NOTARY_API_KEY_ID / NOTARY_API_ISSUER_ID
                            App Store Connect API Key (.p8 path, Key ID, Issuer ID) for CI or
                            keychain-free notarization & stapling.
  NOTARY_TIMEOUT            Wait timeout passed to xcrun notarytool submit --timeout (default: 30m).
  REQUIRE_NOTARIZATION      Set to 1 to require Developer ID signing + notarization (default: 0).
EOF
}

die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

find_unique_developer_id_identity() {
    local identities_output="$1"
    printf '%s\n' "$identities_output" | awk '
        {
            line = $0
            if (sub(/^[[:space:]]*[0-9]+\)[[:space:]]+/, "", line) == 0) {
                next
            }
            hash = substr(line, 1, 40)
            if (length(hash) != 40 || hash !~ /^[0-9A-Fa-f]+$/) {
                next
            }
            rest = substr(line, 41)
            if (sub(/^[[:space:]]+"/, "", rest) == 0) {
                next
            }
            quote_idx = index(rest, "\"")
            if (quote_idx == 0) {
                next
            }
            name = substr(rest, 1, quote_idx - 1)
            if (index(name, "Developer ID Application: ") != 1) {
                next
            }
            hash_key = toupper(hash)
            if (!(hash_key in seen)) {
                seen[hash_key] = 1
                count++
                first_hash = hash_key
                first_name = name
            }
        }
        END {
            if (count == 1) {
                printf "1\t%s\t%s\n", first_hash, first_name
            } else {
                printf "%d\t\t\n", count + 0
            }
        }
    '
}

resolve_codesign_identity() {
    if [[ "$SIGN_IDENTITY" != "auto" ]]; then
        return 0
    fi

    if ! command -v security >/dev/null 2>&1; then
        printf 'Warning: security CLI unavailable; falling back to ad hoc signing (-).\n' >&2
        SIGN_IDENTITY="-"
        return 0
    fi

    local identities_output
    if [[ -n "$SIGN_KEYCHAIN" ]]; then
        identities_output="$(security find-identity -v -p codesigning "$SIGN_KEYCHAIN" 2>/dev/null || true)"
    else
        identities_output="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    fi

    local result count hash name
    result="$(find_unique_developer_id_identity "$identities_output")"
    IFS=$'\t' read -r count hash name <<< "$result"
    if [[ "$count" -eq 1 ]]; then
        SIGN_IDENTITY="$hash"
        printf 'Auto-selected Developer ID Application signing identity: %s\n' "$name"
    elif [[ "$count" -gt 1 ]]; then
        printf 'Warning: Multiple Developer ID Application identities found (%s); falling back to ad hoc signing (-). Set --sign-identity or CODESIGN_IDENTITY explicitly to choose one.\n' "$count" >&2
        SIGN_IDENTITY="-"
    else
        printf 'Warning: No Developer ID Application identity found; falling back to ad hoc signing (-).\n' >&2
        SIGN_IDENTITY="-"
    fi
}

configuration=debug
universal=0
mode=""
create_zip=0
explicit_notary_profile=0

set_mode() {
    local next_mode="$1"
    if [[ -n "$mode" && "$mode" != "$next_mode" ]]; then
        printf 'ERROR: Conflicting mode options: --%s and --%s\n' "$mode" "$next_mode" >&2
        usage >&2
        exit 2
    fi
    mode="$next_mode"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --universal)
            configuration=release
            universal=1
            shift
            ;;
        --build-only)
            set_mode "build-only"
            shift
            ;;
        --verify)
            set_mode "verify"
            shift
            ;;
        --debug)
            set_mode "debug"
            shift
            ;;
        --logs)
            set_mode "logs"
            shift
            ;;
        --zip)
            create_zip=1
            shift
            ;;
        --version)
            [[ $# -ge 2 ]] || { printf 'ERROR: --version requires a value\n' >&2; exit 2; }
            APP_VERSION="$2"
            shift 2
            ;;
        --build-number)
            [[ $# -ge 2 ]] || { printf 'ERROR: --build-number requires a value\n' >&2; exit 2; }
            APP_BUILD="$2"
            shift 2
            ;;
        --sign-identity)
            [[ $# -ge 2 && -n "$2" ]] || { printf 'ERROR: --sign-identity requires a non-empty value\n' >&2; exit 2; }
            SIGN_IDENTITY="$2"
            shift 2
            ;;
        --keychain)
            [[ $# -ge 2 && -n "$2" ]] || { printf 'ERROR: --keychain requires a non-empty value\n' >&2; exit 2; }
            SIGN_KEYCHAIN="$2"
            shift 2
            ;;
        --notary-profile)
            [[ $# -ge 2 && -n "$2" ]] || { printf 'ERROR: --notary-profile requires a non-empty value\n' >&2; exit 2; }
            NOTARY_KEYCHAIN_PROFILE="$2"
            explicit_notary_profile=1
            shift 2
            ;;
        --require-notarization)
            REQUIRE_NOTARIZATION="1"
            shift
            ;;
        *)
            printf 'ERROR: Unknown option: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if ! printf '%s\n' "$APP_VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$'; then
    printf 'ERROR: Invalid SemVer version: %s\n' "$APP_VERSION" >&2
    exit 2
fi
if ! printf '%s\n' "$APP_BUILD" | grep -Eq '^[0-9A-Za-z._-]+$'; then
    printf 'ERROR: Invalid build number: %s\n' "$APP_BUILD" >&2
    exit 2
fi
case "$REQUIRE_NOTARIZATION" in
    0|1) ;;
    *)
        printf 'ERROR: Invalid REQUIRE_NOTARIZATION value: %s (expected 0 or 1)\n' "$REQUIRE_NOTARIZATION" >&2
        exit 2
        ;;
esac
if ! printf '%s\n' "$NOTARY_TIMEOUT" | grep -Eq '^[0-9]+[smhd]?$'; then
    printf 'ERROR: Invalid NOTARY_TIMEOUT value: %s\n' "$NOTARY_TIMEOUT" >&2
    exit 2
fi

if [[ -n "${APPLE_ID:-}" || -n "${APPLE_APP_PASSWORD:-}" ]]; then
    die "APPLE_ID / APPLE_APP_PASSWORD argv notarization is unsupported because it exposes secrets in process arguments (ps/argv). Use NOTARY_KEYCHAIN_PROFILE (--notary-profile) or App Store Connect API Key credentials (NOTARY_API_KEY_PATH, NOTARY_API_KEY_ID, NOTARY_API_ISSUER_ID) instead."
fi

if [[ -n "$SIGN_KEYCHAIN" && ! -f "$SIGN_KEYCHAIN" ]]; then
    die "Signing keychain not found: $SIGN_KEYCHAIN"
fi

if [[ -n "$NOTARY_API_KEY_PATH" || -n "$NOTARY_API_KEY_ID" || -n "$NOTARY_API_ISSUER_ID" ]]; then
    if [[ -z "$NOTARY_API_KEY_PATH" || -z "$NOTARY_API_KEY_ID" || -z "$NOTARY_API_ISSUER_ID" ]]; then
        die "Incomplete App Store Connect API Key config: set NOTARY_API_KEY_PATH, NOTARY_API_KEY_ID, and NOTARY_API_ISSUER_ID together."
    fi
    if [[ ! -f "$NOTARY_API_KEY_PATH" ]]; then
        die "NOTARY_API_KEY_PATH not found: $NOTARY_API_KEY_PATH"
    fi
fi

resolve_codesign_identity

notary_auth_args=()
if [[ -n "$NOTARY_KEYCHAIN_PROFILE" ]]; then
    notary_auth_args=(--keychain-profile "$NOTARY_KEYCHAIN_PROFILE")
elif [[ -n "$NOTARY_API_KEY_PATH" ]]; then
    notary_auth_args=(--key "$NOTARY_API_KEY_PATH" --key-id "$NOTARY_API_KEY_ID" --issuer "$NOTARY_API_ISSUER_ID")
fi

if [[ "$explicit_notary_profile" -eq 1 && "$SIGN_IDENTITY" == "-" ]]; then
    die "--notary-profile requires a non-ad-hoc --sign-identity (or CODESIGN_IDENTITY)."
fi

if [[ "$REQUIRE_NOTARIZATION" == "1" ]]; then
    if [[ "$SIGN_IDENTITY" == "-" ]]; then
        die "--require-notarization requires a non-ad-hoc --sign-identity (or CODESIGN_IDENTITY)."
    fi
    if [[ "${#notary_auth_args[@]}" -eq 0 ]]; then
        die "--require-notarization requires --notary-profile / NOTARY_KEYCHAIN_PROFILE or NOTARY_API_KEY_* credentials."
    fi
    if [[ "$mode" == "debug" ]]; then
        die "--debug cannot be combined with --require-notarization (Hardened Runtime blocks lldb attachment without get-task-allow)."
    fi
fi

if [[ "$mode" == "debug" && "$SIGN_IDENTITY" != "-" ]]; then
    printf 'Warning: --debug with Hardened Runtime signing may block lldb attachment; pass --sign-identity - if needed.\n' >&2
fi

cd "$(dirname "$0")/.."

architectures=()
if [[ "$universal" -eq 1 ]]; then
    architectures=(--arch arm64 --arch x86_64)
fi

swift build -c "$configuration" ${architectures[@]+"${architectures[@]}"}
bin_dir="$(swift build -c "$configuration" ${architectures[@]+"${architectures[@]}"} --show-bin-path)"
executable="$bin_dir/$APP_NAME"
if [[ ! -x "$executable" ]]; then
    die "Built executable not found: $executable"
fi

stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/tandemdiff-bundle.XXXXXX")"
asset_dir="$(mktemp -d "${TMPDIR:-/tmp}/tandemdiff-icon.XXXXXX")"
trap 'rm -rf "$stage_dir" "$asset_dir"' EXIT

bundle="$stage_dir/${APP_NAME}.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
iconset="$asset_dir/${APP_NAME}.iconset"
icon_source="assets/${APP_NAME}.png"
if [[ ! -f "$icon_source" ]]; then
    die "Missing icon source: $icon_source"
fi
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$icon_source" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$icon_source" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/${APP_NAME}.icns"

install -m 0755 "$executable" "$bundle/Contents/MacOS/$APP_NAME"
if [[ "$configuration" == "release" ]]; then
    strip -x "$bundle/Contents/MacOS/$APP_NAME"
fi

# Keep the original bundle identifier so macOS reuses existing preferences.
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundleExecutable</key><string>${APP_NAME}</string>
    <key>CFBundleIconFile</key><string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>
    <key>CFBundleVersion</key><string>${APP_BUILD}</string>
    <key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

plutil -lint "$bundle/Contents/Info.plist" >/dev/null

# Clear Finder metadata / extended attributes before signing.
xattr -cr "$bundle" 2>/dev/null || true

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    sign_args=(--force --sign -)
else
    sign_args=(--force --options runtime --timestamp --sign "$SIGN_IDENTITY")
    if [[ -n "$SIGN_KEYCHAIN" ]]; then
        sign_args+=(--keychain "$SIGN_KEYCHAIN")
    fi
fi

codesign "${sign_args[@]}" "$bundle"
codesign --verify --strict --deep --verbose=2 "$bundle"

if [[ "$universal" -eq 1 ]]; then
    bin="$bundle/Contents/MacOS/$APP_NAME"
    for cpu in arm64 x86_64; do
        lipo "$bin" -verify_arch "$cpu"
        vtool_out="$(xcrun vtool -arch "$cpu" -show-build "$bin")"
        grep -q "minos ${MIN_MACOS}" <<< "$vtool_out"
    done
fi

if [[ "$SIGN_IDENTITY" != "-" ]]; then
    if [[ "${#notary_auth_args[@]}" -gt 0 ]]; then
        notary_zip="$stage_dir/${APP_NAME}-notary.zip"
        notary_json="$stage_dir/${APP_NAME}-notary.json"
        printf 'Submitting %s.app for Apple notarization (timeout: %s)...\n' "$APP_NAME" "$NOTARY_TIMEOUT"
        ditto -c -k --sequesterRsrc --keepParent "$bundle" "$notary_zip"
        if ! xcrun notarytool submit "$notary_zip" "${notary_auth_args[@]}" --wait --timeout "$NOTARY_TIMEOUT" --output-format json > "$notary_json"; then
            cat "$notary_json" >&2 || true
            die "xcrun notarytool submit failed."
        fi
        rm -f "$notary_zip"

        notary_status="$(plutil -extract status raw "$notary_json" 2>/dev/null || true)"
        notary_submission_id="$(plutil -extract id raw "$notary_json" 2>/dev/null || true)"
        printf 'Notarization result: status=%s id=%s\n' "${notary_status:-unknown}" "${notary_submission_id:-unknown}"
        if [[ "$notary_status" != "Accepted" ]]; then
            cat "$notary_json" >&2 || true
            if [[ -n "$notary_submission_id" ]]; then
                printf 'Fetching Apple notarization log for submission %s...\n' "$notary_submission_id" >&2
                xcrun notarytool log "$notary_submission_id" "${notary_auth_args[@]}" >&2 || true
            fi
            die "Apple notarization was not accepted (status: ${notary_status:-unknown})."
        fi
        rm -f "$notary_json"

        printf 'Stapling notarization ticket to %s.app...\n' "$APP_NAME"
        xcrun stapler staple "$bundle"
        xcrun stapler validate "$bundle"

        printf 'Assessing Gatekeeper policy via spctl...\n'
        spctl --assess --type execute --verbose=4 "$bundle"
    else
        printf 'Developer ID signing enabled without notarization credentials; skipping notarization.\n'
    fi
fi

if [[ "$create_zip" -eq 1 ]]; then
    if [[ "$universal" -eq 1 ]]; then
        arch_label="universal"
    else
        arch_label="$(uname -m)"
    fi
    mkdir -p "${PWD}/dist"
    zip_name="${APP_NAME}-${APP_VERSION}-${arch_label}-macos.zip"
    zip_path="${PWD}/dist/${zip_name}"
    rm -f "$zip_path" "${zip_path}.sha256"
    ditto -c -k --sequesterRsrc --keepParent "$bundle" "$zip_path"
    (cd "${PWD}/dist" && shasum -a 256 "$zip_name" > "${zip_name}.sha256" && shasum -a 256 -c "${zip_name}.sha256")
    printf 'Archive ready: %s\n' "$zip_path"
    printf 'SHA-256 file:  %s.sha256\n' "$zip_path"
fi

dest="/Applications/${APP_NAME}.app"

install_app() {
    if [[ ! -d "$bundle" ]]; then
        die "The staged bundle is missing: $bundle"
    fi
    replaced="$stage_dir/replaced-${APP_NAME}.app"
    if [[ -d "$dest" ]] && ! mv "$dest" "$replaced"; then
        die "Cannot replace $dest. Remove it manually and rerun."
    fi
    if ! mv "$bundle" "$dest"; then
        if [[ -d "$replaced" ]]; then mv "$replaced" "$dest"; fi
        die "Cannot install to $dest. The previous app was kept."
    fi
    rm -rf -- "${PWD}/dist/${APP_NAME}.app"
    printf 'Installed %s\n' "$dest"
}

case "$mode" in
    build-only)
        out="${PWD}/dist/${APP_NAME}.app"
        mkdir -p "${PWD}/dist"
        rm -rf -- "$out"
        mv "$bundle" "$out"
        printf '%s\n' "$out"
        ;;
    debug)
        install_app
        lldb -- "$dest/Contents/MacOS/$APP_NAME"
        ;;
    ""|verify|logs)
        install_app
        open "$dest"
        if [[ "$mode" == "verify" ]]; then
            sleep 1
            pgrep -x "$APP_NAME" >/dev/null
        elif [[ "$mode" == "logs" ]]; then
            log stream --info --predicate 'process == "TandemDiff"'
        fi
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac
