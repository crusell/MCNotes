# MCNotes

Listens to piano playing and writes it down as sheet music. Early prototype: an iPhone test app and a command-line tool, both built on the same transcription code.

## Use it

- [iPhone app](docs/usage/ios-app.md): record, transcribe, listen, export.
- [Command-line tool](docs/usage/command-line.md): turn an audio file into MIDI and MusicXML on a Mac.
- [Reading the results](docs/usage/results.md): what the output means, the noise filter, known limits.

Quick start on a Mac:

```bash
swift run mcnotes path/to/recording.m4a --bpm 96 --out out
```

## Work on it

- [Architecture](docs/development/architecture.md): how a recording becomes a score, file by file.
- [Building and testing](docs/development/building.md): package, app, simulator, your own iPhone.
- [Plan](docs/development/plan.md): phases and what is deliberately left out.

## Credits

Transcription model: [Basic Pitch](https://github.com/spotify/basic-pitch) by Spotify, Apache License 2.0.
`Sources/MCNotesCore/Resources/nmp.mlmodelc` is their Core ML model, compiled unchanged.
