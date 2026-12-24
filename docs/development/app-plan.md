# App implementation plan

Builds the designed app (see [Design/README.md](../../Design/README.md) and `Design/index.html`) on top of the core package. The design is the specification: colours, type, spacing, components and screen structure must follow it. Where this plan and the design disagree, the design wins unless listed under "Decisions".

## Decisions

- **Notation font** (changed 2026-12-24, overrides any mention of "Apple Symbols" in a task brief): Bravura, the SMuFL reference font (SIL OFL 1.1), is bundled at `App/MCNotes/Resources/Fonts/Bravura.otf` with `bravura_metadata.json` (glyph bounding boxes and anchors) and `OFL.txt`. All notation glyphs (clefs, noteheads, accidentals, rests, flags, time signature digits, dots, brace) are SMuFL code points drawn with this font at size = 4 staff spaces; stems, beams, ledger and staff lines, ties and barlines are paths with the thicknesses from the metadata `engravingDefaults`. The core layout stays font-free: it emits SMuFL code points and takes glyph metrics through a small `GlyphMetrics` value that the app fills from the metadata file (tests use a fixed table). The app does not register the font: `ScoreRenderer` reads the file from the bundle and hands out the font by size (`ScoreRenderer.font(size:)`).
- **Piano sound** (changed 2026-12-24): a real grand piano. Samples from the Salamander Grand Piano (Yamaha C5, by Alexander Holm, CC BY 3.0) are bundled in `App/MCNotes/Resources/Piano/` as one audio file per key, 88 files A0 to C8, named with the note at the end (`piano-C4.m4a`, `piano-D#4.m4a`, ...; 14 MB, with `CREDITS.txt`). `PlaybackEngine` loads all 88 with `AVAudioUnitSampler.loadAudioFiles(at:)`, which maps each file to the single key in its name (verified on macOS: every key sounds at the right pitch; a key without a file is silent). One velocity layer. Output is quiet (peak about 0.05 at velocity 90), so raise `sampler.overallGain`. The Help screen and README carry the credit line required by the licence, and the font licence.
- **Light mode only**, as in the design. Force `.preferredColorScheme(.light)`.
- **iOS 26** is the minimum (set in `App/project.yml`, wave 0 stream B). Glass = the system `glassEffect`, no fallbacks and no availability checks. Use current SwiftUI API freely. iPhone and iPad are both first-class: every screen must work in compact and regular width.
- **Metronome**: visual only (design open question 2).
- **Default title**: date and time of the recording (open question 3).
- **Progress**: the core reports a fraction and a stage. Per-note confidence = the model's note activation, exposed for Compare.
- Settings that the core supports after wave 0: tempo, time signature (2/4, 3/4, 4/4, 6/8), key (major keys by number of sharps or flats), shortest note (eighth or sixteenth), hand split pitch, noise filter. All are live.
- Apple Pencil squeeze, and count-in, are left out.

## Module layout

```
Sources/MCNotesCore/
  Document/        Piece, PieceNote, editing operations, conversion, export   (wave 0)
  Layout/          ScoreLayout: Piece -> systems of positioned drawing items  (wave 1)
App/MCNotes/
  Theme/           Colours, type styles, spacing, shared components           (wave 0)
  Onboarding/      WelcomeView, MicrophoneExplainerView                       (wave 0)
  Score/           ScoreSystemView (Canvas renderer of ScoreLayout)           (wave 1)
  Store/           Library (pieces on disk), Recorder, PlaybackEngine         (wave 1)
  Recording/       RecordingView, TranscribingView                            (wave 1)
  Settings/        TranscriptionSettingsView                                  (wave 1)
  Library/         LibraryView, incipit cards, root navigation                (wave 2)
  ScoreScreen/     ScoreView, transport, ShareView, PDF export                (wave 2)
  Editor/          ScoreEditorView, inspector, palettes, keyboard             (wave 2)
  Compare/         CompareView                                                (wave 3)
```

The old test screens (`ContentView`, `TakeView`, `TakeStore`, `Playback`) are removed in wave 2 when the new root replaces them. `HelpView` stays, reachable from the library menu, and is rewritten in wave 3.

## Core contracts (wave 0 defines them; later waves rely on these names)

```swift
public struct TimeSignature: Codable, Hashable { public var beats: Int; public var beatUnit: Int }  // 4/4 default
public enum Hand: String, Codable { case right, left }

public struct PieceNote: Codable, Hashable, Identifiable {
    public var id: UUID
    public var pitch: Int        // MIDI number
    public var start: Int        // in grid units from the start of the piece; 1 unit = a sixteenth
    public var duration: Int     // grid units, >= 1
    public var hand: Hand
    public var spelling: Int?    // nil = from key; -1 flat, 0 natural, 1 sharp: how to write a black key
}

public struct Piece: Codable, Equatable {
    public var title: String
    public var bpm: Double
    public var time: TimeSignature
    public var fifths: Int       // key signature: -7...7
    public var notes: [PieceNote]   // kept sorted by start, then pitch
    public var unitsPerBar: Int { get }
    public var barCount: Int { get }
    // editing; each keeps `notes` sorted and valid
    public mutating func add(pitch: Int, start: Int, duration: Int, hand: Hand) -> PieceNote.ID
    public mutating func remove(_ id: PieceNote.ID)
    public mutating func setPitch(_ id: PieceNote.ID, to pitch: Int)
    public mutating func move(_ id: PieceNote.ID, toStart start: Int)
    public mutating func setDuration(_ id: PieceNote.ID, to duration: Int)
    public mutating func setHand(_ id: PieceNote.ID, to hand: Hand)
    public mutating func setSpelling(_ id: PieceNote.ID, to spelling: Int?)
    // output
    public func musicXML() -> String
    public func midi() -> Data
    public static func pitchName(_ pitch: Int, fifths: Int, spelling: Int?) -> String   // "E5", "F♯4"
}

public struct TranscriptionSettings: Codable, Equatable {
    public var bpm: Double = 120
    public var time = TimeSignature(beats: 4, beatUnit: 4)
    public var fifths: Int? = nil        // nil = detect from the notes
    public var shortestNote: Int = 1     // grid units: 1 sixteenth, 2 eighth
    public var splitPitch: Int = 60
    public var filter: Bool = true
}

public struct Transcription {            // result of listening, before quantizing
    public var notes: [Note]
    public var activations: NoteActivations   // time-by-pitch grid of model note activation, for Compare
    public var duration: Double               // seconds of audio
}
public struct NoteActivations { public let framesPerSecond: Double; public let frameCount: Int; public func value(frame: Int, pitch: Int) -> Float }

public enum TranscriptionStage: String { case loading, cleaning, listening, writing }

extension Transcriber {
    public static func transcribe(file: URL, filter: Bool, progress: @Sendable (Double, TranscriptionStage) -> Void) throws -> Transcription  // checks Task.isCancelled between windows, throws CancellationError
    public static func piece(from notes: [Note], settings: TranscriptionSettings, title: String) -> Piece
}
```

Existing API (`Transcriber.notes`, `writeFiles`, `MusicXML.string`, `MIDIWriter.data`) keeps working; the command-line tool is unchanged.

## Layout contract (wave 1)

```swift
public struct ScoreStyle { public var staffSpace: Double; public var singleStaff: Bool; public var showBarNumbers: Bool; public var showTempo: Bool; public var showFinalBarline: Bool }
public struct ScoreLayout {
    public init(piece: Piece, width: Double, barsPerSystem: Int, style: ScoreStyle, barRange: Range<Int>? = nil)
    public let systems: [ScoreSystem]      // each: frame, items
    public let size: CGSize
    public func position(ofUnit unit: Double) -> (system: Int, x: Double)?       // for the playback cursor
    public func frame(of note: PieceNote.ID) -> (system: Int, rect: CGRect)?     // for selection
    public func hit(_ point: CGPoint, inSystem: Int, reach: Double = 2) -> ScoreHit?   // nearest notehead within `reach` staff spaces, or staff position (unit, pitch)
    public func notes(inSystem: Int) -> [PieceNote]                              // for VoiceOver; also `fifths`, `time`, and `id` (new for every layout)
}
public enum ScoreItem { case line(...), glyph(String, at: CGPoint, size: Double, note: PieceNote.ID?), notehead(...), path(...), text(...) }
```

The layout must handle: both clefs, key and time signature, rests of every length, notes split at barlines with ties, chords including seconds, accidentals remembered within a bar, stems, flags, beams within a beat, ledger lines, dotted values, bar numbers, tempo mark. One engine serves the score, incipits, the editor and PDF.

## App contracts (wave 1)

```swift
@MainActor @Observable final class Library {            // Store/Library.swift
    var entries: [LibraryEntry]                          // newest first
    func entry(_ id: UUID) -> LibraryEntry?
    func newRecordingURL() -> (id: UUID, url: URL)
    func add(recording id: UUID, duration: Double)
    func save(_ piece: Piece, settings: TranscriptionSettings? = nil, for id: UUID)   // also writes; settings = what the piece was written with; the title stays the entry's (only `rename` changes it)
    func saveSettings(_ settings: TranscriptionSettings, for id: UUID)
    func saveTranscription(_:filter:for:) async          // cache, written off the main actor: heard.json (notes) + activations.plist
    func heardNotes(for id: UUID) async -> HeardNotes?   // filter, notes, duration
    func activations(for id: UUID) async -> NoteActivations?   // for Compare
    var errorMessage: String?                            // a file could not be read or written; the root view shows it
    func rename(_ id: UUID, to: String); func delete(_ id: UUID)
}
struct LibraryEntry: Identifiable { let id: UUID; var title: String; var created: Date; var duration: Double; var recording: URL; var piece: Piece?; var settings: TranscriptionSettings }

@MainActor @Observable final class Recorder { var isRecording: Bool; var elapsed: TimeInterval; var levels: [Float]; func start(to: URL) async throws; func stop(); static var permission; static func requestPermission() async -> Bool; var headphonesConnected: Bool }

@MainActor @Observable final class PlaybackEngine {      // one AVAudioEngine: recording player + sampler into a mixer
    var isPlaying: Bool; var positionUnits: Double; var balance: Double  /* 0 recording ... 1 score */; var rate: Double; var loop: Range<Int>?
    func load(piece: Piece, recording: URL?, offset: TimeInterval = 0)   // offset: where the piece starts in the recording (Compare); the score and the editor pass none
    func play(); func pause(); func seek(toUnit: Double); func stepBar(_ direction: Int, unitsPerBar: Int); func sound(pitch: Int)   // sound(): short preview note for the editor
    func stop()                                          // ends all sound and gives the audio session back
    var isReady: Bool; var failure: String?              // the piano samples load in the background; play() waits for them
}
// One PlaybackEngine for the whole app, made by the root view and passed through the environment.

struct TranscribingView: View { init(entryID: UUID, settings: TranscriptionSettings? = nil, onDone: () -> Void, onCancel: () -> Void) }   // saves piece and settings together, after the last bar
struct TranscriptionSettingsView: View { init(entryID: UUID, regularWidth: Bool = false, onListenAgain: (TranscriptionSettings) -> Void) }  // pass the settings on to TranscribingView

struct ScoreSystemView: View { init(layout: ScoreLayout, system: Int, cursorUnit: Double? = nil, selection: PieceNote.ID? = nil, sounding: Set<PieceNote.ID> = [], ghost: (pitch: Int, unit: Int)? = nil, revealFraction: Double = 1) }
```

Wave 2 view entry points: `LibraryView()`, `ScoreView(entryID: UUID)`, `ScoreEditorView(entryID: UUID)`, `ShareView(entryID: UUID)`. Wave 3: `CompareView(entryID: UUID)`.

## Waves (two streams at a time)

| Wave | Stream A | Stream B |
|---|---|---|
| 0 | Core document: `Piece`, editing, settings, progress, activations, key detection, export, tests | Theme, shared components, Welcome, Microphone explainer |
| 1 | `ScoreLayout` in core with tests, `ScoreSystemView` renderer | Library store, Recorder, PlaybackEngine, RecordingView, TranscribingView, TranscriptionSettingsView |
| 2 | LibraryView with incipits, root navigation (split view), ScoreView with transport, ShareView with PDF; remove old test screens | ScoreEditorView: selection, drag, inspector, palettes, keyboard, undo |
| 3 | CompareView | iPad layouts, accessibility, HelpView, docs and README |

After each wave: integrate (build, tests), then code review plus simplify review and a design verification against `Design/`, then fixes, then one commit.

## Carried over from the wave 0 review

1. Design point to settle: the record disc has the Lingon glow of the mockup, but the README elevation rule allows no shadow besides the glass one. Either remove the glow or note the exception in `Design/README.md`.
2. Wave 1, with `ScoreSystemView`: give `WelcomeView` its artwork (2 bars, `StaffSpace.welcome`, time signature, Fjord cursor in bar 1, 520 pt wide), then set the gaps against the mockup at 393 x 852 (text block at y 372, assurances at y 612).
3. Wave 1, `RecordingView`: compare the timer in `.ultraLight` and `.thin` with the mockup; add `sensoryFeedback` on start and stop; show `MicrophoneExplainerView(denied:)` on Record when permission is undetermined or denied, and call `requestRecordPermission` only from its `onContinue`.
4. Wave 2, root view: show `WelcomeView` while `@AppStorage(Onboarding.seenKey)` is false; the root sets the flag in `onContinue`.
5. Numbers that change (tempo, bar counts, durations) take `.monospacedDigit()`. Pills that are controls use `PillButton` (44 pt touch area).

## Rules for every stream

- Touch only the files of your stream. If another stream's unfinished file breaks the build, wait and retry; do not edit it.
- Do not boot or use a simulator. Build with `xcodebuild -project App/MCNotes.xcodeproj -scheme MCNotes -destination 'generic/platform=iOS Simulator' -derivedDataPath <your own path> build`. Run `xcodegen` in `App/` after adding files.
- Core changes need tests; `swift test` must pass.
- No new dependencies, no downloads, no git worktrees. Only the integration step commits.
- Minimum that fulfils the design. No speculative options.

## Carried over from the wave 1 review

1. Wave 2, root view: make the one `PlaybackEngine` and put it in the environment; show `library.errorMessage` and `engine.failure` in an alert (and set `errorMessage` back to nil); call `engine.stop()` when the screen that plays goes away.
2. Wave 2, presenting `TranscriptionSettingsView`: pass `regularWidth` from the presenter's size class, and hand the settings of `onListenAgain` to `TranscribingView(settings:)`.
3. Wave 2, with the editor: the design's footer of section 07 says "Your 3 edits will be kept where the notes still match". Today the edits are counted and lost ("Your 3 edits will be lost"). Keeping them needs the editor to record what an edit is.
4. Not in the core, so left out of section 07: a 32nd as shortest note (the grid ends at the sixteenth, see Decisions) and the "Detected 71.6" line under Tempo (there is no tempo detection).
5. Design points to settle: on screen 03 the waveform shows the whole take (0:00 to the end) and is all Fjord once the bars are being written, where the mockup shows a four-bar window around the bar being written; on screen 02 the verdicts "Quiet" and "Loud", the menu of metres on the 4/4 pill and the "Discard this recording?" question are not in the mockup.
6. To check on a device: staff lines and stems use the Bravura thicknesses (0.13 and 0.12 staff spaces) where the mockup draws 0.1 and 0.12; the 22 pt minus and plus of the stepper; the custom segmented control against the mockup; whether the start haptic (150 ms before the microphone opens) stays out of the take.

## Carried over from the wave 2 review

1. Wave 3, Compare: `ScoreView` pushes an `EmptyView` for `.compare`, and the three Compare controls (regular toolbar, compact More menu, transport pill) are disabled. Put `CompareView(entryID:)` there and enable them (search for "WAVE 3"). Compare sets `engine.balance`, `engine.rate` and `engine.loop` when it appears; the score sets them back (1, 1, nil) when it appears. Until then the recording cannot be heard in the app.
2. Wave 3, Compare in regular width: hide the library beside it as the editor does (`\.splitColumns` in the environment: set `.detailOnly` on appear, put the old value back on disappear).
3. Wave 3, Help: `HelpView` is still the old list with the old app's copy, and it is the only item of the library's More menu. Rewrite and restyle it (it must carry the piano and font credits), then settle the library toolbar against the mockups: no buttons in the empty state, and in the sidebar one Search button in the title row.
4. The speed menu on the score's tempo pill is gone (not in the design): the pill shows the written tempo. Speed belongs to Compare.
5. Design points to settle: Delete in menus and confirmation dialogs is the system's red, not Lingon (a system control; note the exception in `Design/README.md` or replace the dialog with a sheet). Apple Pencil squeeze stays left out (see Decisions).
6. To check on a device: no system selection or press highlight behind the library cards (the list is a `List` for its swipe actions); the compact transport panel sits on the 34 pt safe area where the mockup has 24 pt from the screen edge; the score in the narrow detail column of an iPad in portrait (two bars per system under 560 pt); the editor with the library hidden; the 44 pt hit areas around the 36 pt segments and the 40 pt stepper.

## Carried over from the wave 3 review

1. Screens that take the whole width use `.hidesLibrary()` (`SplitColumns` in `MCNotesApp.swift` counts them and puts the library back when the last has gone). The editor sets the engine to balance 1, rate 1, no loop when it appears; Compare sets its own again on the way back and loads the piece again when it changes.
2. Compare draws from `CompareContent`: the piece and what was heard sorted into bars, made once per change. A bar is drawn again only when the content or the sizes change. Add buttons exist for the bars in view only and stay inside them.
3. Help is not in the design. It stays: in compact width in the library's More menu, in the sidebar as a second 40 pt glass button in the title row (the sidebar has no toolbar items of its own). Add it to `Design/README.md`, or decide where else it goes.
4. Design point to settle: the mockup draws Compare's loop and speed pills as Paper with a hairline, `Design/README.md` says glass. The code follows the README. A loop that is on has a Fjord ring; the content of both pills is Ink.
5. Where the heard-notes cache is missing, Compare lines the recording up with the piece at 0 seconds, so the waveform and the sound are early by the silence before the first note.
6. To check on a device: the order of `onAppear` and `onDisappear` on a pop (the code no longer depends on it); the Add capsule at the edges of the lanes and with large text; the sidebar's title row under the status bar; VoiceOver on the bars of Compare ("Bar 2, 9 notes written, 1 heard and not written").
