import SwiftUI

/// In-app help. Keep in step with docs/usage/ios-app.md.
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    private let sections: [(title: String, lines: [String])] = [
        ("Record", [
            "Put the phone near the piano, tap Record, play, tap Stop.",
            "Play to a steady tempo and remember it. Start with the first note on beat 1.",
            "While recording, the screen stays on and the list is locked until you tap Stop.",
            "Swipe a recording left to delete it.",
        ]),
        ("Transcribe", [
            "Tap a recording and set Tempo to the tempo you played at.",
            "Leave Noise filter on. It removes hum, fans and hiss, and drops whistles and bird calls.",
            "Tap Transcribe. A minute of audio takes a few seconds.",
        ]),
        ("Check the result", [
            "Recording plays what the microphone heard.",
            "Transcribed notes plays what the app wrote down, with a plain test tone.",
            "In the diagram, time runs left to right and pitch bottom to top. Thin lines mark each C.",
        ]),
        ("Export", [
            "Score (MusicXML) opens in MuseScore, Dorico, Sibelius and other notation apps.",
            "MIDI keeps the timing exactly as played.",
            "The score assumes 4/4 and C major, with no triplets.",
        ]),
    ]

    var body: some View {
        NavigationStack {
            List(sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.lines, id: \.self) { Text($0) }
                }
            }
            .navigationTitle("Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
