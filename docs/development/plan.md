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

Decide from prototype results. Candidates: tempo and beat tracking, key signature, better hand split, triplets, cleaning of short ghost notes.

## Phase 3: iOS app

A bare test app exists in `App/` (record, transcribe, piano roll, listen, export). Screen design is in progress in `Design/`.
Still to build: rendered score, editing (pitch, duration, add, delete), playback with a real piano sound.
Rendering choice (Verovio or own SwiftUI staff) decided then.
