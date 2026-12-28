#!/bin/zsh

emulate -LR zsh
set -euo pipefail

readonly SCRIPT_DIR="${0:A:h}"
readonly REPO_ROOT="${SCRIPT_DIR:h}"
readonly TEMP_ROOT="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/WristRemoteBuild.XXXXXX")"
trap '/bin/rm -rf -- "$TEMP_ROOT"' EXIT

"$SCRIPT_DIR/doctor.sh" --unsigned

(
  cd "$REPO_ROOT/apps/WristRemote"
  xcodegen generate --spec project.yml
  xcodebuild \
    -jobs 3 \
    -project WristRemote.xcodeproj \
    -scheme WristRemote \
    -configuration Debug \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$TEMP_ROOT/iOSDerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    build
  xcodebuild \
    -jobs 3 \
    -project WristRemote.xcodeproj \
    -scheme WristRemoteWatchApp \
    -configuration Debug \
    -destination 'generic/platform=watchOS Simulator' \
    -derivedDataPath "$TEMP_ROOT/WatchDerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    build
  xcodebuild \
    -jobs 3 \
    -project WristRemote.xcodeproj \
    -scheme WristRemote \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$TEMP_ROOT/DeviceDerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    build
  phone="$TEMP_ROOT/DeviceDerivedData/Build/Products/Release-iphoneos/WristRemote.app"
  watch="$phone/Watch/WristRemoteWatchApp.app"
  [[ -x "$phone/WristRemote" && -x "$watch/WristRemoteWatchApp" ]] || {
    print -u2 -- "Missing iOS binary or embedded Apple Watch app in the device release."
    exit 1
  }
  for key in CFBundleShortVersionString CFBundleVersion; do
    phone_value="$(/usr/bin/plutil -extract "$key" raw "$phone/Info.plist")"
    watch_value="$(/usr/bin/plutil -extract "$key" raw "$watch/Info.plist")"
    [[ -n "$phone_value" && "$phone_value" == "$watch_value" ]] || {
      print -u2 -- "iPhone and Watch versions differ for $key."
      exit 1
    }
  done
  print -- "Verified the embedded watchOS app in the unsigned iOS release."
)

(
  cd "$REPO_ROOT/apps/WristRemoteBridge"
  xcodegen generate --spec project.yml
  xcodebuild \
    -jobs 3 \
    -project WristRemoteBridge.xcodeproj \
    -scheme WristRemoteBridge \
    -configuration Release \
    -destination 'platform=macOS' \
    -derivedDataPath "$TEMP_ROOT/BridgeDerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    build
)

/usr/bin/python3 - "$TEMP_ROOT" <<'PY'
import pathlib
import plistlib
import sys
root = pathlib.Path(sys.argv[1])
phone = root / "DeviceDerivedData/Build/Products/Release-iphoneos/WristRemote.app"
watch = phone / "Watch/WristRemoteWatchApp.app"
mac = root / "BridgeDerivedData/Build/Products/Release/WristRemoteBridge.app/Contents"
info = [plistlib.loads((app / "Info.plist").read_bytes()) for app in (mac, phone, watch)]
for field in ("CFBundleName", "CFBundleDisplayName"):
    if any(item.get(field) != "智表" for item in info):
        raise SystemExit("All three applications must use the same display name.")
for field in ("CFBundleShortVersionString", "CFBundleVersion"):
    values = {item.get(field) for item in info}
    if len(values) != 1 or not info[0].get(field):
        raise SystemExit("Release version mismatch: " + field)
if info[2].get("WKCompanionAppBundleIdentifier") != info[1]["CFBundleIdentifier"]:
    raise SystemExit("Watch companion mismatch.")
print("Verified all three release names and build numbers.")
PY

print -- "All Apple targets built successfully without signing."
