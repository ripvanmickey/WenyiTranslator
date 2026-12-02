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
APP_NAME="$APP_DISPLAY_NAME"
ARTIFACT="Wenyi-${VERSION}-${BUILD_NUMBER}-macOS${MIN_SYSTEM_VERSION%.0}-arm64"
OUTPUT_DIR="${1:-$ROOT_DIR/dist-local}"
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
BUILD_ARGS=(-c release --build-system native -debug-info-format none)
if [[ "${AIRTRANSLATE_DISABLE_MANIFEST_SANDBOX:-0}" == 1 ]]; then BUILD_ARGS+=(--disable-sandbox); fi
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
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/airtranslate-local-dmg.XXXXXX")"
APP="$STAGING/$APP_NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY_DIR/AirTranslate" "$APP/Contents/MacOS/AirTranslate"
cp -R "$ROOT_DIR/Resources/ProviderLogos" "$APP/Contents/Resources/"
cp "$ROOT_DIR/Resources/NemotronBridge.py" "$ROOT_DIR/Resources/NemotronFileBridge.py" "$ROOT_DIR/Resources/NemotronModelGuard.py" "$ROOT_DIR/Resources/NemotronSourceManifest.json" "$APP/Contents/Resources/"
SOURCE_RUNTIME="$ROOT_DIR/Resources/ASRRuntime"
APP_RUNTIME="$APP/Contents/Resources/ASRRuntime"
mkdir -p "$APP_RUNTIME"
/usr/bin/rsync -a --exclude '/packages/transcribe' "$SOURCE_RUNTIME/" "$APP_RUNTIME/"
cp -R "$ROOT_DIR/Resources/ASRProject" "$APP/Contents/Resources/"
python3 "$ROOT_DIR/script/prune_asr_runtime.py" "$APP_RUNTIME" --apply \
  > "$OUTPUT_DIR/$ARTIFACT-runtime-prune.json"
if [[ -e "$APP_RUNTIME/packages/transcribe" || -L "$APP_RUNTIME/packages/transcribe" ||
      ! -f "$APP_RUNTIME/packages/legacy/pip/__main__.py" ||
      -e "$APP_RUNTIME/packages/qwen/pip" || -L "$APP_RUNTIME/packages/qwen/pip" ]] ||
   ! cmp -s "$SOURCE_RUNTIME/requirements-transcribe.txt" "$APP_RUNTIME/requirements-transcribe.txt"; then
  printf 'Invalid ASR runtime staging: expected the pinned Transcribe requirements and one legacy pip installation, without Transcribe packages.\n' >&2
  exit 1
fi
cp "$ROOT_DIR/Resources/ASRModels.py" "$ROOT_DIR/Resources/ASRModelCatalog.json" "$ROOT_DIR/Resources/ASR-Runtime-Notices.md" "$ROOT_DIR/Resources/TranslationModels.py" "$APP/Contents/Resources/"
cp "$ROOT_DIR/Resources/MultitalkerBridge.py" "$APP/Contents/Resources/"
cp -R "$ROOT_DIR/Resources/MultitalkerNative" "$APP/Contents/Resources/"
cp -R "$ROOT_DIR/Vendor/silero-vad-swift-main/Sources/SileroVAD/Resources/silero_vad.mlmodelc" "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/ThirdParty"
cp "$ROOT_DIR/Vendor/silero-vad-swift-main/LICENSE" "$APP/Contents/Resources/ThirdParty/SileroSwift-LICENSE"
cp "$ROOT_DIR/Vendor/silero-vad-swift-main/THIRD_PARTY_NOTICES" "$APP/Contents/Resources/ThirdParty/Silero-NOTICES"
cp "$ROOT_DIR/LICENSE" "$ROOT_DIR/NOTICE" "$APP/Contents/Resources/"
APP_NAME=AirTranslate BUNDLE_ID=dev.appcaster.AirTranslate.LocalQwen \
  BUILD_NUMBER="$BUILD_NUMBER" VERSION="$VERSION" MIN_SYSTEM_VERSION="$MIN_SYSTEM_VERSION" \
  bash "$ROOT_DIR/script/write_info_plist.sh" "$APP/Contents/Info.plist" release
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$APP/Contents/Info.plist"
ICON_INFO="$STAGING/AppIcon.plist"
MINIMUM_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
xcrun --sdk macosx actool "$ROOT_DIR/Resources/AppIcon.icon" \
  --compile "$APP/Contents/Resources" --platform macosx --target-device mac \
  --minimum-deployment-target "$MINIMUM_OS" --development-region en --app-icon AppIcon \
  --output-partial-info-plist "$ICON_INFO"
ICON_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$ICON_INFO")"
test -s "$APP/Contents/Resources/Assets.car"
test -s "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconName string $ICON_NAME" "$APP/Contents/Info.plist"
rm "$ICON_INFO"
/usr/libexec/PlistBuddy -c 'Add :NSAppTransportSecurity dict' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true' "$APP/Contents/Info.plist"
python3 "$ROOT_DIR/script/audit_macos14_bundle.py" "$APP" > "$OUTPUT_DIR/$ARTIFACT-native-audit.json"
python3 "$ROOT_DIR/script/sign_nested_runtime.py" "$APP"
codesign --force --options runtime --timestamp=none --entitlements "$ROOT_DIR/Resources/AirTranslate.entitlements" --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
ln -s /Applications "$STAGING/Applications"
cp "$ROOT_DIR/docs/LOCAL-LM-STUDIO.zh-CN.md" "$STAGING/安装与配置说明.md"
printf 'App staging folder: %s\n' "$STAGING"
DMG="$OUTPUT_DIR/$ARTIFACT.dmg"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGING" -format UDZO "$DMG"
hdiutil verify "$DMG"
(cd "$OUTPUT_DIR" && shasum -a 256 "$ARTIFACT.dmg" > "$ARTIFACT.dmg.sha256")
