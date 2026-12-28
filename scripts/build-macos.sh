#!/bin/zsh

emulate -LR zsh
set -euo pipefail

readonly SCRIPT_DIR="${0:A:h}"
readonly REPO_ROOT="${SCRIPT_DIR:h}"
readonly APP_DIR="$REPO_ROOT/apps/WristRemoteBridge"
readonly BUILD_ROOT="$APP_DIR/.build/Product"
readonly PRODUCT="$BUILD_ROOT/Build/Products/Release/WristRemoteBridge.app"
readonly INSTALL_SAFETY="$SCRIPT_DIR/lib/macos-install-safety.zsh"

source "$INSTALL_SAFETY"

install_app=0
launch_app=1
target_app_argument=''
while (( $# > 0 )); do
  case "$1" in
    --install)
      install_app=1
      shift
      ;;
    --no-launch)
      launch_app=0
      shift
      ;;
    --target-app)
      (( $# >= 2 )) || { print -u2 -- "--target-app requires an absolute .app path"; exit 64; }
      target_app_argument="$2"
      shift 2
      ;;
    -h|--help)
      print -- "usage: scripts/build-macos.sh [--install [--no-launch]] [--target-app /absolute/path/智表.app]"
      exit 0
      ;;
    *) print -u2 -- "unknown argument: $1"; exit 64 ;;
  esac
done

if [[ -n "$target_app_argument" && "$install_app" != 1 ]]; then
  print -u2 -- "--target-app is valid only with --install"
  exit 64
fi

if (( !install_app && !launch_app )); then
  print -u2 -- "--no-launch is valid only with --install"
  exit 64
fi

target=''
rename_target=''
if (( install_app )); then
  if [[ -n "$target_app_argument" ]]; then
    target="$(wristremote_canonical_app_path "$target_app_argument")" || {
      print -u2 -- "--target-app must be a non-symlinked absolute path ending in .app"
      exit 64
    }
  else
    install_dir="${WRISTREMOTE_INSTALL_DIR:-$HOME/Applications}"
    target="$(wristremote_canonical_app_path "${install_dir:A}/智表.app")" || {
      print -u2 -- "Could not resolve the default Mac app target."
      exit 64
    }
    legacy="${install_dir:A}/WristRemoteBridge.app"
    if [[ -e "$legacy" || -L "$legacy" ]]; then
      [[ ! -e "$target" && ! -L "$target" ]] || {
        print -u2 -- "Found both old and new app paths. Refusing to select an app by name."
        exit 64
      }
      rename_target="$target"
      target="$(wristremote_canonical_app_path "$legacy")" || {
        print -u2 -- "The previous app is a symlink. Refusing to migrate it."
        exit 64
      }
    fi
  fi

  [[ "$target" != "${PRODUCT:A}" ]] || {
    print -u2 -- "The install target cannot be the build product itself."
    exit 64
  }
  wristremote_assert_install_target_idle "$target"
fi

"$SCRIPT_DIR/doctor.sh"
cd "$APP_DIR"
xcodegen generate --spec project.yml
xcodebuild \
  -project WristRemoteBridge.xcodeproj \
  -scheme WristRemoteBridge \
  -jobs 3 \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath "$BUILD_ROOT" \
  CODE_SIGNING_ALLOWED=NO \
  clean build

[[ -d "$PRODUCT" ]] || { print -u2 -- "Mac app was not produced."; exit 1; }
wristremote_select_codesign_identity "${WRIST_CODESIGN_IDENTITY:-}"
case "$WRISTREMOTE_CODESIGN_SELECTION" in
  explicit)
    print -- "Signing the Mac app with the explicitly selected local identity."
    ;;
  apple-development)
    print -- "Signing the Mac app with the uniquely available Apple Development identity."
    ;;
  ad-hoc)
    print -- "No Apple Development identity is available; using ad-hoc signing for this local build."
    ;;
  *)
    print -u2 -- "Code-signing identity selection returned an invalid state."
    exit 1
    ;;
esac
if ! /usr/bin/codesign --force --options runtime --timestamp=none --sign "$WRISTREMOTE_SELECTED_CODESIGN_IDENTITY" "$PRODUCT" 2>/dev/null; then
  print -u2 -- "Mac app signing failed with the selected local signing mode."
  exit 1
fi
/usr/bin/codesign --verify --deep --strict --verbose=2 "$PRODUCT"

if (( install_app )); then
  [[ ! -L "$target" ]] || { print -u2 -- "Refusing to replace a symlinked app target: $target"; exit 1; }
  [[ ! -e "$target" || -d "$target" ]] || { print -u2 -- "Install target exists but is not an app directory: $target"; exit 1; }

  product_bundle_identifier="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PRODUCT/Contents/Info.plist")"
  [[ -n "$product_bundle_identifier" ]] || { print -u2 -- "Built app has no Bundle identifier."; exit 1; }
  if [[ -d "$target" ]]; then
    target_bundle_identifier="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)"
    [[ -n "$target_bundle_identifier" ]] || {
      print -u2 -- "Refusing to replace an app with no readable Bundle identifier: $target"
      exit 1
    }
    [[ "$target_bundle_identifier" == "$product_bundle_identifier" ]] || {
      print -u2 -- "Refusing to replace an app with a different Bundle identifier."
      print -u2 -- "Set WRISTREMOTE_BRIDGE_BUNDLE_IDENTIFIER in ignored Config/Local.xcconfig only after verifying the intended in-place upgrade target."
      exit 1
    }
  fi

  wristremote_assert_install_target_idle "$target"
  install_dir="${target:h}"
  /bin/mkdir -p "$install_dir"
  stage="$(/usr/bin/mktemp -d "$install_dir/.WristRemote-install.XXXXXXXX")"
  staged="$stage/WristRemoteBridge.app"
  discard_stage=1
  cleanup_stage() {
    if (( discard_stage )) && [[ -d "$stage" && "$stage" == "$install_dir"/.WristRemote-install.* ]]; then
      /bin/rm -rf -- "$stage"
    elif [[ -d "$stage" ]]; then
      print -u2 -- "Preserving the staged bundle for recovery at: $stage"
    fi
  }
  trap cleanup_stage EXIT
  /usr/bin/ditto "$PRODUCT" "$staged"
  /usr/bin/codesign --verify --deep --strict "$staged"
  xcrun swiftc -j 2 "$SCRIPT_DIR/lib/publish-macos-product.swift" -o "$stage/publish"
  mode=install
  if [[ -e "$target" ]]; then
    /usr/bin/codesign --verify --deep --strict "$target"
    signing_team() {
      /usr/bin/codesign -dv --verbose=4 "$1" 2>&1 | /usr/bin/sed -n 's/^TeamIdentifier=//p'
    }
    previous_team="$(signing_team "$target")"
    next_team="$(signing_team "$staged")"
    if [[ -n "$previous_team" && "$previous_team" != 'not set' && "$next_team" != "$previous_team" ]]; then
      print -u2 -- "Refusing to replace an existing signed bridge with a different signing team."
      exit 1
    fi
    backup="${target%.app}.backup-$(/bin/date +%Y%m%d-%H%M%S).zip"
    [[ ! -e "$backup" && ! -L "$backup" ]] || { print -u2 -- "Backup already exists."; exit 1; }
    /usr/bin/ditto -c -k --keepParent "$target" "$stage/previous.zip"
    /usr/bin/unzip -tq "$stage/previous.zip"
    /usr/bin/ditto -x -k "$stage/previous.zip" "$stage/restore-test"
    /usr/bin/codesign --verify --deep --strict "$stage/restore-test/${target:t}"
    /bin/mv -n "$stage/previous.zip" "$backup"
    [[ ! -e "$stage/previous.zip" && -f "$backup" ]] || { print -u2 -- "Backup not saved."; exit 1; }
    print -- "Verified previous app archive: $backup"
    mode=exchange
  fi

  wristremote_assert_install_target_idle "$target"
  discard_stage=0
  "$stage/publish" "$mode" "$staged" "$target" "$product_bundle_identifier"
  if ! /usr/bin/codesign --verify --deep --strict --verbose=2 "$target" ||
     [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)" != "$product_bundle_identifier" ]]; then
    if [[ "$mode" == exchange ]]; then
      "$stage/publish" exchange "$staged" "$target" "$product_bundle_identifier"
      /usr/bin/codesign --verify --deep --strict "$target"
      print -u2 -- "Installation verification failed. Previous app restored."
    else
      print -u2 -- "Installation verification failed."
    fi
    exit 1
  fi
  if [[ -n "$rename_target" ]]; then
    # A same-volume, no-replace rename preserves the upgrade identity. On
    # collision, put the untouched older bundle back at its original path.
    if ! "$stage/publish" install "$target" "$rename_target" "$product_bundle_identifier"; then
      "$stage/publish" exchange "$staged" "$target" "$product_bundle_identifier"
      /usr/bin/codesign --verify --deep --strict "$target"
      print -u2 -- "Could not move the verified app. Previous app restored."
      exit 1
    fi
    target="$rename_target"
    /usr/bin/codesign --verify --deep --strict "$target"
  fi
  discard_stage=1
  if (( launch_app )); then
    wristremote_assert_install_target_idle "$target"
    /usr/bin/open "$target"
    print -- "Installed and opened: $target"
  else
    print -- "Installed without launching: $target"
  fi
else
  print -- "Built and locally signed: $PRODUCT"
fi
