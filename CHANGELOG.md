# Changelog

All notable changes to AirTranslate are documented in this file.

## 1.16.33 - 2026-12-02

- Add Nemotron Transcribe 30B to on-device speech recognition. It produces captions in segments and releases the model on pause or stop.
- Add Qwen3-ASR 0.6B as a media caption source, following the two Nemotron models. Recognition uses the same installed model files in both modes.
- Keep the current window width when the media sidebar fits. Place local translation configuration within the translation engine settings.
- Display `0.1.0` and the separate build number in About. Append the Daily Beta label to beta versions only.

## 1.16.32 - 2026-12-02

- Add Chrome and Safari application icons to the browser picker. **Locate current video** searches the selected browser's open tabs for a YouTube video, displays its title, and starts subtitle preparation. A manually entered link limits the search to that video.
- Install the Nemotron Transcribe 30B runtime when downloading or importing the model. The installer includes the prerequisites for setting up the runtime on demand.
- Show estimated memory and storage requirements for local speech recognition models. Apply the chosen model when the user confirms the selection. Keep the build number and update controls in About.

## 1.16.31 - 2026-12-02

- Release local models that Wenyi started when a task ends. Confirm the previous model has unloaded before switching. Pause when a model already loaded in Bionic or LM Studio conflicts.
- Identify YouTube audio and subtitle retrieval failures such as throttling, sign-in verification, and network errors.

## 1.16.29 - 2026-12-01

- Keep source text and translation paired when splitting long media captions for playback and SRT export. The updated split applies to cached captions.
- Show and save the elapsed time for caption review. Resuming a review adds to the previous duration, and reviewing every sentence again starts a new timer.
- Retry malformed review JSON once with compatible models. Distinguish malformed review data, empty retranslations, and invalid saved progress.
- YouTube captions support advanced review. Fetch audio only when a proposed edit needs verification.
- Saving a local model applies it to the translation or review picker that opened the dialog. Keep the other picker's model and its caption cache selection.

## 1.16.28 - 2026-12-01

- Media advanced review is controlled by the review model picker. It defaults to **None**. Selecting a model enables advanced review after preparation and lets you review completed subtitles.
- Translation and review pickers show a local service model once per address and model ID. An existing selection keeps its credential settings.
- Manage downloadable Hy-MT3-7B and local servers from the same configuration dialog.
- Show the local server's error details when it rejects a review request, including errors when the request exceeds the loaded model's context window.

## 1.16.27 - 2026-12-01

- Media subtitle sources appear in this order: Nemotron, OpenAI GPT-Transcribe, Gemini, YouTube captions, and SRT/VTT import.
- The media translation and advanced review pickers show configured online providers, installed on-device Hy-MT3-7B, and configured local services by model name. Configure them with the existing settings dialogs.
- Advanced review has a separate switch. Turn it on to choose a review model and review new audio-based subtitles after preparation. Completed subtitles can also be reviewed from the Media panel.

## 1.16.26 - 2026-12-01

- Advanced media review can retry an unconfirmed automatic audio check once, adding up to 0.25 seconds on either side within the gaps between captions. The existing confirmation checks and the original subtitle timings are preserved.
- Hy-MT3-7B is available for on-device translation with an on-demand model download. Media review can select Astra, Hy-MT3-7B, or a configured local model independently of the translation model.

- The media caption window can be closed while it waits for a caption. It shows the original when the translation is pending and keeps the previous caption visible through short gaps in speech.
- Confirming subtitle cache removal during media preparation or review now stops that task before removing its cached data.
- Missing media translations can be retried while the video is synchronized. The progress label shows the latest prepared translation and how many cues are missing. Index can use a separate recovery prompt for a saved missing cue after repeated invalid results.
- Completed audio-based captions can be sent to advanced review from a separate action, including during synchronized playback.

## 1.16.25 - 2026-12-01

- Media captions and advanced review validate Index translations before saving. A caption reply with a JSON wrapper is read as text, and obvious title or summary echoes are rejected. Media preparation retries without the metadata when the reply is invalid.
- Cached Index captions with detectable format or metadata errors are queued for translation again. A single unusable reply leaves that caption pending while preparation continues for the rest of the video.

## 1.16.24 - 2026-11-30

- Build 1298 retires local WhisperKit Tiny, Base, and Small and Qwen3-ASR 1.7B. Wenyi migrates those selections to Nemotron 3.5 0.6B on upgrade.
- GPT-Live-Transcribe keeps unfinished Mac audio fragments together when they belong to the same sentence, with translations paired to the source captions.
- OpenAI Keychain reads are quiet in the background. Use the authorization control in settings to allow access to the stored key.

## 1.16.23 - 2026-11-30

- Build 1294 groups Qwen3.8 LiveTranslate and Qwen Audio 3.1 Realtime Plus captions by utterance. Each translation stays paired with its source even when responses arrive out of order.
- GPT-Live-Transcribe now displays each utterance separately and keeps GPT-6 Luna translations and saved transcripts in the same order.
- Advanced media review can retry audio verification for a term supported by nearby captions, using a short clip that stays within the gaps before and after the target cue.

## 1.16.20 - 2026-11-30

- Build 1291 saves per-caption advanced review outcomes in the local cache, including whether a correction was proposed, verified against audio, retranslated, and saved.
- Select **Review Every Sentence Again** to rerun advanced review on cached media subtitles. Captions remain available while the new review runs.

## 1.16.19 - 2026-11-30

- Build 1290 lets you scroll through earlier media captions during playback. Select **Return to Current Caption** to resume following the video.
- Advanced review prioritizes corrections with strong contextual evidence. A verbatim two-character term in neighboring captions can now trigger audio verification. A confirmed correction keeps its original timing and is retranslated with the selected model.
- Previously reviewed captions remain available. Run advanced review again to check them with the updated rule.

## 1.16.18 - 2026-11-30

- Build 1289 defaults new live caption setups to GPT-Live-Transcribe. OpenAI text translation uses GPT-6 Luna.
- Media defaults to GPT-Transcribe for audio recognition and Index for translation. Subtitle times use locally detected speech intervals when recognition provides no word timestamps.
- Advanced review uses GPT-6.2 Astra to check subtitle text and GPT-Transcribe to verify short audio excerpts. The selected translation model retranslates affected cues after confirmation.
- When native AAC encoding fails, the OpenAI media path can copy a bounded excerpt from the existing M4A audio and keep its original timing.

## 1.16.17 - 2026-11-29

- Build 1288 uses OpenAI `whisper-1` for optional advanced media subtitle review. Wenyi sends only short audio excerpts from suspicious passages. When the audio confirms a correction, the selected translation model retranslates only the changed cues.
- Use word timing to match the correction to the intended cue and preserve the saved subtitles when the evidence is inconclusive or the request fails.

## 1.16.16 - 2026-11-29

- Build 1287 uses detected speech and available word timestamps to align media captions with the audio, including gaps between spoken phrases. OpenAI media transcription uses Whisper word timestamps.
- Split Chinese and Japanese bilingual media captions into at most 26 characters on screen, including punctuation and spaces. Playback and SRT export share the split. Previously cached captions need to be recognized again to use the new speech timing.

## 1.16.15 - 2026-11-29

- Build 1286 improves media caption segmentation when a long original sentence has a shorter translation. Split both at corresponding clause boundaries and use matching terms and numbers to keep the text paired. Apply the same timing in the main window, floating window, and SRT exports from existing caches.

## 1.16.14 - 2026-11-29

- Build 1285 uses the same short media cues in the main window, floating captions, and SRT exports. Prefer one sentence and use up to two when pairing bilingual captions. Split long text only at complete sentences or clear clauses. Existing caches use the shorter display cues.
- Use the video title and surrounding captions to verify ASR terms and retranslate edits. Optional advanced review checks each sentence with wider context and keeps the original when the evidence is weak.
- Clear local subtitle caches for the current video or all videos from the Media panel. Clearing a cache removes the saved captions and preparation progress for that video.

## 1.16.13 - 2026-11-29

- Build 1284 uses 闻译 in Simplified Chinese and 聞訳 in Japanese across the app and website. The English name is Wenyi.
- Build 1284 splits long media captions into shorter timed cues for floating playback and SRT export. Aim for thirds at complete sentences or clear clause boundaries, retain longer passages when suitable cuts are unavailable, and keep original and translated text paired.
- Default SRT exports from Media and Saved Transcripts to `wenyi-<video title>.srt`. Use the video ID when no usable title is available.

## 1.16.12 - 2026-11-28

- Build 1283 defaults Media to on-device Nemotron audio recognition and Index online translation. Existing caption caches can be reused by selecting the original source and translation model.

- Build 1282 aligns saved TXT and media subtitle details with the top of the record list. Add a shared floating-caption width setting for live and media windows, with immediate preview and width persistence.

## 1.16.11 - 2026-11-28

- Build 1281 adds optional AI review after media audio captions are ready. Review neighboring source cues with the selected translation model, apply targeted context-supported ASR corrections, and translate the edited cues again. Review existing caption caches without processing audio again. Save bilingual changes and review progress together while keeping cue timings.

- Build 1280 shows long video captions in two shorter parts in the floating window. Prefer sentence, phrase or word boundaries and switch at the appropriate point in the video timeline. Cached captions and SRT exports retain the original text and timestamps.

- Build 1279 skips empty transcript files during periodic saves, stop and quit. OpenAI Realtime and Gemini Live save available source and translation text according to the selected content setting and omit display placeholders.

## 1.16.10 - 2026-11-26

- Build 1278: show cached media subtitles in Saved Transcripts and add Download SRT to the media detail card. Export original captions, existing translations and their video timestamps from local storage. Older and partially prepared caches are available without reopening the video.

- Build 1277: restore the saved-record editor's compact layout by moving selected-model and cloud-usage details into AI button help. Keep both AI buttons the same size while loading, retain the title field's space, and allow long results to scroll within the editor without changing the library window's minimum size. Restore the native SwiftPM build path and reject packaged executables whose linked SDK differs from the active Xcode SDK; build 1276 had incorrectly recorded SDK 14.0 despite using the macOS 27 SDK. Preserve selected-AI processing and the macOS 14 deployment floor.

- Build 1276: use the currently selected text translation AI for saved-record formatting and title generation, including Media's translator selection. Preserve the chosen Index, Cloudflare account/model, OpenAI text model or local model instead of forcing a loopback service. Show the selected model and action results inside the record editor, honor Cloudflare text-sharing consent, and report unsupported audio-only/Apple translation models without selecting a fallback. Keep generated results as drafts until saved and preserve drafts on errors or cancellation. Request-routing and draft-protection tests use mocked services without uploading user transcripts.

- Build 1275: read YouTube tab titles alongside URLs and use on-device language recognition to suggest and select the media source language. Leave short, mixed, uncertain and unsupported titles unchanged. Show that this is a title-based hint, preserve manual choices until re-enabled, and pin language during preparation and sync. Restore caches using the inferred source language; re-check the first connected video's title before starting a new preparation.

- Build 1274: move browser sync to the top of Media settings and automatically read the selected browser's current YouTube tab while idle. Fill the canonical video link and reuse the existing local-cache lookup without starting downloads, recognition or translation. Manual link edits pause discovery; preparation and playback sync pin the selected video. Cancel discovery when leaving Media and ignore stale browser reads after edits, browser changes or stop actions. Read tab metadata without requiring Apple-event JavaScript; keep actual playback sync behind the existing Connect action.

## 1.16.9 - 2026-11-26

- Build 1273: keep floating-caption placement fixed while waiting, discard stale queued layout updates, and retain the user-selected anchor when temporary screen-edge corrections are needed during automatic resizing.

## 1.16.8 - 2026-11-25

- Build 1272: size live and media floating-caption backgrounds to measured text, shrink previously enlarged windows while preserving their bottom edge, and cap long passages to a scrollable 420-point overlay. Connecting the current video now automatically prepares captions, reusing complete caches and resuming unfinished work with the selected provider.

- Build 1271: remove the original and translation text editors from saved records; retain title editing, copy, Finder access, and record management.

- Build 1270: align plain/action setting notices to the same full-width content column, keep action buttons trailing or beneath notice text on narrow layouts, and left-align the microphone device menu with the other audio controls. Keep floating-caption advanced options permanently expanded, with font size, spacing, opacity, alignment, and window settings directly accessible.

## 1.16.7 - 2026-11-25

- Build 1269: fix Cloudflare setup/consent recovery to open its own API configuration. Replace the generic settings recovery button’s stale Nari label with Open Settings; keep the text-sharing opt-in explicit.

## 1.16.6 - 2026-11-25

- Build 1268: add Cloudflare Workers AI text translation after on-device recognition and for media captions; separate Account ID/model/Token configuration, explicit text-sharing opt-in, fixed-host requests and provider/account/model-specific caches. Bundle provider logos with source/license notices; mark Meta as not live-tested.

## 1.16.5 - 2026-11-25

- Build 1267: remove Azure/MAI, Nari and Jev configuration entries and disable legacy selection/restore paths. Older Azure/Nari selections fall back to local recognition; Jev stays off. Preserve stored credentials without querying retired providers at launch. Restore MAI voice preferences to Apple; initialize unused realtime playback nodes only when audio is played, so settings restoration does not require an audio component.

- Build 1266: segment Gemini Live translation into sentence-prefix paragraphs and finalize/reset each completed turn; preserve interrupted text without marking it translated. Add Gemini 3.5 Transcribe as a media audio source with an inline Gemini credential shortcut, phrase checkpointing, provider-specific caches and existing browser sync. Validate request/response contracts and stream events without uploading user audio.

- Build 1265: show the experimental Jev candidate selector only when the active Apple Speech recognition path supports it; hide the toggle and related notices/key shortcut for Nemotron, Qwen and other unsupported paths. Remove the generic automatic-language-detection status row below the language summary.

- Build 1264: restore the full-width main header with status/languages at the left and engine information at the right; avoid collapsing its spacer to intrinsic width. Unify live/media floating captions and their 16:9 settings preview around one system-font, black translucent, white-source/yellow-translation presentation. Remove skin presets and complex font/effect/color choices. Move font size, spacing, height, alignment, opacity and always-on-top controls into collapsed Advanced options. Reference FluentRead's preview layout with an independent SwiftUI implementation.

- Build 1263: present speech model management from the stable settings-window root instead of nesting its sheet inside local translation sheet presenters. Restore the recognition-engine gear action for local, Index and OpenAI on-device recognition; retain model import, verification and deletion controls.

- Build 1262: the console pause/resume button and Command-Shift-Space control the linked Chrome/Safari video in Media mode. Follow actual browser playback state, prevent duplicate commands, and retain subtitle sync and locked configuration while paused. Surface rejected playback actions without disconnecting.

- Build 1261: keep the main caption workspace and bottom console mounted when window occlusion or app activation changes. Avoid blank left columns, lost caption scroll state and layout jumps while the media inspector remains visible. Refresh visibility on window/app activation without using it to remove layout components. Retain Nemotron audio preloading.

- Build 1260: add Nemotron on-device audio recognition as a media caption source. Recognize 16 kHz PCM phrases locally with one offline model worker per job, translate text progressively, and reuse engine-specific recognition checkpoints and caption caches. No audio is sent to a cloud ASR endpoint in this mode.

- Build 1259: translate media controls, progress, browser sync and video-processing notices into English and Japanese; retain translations for existing progress messages when the interface language changes. Adapt segmented-control widths, language rows and sidebar actions to localized labels. Keep toolbar shortcuts above the main caption column when the media extension is open. Add browser-specific setup steps and an optional animated illustration within browser sync, respecting Reduce Motion.

- Build 1258: follow the linked YouTube tab across browser window/fullscreen changes and automatically retry transient playback-read failures without discarding caption state. Keep permission/configuration failures actionable and stop retrying when disconnected. Remove the duplicate media-sidebar floating-caption toggle; use the main toolbar toggle.

- Build 1257: keep the native Mac Audio / Microphone / Media tabs visible but prevent mode changes during capture, startup, media preparation, or browser sync (including pause). Clicking the locked tabs asks the user to end the current recording first. Guard the selection binding and media-sidebar close action as well.

- Retain the main media caption and its neighbouring reading context during silent gaps and playback pauses. Re-anchor on seek; keep floating overlays restricted to each cue's actual timing.

- Lock session-affecting settings and media source/model selectors while media preparation or browser sync is active, including paused sync. Unlock on stop and retain display controls and disconnect actions.

- Build 1256: use native AppKit window dragging for floating-caption handles instead of clamping every drag update to the current display. Both live and media captions can move between monitors.

- Build 1255: left-align the media subtitle-source and translation-model pickers with their section headings while retaining flexible widths and conditional trailing actions.

- Fix main-window resize clipping: propagate the active media minimum to the scene and use native content-minimum window resizing, so the window cannot shrink below the single-row console and inspector. Let inspector model menus shrink within their column.

- Add an explicit drag handle across the media floating-caption header. Dragging moves the panel within the visible screen while caption text selection and the close button remain available.

- Build 1254: improve light-appearance caption contrast with dark yellow (#9A6700) translations. Dark surfaces and floating overlays retain bright yellow (#FFD600).

- Caption surfaces follow system appearance again: black source text on the light solid canvas, white source text on dark surfaces, and yellow translations in both appearances. Floating dark overlays retain white source text.

- Build 1253: keep all console controls on one row. Enforce a 900 pt caption-column minimum and a 1201 pt minimum window width when the media inspector is open; cap inspector width to preserve that column. Remove the compact wrapping console.

- Build 1252: align the media workspace with the Figma layout: keep the console below the left caption column, size the right inspector proportionally, arrange languages inline, restore compact source/model rows, and show neighbouring caption phrases with the current phrase outlined. On narrow windows the console wraps within the left column.

- Build 1251: add Media beside Mac Audio and Microphone. Move video preloading and browser sync controls into a right-hand main-window sidebar, and display prepared captions in the shared left workspace. Import and OpenAI configuration actions appear inline only for applicable selections. Media actions and keyboard shortcuts do not start live audio capture.

- Make OpenAI video-audio preloading progressive: recognize a phrase, persist its source text and audio checkpoint, translate it, and expose the whole caption before recognizing later phrases. Playback no longer waits for full-track recognition. The initial audio download is still required.
- Persist the original audio segmentation and completed-range cursor so interrupted jobs reuse recognized phrases, including ranges without speech. Retry a failed translation from saved text without uploading that audio again. Older complete-source caches remain compatible.
- Show how far translated captions are ready for playback and distinguish continuing audio preparation from filling missing translations.

## 1.16.4 - 2026-11-25

- Automatically restore matching local video subtitle caches when the video or language selection changes. Reuse complete caches without network requests and only translate missing cues on explicit resume. Show concrete browser automation errors for connection failures.

- Add an opt-in YouTube subtitle preloader with Chrome/Safari media-time synchronization, local subtitle cache, bilingual SRT export and a separate white/yellow overlay. Choose existing/imported timed subtitles or explicitly start OpenAI audio transcription. See docs/VIDEO-SUBTITLE-PRELOAD.zh-CN.md for setup, data flow and test boundaries.

- Use fixed white source captions and yellow translated captions in the main window, floating captions and settings preview, regardless of provider or preset. Keep a dark caption surface in light appearance for readable white text.

## 1.16.3 - 2026-11-24

- Authorize the OpenAI key before capture and reuse it in memory. Failed authorization waits for an explicit retry, preventing repeated Keychain dialogs for caption requests.
- Allow OpenAI translation to use an on-device ASR engine and GPT-4.1 mini text translation, uploading caption text only. Keep the existing system picker and settings-row layout.
- Split OpenAI realtime translation into completed caption paragraphs and a live tail, retaining all paragraphs in saved transcripts and their timestamps.
- Show and hide saved API keys on demand in API Keys settings. Saving a key now gives explicit storage and access-validation feedback.
- Update OpenAI realtime session configuration for translation and Whisper transcription, and distinguish authentication, access, quota, rate-limit, configuration, and network failures.
- Preserve the existing OpenAI key if replacing it in Keychain fails.

## 1.16.2 - 2026-11-17

- Add optional elapsed timestamps to saved transcripts. Source and translated captions share a timestamp for the same segment.
- Add per-request diagnostics for Index online translation to help distinguish timeouts and incomplete responses.
- Align settings controls and use the system font for the Index endpoint address.

## 1.16.1 - 2026-11-17

- Check GitHub for compatible Wenyi releases at launch or in Settings → About. The update buttons open the matching DMG directly, and optional macOS notifications announce new versions.
- Move Qwen audio-file transcription settings into a dialog and remember the last saved audio link.
- Keep macOS 14 as the minimum system version for the Apple Silicon installer, built with the macOS 27.2 SDK.

## 1.16.0 - 2026-10-04

### Added

- Floating-only mode starts or resumes capture and minimizes the main window only after capture is running. Menu-bar and app-menu controls provide start/stop and pause/resume. Startup failures keep the main controls available.
- Previous-caption history shows one prior block for up to eight seconds and two lines, with Reduce Motion support.
- Experimental, opt-in Jev selection chooses among Apple final recognition candidates before translation. Candidate text and recent transcript context go directly to TypeSafe with the user's Keychain-stored key. Requests add API usage and up to 1.2 seconds of response waiting, with original-text fallback on uncertainty or failure.
- Apple text translation offers Realtime and Quality first choices plus protected terms on macOS 26.4+. Failed quality-first requests fall back to realtime for that language pair until restart. If Apple changes a registered term, the affected segment remains in its original language.

### Changed

- Floating captions reuse bounded layouts, and the minimized main window avoids caption display work while transcription and translation continue.
- On macOS 27, Apple speech input adapts differing PCM formats while preserving the existing 16 kHz mono path.
- Source builds now require Xcode 27, the macOS 27 SDK, and Swift 6.4 or later. The app's minimum runtime remains macOS 26.

### Fixed

- Apple transcription uses surrounding recognition context and preserves final speech when stopping. Superseded translation work no longer overwrites newer captions.

## 1.15.0 - 2026-10-02

### Added

- Optional MAI-Transcribe-2-Streaming transcription through Microsoft Foundry, with intermediate source captions and Apple translation of finalized text. Configure the resource endpoint, resource key, and deployment name in API Keys.
- MAI-Voice-2.1 and MAI-Voice-2.1-Flash translated speech through OpenRouter, with a separate Keychain entry and voices matched to the target language. Korean is supported; Japanese is currently absent from the provider's voice catalog.

### Fixed

- Stopping Azure capture waits for the last finalized translations within a bounded timeout before ending the session.
- Empty final Azure results remove provisional captions from both the main workspace and floating captions.

## 1.14.2 - 2026-09-24

### Changed

- The main model picker now separates realtime translation, realtime transcription, and translated-speech synthesis according to provider documentation and AirTranslate's actual API workflows. Gemini TTS stays in the separate translated-speech selector and is used only for text translation.
- Qwen Audio 3.1 Realtime Plus is described as a full-duplex voice-conversation model that receives translation instructions from AirTranslate, distinct from Qwen3.8 LiveTranslate's dedicated realtime translation workflow.

## 1.14.1 - 2026-09-24

### Fixed

- Gemini 3.8 Flash TTS and Flash-Lite TTS now appear in the Gemini model menu on the main workspace and update the saved translated-speech preference independently of the realtime model.
- The main picker keeps the selected realtime model and translated-speech model visibly separate; Gemini TTS remains available only to text-translation workflows while realtime providers use native audio.

## 1.14.0 - 2026-09-24

### Added

- The bottom-right mode control now opens a provider and model picker so the active provider's model can be changed directly from the main workspace.
- The main picker exposes model choices for Apple, OpenAI, Gemini, Qwen, and Nari, including Qwen Audio 3.1, Gemini Live and TTS, and Nari GA options where applicable.

### Changed

- The console badge now shows the selected model name instead of only the provider name, while keeping the key-aware provider list and Settings shortcuts in the same popover.
- Translated speech model selection is available beside the provider model choice when the active workflow can use local Apple or Gemini TTS output.

## 1.13.0 - 2026-09-24

### Added

- Translated speech output can now use Google Gemini 3.8 Flash TTS or Gemini 3.8 Flash-Lite TTS as user-selectable alternatives to the default Apple system voice.

### Changed

- Gemini speech output uses the saved Gemini API key from macOS Keychain, speaks only stable translated text, and stays disabled for realtime audio providers that already produce their own speech.

## 1.12.1 - 2026-09-23

### Fixed

- AirTranslate now declares itself as a single-instance macOS app so launching it again does not create parallel app processes.

## 1.12.0 - 2026-09-23

### Added

- Qwen LiveTranslate can use `qwen-audio-3.1-realtime-plus` as an alternate realtime model while preserving the existing Qwen3.8 default and saved model choice.
- Settings > General includes Qwen Audio 3.1 ASR Flash Filetrans for asynchronous transcription from a user-provided public HTTPS audio URL. QwenCloud fetches that URL; local audio-file uploads are not supported by this workflow.

### Changed

- Qwen model details explain the Realtime Plus workflow and direct users to the current Singapore console for its usage-based rate.
- Qwen Audio 3.1 Realtime Plus and Filetrans use the Singapore API key without a workspace ID; Qwen3.8 LiveTranslate continues to require the workspace ID.
- Qwen setup and privacy documentation describe the realtime and file-transcription data paths separately.

## 1.11.0 - 2026-09-20

### Added

- Qwen LiveTranslate uses `qwen3.8-livetranslate-flash-realtime` for microphone or Mac-audio translation with a Singapore workspace API key and workspace ID. Keys stay in a dedicated macOS Keychain item; selected audio goes directly to Alibaba Cloud Singapore.
- Qwen returns original transcripts and translated captions with automatic source-language detection. Speech output is optional, starts off, and has an independent saved preference.
- Floating-caption Settings adds five text styles, typography and color controls, width, ordering, and sample previews without recording.

### Changed

- A key-aware mode picker shows provider availability, per-row settings shortcuts, and model/pricing information; the API-key screen uses consistent provider rows and concise information icons.
- OpenAI Audio combines translation and source transcription in one provider entry while preserving language and output preferences.
- Floating captions display text only, without background, border, toolbar, status text, or hover resize affordances. Controls remain in Settings, the main window, and the menu bar.

### Fixed

- Qwen stop and system-capture termination drain final captions before closing the active session.
- Empty Qwen final results retract provisional text from the main and floating captions. File saves and periodic checkpoints contain confirmed Qwen results only.

## 1.10.0 - 2026-09-18

### Added

- Optional Grok STT uses SpaceXAI (xAI) Grok Voice Transcribe 2.0 for microphone or Mac-audio transcription.
- API Keys includes a dedicated SpaceXAI (xAI) entry; keys are stored separately in macOS Keychain and audio goes directly to xAI only when Grok capture starts.

### Changed

- Grok starts with original-only captions and automatic spoken-language recognition. Existing Apple defaults and other provider settings remain available; Apple Translation can be enabled separately.

### Fixed

- Grok final-response handling avoids duplicating completed utterances, including Japanese utterances joined without spaces.
- Saved Grok transcripts exclude provisional captions and translation-status messages.
- Switching away from Grok clears its missing-key notice while preserving unrelated errors.

## 1.9.2 - 2026-09-16

### Fixed

- Fixed translation language-pack downloads in Settings > Assets by using Apple's in-app language download approval flow instead of a session restricted to already-installed languages (Issue #14).
- Refresh asset availability after downloads and allow retry after cancellation or failure.
- Keep download completion tied to the requested language pair so an outdated request cannot start capture with a different selection.

## 1.9.1 - 2026-09-16

### Added

- Added precise #RRGGBB color-code input with keyboard Apply for caption text and background colors.

- Added a resizable floating caption window that can be adjusted in both width and height.
- Added visible hover affordances for moving and resizing floating captions.
- Added custom floating-caption font sizing while keeping the existing preset sizes.
- Added floating-caption text color, background color, and background opacity controls that do not fade caption text.
- Added persistence and reset behavior for floating-caption window and style preferences.

## 1.9.0 - 2026-09-16

### Added

- Added optional Nari STT with Qwen3-ASR realtime transcription. It sends microphone or Mac audio to Nari only after the user selects Nari STT and configures a Nari API key, then uses the existing Apple Translation workflow when translation output is enabled.
- Added Nari model selection for the current GA STT IDs `qwen3-asr-fast` and `qwen3-asr`. Model availability, limits, and paid-credit requirements follow Nari's current provider documentation and account state.
- Added Nari source-language handling with manual source language selection and Nari-specific automatic spoken-language detection for supported languages, including Korean.

### Changed

- Redesigned API key settings around provider rows for OpenAI, Gemini, Meta, Azure, and Nari, with saved/setup status, active-engine context, provider icons, key-console links, and a Keychain information popover.
- Selecting Nari STT starts in original-only transcription by default. Users can switch to translation output when the selected or detected source language is available in AirTranslate's Apple translation workflow.
- New Nari selections use the GA Fast model with a paid-credit notice. Saved Free Public Beta model choices are preserved and blocked from starting, without automatic migration to a paid model; Settings > General provides an explicit GA model selection to resume.
- Refocused localized README files around the current product, download path, engine table, privacy boundary, and documentation links. Release chronology now lives in this changelog and `Release/VERSION-HISTORY.md`.
- Updated public release metadata and README download links for 1.9.0/build190.

### Fixed

- API key presence checks include Nari without reading secret data or allowing Keychain authentication UI during startup status refreshes.
- Nari session lifecycle handling preserves completed source captions across pause, stop, reconnect, and queue-limit failures while avoiding automatic replay of unfinished audio.
- README provider wording now distinguishes a configured key from verified external service authorization.

## 1.8.0 - 2026-09-08

### Added

- Azure MAI is available as a preview transcription engine. It sends 5-second audio segments to Azure Speech MAI-Transcribe-2 only after the user configures an Azure Speech endpoint and API key, then uses Apple Translation for captions.
- Focused Apple caption pipeline tests now cover audio-segment metadata, repeated final utterances, stale recognition rejection, bounded partial translation requests, and Stage rewrite presentation.

### Changed

- Transcript file saving is now opt-in. **Save Transcript Files** is off by default, so Stop and app quit do not create transcript `.txt` files unless the user enables file saving in Settings > Transcript.
- Apple Mode now carries audio range, segment revision, and final-result metadata through recognition, translation, display, and saving so short final utterances and repeated sentences remain distinct.
- Stage captions publish the first text and appended text immediately, while non-prefix rewrites are held briefly and replaced in one piece to make live captions easier to read. Floating-caption stale translation expiry is now calculated from the request deadline instead of a delayed task start.

### Fixed

- Apple final results can now restore prepended words that were missing from an earlier partial result without losing the utterance or merging it with a later repeated sentence.
- Copy controls for transcript panes are reachable by keyboard and accessibility focus, even when the pointer is not hovering over the pane.

## 1.7.1 - 2026-09-02

### Added

- Caption Stability (Responsive / Balanced / Steady) and Caption Alignment (Center / Left) controls in Settings and the menu bar for the floating caption window.

### Changed

- Floating captions reserve a fixed caption height and fade replacement text in one piece so the source line does not jump or re-center on every update.

### Fixed

- Floating translations no longer rewrite or flicker on every recognizer revision. The overlay holds the previous translation until a new one is ready, and wraps to the measured window width.

## 1.7.0 - 2026-09-02

### Added

- Meta Scribe mode powered by Muse Voice Transcribe adds realtime transcription, speaker labels, and 25-language code-switching before AirTranslate's existing translation layer.

### Changed

- Redesigned the whole app around a "Stage & Console" layout. The main window no longer uses a settings sidebar: live captions fill the window as turn-based blocks (source line above a larger translated line, speaker chip when available, newest turn anchored just above the console), and a floating console bar at the bottom holds Start/Stop with a live audio meter, Pause, audio source, language route, output mode, voice output and volume, and the active engine badge. On narrow windows the secondary controls collapse into a More menu.
- Introduced a shared design system (adaptive "Air teal" accent, listening/paused/stopped state colors, layered surfaces, a typography scale for captions and UI, spacing/radius/elevation/motion tokens) applied consistently across the main window, Settings, transcript library, floating captions, and menu bar, in both light and dark appearance.
- Keyboard focus now uses an accent-colored focus ring across custom controls, the Start button receives initial focus, and session-locked controls are shown dimmed with a single lock indicator while remaining fully described to assistive technologies.

### Fixed

- Apple default mode no longer slows down over long sessions. Previously the entire transcript accumulated into one caption line, so every recognition update re-normalized, re-segmented, and re-laid-out the whole session's text on the main thread. Apple mode now rolls the live line over into a new turn block after roughly 600 committed characters (or a shorter block after a long silence), with a replay guard so late final results that revise an already-rolled sentence are merged instead of duplicated. Saved transcripts and the library still contain the full session text across all blocks.
- The Stage could go blank after a long session or a stop/start cycle. The transcript feed now renders the most recent turn blocks (12) with a plain stack instead of a lazy stack, which fixes the disappearing captions and keeps rendering cost constant regardless of session length.

## 1.6.2 - 2026-08-27

### Fixed

- Screen Recording access is now requested only on the first necessary attempt. Later capture failures direct the user to macOS Privacy & Security settings instead of repeatedly opening the system permission prompt.
- Clarified recovery for TCC identity conflicts: remove or archive older AirTranslate copies and differently signed builds that share `dev.appcaster.AirTranslate`, then keep and launch only the intended installation before checking its permission state.
- Documented that the public ad-hoc signed DMG and ZIP do not provide stable TCC permission inheritance across updates; users may need to confirm the newly installed build in System Settings.
- Removed the hidden Settings Scene's segmented `Picker` from the capture-start state transition. Changing that hidden control to disabled could enter an AppKit focus-navigation/AttributeGraph loop and make the top Gemini Live Start control appear stuck; capture startup can now continue without that hidden settings control participating.

## 1.6.1 - 2026-08-27

### Fixed

- Fixed the top Start control so it begins a Gemini Live capture using the selected Gemini mode instead of being blocked by the workspace state.
- Avoided the macOS SwiftUI/AppKit `NSSegmentedCell` disabled-state focus cycle that could drive AttributeGraph CPU use near 100% while a capture starts; locked segmented controls now keep their visible state while ignoring interaction.
- Replaced transient start-error overlays with an in-window recovery message that offers the relevant API-key Settings, macOS Privacy Settings, or retry action.
- Clarified privacy guidance for the current signed app build: keep the active copy, refresh the affected macOS permission once when necessary, then quit and relaunch instead of routinely resetting all TCC grants.

## 1.6.0 - 2026-08-27

### Added

- Added optional Gemini 3.5 Transcribe Live for source-only captions with automatic spoken-language detection. It remains opt-in and requires a user-provided Gemini API key.

### Changed

- Gemini Live sessions now interpret finished state, reuse session-resumption handles during scheduled refreshes, respond to GoAway reconnection recommendations, compress retained context, and send audio in 40 ms chunks to keep long-running capture responsive.
- The smallest supported workspace and Settings layouts now reflow controls without clipping, and every transcription mode uses the same original-only output contract.

### Fixed

- Source-only transcription no longer exposes translated-voice controls or a target-language route that does not apply to the active mode.

## 1.5.1 - 2026-08-09

### Added

- Added per-permission rows with available status or System Settings verification guidance, focused settings actions and refresh, translation-asset progress/error/retry states, and app version/build details.

### Changed

- Redesigned the main workspace, sidebar, menu bar, floating captions, transcript library, and all Settings panes around one minimal visual system for spacing, icons, surfaces, selection, and hover feedback.
- Settings now explain saved-versus-replacement API keys, show a floating-caption preview that follows the selected display mode, and make control dependencies easier to understand.
- Improved keyboard navigation, selection identity, accessibility labels and values, and Reduce Motion behavior across the redesigned surfaces.

### Fixed

- Disabled the translated-voice volume control whenever voice output is unavailable or off, with an explicit explanation of the dependency.
- Consolidated API-key persistence behind the session store so Settings no longer performs duplicate Keychain writes.
- Made startup API-key presence checks noninteractive so an updated ad-hoc build cannot block the first app window while macOS protects an existing Keychain item.
- Made the About pane read version and build metadata from the running packaged app, even when another local AirTranslate copy shares the same bundle identifier.
- Made failed translation-language assets downloadable again and preserved each Settings pane's scroll identity while switching sections.

## 1.5.0 - 2026-08-02

### Added

- Added the optional `gpt-live-transcribe` GPT Transcription mode for source-language captions. It requires a user-provided OpenAI API key; Apple Mode remains the default local-first path.
- Added focused regression coverage for GPT transcription selection and restore behavior, session configuration locking, permission cancellation, external capture stops, and speech-input backpressure.

### Changed

- Apple Mode now treats a start attempt as one generation-scoped session: permission waits, warm-up work, and callbacks from an old attempt cannot alter a newer session.
- Settings remain locked while a capture start is in flight and are restored after a blocked, cancelled, or failed start.

### Fixed

- Fixed Apple system-audio sessions so an external user stop saves the transcript, releases the session state, and allows a clean restart.
- Fixed live speech input backpressure so audio is never silently discarded; the app stops with a visible controlled error instead.
- Fixed stale OpenAI and Gemini connection callbacks and provider errors from overriding the active session, and keep user-visible provider failures free of raw connection details.

## 1.4.2 - 2026-07-31

### Fixed

- Fixed local and release app signing so the signed bundle embeds the required microphone audio-input entitlement under Hardened Runtime.
- Fixed the privacy-reset helper to reset Microphone permission alongside the other AirTranslate capture permissions.
- Added a packaging permission check that verifies the release/debug entitlement split, embedded entitlement values, Hardened Runtime, and microphone usage descriptions.

## 1.4.1 - 2026-07-24

### Changed

- Translated speech output in Apple mode now waits for stable sentence boundaries during streaming and still speaks final translation text that arrives without punctuation.
- Dubbing progress is now tracked by a focused core helper so speech-output replay behavior can be tested independently from the main session store.

### Fixed

- Fixed Apple-mode translated speech repeating restored sentence tails after shorter streaming rewrites.
- Fixed translated speech replaying near-duplicate finalization variants or rereading text that was already visible when dubbing was enabled.
- Fixed short repeated suffixes such as repeated closing words being spoken again while still allowing legitimate repeated phrases later in the session.

## 1.4.0 - 2026-07-10

### Added

- Added 30-second in-session transcript checkpoints that update the same files without stopping capture.
- Added native macOS capture shortcuts for start/stop and pause/resume.
- Added focused regression coverage for long sessions, realtime transcript tails, provider retries, floating-window placement, and translated-speech backlog behavior.

### Changed

- Long Apple sessions now coalesce recognition and presentation updates automatically after 4,000 characters, move expensive translation preparation off the MainActor, and use a bounded LRU segment cache.
- Gemini Live now configures low-latency activity detection and buffers a bounded amount of audio while setup completes.
- OpenAI text translation now streams partial results, applies bounded request timeouts, and retries rate-limit or server failures once.
- Realtime translated audio and Apple speech output now bound stale backlog instead of drifting farther behind live captions.
- The main workspace, sidebar, menu bar, floating captions, and settings surfaces now use clearer state hierarchy, keyboard access, and reduced-motion behavior.

### Fixed

- Fixed suppressed realtime transcript tails and empty completion events losing the last recognized words.
- Fixed pause, stop, and app termination paths so pending caption text is flushed before saving.
- Fixed floating caption windows reopening outside the visible area after display changes.
- Fixed Gemini connection failures potentially exposing an authenticated WebSocket URL in user-visible error text.

## 1.3.6 - 2026-06-13

### Added

- Added Gemini 3.5 Live Translate mode for direct live audio translation with input and output transcripts.
- Added Gemini API key storage and missing-key guidance alongside the existing OpenAI key workflow.
- Added a compact LIVE Translation entry point for API-backed GPT and Gemini modes.
- Added sidebar voice-output controls with a single volume slider for translated speech.

### Changed

- GPT mode now uses the realtime translation path only and shows source transcript updates returned by the realtime session.
- API-backed modes now use a shared translated-audio output path and default voice output on.
- Apple basic mode keeps voice output off by default while still allowing users to enable it manually.
- Settings and sidebar mode controls were redesigned so Apple, GPT Realtime, and Gemini Live are clearly separated.

### Fixed

- Fixed the quick source-language button path so changing the source language no longer silently switches to Transcribe Only mode.
- Fixed GPT realtime translation sessions not showing the original transcript.
- Fixed translated audio playback so GPT and Gemini live modes output the translated voice through one speaker path.
- Fixed Apple basic-mode translated speech output lowering the Mac system volume.

## 1.3.5 - 2026-06-13

### Changed

- Saved transcript history now loads lightweight previews first and opens full text only when a transcript is selected.
- Realtime GPT transcript updates are coalesced to reduce MainActor and UI churn during long sessions.
- Realtime audio send backlog is bounded so stalled websocket sends cannot accumulate without limit.
- Capture start now waits for previous stop teardown before opening a new capture session.

### Fixed

- Very large transcript panes now render a bounded display tail even in standard session mode while preserving the full saved text.
- GPT translated audio output now decodes base64 audio on the audio queue instead of the MainActor path.

## 1.3.4 - 2026-05-26

### Changed

- Floating caption wrapping now scales with the selected text size so larger caption fonts keep more usable text on screen.

### Applied Pull Requests

- Applied `lidge-jun` / YEEE's PR #6, "fix: scale floating caption wrapping by text size", as the 1.3.4 user-facing floating-caption improvement.

## 1.3.3 - 2026-05-26

### Added

- Added a clearer Transcribe Only output mode that hides the translation pane and keeps the live workspace focused on the original transcript.

### Changed

- Floating captions now preserve readable line wrapping while streaming and stay original-only while Transcribe Only mode is active.
- Transcribe Only mode now keeps its hidden target language synchronized with the visible source language so changing the source language does not silently switch back to Translation mode.

### Fixed

- Prevented translation-only floating caption display choices from creating blank captions while Transcribe Only mode is active.

### Applied Pull Requests

- Applied `lidge-jun` / YEEE's PR #4, "fix: wrap floating captions while streaming", as part of the 1.3.3 floating-caption behavior.
- Applied `lidge-jun` / YEEE's PR #5, "fix: improve transcribe-only mode behavior", with follow-up fixes for hidden target-language sync and Transcribe Only floating-display limits.
- Included PR #7, "Release AirTranslate 1.3.3", by `himomohi` / Appcaster to ship the aligned version, release notes, and artifacts.
- Release preparation also includes `lidge-jun` / YEEE's PR #3, "docs: add repository structure guide".

## 1.3.2 - 2026-05-17

### Fixed

- Centered the empty transcript placeholder so the no-captions state no longer sits too high in the main workspace.

## 1.3.1 - 2026-05-16

### Changed

- Temporarily disabled Apple basic-mode source-language auto-detection while the mid-session language-switch behavior is improved.
- Added an in-app notice when the disabled auto-detect toggle is clicked.
- Updated release packaging metadata for the 1.3.1 hotfix build.

### Fixed

- Prevented previously saved auto-detect settings from enabling the feature in the current build.

## 1.3.0 - 2026-05-16

### Added

- Added input support for built-in, Bluetooth, and AirPods microphones.
- Added source-language auto-detection for Apple basic mode when the input stream makes source language inference possible.

### Changed

- Improved microphone pipeline handling for long-running sessions to reduce duplicate input spikes.

### Fixed

- Fixed unstable microphone source behavior that could duplicate incoming segments.
- Improved input handling when switching between system audio and microphone capture.

## 1.2.1 - 2026-05-14

### Changed

- Apple mode now resets GPT transcription and translation model state when selected.
- Apple and GPT mode switching now uses shared session helpers to keep visible mode and internal processing state aligned.

### Fixed

- Fixed Apple default mode translation staying inactive while live transcription continued.
- Translation unavailable states now appear in the translation output instead of leaving the pane stuck on `Translating...`.

## 1.2.0 - 2026-05-13

### Added

- Added optional OpenAI Realtime transcription and translation modes for GPT-powered captions.
- Added a realtime translation-only model path with optional translated audio playback.
- Added macOS Keychain storage for user-provided OpenAI API keys.
- Added English, Korean, Japanese, and Simplified Chinese README files.
- Added separate Apple Intelligence Writing Tools buttons for the original and translation panes in the saved transcript editor.
- Added grouped saved transcript display for original-plus-translation saves.

### Changed

- GPT realtime floating captions now show only the current live caption unit instead of the accumulated transcript, so the overlay behaves more like movie subtitles.
- GPT realtime delta handling now builds the current utterance before publishing it to the caption flow.
- GPT modes disable transcript lint cleanup so realtime model output is not rewritten by Apple spell-check cleanup.
- Saved `Original + Translation` transcripts are now stored as separate `*_original.txt` and `*_translation.txt` files that share the same base name.
- The library presents those paired files as one saved transcript and shows original and translation editors in the same detail section.
- The saved transcript editor now uses plain `NSTextView` editors for Writing Tools so macOS treats each pane as editable plain text.
- The library row hit area now spans the full row, making saved transcript selection easier.

### Fixed

- Reduced duplicate source and translation text after paragraph cleanup or settings changes.
- Fixed GPT realtime floating captions so the overlay shows only the current live caption unit instead of the accumulated transcript.

## 1.1.0 - 2026-05-10

### Added

- Added a centered live audio waveform meter that reacts to captured system-audio decibel levels while capture is running.
- Added visible hover, pressed, active, and short click-confirmation feedback to the header transport controls.

### Changed

- Moved the live audio waveform out of the right-side button cluster into a wider center header area.
- Increased audio-level reporting frequency so the waveform responds more smoothly to current input.
- Kept stop, pause/resume, and floating-caption controls grouped on the right while preserving accessibility labels and values.

## 2026-05-09 - Library Modal UI

### Added

- Added a saved transcript content selector for original, original plus translation, or translation-only output.
- Added a confirmation-protected delete-all action for saved transcript files.

### Changed

- Moved saved transcript management out of the sidebar into a focused modal library view.
- Kept the sidebar storage area as a compact entry point for opening saved transcript management.

## 2026-05-09 - Transcript Control and Stability

### Added

- Added a settings control for the silence interval that starts a new transcript paragraph.
- The paragraph break interval keeps the previous default of 5 seconds and can now be adjusted from 1 to 15 seconds in 0.5 second steps.

### Fixed

- Limited live speech analyzer input buffering to the latest 32 audio chunks so delayed analysis cannot grow an unbounded queue.
- Limited the live translation segment cache to 240 recent entries and reset it when the session, language, or model changes.
- Disabled streaming text animation for long transcript updates to reduce SwiftUI layout and attributed-text work during long sessions.
