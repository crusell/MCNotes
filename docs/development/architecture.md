# Architecture

Three parts in one repository:

| Part | Path | What it is |
| --- | --- | --- |
| Core | `Sources/MCNotesCore` | Swift package, macOS and iOS. Transcription, the document model and the score layout. |
| Command-line tool | `Sources/mcnotes` | Thin wrapper around the core. |
| App | `App/` | SwiftUI app for iPhone and iPad (iOS 26), depends on the core as a local package. |

## From recording to score

`Transcriber.notes(samples:filter:)` runs steps 2 to 4.

1. **`AudioLoader.load`**: any Core Audio file to mono `[Float]` at 22050 Hz, read in chunks.
2. **`NoiseFilter.removeSteadyNoise`**: short-time spectrum (`Spectrogram`, 2048 frame, 512 hop). Per bin, the 10th-percentile magnitude is the noise floor; twice that is subtracted. Done in stretches of about a minute so memory does not grow with length.
3. **`BasicPitch.run`**: Core ML model on overlapping 2-second windows (43844 samples, 30 frames overlap). Returns `Activations`: note and onset probability per frame (11.6 ms) and piano key (88).
4. **`NoteDecoder.decode`** then **`NoiseFilter.removeUnstruckNotes`**: activations to `Note` (seconds, MIDI pitch, amplitude); then notes from C6 up whose loudest moment is more than 0.1 s after onset are dropped. **`NoiseFilter.removeFaintNotes`** then drops notes whose sound is neither 10 dB above the quietest moments of the take nor within 20 dB of the loud notes: what the model hears in room noise and in silence. `Transcriber.piece` lets a note last until the next one in its hand when the silence between them is at most an eighth and no longer than the note; `Piece.detectKey` counts notes outside a key's scale against that key.
5. **`Quantizer.quantize`**: `Note` to `QuantizedNote` on a sixteenth grid at a given tempo; first note becomes step 0.
6. **`MusicXML.string`** and **`MIDIWriter.data`**: output. MIDI uses the unquantized notes.

Steps 5 and 6 are the command-line tool's path. The app goes from step 4 to the document model below.

`BasicPitch` and `NoteDecoder` are ports of `inference.py` and `note_creation.py` from Spotify's Basic Pitch; constants and thresholds match the Python defaults. When in doubt, compare with that source.

## Document model

`Sources/MCNotesCore/Document`. A `Piece` is the score the app shows and edits: title, tempo, `TimeSignature`, key (`fifths`) and `PieceNote`s. A note has a MIDI pitch, a start and a duration in grid units (1 unit = a sixteenth), a `Hand` and an optional spelling for black keys.

- `Transcriber.transcribe(file:filter:progress:)` listens and returns a `Transcription`: the notes in seconds, and the model's `NoteActivations` for Compare. It reports a fraction and a `TranscriptionStage`.
- `Transcriber.piece(from:settings:title:)` writes the notes as a `Piece` with `TranscriptionSettings` (tempo, time, key or detect, shortest note, split pitch, filter). Listening is the slow part, so the app caches what was heard and only writes again when notation settings change.
- Editing goes through `Piece`'s mutating functions (`add`, `remove`, `setPitch`, `move`, `setDuration`, `setHand`, `setSpelling`); each keeps the notes sorted and valid.
- Output: `musicXML()` and `midi()`.

## Layout engine

`Sources/MCNotesCore/Layout`. `ScoreLayout(piece:width:barsPerSystem:style:barRange:)` turns a piece into systems of positioned `ScoreItem`s: lines, SMuFL glyphs, noteheads, paths and text. It handles both clefs, key and time signature, rests, ties across barlines, chords with seconds, accidentals within a bar, stems, flags, beams, ledger lines, dots, bar numbers and the tempo mark.

The layout has no font. It emits SMuFL code points and takes sizes from a `GlyphMetrics` value, which the app fills from Bravura's metadata and the tests from a fixed table. It also answers where a grid unit is (`position(ofUnit:)`, for the cursor), where a note is (`frame(of:)`) and what is under a point (`hit`).

One engine serves the score, the incipits in the library, the editor and the PDF.

## App

`App/MCNotes`. Light mode only. The horizontal size class decides the layout, not the device: compact gets the iPhone layouts, regular the iPad ones (library as a sidebar, four bars per system, single-column screens in a centred column of at most 520 pt, sheets as form sheets).

| Folder | Role |
| --- | --- |
| `Theme/` | Colours, type styles, spacing and shared components of the design (`Design/README.md`). |
| `Onboarding/` | Welcome, shown once, and the microphone explainer. |
| `Store/` | `Library`, `Recorder`, `PlaybackEngine`, audio session setup. |
| `Score/` | `ScoreSystemView` and `ScoreRenderer`: one system of a `ScoreLayout` drawn in a `Canvas` with Bravura. |
| `Library/` | `LibraryView`: incipit cards grouped by date, search, record. |
| `Recording/` | `RecordingView` (timer, waveform, visual metronome) and `TranscribingView` (progress as bars appearing). |
| `ScoreScreen/` | `ScoreView`, the transport, `ShareView` and the export (`ScorePDF`, `ScoreExport`). |
| `Editor/` | `ScoreEditorView`: selection, drag, inspector, palettes, keyboard, undo. |
| `Compare/` | `CompareView`: recording and piano roll on one time axis. |
| `Settings/` | `TranscriptionSettingsView` and its controls. |
| `HelpView.swift` | In-app help and credits. Keep in step with `docs/usage/ios-app.md`. |
| `MCNotesApp.swift` | `RootView`: Welcome, then a `NavigationSplitView` of library and score that collapses to a stack in compact width. |

### Stores

All three are `@MainActor @Observable` and passed through the environment.

- **`Library`**: the pieces on disk, newest first. Each entry is a folder in Documents named by its id: `recording.m4a`, `meta.json`, `piece.json` once transcribed, and the cache of what was heard (`heard.json`, `activations.plist`). File errors land in `errorMessage`, which the root shows.
- **`Recorder`**: records to a file and publishes elapsed time, input levels and whether headphones are connected. The audio session uses `.measurement` mode so iOS does not apply voice processing or automatic gain to the piano.
- **`PlaybackEngine`**: one for the whole app, made by the root.

### Playback

One `AVAudioEngine`: a player for the recording and an `AVAudioUnitSampler` for the score, into a mixer. `balance` (0 recording, 1 score), `rate` and `loop` serve Compare; the score sets them back. `positionUnits` is the clock that the cursor and the sounding notes follow.

The sampler plays the Salamander Grand Piano: 88 files in `Resources/Piano`, one per key, loaded in the background (`isReady`; `play()` waits). `sound(pitch:)` plays a short note for the editor.

### Accessibility

- `ScoreSystemView` gives VoiceOver one element per note, placed on its notehead (`NoteWords.spoken`). The editor adds its own, which select on activation.
- `Color.stone` becomes Slate under Increase Contrast; the renderer does the same for bar numbers.
- Reduce Motion: `TimeSignature.cursorUnit(_:reduceMotion:)` steps the cursor per beat; `TranscribingView` shows the bars at once.
- `textStyle(_:)` scales every type style with Dynamic Type except the timer. Fixed sizes that hold text use `@ScaledMetric`.

The Xcode project is generated from `App/project.yml` with XcodeGen and committed. Run `xcodegen` in `App/` after adding or removing files.
