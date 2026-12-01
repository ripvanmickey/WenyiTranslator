#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME="$ROOT_DIR/Resources/ASRRuntime"
PYTHON="$RUNTIME/bin/python3.12"
PROFILE="$RUNTIME/packages/transcribe"
REQUIREMENTS="$RUNTIME/requirements-transcribe.txt"

if [[ -f "$PROFILE/.requirements" ]] && cmp -s "$REQUIREMENTS" "$PROFILE/.requirements"; then
  exit 0
fi
if [[ ! -x "$PYTHON" ]]; then
  printf 'Prepare the bundled CPython runtime before installing the Transcribe profile.\n' >&2
  exit 1
fi

mkdir -p "$ROOT_DIR/.build"
TEMP_DIR="$(mktemp -d "$ROOT_DIR/.build/transcribe-runtime.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT
STAGING="$TEMP_DIR/packages"
LOCK="$TEMP_DIR/requirements.txt"
cp "$REQUIREMENTS" "$LOCK"
if [[ -n "${WENYI_TRANSCRIBE_WHEELHOUSE:-}" ]]; then
  SOURCE=(--no-index --find-links "$WENYI_TRANSCRIBE_WHEELHOUSE")
else
  SOURCE=(--index-url https://pypi.org/simple --cache-dir "$ROOT_DIR/.build/transcribe-wheel-cache")
fi
PYTHONHOME="$RUNTIME" PYTHONPATH="$RUNTIME/packages/legacy" PYTHONNOUSERSITE=1 PYTHONDONTWRITEBYTECODE=1 \
  "$PYTHON" -m pip --isolated --disable-pip-version-check install \
  "${SOURCE[@]}" --ignore-installed --only-binary=:all: --require-hashes \
  --platform macosx_14_0_arm64 --implementation cp --python-version 3.12 --abi cp312 \
  --no-compile --target "$STAGING" --requirement "$LOCK"
# SciPy's delocated libraries already reference one another with @loader_path.
# Remove the absolute build-time IDs before signing the bundled runtime.
for library in "$STAGING/scipy/.dylibs/"*.dylib; do
  install_name_tool -id "@rpath/${library##*/}" "$library"
  codesign --force --sign - --timestamp=none "$library"
done
cp "$LOCK" "$STAGING/.requirements"
if [[ -e "$PROFILE" ]]; then
  mv "$PROFILE" "$TEMP_DIR/previous"
fi
if ! mv "$STAGING" "$PROFILE"; then
  if [[ -d "$TEMP_DIR/previous" ]]; then mv "$TEMP_DIR/previous" "$PROFILE"; fi
  exit 1
fi
