# AI Clip Maker for Creators — Project Plan

## 1. Product goal

Build a free-to-use Android app that helps creators turn their own long-form videos into short, shareable clips. The user selects a video stored on their phone; the app analyzes and edits it on-device, then saves the finished clips locally.

The app will not upload video to an online storage service or depend on a paid clipping API. Video analysis and rendering happen on the Android device.

## 2. First-version scope

- Android only.
- Flutter UI with Riverpod state management.
- YouTube links as the only supported social link type for now.
- Local video files up to 30 minutes as the media source for clipping.
- On-device transcription, clip suggestions, captions, and rendering.
- Generated clips saved in app storage, organized in a folder named after the source video.
- Optional export to the Gallery/Photos app or sharing sheet.
- No user account required for the core local workflow.

## 3. YouTube link and source-video behavior

The user may paste a YouTube link. The app can validate the URL and, where permitted, use the YouTube Data API to display basic video information such as title, thumbnail, and duration.

A YouTube link by itself does not provide the app with a video file that it can clip. The user must select a local copy of a video they own or are authorized to use. The app will not scrape or download YouTube videos from arbitrary links. This keeps the source workflow aligned with YouTube's developer policies, which restrict downloading or storing audiovisual content without prior written approval.

If the user pastes a link but has not selected a local file, explain the limitation and offer the Android file picker. The file picker should be available independently of link entry, so creators can start directly with a local video.

## 4. Main user flow

1. The app opens to **My Clips**, the clips library.
2. The user taps **Create clips**.
3. The user can paste a YouTube link for identification or choose a local video file. A local video file is required for processing.
4. The app reads video metadata and checks that the video is no longer than 30 minutes.
5. The app estimates output and temporary working space, checks available device storage, and warns the user if there may not be enough room.
6. The user chooses clip count, target duration, aspect ratio, caption style, and language when needed.
7. The app analyzes the video on-device and presents suggested clips with a hook and transcript excerpt for each.
8. The user previews, trims, edits captions/hooks, and chooses which clips to render.
9. The app renders the selected clips locally and saves them in the source video's app folder.
10. The user can review, rename, delete, regenerate, export, or share clips.

## 5. Core features

### Video import

- Android system file picker for videos.
- Accept common Android video formats, subject to the device's native decoder support.
- Show selected filename, duration, resolution, and file size.
- Leave the original file in its original location and never overwrite it.
- Support YouTube URL validation and optional metadata lookup; no URL-based video downloading.

### Storage check

- Check free space before starting analysis and rendering.
- Estimate space for generated outputs plus temporary files; estimates should be conservative because output size depends on source quality and encoding settings.
- Current preflight estimates five 30-second clips from the source bitrate with a 1.5 safety factor, a 128 MiB minimum output allowance, and 128 MiB of temporary workspace.
- Warn before work begins when space is low, and explain that temporary processing files also need room.
- Recheck available space before rendering if the workflow has been idle or the user selected many clips.
- Show a clear error and preserve completed clips if storage runs out during processing.

### On-device analysis

- Transcribe speech locally.
- Find candidate moments using transcript signals such as complete thoughts, strong opening lines, and concise sections.
- Suggest a short hook/title for each candidate.
- Rank suggestions and show why each moment was selected, such as a question, key takeaway, or energetic phrase.
- Make clear that suggestions are editable and may need creator review.

### Clip editing and captions

- Preview each suggested segment before rendering.
- Adjust start and end times.
- Edit or remove the suggested hook.
- Edit caption text and timing.
- Choose caption appearance with readable contrast and safe margins.
- Offer vertical (9:16), square (1:1), and landscape (16:9) output presets.
- For vertical reframing, start with center crop and provide a manual framing adjustment. Add automatic speaker/face tracking only if it can run locally and reliably on supported devices.

### Clips library

- Make **My Clips** the first/default screen.
- Display clip thumbnail, title/hook, duration, aspect ratio, and creation date.
- Group clips by source video.
- Provide preview, rename, delete, and export/share actions.
- Keep clips available inside the app without requiring export to Gallery.

### Ads and clip unlocks

- Use AppLovin MAX for Android ad mediation and the requested banner, rewarded, interstitial, and app-open formats.
- Show the first 5 suggested clips for each source video without requiring an ad.
- Offer an optional rewarded ad to unlock up to 5 additional clips. Allow at most 2 rewarded unlocks per source video, for a maximum of 15 available suggestions per video.
- Clearly show the reward before the user opts in, for example: **“Watch an ad to unlock up to 5 more clips.”** Only grant the additional batch after the ad network confirms the reward.
- If the user declines, no ad is available, or the ad fails, keep all already-unlocked clips available. Never require an ad to review, edit, render, save, export, or share unlocked clips.
- Use a banner only on **My Clips**, positioned above the bottom navigation. Hide it in video selection, preview, editing, and rendering flows.
- Show interstitials only at natural breaks after a successful export, with a conservative frequency cap (initial proposal: no more than one per 3 exports).
- Show app-open ads on a later launch or return after a longer absence, not on first use, while returning to an active job, or immediately after another full-screen ad. Apply a shared cooldown across full-screen formats.
- Use AppLovin test mode during development and configure production MAX placements before release.
- Follow Google Play and ad-network policies: ads must not block core functionality or force users to interact with an ad to use the app.

## 6. Local storage behavior

- Store generated videos in app-specific Android storage, organized by sanitized source filename, for example `MyInterview/`.
- Keep internal clip records (source name, clip paths, timestamps, settings, and captions) in app-private JSON sidecars beside each rendered MP4. Rebuild the library by scanning these files on app start, so records remain aligned with clips and do not need a separate database migration.
- Keep the original source video at its existing location. Read it through the URI granted by Android's system picker; only create a temporary working copy if a processing component requires a seekable local path.
- Store temporary analysis/render files separately from completed clips and clean them up after success, cancellation, or recoverable failure.
- Explain that app-private clips may not appear in Gallery or other apps until the user exports or shares them.
- Add an optional **Save to Gallery** action that copies a completed clip into shared media storage with the appropriate Android media APIs.
- Add a storage-management view showing space used by this app and allowing deletion of generated clips.

## 7. Proposed technical architecture

### Flutter app

- Flutter for Android UI.
- Riverpod for app state, settings, processing state, clip records, and error handling.
- Android system document picker integration for selecting source videos.
- Local database for clip metadata and job recovery.

### Android media and processing layer

- Use Android-native media APIs where practical for probing, decoding, encoding, and writing video, called from Flutter through a maintained plugin or a small Kotlin platform integration.
- Evaluate native `MediaExtractor`, `MediaCodec`, and `MediaMuxer` for trimming and encoding. Choose the implementation after a short device/codec prototype.
- Avoid basing the project on the original FFmpegKit package without reviewing its maintenance status and binary distribution. If FFmpeg is selected, verify package maintenance, Android ABI coverage, and LGPL/GPL obligations before shipping.
- Run lengthy, user-initiated processing with visible progress and a notification where needed. Support cancellation and preserve finished outputs if the job is interrupted.

### On-device speech and intelligence

- Evaluate `whisper.cpp` Android bindings for local transcription, with model size selected to balance accuracy, app download size, speed, RAM, and battery usage.
- Keep transcription and moment selection local. No transcript or video is sent to a cloud AI API.
- Start with explainable transcript-based candidate detection and local hook templates/heuristics. Evaluate a small on-device language model only if it fits performance and device-size goals.
- Clearly disclose if an AI model must be downloaded once. Store it on-device, provide its size and Wi-Fi preference, and make it removable from settings if practical.

## 8. Processing, reliability, and privacy

- Show stages such as **Preparing video**, **Transcribing**, **Finding moments**, **Rendering clip 2 of 5**, and **Saving**.
- Show elapsed/progress information where the underlying stage supports it; avoid inventing precise percentages for work that cannot be measured.
- Provide cancel and retry actions.
- Persist job state so the app can recover or explain what happened after process termination.
- Keep the screen awake during active rendering when appropriate and give the user a visible notification for long-running work.
- Do not transmit source video, extracted audio, transcripts, or clips to a server.
- Request only the Android access needed for user-selected files and optional Gallery export.
- Add an in-app privacy explanation describing local processing and file locations.

## 9. Free-use and licensing goals

- No subscription, paid clipping service, or per-minute API bill in the core workflow. The free app is supported by optional ads; rewarded ads can unlock extra clip suggestions as described above.
- Users can always review and save clips they have already unlocked without watching an ad.
- Prefer open-source local models and libraries, while checking each license and redistribution requirement before bundling or publishing.
- Keep model download size and device compatibility visible during technical planning.
- The app itself may still have ordinary costs for development, testing devices, signing, store distribution, and maintenance; “free-to-use” means no paid clipping service is required to create clips.

## 10. Out of scope for the first version

- iOS support.
- Facebook or other social-platform links.
- Downloading video from a YouTube URL.
- Cloud upload, cloud storage, or server-side video processing.
- Team workspaces, accounts, and cross-device sync.
- Automatic publishing to YouTube, TikTok, Instagram, or other platforms.
- Guaranteed viral performance; hooks and clip recommendations are suggestions.

## 11. Implementation phases

The phases are ordered so the app proves local video processing first, adds AI-assisted editing next, and adds ads after the core clip workflow works.

### Phase 1 — App foundation and navigation — Complete

- Establish the Flutter Android project and add Riverpod.
- Build **My Clips** as the default screen, plus the create flow and settings entry point.
- Define app state, local clip metadata, and the app-specific storage layout.

**Deliverable:** A navigable Android app shell with Riverpod-managed state and a clips library screen.

### Phase 2 — Video selection and storage preflight — Implemented

- Integrate Android's system document picker with a read-only content URI; request persistable read access when available.
- Read the selected video's name, MIME type, duration, resolution, and size without changing or moving the original.
- Enforce the 30-minute source limit.
- Estimate space for the first five 30-second clips plus temporary workspace, query available app-volume storage, and show a warning when space is low.
- Handle inaccessible, moved, unsupported, or deleted source files.

**Deliverable:** A local-source flow that displays metadata, rejects over-limit videos, and reports whether estimated storage is available. Verified with Dart analysis, widget/unit tests, and an Android debug build; a manual selection of a real media file remains useful on a physical device.

### Phase 3 — Local clip rendering foundation — Implemented (broader compatibility validation pending)

- Add an Android native renderer using `MediaExtractor` and `MediaMuxer` to remux a user-selected range into an MP4 without an online service or a paid media SDK.
- Save outputs in the app-private `clips/<source video name>/` folder; leave the original video in its existing location.
- Limit this foundation to a selected range of up to 30 seconds. The native renderer keeps the source audio and video tracks when present.
- Recheck free space at render time, estimate the selected clip's output/workspace need, show progress, support cancellation, and delete a cancelled partial output.
- Explain that clip starts may move earlier to a preceding keyframe. This first renderer remuxes supported source streams and does not yet transcode or burn captions.
- Add Riverpod rendering state plus unit/widget tests for low-storage blocking, progress completion, cancellation, and the saved-clip state.
- Validate real files and performance across device/codec combinations before treating this phase as release-ready. A 30-second clip from the reported WhatsApp MP4 rendered on the Android emulator and was verified to contain H.264 video and AAC audio. Unsupported containers/codecs, physical-device performance, and interrupted-process recovery still need follow-up testing.

**Deliverable:** Implemented local selected-range rendering and app-private saving. Verified with 14 passing Flutter tests, Dart analysis, an Android debug build, and a real-media-file emulator render. Broader device/codec compatibility and performance runs remain pending.

### Phase 4 — On-device transcription and clip suggestions — Implemented MVP (quality validation pending)

- Use Whisper.cpp through `whisper_cpp_flutter_plus` with the tiny multilingual model on the Android device. The model is downloaded once (about 74 MiB); transcription and audio preparation run locally, with temporary WAV audio removed after analysis.
- Extract and resample the selected video's audio natively on Android, then produce timestamped transcript segments on-device.
- Find and rank up to five candidate 30-second windows using transcript content and timing signals. Show each suggestion's hook, transcript excerpt, and reason, and let the creator select it for review before rendering.
- Show first-use model download progress, processing progress, cancellation, free-space checks, and errors. The model download requires internet on first use; subsequent analysis can run offline.
- Automated coverage includes suggestion ranking, empty/short transcripts, Riverpod analysis state/cancel, and the Create-screen suggestion flow.
- Remaining quality work: benchmark speed and recognition quality across real devices, languages, and noisy/quiet recordings; improve detection of music-only and no-speech audio. In the emulator sample, song lyrics were transcribed as speech, so candidates must remain clearly labeled as suggestions and be reviewed by the creator.

**Deliverable:** The app can transcribe locally and present reviewable clip candidates with transcript-based hooks. Verified with Dart analysis, 20 Flutter tests, an Android debug build, and an emulator run that produced suggestions from a local video. Recognition quality and physical-device performance remain pending.

### Phase 5 — Creator review, captions, and formats — Implemented MVP (device validation pending)

- Add an in-app source-video preview with play/pause and a trim range; choosing a suggested moment loads its hook and transcript excerpt into the editor.
- Add editable hook/title and caption fields, preview overlays, and burn both lines into the exported MP4 with safe top/bottom placement.
- Add vertical (9:16), square (1:1), and landscape (16:9) output presets. Edited exports use AndroidX Media3 Transformer for crop, overlay, and local transcode; untouched 16:9 clips continue to use the fast remux path.
- Add a left/center/right horizontal reframe control for wide source video in portrait/square formats; show the selected crop in the preview and apply it on export.
- Keep editor state in Riverpod, clear edits when a new source is selected, and preserve the original source video.
- Add Riverpod state and Create-screen widget coverage for format, editable text, preview controls, and selecting a suggested moment. Validate Media3 crop/overlay layout on physical devices and additional video orientations before release.

**Deliverable:** Creators can review a source clip, adjust its range and framing, edit text, choose an aspect ratio, preview those edits, and export a transformed clip on-device. Verified with Dart analysis, 23 Flutter tests, an Android debug build, and a manual emulator render; physical-device compatibility and visual caption QA remain pending.

### Phase 6 — Library completion and export

**Status: Implemented MVP; Android Gallery export and share flows still need a manual device pass.**

- Scan the app-private clips folder and group saved videos by source in **My Clips**; show a video-frame thumbnail, duration, file size, ratio, and rendered hook.
- Add playback preview, rename, delete, source-based recreate, Android Gallery export through MediaStore, and file sharing through the Android share sheet.
- Persist each clip's source URI and render settings in a JSON sidecar, then reconstruct the library after app restarts. Clean abandoned audio/render temporary files at launch and expose manual cleanup.
- Add storage management showing generated clips and used bytes, with confirmed bulk deletion.

**Deliverable:** Creators can manage, replay, recreate, share, and optionally export clips. Verified with Dart model tests, an Android debug build, and an emulator render that wrote a metadata sidecar and appeared in **My Clips** after the render. Gallery insertion and system sharing still need a device UI pass.

### Phase 7 — AppLovin MAX monetization

**Status: Implemented and configured for local MAX IDs; live ad delivery remains unverified until account values and test-device settings are filled in.**

- Add the official AppLovin MAX Flutter SDK, load local `.env` configuration, and keep startup/core workflows functional when ad setup is absent or fails.
- Add a banner above navigation on **My Clips** only; it is absent on create, preview, editing, and rendering.
- Generate up to 15 candidate moments; show 5 free and persist up to 2 rewarded unlocks per source URI, each revealing up to 5 more candidates only after MAX reports its reward callback.
- Keep review, editing, rendering, saving, exporting, and sharing available for all unlocked clips without requiring an ad.
- Add an interstitial after a successful export, initially capped at one per 3 exports.
- Add an app-open ad only after the first use and following a longer absence; respect a shared fullscreen-ad cooldown and skip during active jobs or file selection.
- Add an explicit contextual/personalized ad consent choice in Settings; do not initialize MAX until a choice is stored. Add verbose logging and optional test-device ID configuration for development.
- Provide `.env.example` and a gitignored local `.env` for SDK key, banner, rewarded, interstitial, app-open and test-device IDs. Values remain blank until supplied by the developer.

**Deliverable:** MAX banner, rewarded, interstitial, and app-open flows are wired with conservative limits and fail-open behavior. Test/production ad delivery is pending real MAX IDs and dashboard test-mode setup.

### Phase 8 — Device compatibility and release preparation

**Status: Android debug release-prep build and checklist completed; physical-device, store-policy, and production-account checks remain open.**

- Build and install the Android debug APK; verify local video selection, a new 30-second render, sidecar persistence, playback preview, library refresh, and library restoration after app restart on the emulator.
- Add [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) with the remaining cross-device, privacy/licensing, MAX test-account, signing, and Play store preparation steps.
- Keep physical-device compatibility, Gallery/share manual validation, production MAX IDs/dashboard setup, final privacy policy/CMP review, signing key, and store artifacts open for the release owner.

**Deliverable:** A tested debug build and release handoff checklist. This is not yet a store-ready signed release; follow the open items in `RELEASE_CHECKLIST.md` before publishing.

## 12. First-version acceptance criteria

- User can pick a local video up to 30 minutes and the original remains unchanged.
- App warns before processing when estimated free space is insufficient or close to the required amount.
- Video processing, transcription, and clip rendering run on-device without uploading media or transcripts.
- User can review and adjust suggested clip boundaries, hooks, and captions before export.
- Completed clips are saved under an app folder named for the source video and appear in **My Clips** after app restart.
- User can cancel processing and delete clips to free device storage.
- Gallery export is optional and initiated by the user.
- A YouTube link is never treated as a downloadable video source; local video selection is required.
- Five clip suggestions are available per source video without ads; up to two optional rewarded ads can each unlock up to five more suggestions.
- Review, editing, rendering, and saving unlocked clips never depend on watching an ad.
