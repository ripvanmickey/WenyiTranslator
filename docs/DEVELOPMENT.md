# AirTranslate Development

AirTranslate is a macOS SwiftPM app. Use the repository scripts first so local app metadata, bundle generation, and verification stay aligned with release packaging.

## Toolchain

Source builds require Xcode 27 with the macOS 27 SDK and Swift 6.4 or later for the speech input converter. The app targets macOS 14 on Apple Silicon and checks system availability before using newer APIs. Select the intended Xcode installation before running the commands below.

## Common Commands

Run the app bundle:

```bash
./script/build_and_run.sh
```

Build and verify launch:

```bash
./script/build_and_run.sh --verify
```

View logs:

```bash
./script/build_and_run.sh --logs
```

Reset development permissions for the local build:

```bash
./script/build_and_run.sh --reset-permissions
```

SwiftPM checks:

```bash
swift build
swift test
```

Release build:

```bash
swift build -c release
```

### Nemotron media recognition

The media caption source menu offers Nemotron 3.5 Streaming 0.6B and Nemotron 3.5 Transcribe 30B-A4B NVFP4. The 30B worker acquires an exclusive lock and checks for other local inference processes before loading the model. It keeps checking while it runs. If a conflict is detected, it exits and the app retains the recognition checkpoint. Wenyi's managed translation server holds a shared lock until its process exits.

During initial 30B transcription, the prompt includes the selected source language and the available video title for topic and spelling reference. Audio verification during advanced review omits the video title.

Wenyi serializes local text model requests. At the end of a job or before a model switch, it waits for its built-in Hy-MT3 process to exit or verifies the unload through the Bionic or LM Studio native model API. A preloaded instance from another client is preserved. If it conflicts with the requested model, the job pauses. Other compatible servers manage their own model lifetime.

When 30B is used for media recognition with local translation, translation starts after the recognition worker exits. Advanced review uses the 0.6B worker for local audio verification when its review or retranslation also uses a local text model. The 30B guard checks for external inference processes and pauses its own worker if it detects a conflict.

The local DMG builder and the ZIP/DMG builder under `Release/` share `script/stage_release_app.sh`. Set `WENYI_ASR_RUNTIME_SOURCE` to a prepared Python 3.12 runtime directory with the legacy and Qwen profiles, or place it in `Resources/ASRRuntime`. CI verifies the checksum of the 1320 DMG before reusing its runtime, then builds and checks the same distribution DMG as the local release command. When the pinned legacy or Qwen runtime changes, update the CI runtime source and checksum together.

The release bundle includes CPython, pip and the pinned Transcribe requirements. When a user downloads or imports the 30B model, Wenyi installs the separate Transcribe profile from official PyPI wheels in the user's application support folder. Model weights are also managed in that folder.

## Version Metadata

The app version and build number live in:

```text
script/app_metadata.sh
```

## Key Implementation Areas

- `SystemAudioCapture`: captures Mac system audio through ScreenCaptureKit.
- `LiveSpeechTranscriber`: streams speech recognition through Apple Speech.
- `AppleTranslationService`: isolates Apple Translation work.
- `OpenAIRealtimeTranscriber`: handles optional OpenAI realtime translation and transcription events.
- `GeminiLiveTranslationService`: handles optional Gemini Live Translate and Transcribe Live sessions.
- `MetaVoiceTranscribeService`: handles optional Meta Scribe sessions.
- `AzureMAITranscriber`: handles optional Azure MAI-Transcribe-2 REST segments.
- `NariRealtimeTranscriber`: handles optional Nari Qwen3-ASR realtime transcription.
- `TranslationSessionStore`: coordinates capture, transcript state, translation, saving, and playback.
- `APIKeySettingsView`: manages OpenAI, Gemini, Meta, Azure, and Nari keys.
- `CaptionBoardView`: displays live transcript, translation, controls, and audio meter.
- `TranscriptLibraryView`: manages saved transcript files.
- `FloatingCaptionWindowController`: owns floating caption window lifecycle.
