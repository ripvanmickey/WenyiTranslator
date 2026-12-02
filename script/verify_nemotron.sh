#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASR_RUNTIME="${1:-$ROOT_DIR/Resources/ASRRuntime}"
if [[ ! -x "$ASR_RUNTIME/bin/python3.12" ]]; then
  echo "Pass the packaged ASRRuntime directory to run the transport checks." >&2
  exit 1
fi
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
"$CHECK_DIR/transport-check" "$ASR_RUNTIME"
