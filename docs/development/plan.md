# MCNotes plan

Goal: iOS app that listens to piano, writes sheet music, lets the user edit it and plays it back.

## Phase 1: prototype (now)

Command-line tool on macOS. Recording in, MIDI and MusicXML out. No UI.
Purpose: judge transcription and notation quality on real recordings before building an app.

Pipeline, all in a Swift package (`MCNotesCore`) so the iOS app can reuse it:

1. Load audio file, resample to 22050 Hz mono (`AVAudioFile`, `AVAudioConverter`).
2. Run Spotify Basic Pitch Core ML model in overlapping 2-second windows.
3. Turn model output into note events (onset, duration, pitch, velocity).
4. Quantize to a grid. Tempo given by the user (`--bpm`), 4/4, sixteenth-note grid.
5. Split hands at middle C, write MusicXML (two staves) and a MIDI file.

Added after the first version: noise filter between steps 1 and 3 (steady-noise removal on the audio, then a check that high notes are struck).

Check: a test renders known notes to audio with the built-in macOS synth, transcribes them, and compares with the input.

Deliberately left out of phase 1: tempo detection, key detection, triplets, voice separation, pedal, real-time, any UI.

## Phase 2: notation quality

Done in the core: key detection, time signatures (2/4, 3/4, 4/4, 6/8), shortest note, hand split pitch, cleaning of faint and unstruck notes.

Open: tempo and beat tracking, triplets, 32nd notes, voice separation, pedal.

## Phase 3: iOS app

Built for iPhone and iPad (iOS 26) after the design in `Design/`; details in [app-plan.md](app-plan.md).

Done: library with incipits, recording with a visual metronome, transcribing with progress, rendered score (own layout engine, Bravura font), playback with a sampled grand piano (Salamander), editor (pitch, time, length, accidental, hand, add, delete, undo), Compare, transcription settings, export (PDF, MusicXML, MIDI, recording), iPad layouts, accessibility, help.

Left:

- Dark mode. The app is light only; a dark "stage" mode is a design decision.
- Piano sound: one velocity layer today, so loud and soft notes have the same timbre.
- Notation font: fixed to Bravura; staff line and stem thickness to compare with the mockups on a device.
- Transcribe again loses the edits; the design wants them kept where the notes still match.
- Checks on real devices listed in [app-plan.md](app-plan.md): touch areas, safe areas, haptics, large text sizes.
- Left out on purpose: count-in, audible metronome through the speaker, Apple Pencil squeeze.

## Decided 2026-12-24: beats from Music Understanding

Built after the wave pipeline has finished.

- iOS 27: `MusicUnderstandingSession` (framework `MusicUnderstanding`, on device) gives beats, bars, tempo and key for the recording. The beats drive quantizing in place of a fixed tempo. Its key replaces our own guess.
- iOS 26: as now, tempo set by hand, key from `Piece.detectKey`.
- The tempo can come out doubled (a scale at 64 was read as 128): settings get "half" and "double".
- The framework gives no time signature and merged 3/4 bars in pairs in a test: time signature stays manual.
- Core first: quantize against a list of beat times, testable without the framework.
- Measured on three clips only (one real take, two synthetic). Test with real playing before it counts as done.

## Found in the simulator, wave 2 (commit 990ea1c)

Fixed:

1. Editor blank after a new recording. `ScoreEditorView` made its model in `onAppear` on a `Group` that had nothing in it yet, so `onAppear` had no view to belong to. It is a `ZStack` now.
2. Transcribing never finished when the screen was opened while a sheet or a swipe was closing: SwiftUI reported that the screen disappeared (which cancelled its `.task`) and never that it came back. The work is now a `Task` in the view's state, started once in `onAppear` and cancelled only by the Cancel button. After Back it finishes on its own and saves.

3. The time menu on the recording screen did not take a choice while recording: the layout is drawn again for every level reading and rebuilt the menu. The metronome card is now a view of its own, equatable.

Open:

3. A stray note before the playing moves every bar: `Quantizer` puts the first note on beat 1. Beat tracking (above) removes the cause.
4. The model sometimes writes an octave above a played note (C5 over the first C4). Whistling in the room during some test takes may be the cause there: a whistle is a steady tone in the piano's range, and no filter step removes it.

## Test with a real piece, 2026-12-24

The first eight bars of the Minuet in G (Petzold, BWV Anh. 114), both hands, 44 notes, rendered with the app's piano samples at 100 in 3/4, played over a speaker into the simulator's microphone.

- Transcribed at the right tempo (100, 3/4, shortest note an eighth): 44 of 44 notes at the right pitch and place, G major found, 5 extra notes (an octave above a played note, or a held note struck again). Middle C in the left hand goes to the right hand (split at C4).
- Transcribed at 119 by mistake: right pitches, unreadable rhythm. The tempo has to be right, which is what beat tracking is for.
- The clean render, without the room, gives more extra notes (25) than the microphone take: held bass notes are heard again on each new note above them.

## Whistling, measured 2026-12-24 (not fixed)

- Today's nine simulator takes, during some of which someone whistled: no detected note comes from a whistle. The extra notes are octave ghosts: a C5 on top of the first C4, a G5 on top of a G4, where the tone an octave below is 5 to 14 dB stronger than the note itself.
- A synthetic whistled tune (steady tones E5 to G6 with vibrato) over the minuet: 6 to 9 of its notes are written. Synthetic bird chirps (short glides, 2.4 to 3.6 kHz) are all removed already.
- Two simple signs do not tell a whistle from the piano's high notes: overtone strength (whistle -31 to -40 dB, piano F sharp 5 and G5 -39 dB) and decay over the first 300 ms (both -1 to -5 dB). `removeUnstruckNotes` only looks at C6 and above, and cannot go lower as it is: a held note gets louder at its own frequency when the octave below is struck.
- Next: a real take with whistling over playing, then try pitch that wanders or sits off the tuned pitch, and the missing hammer noise at the start.

## Test with a phone recording, 2026-12-24

A 50 s recording of real playing (mp3 from a phone), played over a speaker into the simulator at the measured settings (116, 3/4; Music Understanding says 115.9, bars of three beats, E flat major).

- E flat major found, 37 bars written, nothing hangs.
- Sounds in the room before the playing became notes, and since the first note is put on beat 1 of bar 1, four nearly empty bars come first and every bar after is shifted.
- The rhythm is not readable: sixteenths and ties everywhere. The playing is not metronomic (beats 0.48 to 0.66 s apart), and a fixed tempo cannot follow it. Quantizing against the tracked beats is the fix; it is the next thing to build.
- "Writing the bars" showed an empty staff for more than ten seconds on this one-minute take before the bars appeared. Not looked into.

## Beat tracking and time signatures, 2026-12-24

Built: `BeatTrack` and `Quantizer.quantize(_:track:unitsPerBeat:grid:)` in the core (notes are placed between
measured beats; the piece starts at the bar line before the first note); `TranscriptionSettings.beatTrack`,
`followsBeats`, `unitsPerBeat`; `BeatFinder` in the app (Music Understanding, iOS 27; iOS 26 keeps the fixed
tempo). Time signatures: 2/4, 3/4, 4/4, 5/4, 6/4, 2/2, 3/8, 5/8, 6/8, 7/8, 9/8, 12/8.

Measured through the core, fixed tempo against measured beats:

| Take | Fixed | Measured beats |
|---|---|---|
| Phone recording, 12/8, beat = eighth | 122 ties, 205 notes off the eighth grid | 11 ties, 65 off |
| Minuet in G, mic take, 3/4 (fixed at the wrong 119) | 38 ties, 25 off | 3 ties, 0 off, tempo found: 100 |

In the simulator the phone recording comes out as E flat major, 12/8, 9 bars, tempo 58.

Not done: the key still comes from the app's own detection, not from Music Understanding; the time signature
is not guessed; 5/8 and 7/8 are beamed as one group; the key name "B-dur" in Swedish is the international B.

## Piano keys over USB and landscape, 2026-12-24

**Piano keys (USB MIDI).** `PianoInput` (app) opens a Core MIDI client and an input port in MIDI 1.0
protocol and connects every online source. While a take runs, note-on and note-off words become
`KeyEvent`s (`KeyNotes.event`), timed from the start of the take. At stop, `KeyNotes.notes` pairs them
into `Note`s, and `Library.saveKeys` stores them as the heard-notes cache with `fromKeys`, so the
transcription uses them and never runs the model, whatever the noise filter is set to. The microphone
records as before, for listening and Compare.

- A key take starts with **Follow the beat** off: beats are measured in the sound, and a piano with a
  cable may be played with headphones. It can be turned on in the transcription settings.
- The simulator allows no MIDI source of the app's own (`MIDISourceCreateWithProtocol` gives -10844).
  The launch argument `-pianoDemo` (DEBUG) feeds a scale to the same receive code instead.
- The right and the middle pedal hold the notes (`KeyNotes.notes`); the soft pedal does nothing to them.
- The key notes are kept in `keys.json`. **Notes from the piano keys** in the transcription settings (`usesKeys`) chooses between them and listening to the recording.
- Not done: a real piano (only the demo and the
  unit tests so far), choosing between several MIDI sources (all are heard), Bluetooth MIDI.

**Landscape.** A phone on its side has compact height. `RootView` then gives compact width to everything
below it, so the large phones do not get the iPad layouts. The recording screen puts the clock left and
the metronome and button right; the editor puts the tools beside the score over lower keys; the
transport of the score is one row; Compare moves its presets into the bar. Checked in the simulator
(iPhone 18 Pro): library, recording, score, editor, Compare. Not checked: welcome, sheets, iPad.

**Import.** More → Import from Files (sound or film, `fileImporter`) or Import a video from Photos
(`PhotosPicker`). `Library.add(file:title:)` exports the sound to `recording.m4a` with
`AVAssetExportSession` and makes the entry; opening it writes it down. Checked in the simulator with an
m4a from Files and a mov (video and sound) from Photos and Files.

**iPad, 2026-12-24.** Checked on iPad Pro 11-inch in the simulator, upright and on its side: library,
import from Photos, score, editor (select and drag a note), recording with the demo piano, Compare and
the transcription settings. Fixed: upright, the app opened on an empty page; the library now shows from
the start (`SplitColumns.visibility = .all`). Apple Pencil: the editor uses plain SwiftUI tap and drag
gestures, which take the Pencil as a touch; the simulator cannot send Pencil touches, so not tried.

**Better listening, 2026-12-25.** The phone recording (Chopin, Nocturne op. 9 no. 2, first eight bars) was
written badly: melody notes missing, held notes split, many short ghost notes, left-hand chords in the
upper staff. Measured on the model's output: the melody notes have clear onsets (0.6 to 0.8) but their
sound falls under the frame threshold within 0.1 s, so the decoder dropped them. Built: `NoteDecoder.heard`
keeps clear strikes; `NoteCleanup.played` joins the halves of held notes, drops short notes that the sound
does not confirm, and lets notes last as long as they sound; `Hands.splits` moves the hand split.

| Take | Before | After |
|---|---|---|
| Phone recording: notes heard | 368, 81 shorter than 0.2 s | 297, 6 shorter than 0.2 s |
| Phone recording: melody of bar 1 (7 notes) | 7 found, cut short, chords in the same staff | 7 found, alone in the upper staff |
| Phone recording: melody of bar 2 (7 notes) | 2 found | 6 found, and a wrong C sharp |
| Minuet in G, mic take: missing, extra | 0, 5 | 0, 2 |
| Minuet in G, rendered: missing, extra | 0, 25 | 0, 12 |

Not solved: from bar 2 on, the hands are still mixed where a bass note and a chord are heard together;
melody notes held longer than they sound get a rest; overtone notes an octave above a bass note; wrong
inner chord notes. The next step up is a model trained on piano only (it gives onsets, releases and pedal),
which needs a licence check and a Core ML conversion.

**Second round, 2026-12-25.** Same recording, writing only (the notes heard are the same 297).

- Bars started three eighths late: the tracker measures bars of three eighths, and the bar before the upbeat was taken as bar 1. Now the first bass note starts a bar; bar 1 holds the upbeat alone.
- Bass and melody of the first downbeat were a sixteenth apart (the bass was played 0.2 s early). Now one chord.
- Upper staff of the first written bar: G5, F5, G5, F5, E flat 5 and the upbeat, plus one stray E flat 4; before, chord tops (G4) strayed up in every beat.
- Minuet clean: wrong hands 1 + 4 to 1 + 1. Minuet mic: unchanged (0 + 2, extras 2).
- Still wrong: a two-note chord an octave under a held melody note goes to the right hand; chords are sometimes written a sixteenth off the beat; C sharp 5 beside C5.

**Third round, 2026-12-25.** Same recording.

- Chords written on an odd sixteenth: 32 to 24 of 178 (weak sixteenths go to the eighth unless clearly played).
- Upper staff, bars 2 to 9: notes below A flat 4 (chord notes, not melody) went from 24 to 10, after the left hand was allowed its bass note under a chord and the reward for wide gaps was removed.
- Minuet takes unchanged (0 + 2 and 1 + 1 wrong hands).
