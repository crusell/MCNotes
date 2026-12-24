# MCNotes

Listens to piano playing and writes it down as sheet music. An app for iPhone and iPad (iOS 26) that records, writes the score, lets you edit it and plays it back, and a command-line tool, both built on the same core.

## Use it

- [iPhone and iPad app](docs/usage/ios-app.md): record, transcribe, read and play, edit, compare, export.
- [Command-line tool](docs/usage/command-line.md): turn an audio file into MIDI and MusicXML on a Mac.
- [Reading the results](docs/usage/results.md): what the output means, the noise filter, known limits.

Quick start on a Mac:

```bash
swift run mcnotes path/to/recording.m4a --bpm 96 --out out
```

## Work on it

- [Architecture](docs/development/architecture.md): how a recording becomes a score, the document model, the layout engine, the app.
- [Building and testing](docs/development/building.md): package, app, XcodeGen, simulator, your own device.
- [Plan](docs/development/plan.md): phases, what is left, what is deliberately left out.
- [App plan](docs/development/app-plan.md): decisions and contracts of the app. Design: [Design/README.md](Design/README.md).
- [App Store](docs/development/app-store.md): listing and review notes.

## Credits

Transcription model: [Basic Pitch](https://github.com/spotify/basic-pitch) by Spotify, Apache License 2.0.
`Sources/MCNotesCore/Resources/nmp.mlmodelc` is their Core ML model, compiled unchanged.

Piano sound: [Salamander Grand Piano](https://github.com/sfzinstruments/SalamanderGrandPiano) by Alexander Holm, CC BY 3.0. Changes are listed in `App/MCNotes/Resources/Piano/CREDITS.txt`.

Notation font: [Bravura](https://github.com/steinbergmedia/bravura) by Steinberg, SIL Open Font License 1.1.

## Licence

Copyright (C) 2026 Martin Crusell and Cristoffer Crusell.

MCNotes is free software under the [GNU General Public License v3.0](LICENSE): you may use, study, share and change it, and anything built from it must stay under the same licence.

Contributions: not accepted yet. The authors keep all rights to the code so the licence can be decided by them in the future.

Third-party parts keep their own licences: Basic Pitch model (Apache 2.0), Bravura font (SIL Open Font License 1.1), Salamander Grand Piano samples by Alexander Holm (CC BY 3.0).
