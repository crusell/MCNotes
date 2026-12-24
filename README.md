# MCNotes

Prototype: piano recording in, sheet music out. See [PLAN.md](PLAN.md).

## Try a recording

```bash
swift run mcnotes path/to/recording.m4a --bpm 96 --out out
```

Accepts wav, m4a, mp3, aiff, caf. Writes two files:

- `recording.mid`: notes with the timing as played. Tells you how well the notes were heard.
- `recording.musicxml`: quantized two-staff score. Open in MuseScore, Dorico, Sibelius or similar.

`--bpm` is the tempo you played at (default 120). The score assumes 4/4 and that the first note is beat 1 of bar 1.

A noise filter is on by default. It removes steady background sound (mains hum, fans, hiss) and drops high notes that swell instead of being struck (whistles, bird calls). Add `--no-filter` to compare without it.

## Tests

```bash
swift test
```

Renders a short piano phrase with the built-in macOS synth, transcribes it and compares.

## Credits

Transcription model: [Basic Pitch](https://github.com/spotify/basic-pitch) by Spotify, Apache License 2.0.
`Sources/MCNotesCore/Resources/nmp.mlmodelc` is their Core ML model, compiled unchanged.
