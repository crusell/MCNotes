# Architecture

Three parts in one repository:

| Part | Path | What it is |
| --- | --- | --- |
| Core | `Sources/MCNotesCore` | Swift package, macOS and iOS. All transcription logic. |
| Command-line tool | `Sources/mcnotes` | Thin wrapper around the core. |
| iPhone app | `App/` | SwiftUI test app, depends on the core as a local package. |

## From recording to score

`Transcriber.notes(samples:filter:)` runs steps 2 to 4.

1. **`AudioLoader.load`**: any Core Audio file to mono `[Float]` at 22050 Hz, read in chunks.
2. **`NoiseFilter.removeSteadyNoise`**: short-time spectrum (`Spectrogram`, 2048 frame, 512 hop). Per bin, the 10th-percentile magnitude is the noise floor; twice that is subtracted. Done in stretches of about a minute so memory does not grow with length.
3. **`BasicPitch.run`**: Core ML model on overlapping 2-second windows (43844 samples, 30 frames overlap). Returns `Activations`: note and onset probability per frame (11.6 ms) and piano key (88).
4. **`NoteDecoder.decode`** then **`NoiseFilter.removeUnstruckNotes`**: activations to `Note` (seconds, MIDI pitch, amplitude); then notes from C6 up whose loudest moment is more than 0.1 s after onset are dropped. **`NoiseFilter.removeFaintNotes`** then drops notes whose sound is neither 10 dB above the quietest moments of the take nor within 20 dB of the loud notes: what the model hears in room noise and in silence. `Transcriber.piece` lets a note last until the next one in its hand when the silence between them is at most an eighth and no longer than the note; `Piece.detectKey` counts notes outside a key's scale against that key.
5. **`Quantizer.quantize`**: `Note` to `QuantizedNote` on a sixteenth grid at a given tempo; first note becomes step 0.
6. **`MusicXML.string`** and **`MIDIWriter.data`**: output. MIDI uses the unquantized notes.

`BasicPitch` and `NoteDecoder` are ports of `inference.py` and `note_creation.py` from Spotify's Basic Pitch; constants and thresholds match the Python defaults. When in doubt, compare with that source.

## App

| File | Role |
| --- | --- |
| `TakeStore.swift` | Recordings are `.m4a` files in Documents. Lists, records (`AVAudioRecorder`), deletes. |
| `ContentView.swift` | List of recordings and the Record button. |
| `TakeView.swift` | One recording: settings, transcribe, listen, piano roll, export. |
| `Playback.swift` | Plays the recording (`AVAudioPlayer`) or the notes (`AVAudioSequencer` into `AVAudioUnitSampler`). |
| `HelpView.swift` | In-app help. Keep in step with `docs/usage/ios-app.md`. |

The audio session uses `.measurement` mode so iOS does not apply voice processing or automatic gain to the piano.

The Xcode project is generated from `App/project.yml` with XcodeGen and committed, so XcodeGen is only needed when the project settings change.
