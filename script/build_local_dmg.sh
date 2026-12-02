#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/script/app_metadata.sh"
APP_NAME="$APP_DISPLAY_NAME"
ARTIFACT="Wenyi-${ARTIFACT_VERSION}-${BUILD_NUMBER}-macOS${MIN_SYSTEM_VERSION%.0}-arm64"
OUTPUT_DIR="${1:-$ROOT_DIR/dist-local}"
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/airtranslate-local-dmg.XXXXXX")"
APP="$STAGING/$APP_NAME.app"
BUNDLE_ID=dev.appcaster.AirTranslate.LocalQwen \
  bash "$ROOT_DIR/script/stage_release_app.sh" "$APP" "$OUTPUT_DIR/$ARTIFACT"
ln -s /Applications "$STAGING/Applications"
cp "$ROOT_DIR/docs/LOCAL-LM-STUDIO.zh-CN.md" "$STAGING/安装与配置说明.md"
printf 'App staging folder: %s\n' "$STAGING"
DMG="$OUTPUT_DIR/$ARTIFACT.dmg"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGING" -format UDZO "$DMG"
hdiutil verify "$DMG"
(cd "$OUTPUT_DIR" && shasum -a 256 "$ARTIFACT.dmg" > "$ARTIFACT.dmg.sha256")
