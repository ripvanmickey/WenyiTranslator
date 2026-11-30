#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/wenyi-nemotron-check.XXXXXX")"
trap 'rm -rf "$CHECK_DIR"' EXIT
swiftc -O -swift-version 6 -module-cache-path "$CHECK_DIR/module-cache" \
 "$ROOT_DIR/Sources/AirTranslate/Services/CoreAudioTapCapture.swift" \
 "$ROOT_DIR/Sources/AirTranslate/Services/LocalSpeechTranscriber.swift" \
 "$ROOT_DIR/Sources/AirTranslate/Services/NemotronSpeechTranscriber.swift" \
 "$ROOT_DIR/Sources/AirTranslate/Services/ManagedASRRuntime.swift" \
 "$ROOT_DIR/Sources/AirTranslate/Models/AppleSpeechRecognitionMetadata.swift" \
 "$ROOT_DIR/script/NemotronTransportChecks.swift" \
 -framework AVFoundation -o "$CHECK_DIR/transport-check"
"$CHECK_DIR/transport-check" "$ROOT_DIR/Resources/ASRRuntime"
