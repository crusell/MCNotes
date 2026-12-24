import SwiftUI

/// In-app help: a sheet from the library (the More menu, or the button in the sidebar's title row). Keep in step with docs/usage/ios-app.md.
/// It carries the credits that the licences of the piano samples and the notation font ask for.
struct HelpView: View {
    /// The presenter's width: a form sheet in regular width.
    var regularWidth = false

    @Environment(\.dismiss) private var dismiss

    private static let sections: [(title: String, lines: [String])] = [
        (String(localized: "Record"), [
            String(localized: "Put your \(Device.name) on or near the piano and press the red button. Set the tempo and the time if you like, then press the red button again and play. Press it once more to stop."),
            String(localized: "The dots show a silent metronome. Set its tempo with minus and plus or with Tap tempo, and choose the time. Playing to it makes the rhythm easier to write down. Start on beat 1."),
            String(localized: "With headphones connected, Headphone click lets you hear the metronome without it ending up in the recording."),
            String(localized: "Input shows how loud the piano is. Aim for Good."),
            String(localized: "Cancel throws the recording away."),
        ]),
        (String(localized: "Transcribe"), [
            String(localized: "When you stop, MCNotes listens to the recording and writes the bars. A minute of piano takes a few seconds."),
            String(localized: "Everything happens on your \(Device.name). Nothing is uploaded."),
            String(localized: "Cancel keeps the recording. It stays in the library with a Transcribe button."),
            String(localized: "If you go back while it is working, it finishes on its own and the score is in the library."),
        ]),
        (String(localized: "Read and play the score"), [
            String(localized: "The library shows each piece by its opening bars. Tap one to open its score. Swipe a piece left to rename or delete it. Swipe a recording that is not written down yet to the right to transcribe it."),
            String(localized: "Tap the title to change it."),
            String(localized: "Play starts the piano. The blue line follows the music, and the notes that sound turn blue."),
            String(localized: "Drag the scrubber to move. On iPhone the buttons beside Play step one bar back or forward."),
        ]),
        (String(localized: "Edit"), [
            String(localized: "Tap Edit, then tap a note to select it."),
            String(localized: "Drag the note up or down to change its pitch, and sideways to move it in time. You can also tap a key on the keyboard or use the up and down buttons."),
            String(localized: "The palettes change the length, add a dot or a tie, set sharp, flat or natural, and move the note to the other hand."),
            String(localized: "Add places new notes where you tap the staff or a key. Erase removes the notes you tap."),
            String(localized: "Undo and Redo step through your changes. Done returns to the score."),
        ]),
        (String(localized: "Compare"), [
            String(localized: "Compare shows the recording above the notes that were written, on the same time line."),
            String(localized: "Grey smudges are what MCNotes heard. A dashed outline is a note it heard but did not write. Tap Add to put it in the score."),
            String(localized: "Listen to the recording, the score or both, and change the balance with the slider. Loop a few bars and slow them down to hear the details."),
        ]),
        (String(localized: "Transcription settings"), [
            String(localized: "Tempo, time, key, shortest note and the split between the hands decide how the notes are written. Change them if the score looks wrong: too many ties usually means the wrong tempo."),
            String(localized: "On iOS 27 the app measures the beats of the recording and lets the bars follow them, so you do not have to play to the metronome. If the notes come out twice too long or too short, change One beat is. Follow the beat can be turned off: then the tempo you set is used."),
            String(localized: "Noise filter removes hum, hiss and birdsong before listening. Leave it on."),
            String(localized: "Transcribe again replaces the score with a new one. The edits you have made are lost."),
        ]),
        (String(localized: "Export"), [
            String(localized: "Share shows the first page and four formats."),
            String(localized: "Sheet music is a PDF, ready to print."),
            String(localized: "Editable score is MusicXML for MuseScore, Dorico and other notation apps."),
            String(localized: "MIDI is for GarageBand, Logic and keyboards."),
            String(localized: "Recording is the sound you recorded."),
        ]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.sections, id: \.title) { section in
                    Eyebrow(verbatim: section.title)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, Spacing.s4)
                        .padding(.top, section.title == Self.sections.first?.title ? 0 : Spacing.s24)
                        .padding(.bottom, Spacing.s8)
                    Card {
                        VStack(spacing: 0) {
                            ForEach(section.lines, id: \.self) { line in
                                if line != section.lines.first { RowSeparator() }
                                Text(line)
                                    .textStyle(.body)
                                    .foregroundStyle(.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, Spacing.s16)
                                    .padding(.vertical, Spacing.s12)
                            }
                        }
                    }
                }
                credits
            }
            .padding(.horizontal, Spacing.cardMargin)
            .padding(.top, 10)
            .padding(.bottom, Spacing.s24)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background(.snow)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(regularWidth ? Radius.sheetRegular : Radius.sheet)
        .presentationSizing(.form)
    }

    private var header: some View {
        HStack {
            Text("Help").textStyle(.title).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            SheetCloseButton { dismiss() }
        }
        .padding(EdgeInsets(top: 14, leading: 20, bottom: 6, trailing: 16))
        .background(.snow)
    }

    /// Slate, not Stone: the licences ask for these lines to be readable.
    private var credits: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            Eyebrow("Credits").accessibilityAddTraits(.isHeader)
            Text("Piano sound: Salamander Grand Piano by Alexander Holm, Creative Commons Attribution 3.0. One velocity layer is used, some notes are resampled from their neighbours, and the files are converted to AAC.")
            Text("Notation font: Bravura, copyright Steinberg Media Technologies GmbH, SIL Open Font License 1.1.")
            Text("Listening model: Basic Pitch by Spotify, Apache License 2.0.")
        }
        .textStyle(.footnote)
        .foregroundStyle(.slate)
        .padding(.horizontal, Spacing.s4)
        .padding(.top, Spacing.s32)
    }
}

#Preview("Help") {
    Color.paper.sheet(isPresented: .constant(true)) { HelpView() }
}
