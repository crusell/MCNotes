# Building and testing

Needs a Mac with Xcode (built with Xcode 27, Swift 6.4; app targets iOS 17).

## Core and command-line tool

```bash
swift build
```

```bash
swift test
```

The tests render short piano phrases with the built-in macOS synth, add synthetic hum, hiss and bird sounds, transcribe, and compare with what was played. They are macOS only.

## iPhone app

Open `App/MCNotes.xcodeproj` in Xcode, pick a simulator, run.

On your own iPhone: select the MCNotes target, **Signing & Capabilities**, choose your team, then run with the phone connected. The bundle identifier is `com.crusell.MCNotes`; change it in `App/project.yml` if your team cannot use it.

In the simulator the microphone is the Mac's microphone.

After changing `App/project.yml`, regenerate the project:

```bash
cd App && xcodegen
```

## Model

`Sources/MCNotesCore/Resources/nmp.mlmodelc` is compiled from `basic_pitch/saved_models/icassp_2022/nmp.mlpackage` in the Basic Pitch repository:

```bash
xcrun coremlcompiler compile nmp.mlpackage Sources/MCNotesCore/Resources
```

## Documentation

Every change updates the docs in the same commit: `docs/usage` for people using it, `docs/development` for people changing it, the README as the index, and the in-app help in `App/MCNotes/HelpView.swift`.
