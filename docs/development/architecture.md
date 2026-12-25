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
4. **`NoteDecoder.heard`** then **`NoteCleanup.played`**: activations to `Note` (seconds, MIDI pitch, amplitude), checked against the sound (see below). Then **`NoiseFilter.removeUnstruckNotes`**: notes from C6 up whose loudest moment is more than 0.1 s after onset are dropped. **`NoiseFilter.removeFaintNotes`** then drops notes whose sound is neither 10 dB above the quietest moments of the take nor within 20 dB of the loud notes: what the model hears in room noise and in silence. `Transcriber.piece` lets a note last until the next one in its hand when the silence between them is at most an eighth and no longer than the note; `Piece.detectKey` counts notes outside a key's scale against that key.
5. **`Quantizer.quantize`**: `Note` to `QuantizedNote` on a sixteenth grid at a given tempo; first note becomes step 0.
6. **`MusicXML.string`** and **`MIDIWriter.data`**: output. MIDI uses the unquantized notes.

Steps 5 and 6 are the command-line tool's path. The app goes from step 4 to the document model below.

`BasicPitch` and `NoteDecoder` are ports of `inference.py` and `note_creation.py` from Spotify's Basic Pitch; constants and thresholds match the Python defaults. When in doubt, compare with that source. One addition: an onset of 0.6 or more gives a note however short its sound is (the Python code drops notes under 11 frames), because the treble of a piano fades at once in a phone recording.

`NoteCleanup.played` decides what was played, with `KeyLevels`: the power around every key's fundamental (2048 frame, 512 hop, the key's bin and its two neighbours).

- **One strike, one note.** Two notes of a key that follow each other without silence are joined when the first is shorter than 0.11 s (the model heard the strike early) or when the second has an onset under 0.8 and the key is less than 1.5 times louder after it than before: the model starts a new note in a held one when other keys go down.
- **Short notes** (under 0.2 s) stay only with an onset of 0.6 or more and a key at least twice as loud after as before. Faint ones (mean activation under 0.35) stay only from C5 up, and not an octave, a twelfth or two octaves above a key struck at the same moment with a stronger onset: that is an overtone.
- **Length** (`NoteCleanup.sustained`, run last, after the noise filters, so they judge the notes as the model heard them). A note lasts until its key has stayed, for 0.1 s, under a thousandth of its loudest or under three times the quiet of the take at that pitch, or until the key is struck again; 0.1 s is taken off for the ringing after release. Overtones of lower keys keep a pitch sounding, so notes an octave above a held bass note come out long.

The thresholds were set on one phone recording (Chopin, Nocturne op. 9 no. 2) and checked on the Minuet takes; see `plan.md`.

**Writing it down, 2026-12-25.** Three rules between the notes and the score:

- **Struck together, written together** (`Quantizer.together`). Notes within 0.4 grid steps of the first of them are one chord and get the step nearest their middle; the hands of a chord are seldom exactly together.
- **Which measured bar starts a bar** (`Quantizer.quantize(track:)`). The beat tracker can measure shorter bars than the time signature (a 12/8 as bars of three eighths). When the measured bar divides the written one, the measured bar line nearest the first note below the split pitch starts a bar; notes before it are an upbeat in a bar of their own. That note is put on the bar line when it was played less than a beat early.
- **Weak sixteenths.** With a sixteenth as the shortest note, an odd step is written only when the notes are within 0.3 of it; otherwise they go to the eighth on that side.
- **Bass and chord** (`Hands.splits`). A left-hand note an octave or more under the rest of its hand does not count in the stretch: it is struck first and held by the pedal. There is no reward for a wide gap any more; notes that either hand could take cost the right hand 0.1 each, so they go with the bass.
- **A held melody note** (`Hands.splits`). The top note counts as held by the right hand until a quarter after it ends, or until a new top note above it or at most a fifth under it. A chord far below it then costs the right hand its stretch twice over, so it goes to the left. Splitting a chord of three or more notes within reach costs 2.

## Document model

`Sources/MCNotesCore/Document`. A `Piece` is the score the app shows and edits: title, tempo, `TimeSignature`, key (`fifths`) and `PieceNote`s. A note has a MIDI pitch, a start and a duration in grid units (1 unit = a sixteenth), a `Hand` and an optional spelling for black keys.

- `Transcriber.transcribe(file:filter:progress:)` listens and returns a `Transcription`: the notes in seconds, and the model's `NoteActivations` for Compare. It reports a fraction and a `TranscriptionStage`.
- `Transcriber.piece(from:settings:title:)` writes the notes as a `Piece` with `TranscriptionSettings` (tempo, time, key or detect, shortest note, split pitch, filter). `Hands.splits` gives the split for every start time: it stays at the split pitch unless notes struck together span more than a ninth; then it moves into their widest gap, and from there it moves at a cost per semitone (cheapest path through all chords). A chord of three or more notes within reach is rather kept in one hand. Listening is the slow part, so the app caches what was heard and only writes again when notation settings change.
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
- **`PlaybackEngine`**: one for the whole app, made by the root. `AVAudioUnitSampler` forgets its samples when the engine stops and then plays a plain tone, so the samples are loaded again before each engine start. It keeps one `AVAudioSequencer` and loads each piece into it: a second sequencer on the same engine stops reaching the sampler once the first is released. The idle timer is off while it plays; `RecordingView` turns it off while it is open.

### Playback

One `AVAudioEngine`: a player for the recording and an `AVAudioUnitSampler` for the score, into a mixer. `balance` (0 recording, 1 score), `rate` and `loop` serve Compare; the score sets them back. `positionUnits` is the clock that the cursor and the sounding notes follow.

The sampler plays the Salamander Grand Piano: 88 files in `Resources/Piano`, one per key, loaded in the background (`isReady`; `play()` waits). `sound(pitch:)` plays a short note for the editor.

### Accessibility

- `ScoreSystemView` gives VoiceOver one element per note, placed on its notehead (`NoteWords.spoken`). The editor adds its own, which select on activation.
- `Color.stone` becomes Slate under Increase Contrast; the renderer does the same for bar numbers.
- Reduce Motion: `TimeSignature.cursorUnit(_:reduceMotion:)` steps the cursor per beat; `TranscribingView` shows the bars at once.
- `textStyle(_:)` scales every type style with Dynamic Type except the timer. Fixed sizes that hold text use `@ScaledMetric`.

The Xcode project is generated from `App/project.yml` with XcodeGen and committed. Run `xcodegen` in `App/` after adding or removing files.
