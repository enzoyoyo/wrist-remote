#!/bin/zsh
# Local debug preview only. No installed app, profile, network or pairing access.
emulate -LR zsh
set -euo pipefail

readonly ROOT="${0:A:h:h}"
readonly APP_ROOT="$ROOT/apps/WristRemoteBridge"
readonly DERIVED="$APP_ROOT/.build/ControlCenterPreview"
readonly PRODUCT="$DERIVED/Build/Products/Debug/WristRemoteBridge.app"
readonly PREVIEW_ID="dev.wristremote.control-center-preview"
readonly EXECUTABLE="$PRODUCT/Contents/MacOS/WristRemoteBridge"

case "${1:-}" in
  --verify|--build-only|--connected|--dark|"") ;;
  *) print -u2 -- "usage: script/build_and_run.sh [--verify|--build-only|--connected|--dark]"; exit 64 ;;
esac
cd "$APP_ROOT"
xcodegen generate --spec project.yml
xcodebuild -quiet -jobs 3 -project WristRemoteBridge.xcodeproj \
  -scheme WristRemoteBridge -configuration Debug -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$DERIVED" WRISTREMOTE_BRIDGE_BUNDLE_IDENTIFIER="$PREVIEW_ID" \
  CODE_SIGNING_ALLOWED=NO build
[[ -x "$EXECUTABLE" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PRODUCT/Contents/Info.plist")" == "$PREVIEW_ID" ]]
/usr/bin/codesign --force --sign - "$PRODUCT"
/usr/bin/codesign --verify --strict "$PRODUCT"
case "${1:-}" in
  --verify) exec "$ROOT/scripts/test-macos-ui.sh" --built-preview ;;
  --build-only) print -- "$PRODUCT"; exit 0 ;;
  --connected) extras=(--preview-connected --preview-reading --preview-television) ;;
  --dark) extras=(--preview-connected --preview-reading --preview-television --preview-dark) ;;
  *) extras=() ;;
esac
/usr/bin/open "$PRODUCT" --args --control-center-preview "${extras[@]}"
