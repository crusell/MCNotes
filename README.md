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

## Licence

Copyright (C) 2026 Martin Crusell and Cristoffer Crusell.

MCNotes is free software under the [GNU General Public License v3.0](LICENSE): you may use, study, share and change it, and anything built from it must stay under the same licence.

Contributions: not accepted yet. The authors keep all rights to the code so the licence can be decided by them in the future.

Third-party parts keep their own licences: Basic Pitch model (Apache 2.0), Bravura font (SIL Open Font License 1.1), Salamander Grand Piano samples by Alexander Holm (CC BY 3.0).
