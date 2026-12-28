#!/bin/zsh

emulate -LR zsh
set -euo pipefail

readonly SCRIPT_DIR="${0:A:h}"
readonly REPO_ROOT="${SCRIPT_DIR:h}"
readonly APP_DIR="$REPO_ROOT/apps/WristRemote"
readonly PROJECT="$APP_DIR/WristRemote.xcodeproj"
readonly TEMP_ROOT="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/WristRemoteSimulatorTests.XXXXXX")"
readonly DEVICES_JSON="$TEMP_ROOT/devices.json"
readonly RESULT_BASE="${WRISTREMOTE_TEST_RESULTS_DIR:-$TEMP_ROOT/results}"
/bin/mkdir -p "$RESULT_BASE"
readonly RESULT_ROOT="$(/usr/bin/mktemp -d "$RESULT_BASE/run.XXXXXX")"

cleanup() {
  local allowed_prefix="${TMPDIR:-/tmp}/WristRemoteSimulatorTests."
  if [[ -n "$TEMP_ROOT" && "$TEMP_ROOT" == ${allowed_prefix}* && -d "$TEMP_ROOT" ]]; then
    /bin/rm -rf -- "$TEMP_ROOT"
  fi
}
trap cleanup EXIT INT TERM

for tool in xcodebuild xcrun xcodegen python3; do
  command -v "$tool" >/dev/null 2>&1 || {
    print -u2 -- "Missing required tool: $tool"
    exit 1
  }
done

(
  cd "$APP_DIR"
  xcodegen generate --spec project.yml
)

xcrun simctl list devices available --json > "$DEVICES_JSON"
readonly IOS_SIMULATOR_SDK="$(xcrun --sdk iphonesimulator --show-sdk-version)"
readonly WATCH_SIMULATOR_SDK="$(xcrun --sdk watchsimulator --show-sdk-version)"

print -- "Active Xcode:"
xcodebuild -version
print -- "Active Simulator SDKs: iOS $IOS_SIMULATOR_SDK; watchOS $WATCH_SIMULATOR_SDK"

select_simulator() {
  local platform="$1"
  local maximum_sdk_version="$2"
  local device_prefix="${3:-}"
  python3 - "$platform" "$maximum_sdk_version" "$DEVICES_JSON" "$device_prefix" <<'PY'
import json
import re
import sys

platform, maximum_sdk_text, source, device_prefix = sys.argv[1:]
with open(source, encoding="utf-8") as handle:
    payload = json.load(handle)

def version_tuple(value):
    parts = [int(part) for part in re.findall(r"\d+", value)]
    if not parts:
        raise SystemExit(f"Could not parse version: {value}")
    return tuple((parts + [0, 0, 0, 0])[:4])

marker = f".SimRuntime.{platform}-"
required_name_prefix = device_prefix or ("iPhone" if platform == "iOS" else "Apple Watch")
maximum_sdk = version_tuple(maximum_sdk_text)
candidates = []
for runtime, devices in payload.get("devices", {}).items():
    if marker not in runtime:
        continue
    version_text = runtime.split(marker, 1)[1]
    version = version_tuple(version_text)
    if version > maximum_sdk:
        continue
    for device in devices:
        name = str(device.get("name", ""))
        udid = str(device.get("udid", ""))
        if not name.startswith(required_name_prefix) or not udid:
            continue
        if device.get("isAvailable") is False or device.get("availabilityError"):
            continue
        candidates.append((version, name, udid))

if not candidates:
    raise SystemExit(
        f"No available {platform} Simulator device is compatible with active SDK {maximum_sdk_text}."
    )

latest_version = max(item[0] for item in candidates)
latest = sorted(
    (item for item in candidates if item[0] == latest_version),
    # Keep the smallest available watch in the gate. Its safe area has
    # exposed overlaps that larger watch displays can hide.
    key=lambda item: (0 if platform == "watchOS" and "40mm" in item[1] else 1, item[1]),
)
_, name, udid = latest[0]
print(f"{udid}|{name}")
PY
}

if ! ios_selection="$(select_simulator iOS "$IOS_SIMULATOR_SDK")"; then
  print -u2 -- "Install an iOS Simulator runtime compatible with active SDK $IOS_SIMULATOR_SDK before running simulator tests."
  exit 1
fi
if ! watch_selection="$(select_simulator watchOS "$WATCH_SIMULATOR_SDK")"; then
  print -u2 -- "Install a watchOS Simulator runtime compatible with active SDK $WATCH_SIMULATOR_SDK before running simulator tests."
  exit 1
fi

readonly IOS_UDID="${ios_selection%%|*}"
readonly IOS_NAME="${ios_selection#*|}"
readonly WATCH_UDID="${watch_selection%%|*}"
readonly WATCH_NAME="${watch_selection#*|}"

print -- "iOS unit-test destination: $IOS_NAME"
xcodebuild \
  -project "$PROJECT" \
  -scheme WristRemote \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=$IOS_UDID" \
  -derivedDataPath "$TEMP_ROOT/iOSDerivedData" \
  -resultBundlePath "$RESULT_ROOT/ios-unit.xcresult" \
  -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -jobs 3 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  test

print -- "iPhone controls and reading UI destination: $IOS_NAME"
xcodebuild \
  -project "$PROJECT" \
  -scheme WristReadingUI \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=$IOS_UDID" \
  -derivedDataPath "$TEMP_ROOT/iOSDerivedData" \
  -resultBundlePath "$RESULT_ROOT/iphone-ui.xcresult" \
  -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -jobs 3 \
  -only-testing:WristRemoteUITests/WristPhoneUITests \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  test

print -- "watchOS control UI destination: $WATCH_NAME"
xcodebuild \
  -project "$PROJECT" \
  -scheme WristRemoteWatchApp \
  -configuration Debug \
  -destination "platform=watchOS Simulator,id=$WATCH_UDID" \
  -derivedDataPath "$TEMP_ROOT/WatchDerivedData" \
  -resultBundlePath "$RESULT_ROOT/watch-ui.xcresult" \
  -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -jobs 3 \
  -only-testing:WristRemoteWatchUITests/WatchControlCenterUITests \
  -only-testing:WristRemoteWatchUITests/WatchButtonDeckUITests \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testCodexAndAllRemotePagesRemainReachable \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testCodexConversationDestinationIsExplicitlySelectable \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testConversationPickerAlwaysHasAnAppOwnedEscapePath \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testExplicitPagePickerNeverStartsFromARemoteButton \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testPopulatedLongTitleLayoutKeepsVoiceAndRepeatedCloseReachable \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testLargeTypeKeepsVoiceAndPickerEscapeReachable \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testSelectedDestinationKeepsItsFullReadableIdentity \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testVoiceFailureIsVisibleInlineAndInAccessibleStatus \
  -only-testing:WristRemoteWatchUITests/WristRemoteWatchUITests/testBlankTaskIsSeparateFromProjectTaskAndCancelIsSafe \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  test

ipad_selection="$(select_simulator iOS "$IOS_SIMULATOR_SDK" iPad)"
readonly IPAD_UDID="${ipad_selection%%|*}"
print -- "iPad reading UI destination: ${ipad_selection#*|}"
xcodebuild \
  -project "$PROJECT" \
  -scheme WristReadingUI \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=$IPAD_UDID" \
  -derivedDataPath "$TEMP_ROOT/iPadDerivedData" \
  -resultBundlePath "$RESULT_ROOT/ipad-ui.xcresult" \
  -only-testing:WristRemoteUITests/WristReadingUITests \
  -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -jobs 3 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  test

print -- "Simulator unit, iPhone remote, Watch control-center and iPad reading UI tests passed."
