#!/bin/bash
# Distribute only the Command tap feature. The Xcode project also hosts upstream compatibility tests.
set -euo pipefail
cd "$(dirname "$0")"
APP_NAME="⌘英かな"
APP_DIR="$PWD/build/$APP_NAME.app"
python3 Scripts/verify-fork.py
xcodebuild -version

mkdir -p build
stage=$(mktemp -d "$PWD/build/release.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/$APP_NAME.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp Fork/Info.plist "$contents/Info.plist"
cp LICENSE "$contents/Resources/"
xcrun actool --platform macosx --target-device mac --minimum-deployment-target 26.0 \
  --app-icon AppIcon --output-partial-info-plist "$stage/Icon.plist" \
  --compile "$contents/Resources" cmd-eikana/AppIcon.icon >/dev/null
# Explicit inputs keep inherited remapping, startup hooks and future files out of this executable.
xcrun swiftc -target arm64-apple-macos26.0 -swift-version 5 -parse-as-library -O \
  -whole-module-optimization -module-name CommandInput \
  cmd-eikana/CommandSwitch.swift cmd-eikana/CommandMonitor.swift cmd-eikana/CommandMenu.swift \
  Fork/CommandApp.swift \
  -o "$contents/MacOS/$APP_NAME"

IDENTITY="${CODESIGN_IDENTITY:--}"
SIGN=(--force --sign "$IDENTITY" --options runtime --entitlements Fork/App.entitlements)
if [ "$IDENTITY" != '-' ]; then SIGN+=(--timestamp); fi
codesign "${SIGN[@]}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
python3 Scripts/verify-fork.py "$app"

# Replace only the generated bundle and only after validating the new one.
if [[ -e "$APP_DIR" ]]; then mv "$APP_DIR" "$stage/prior.app"; fi
mv "$app" "$APP_DIR"
{
  printf 'source_commit='; git rev-parse HEAD
  printf 'source_status_begin\n'; git status --porcelain --untracked-files=normal
  printf 'source_status_end\n'
  printf 'tracked_diff_sha256='; git diff HEAD --binary | shasum -a 256
  xcodebuild -version
  sw_vers
  shasum -a 256 "$APP_DIR/Contents/MacOS/$APP_NAME"
} > build/build-receipt.txt
printf 'Built: %s\nReceipt: %s/build/build-receipt.txt\n' "$APP_DIR" "$PWD"
