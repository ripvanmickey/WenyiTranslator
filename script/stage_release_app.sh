#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/script/app_metadata.sh"
XCODE_VERSION="$(xcodebuild -version | sed -n '1p')"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
if [[ "$XCODE_VERSION" != "Xcode 27" && "$XCODE_VERSION" != "Xcode 27."* ]] ||
   [[ "$SDK_VERSION" != 27 && "$SDK_VERSION" != 27.* ]]; then
  printf 'Select Xcode 27 and its macOS 27 SDK using DEVELOPER_DIR.\n' >&2
  exit 1
fi
APP="${1:?Usage: stage_release_app.sh /path/to/Name.app /path/to/audit-prefix}"
AUDIT_PREFIX="${2:?An audit output prefix is required}"
DISPLAY_NAME="$(basename "$APP" .app)"
ENTITLEMENTS_PATH="$ROOT_DIR/Resources/AirTranslate.entitlements"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
SOURCE_RUNTIME="${WENYI_ASR_RUNTIME_SOURCE:-$ROOT_DIR/Resources/ASRRuntime}"
if [[ -e "$APP" || -L "$APP" ]]; then
  printf 'App staging path already exists: %s\n' "$APP" >&2
  exit 1
fi
if [[ ! -x "$SOURCE_RUNTIME/bin/python3.12" || ! -d "$SOURCE_RUNTIME/packages/legacy" ||
      ! -d "$SOURCE_RUNTIME/packages/qwen" ]]; then
  printf 'Prepare the bundled Python 3.12, legacy and Qwen runtime first. See docs/DEVELOPMENT.md.\n' >&2
  exit 1
fi
SOURCE_RUNTIME="$(cd "$SOURCE_RUNTIME" && pwd)"
BUILD_ARGS=(-c release --build-system native -debug-info-format none)
if [[ "${AIRTRANSLATE_DISABLE_MANIFEST_SANDBOX:-0}" == 1 ]]; then BUILD_ARGS+=(--disable-sandbox --manifest-cache none); fi
if [[ -n "${SWIFT_CACHE_PATH:-}" ]]; then BUILD_ARGS+=(--cache-path "$SWIFT_CACHE_PATH"); fi
if [[ -n "${SWIFT_BUILD_PATH:-}" ]]; then BUILD_ARGS+=(--scratch-path "$SWIFT_BUILD_PATH"); fi
cd "$ROOT_DIR"
xcrun --sdk macosx swift build "${BUILD_ARGS[@]}"
BINARY_DIR="$(xcrun --sdk macosx swift build "${BUILD_ARGS[@]}" --show-bin-path)"
LINKED_SDK="$(xcrun vtool -show-build "$BINARY_DIR/AirTranslate" | awk '$1 == "sdk" { print $2 }')"
if [[ "$LINKED_SDK" != "$SDK_VERSION" ]]; then
  printf 'Expected macOS SDK %s in the executable, found %s.\n' "$SDK_VERSION" "$LINKED_SDK" >&2
  exit 1
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
install -m 755 "$BINARY_DIR/AirTranslate" "$APP/Contents/MacOS/AirTranslate"
/usr/bin/strip -S "$APP/Contents/MacOS/AirTranslate"
if /usr/bin/grep -aEq '/(Users|home)/[^[:space:]]+' "$APP/Contents/MacOS/AirTranslate"; then
  printf 'Release executable contains a local build path.\n' >&2
  exit 1
else
  scan_status=$?
  [[ "$scan_status" -eq 1 ]] || exit "$scan_status"
fi
cp -R "$ROOT_DIR/Resources/ProviderLogos" "$APP/Contents/Resources/"
cp -R "$ROOT_DIR/Resources/Animations" "$APP/Contents/Resources/"
cp "$ROOT_DIR/Resources/NemotronBridge.py" "$ROOT_DIR/Resources/NemotronFileBridge.py" "$ROOT_DIR/Resources/NemotronModelGuard.py" "$ROOT_DIR/Resources/NemotronSourceManifest.json" "$APP/Contents/Resources/"
APP_RUNTIME="$APP/Contents/Resources/ASRRuntime"
mkdir -p "$APP_RUNTIME"
/usr/bin/rsync -a --exclude '/packages/transcribe' --exclude '__pycache__' --exclude '*.pyc' "$SOURCE_RUNTIME/" "$APP_RUNTIME/"
cp -R "$ROOT_DIR/Resources/ASRProject" "$APP/Contents/Resources/"
python3 "$ROOT_DIR/script/prune_asr_runtime.py" "$APP_RUNTIME" --apply \
  > "$AUDIT_PREFIX-runtime-prune.json"
if [[ -e "$APP_RUNTIME/packages/transcribe" || -L "$APP_RUNTIME/packages/transcribe" ||
      ! -f "$APP_RUNTIME/packages/legacy/pip/__main__.py" ||
      -e "$APP_RUNTIME/packages/qwen/pip" || -L "$APP_RUNTIME/packages/qwen/pip" ]] ||
   ! cmp -s "$ROOT_DIR/Resources/ASRRuntime/requirements-legacy.txt" "$APP_RUNTIME/requirements-legacy.txt" ||
   ! cmp -s "$ROOT_DIR/Resources/ASRRuntime/requirements-qwen.txt" "$APP_RUNTIME/requirements-qwen.txt" ||
   ! cmp -s "$ROOT_DIR/Resources/ASRRuntime/requirements-transcribe.txt" "$APP_RUNTIME/requirements-transcribe.txt"; then
  printf 'Invalid ASR runtime staging: expected the pinned Transcribe requirements and one legacy pip installation, without Transcribe packages.\n' >&2
  exit 1
fi
cp "$ROOT_DIR/Resources/ASRModels.py" "$ROOT_DIR/Resources/ASRModelCatalog.json" "$ROOT_DIR/Resources/ASR-Runtime-Notices.md" "$ROOT_DIR/Resources/TranslationModels.py" "$APP/Contents/Resources/"
cp -R "$ROOT_DIR/Vendor/silero-vad-swift-main/Sources/SileroVAD/Resources/silero_vad.mlmodelc" "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/ThirdParty"
cp "$ROOT_DIR/Vendor/silero-vad-swift-main/LICENSE" "$APP/Contents/Resources/ThirdParty/SileroSwift-LICENSE"
cp "$ROOT_DIR/Vendor/silero-vad-swift-main/THIRD_PARTY_NOTICES" "$APP/Contents/Resources/ThirdParty/Silero-NOTICES"
cp "$ROOT_DIR/LICENSE" "$ROOT_DIR/NOTICE" "$APP/Contents/Resources/"
APP_NAME=AirTranslate BUNDLE_ID="$BUNDLE_ID" \
  BUILD_NUMBER="$BUILD_NUMBER" VERSION="$VERSION" MIN_SYSTEM_VERSION="$MIN_SYSTEM_VERSION" \
  bash "$ROOT_DIR/script/write_info_plist.sh" "$APP/Contents/Info.plist" release
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $DISPLAY_NAME" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $DISPLAY_NAME" "$APP/Contents/Info.plist"
ICON_DIR="$(mktemp -d "$(dirname "$APP")/AppIcon.XXXXXX")"
trap 'rm -rf "$ICON_DIR"' EXIT
ICON_INFO="$ICON_DIR/Info.plist"
MINIMUM_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
xcrun --sdk macosx actool "$ROOT_DIR/Resources/AppIcon.icon" \
  --compile "$APP/Contents/Resources" --platform macosx --target-device mac \
  --minimum-deployment-target "$MINIMUM_OS" --development-region en --app-icon AppIcon \
  --output-partial-info-plist "$ICON_INFO"
ICON_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$ICON_INFO")"
test -s "$APP/Contents/Resources/Assets.car"
test -s "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconName string $ICON_NAME" "$APP/Contents/Info.plist"
/usr/bin/plutil -lint "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :NSAppTransportSecurity dict' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true' "$APP/Contents/Info.plist"
python3 "$ROOT_DIR/script/audit_macos14_bundle.py" "$APP" > "$AUDIT_PREFIX-native-audit.json"
python3 "$ROOT_DIR/script/sign_nested_runtime.py" "$APP"
CODESIGN_ARGS=(--force --options runtime --entitlements "$ENTITLEMENTS_PATH" --sign "$SIGNING_IDENTITY")
if [[ "$SIGNING_IDENTITY" == "-" ]]; then CODESIGN_ARGS+=(--timestamp=none); fi
codesign "${CODESIGN_ARGS[@]}" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
