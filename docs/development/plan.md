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

Open:

3. A stray note before the playing moves every bar: `Quantizer` puts the first note on beat 1. Beat tracking (above) removes the cause.
4. The model sometimes writes an octave above a played note (C5 over the first C4). Whistling in the room during some test takes may be the cause there: a whistle is a steady tone in the piano's range, and no filter step removes it.

