# Nocturne

**Nocturne** is a private iPhone app that listens while you sleep, keeps only short clips of the sounds that matter, sorts them into categories, and greets you with a calm Morning Report.

Everything happens on the device: no accounts, no servers, no analytics, no network calls.

> "Nocturne" is a working name. To rename the app, change `APP_DISPLAY_NAME` (and, if you like, `PRODUCT_BUNDLE_IDENTIFIER`) in [`project.yml`](project.yml). The code reads the display name from the bundle.

## Features

- **Overnight listening with the screen locked.** Uses `AVAudioEngine` with the `audio` background mode and a `.playAndRecord` / `.measurement` session. It recovers from calls, alarms, route changes and media-service resets on its own, because a sleeping person can't tap "resume".
- **On-device sound classification.** Uses SoundAnalysis (`SNClassifySoundRequest`, built-in classifier `.version1`) on the live stream, plus a loudness detector for loud sounds the classifier doesn't name.
- **Only the moments, not the night.** A 12 s rolling buffer gives each clip about 5 s of lead-up. A clip ends after ~4 s of silence; events closer than 3 s merge; clips are capped at 60 s. Clips are saved as mono AAC `.m4a` at 22.05 kHz (~4 KB/s).
- **Ten categories:** sleep talking, snoring, coughing, sneezing, laughter/crying, irregular breathing (gasps, heavy breathing), movement/rustling, door/footsteps, farts, and other loud noise. The label-to-category table lives in one editable file: [`CategoryMapping.swift`](Nocturne/Config/CategoryMapping.swift).
- **Per-category on/off and sensitivity.** Thresholds adapt to the room's noise floor, which is measured during the first 60 s of each night.
- **All sounds in one tab.** Every saved clip from every night, filterable by category or favorites, with *Play all*.
- **Learns from corrections.** In the Morning Report, *Change category* or *Not a real sound* makes that category slightly less eager next time.
- **Sleep-talking transcripts (optional).** Uses `SFSpeechRecognizer` with `requiresOnDeviceRecognition = true`, in English or Russian (defaults to the system language). If on-device recognition isn't available, transcription is skipped quietly.
- **Smart start and stop.** You can delay the start by N minutes, auto-stop at a wake time, and get a gentle notification when the night ends.
- **Battery and storage care.** Shows a "plug in your phone" hint below 50%, a storage estimate before starting, and stops gracefully below 500 MB free. Clips older than N days (default 30) are deleted automatically; favorites are kept.
- **Morning Report.** Total events, time per category, quietest and loudest hour, a color-coded Swift Charts timeline (with small sparkles on the loudest peaks in the winter theme), and an event list. Each event has a waveform, play/pause, speed control (0.5×–2×), category chip, confidence, time, transcript, favorite, share (AirDrop / Share Sheet) and delete.
- **History.** Nights grouped by week, with a trend chart of snoring and sleep-talking minutes.
- **Settings.** Sensitivity, retention, language, transcription, winter theme, export of all clips as a `.zip` (readable file names plus an `events.csv` index), delete all data, and a privacy statement.
- **Siri and Shortcuts.** *Start night* and *Stop night* App Intents ("Start night in Nocturne").
- **English and Russian.** The whole interface is localized; translations live in `Nocturne/Resources/ru.lproj/Localizable.strings`.
- **Demo mode.** Generates a synthetic fortnight (generated tones and shaped noise, never real recordings), so every screen works in the simulator without a microphone.

## Design

A winter mood that aims to be elegant, not kitsch. The app is dark-only, because it is used in a bedroom.

- **Palette.** A deep midnight-navy-to-ink gradient with soft aurora glows in muted teal and violet. Accents are champagne gold and cool silver-white, and deep wine red appears only as a rare highlight.
- **Winter details.** A very slow, sparse, blurred snowfall (about 60 particles with a few six-armed crystals in a `Canvas`/`TimelineView`), a faint frosted-window texture, sparkles on chart peaks, and a tiny garland of warm lights on onboarding only. No Santa, reindeer or red-and-green clichés.
- **Liquid Glass (iOS 26).** Uses `.glassEffect`, `GlassEffectContainer`, `glassEffectID` morphing (the *Start night* button morphs into the recording status pill), `.buttonStyle(.glass)` / `.glassProminent`, and a glass tab bar that minimizes on scroll.
- **Typography.** New York serif for headings and SF Pro Rounded for numbers. Calm, slow springs; haptics only on key actions.
- **Accessibility.** Supports Dynamic Type and has VoiceOver labels on controls and chart marks. With Reduce Motion, snow, aurora and the breathing glow stop moving. With Reduce Transparency, solid dark surfaces replace glass.
- **Themes.** The **Winter theme** is on by default; turning it off gives a neutral night theme for after the holidays.

## Screenshots

Captured from the iPhone 17 simulator in demo mode (synthetic data). The images are produced by CI and committed to `docs/screenshots/`; until the first CI run they may be missing.

| Tonight | Recording | Morning Report | History |
|---|---|---|---|
| ![Tonight](docs/screenshots/tonight.png) | ![Recording](docs/screenshots/recording.png) | ![Morning Report](docs/screenshots/report.png) | ![History](docs/screenshots/history.png) |

The screenshots are produced by [`scripts/take-screenshots.sh`](scripts/take-screenshots.sh), which the CI workflow runs and uploads as the `screenshots` artifact. To refresh them locally, run:

```sh
./scripts/take-screenshots.sh build/DerivedData docs/screenshots
```

## Requirements

- Xcode 26 or later
- iOS 26.0 or later (iPhone, portrait)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), which generates the Xcode project from `project.yml`

## Build and run

```sh
brew install xcodegen
xcodegen generate
open Nocturne.xcodeproj
```

Choose the **Nocturne** scheme and an iPhone 17 simulator (or your iPhone), then press Run. To run on a device, set your team under *Signing & Capabilities*. No other setup is needed, and there are no third-party dependencies.

Run the tests from the command line:

```sh
xcodebuild test -project Nocturne.xcodeproj -scheme Nocturne \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

### Demo mode

To see every screen without a microphone, do either of the following:

- In the app, open **Settings › Demo › Load demo nights**, or tap **Explore a demo night** on the empty Nights tab.
- Launch with arguments (Scheme › Run › Arguments): `-NocturneDemo YES -NocturneScreen report`. Valid screens are `onboarding`, `tonight`, `recording`, `report`, `history` and `settings`. Add `-NocturneEphemeral YES` to keep demo data in memory only.

## Architecture

The app uses MVVM: SwiftUI views over small, testable services. Persistence is SwiftData (`Night`, `SoundEvent`).

```
Microphone ─▶ AudioCaptureService ─▶ NightRecorder (serial queue)
                                       ├─ MonoResampler → 22.05 kHz mono
                                       ├─ SampleRingBuffer (pre-roll)
                                       ├─ NoiseFloorCalibrator + loudness detector
                                       ├─ SoundClassifierService (SoundAnalysis .version1)
                                       │     └─ CategoryMapping + DetectionTuning thresholds
                                       ├─ EventSegmenter (pure: pre-roll, merge, silence, cap)
                                       └─ ClipWriter (AAC .m4a) ─▶ ClipStore
                                                   │
NightSessionController (@MainActor) ◀── CapturedEvent
  ├─ SwiftData: Night, SoundEvent
  ├─ TranscriptionService (on-device Speech)
  ├─ interruptions, route changes, smart start/stop, storage watchdog
  └─ UserNotifications (wake)

ReportBuilder (pure) ─▶ Morning Report, History trends
```

| Folder | Contents |
|---|---|
| `Nocturne/App` | App entry, root navigation, settings, launch options |
| `Nocturne/Models` | SwiftData models and `SoundCategory` |
| `Nocturne/Config` | `CategoryMapping` — the editable label table |
| `Nocturne/Services/Audio` | Capture, classifier, segmenter, recorder, DSP helpers |
| `Nocturne/Services/Session` | Session controller, transcription, player, device monitor |
| `Nocturne/Services/Report` | `ReportBuilder` |
| `Nocturne/Services/Storage` | `ClipStore`, retention, export |
| `Nocturne/Services/Demo` | Synthetic nights and audio for demo mode and previews |
| `Nocturne/Design` | Theme, background, glass components |
| `Nocturne/Features` | Onboarding, Tonight, Recording, Report, History, Settings |
| `Nocturne/Intents` | Siri / Shortcuts App Intents |
| `NocturneTests` | Swift Testing suites for the segmenter, mapping, tuning, feedback and reports |

Every screen has a SwiftUI preview that uses in-memory sample data (`#Preview(traits: .sampleData)`).

## Privacy

- All analysis, transcription and storage happen on the iPhone, and the app contains no networking code.
- Clips are stored in Application Support with `completeUntilFirstUserAuthentication` protection (so they can be written while the phone is locked) and are excluded from iCloud backup.
- Audio leaves the device only when you explicitly share or export it.
- [`PrivacyInfo.xcprivacy`](Nocturne/Supporting/PrivacyInfo.xcprivacy) declares no tracking and no collected data. It lists the required-reason APIs used: UserDefaults, disk space and file timestamps.
- The interface and the microphone and speech-recognition usage strings are provided in English and Russian.
- This repository contains no recordings. Demo audio is synthesized at runtime, and `*.m4a`, `*.wav` and similar files are git-ignored.

## Roadmap

1. **Tuning on real nights.** Calibrate per-category thresholds and the label map against real bedroom recordings, and add a "this wasn't snoring" correction that feeds per-user thresholds.
2. **SpeechAnalyzer.** Move transcription to the iOS 26 `SpeechAnalyzer` API, which can download on-device models for more languages.
3. **More languages.** English and Russian are done; add others, with proper plural rules via a String Catalog.
4. **Health and widgets.** Optionally write sleep-sound minutes to HealthKit, and add a Live Activity and a Lock Screen widget for the running night.
5. **Smarter alarms.** A gentle wake window based on activity.

## License

[MIT](LICENSE)
