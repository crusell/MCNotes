# Command-line tool

Runs on a Mac with Xcode installed. Turns one audio file into a MIDI file and a score.

```bash
swift run mcnotes path/to/recording.m4a --bpm 96 --out out
```

| Option | Meaning | Default |
| --- | --- | --- |
| `--bpm <number>` | Tempo you played at, 20 to 400 | 120 |
| `--out <folder>` | Where to write the files | Next to the audio file |
| `--no-filter` | Turn the noise filter off | Filter on |

Accepts wav, m4a, mp3, aiff and caf.

Output, named after the audio file:

- `recording.mid`: notes with the timing as played.
- `recording.musicxml`: two-staff score, quantized.

See [Reading the results](results.md).
