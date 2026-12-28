#!/bin/zsh
# No global keyboard or mouse events. The AX driver can only attach to this build.
emulate -LR zsh
set -euo pipefail

readonly ROOT="${0:A:h:h}"
readonly DERIVED="$ROOT/apps/WristRemoteBridge/.build/ControlCenterPreview"
readonly PRODUCT="$DERIVED/Build/Products/Debug/WristRemoteBridge.app"
readonly EXECUTABLE="$PRODUCT/Contents/MacOS/WristRemoteBridge"
if [[ "${1:-}" != --built-preview ]]; then
  "$ROOT/script/build_and_run.sh" --build-only
fi
[[ -x "$EXECUTABLE" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PRODUCT/Contents/Info.plist")" == dev.wristremote.control-center-preview ]]
if /bin/ps -A -o command= | /usr/bin/awk -v path="$EXECUTABLE" 'index($0,path)==1{seen=1} END {exit !seen}'; then
  print -u2 -- "Close the isolated debug preview before running the UI check."
  exit 1
fi
swiftc -j 2 "$ROOT/scripts/bridge-ui-check.swift" -o "$DERIVED/bridge-ui-check"
for mode in empty approval connected; do
  case "$mode" in
    empty) extras=() ;;
    approval) extras=(--preview-approval) ;;
    connected) extras=(--preview-connected --preview-television --preview-reading --preview-dark) ;;
  esac
  "$EXECUTABLE" --control-center-preview "${extras[@]}" >"$DERIVED/$mode.log" 2>&1 &
  child=$!
  if ! "$DERIVED/bridge-ui-check" "$PRODUCT" "$mode"; then
    # Only terminate the isolated child started directly by this test.
    kill -TERM "$child" 2>/dev/null || true
    wait "$child" 2>/dev/null || true
    exit 1
  fi
  wait "$child"
done
print -- "Mac UI checks passed."
