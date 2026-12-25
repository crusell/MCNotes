import AVFAudio
import MCNotesCore
import SwiftUI

/// Records a take (design section 02). Present it with `fullScreenCover` from Record.
/// It opens ready, so that tempo and time can be set first, and records from the press of the red button.
/// Before the microphone may be used it explains why it is needed.
struct RecordingView: View {
    /// Stop was pressed and the take is in the library: the caller goes on to `TranscribingView`.
    let onFinish: (UUID) -> Void
    /// Nothing was kept.
    let onCancel: () -> Void

    @Environment(Library.self) private var library
    @Environment(\.openURL) private var openURL
    @State private var recorder = Recorder()
    @State private var click = MetronomeClick()
    @State private var piano = PianoInput()
    @State private var permission = Recorder.permission
    /// The take being recorded. Nil before the start and once it is finished or discarded.
    @State private var take: UUID?
    @State private var beatOrigin = Date()
    /// Between the press on the red button and the microphone opening. Cancel sets it back.
    @State private var starting = false
    @State private var taps: [Date] = []
    @State private var failure: String?
    @State private var confirmsDiscard = false
    /// Counts the starts, for the haptic.
    @State private var starts = 0
    @AppStorage("metronome.bpm") private var bpm = 120.0
    @AppStorage("metronome.beats") private var beats = 4
    @AppStorage("metronome.beatUnit") private var beatUnit = 4
    @AppStorage("metronome.click") private var clicks = false

    private var time: Binding<TimeSignature> {
        Binding {
            TimeSignature(beats: beats, beatUnit: beatUnit)
        } set: {
            beats = $0.beats
            beatUnit = $0.beatUnit
        }
    }

    /// The beat of the click, or nil when it is silent. The sound needs headphones.
    private var clickInterval: TimeInterval? {
        clicks && recorder.headphonesConnected && recorder.isRecording ? time.wrappedValue.beatDuration(bpm: bpm) : nil
    }

    var body: some View {
        Group {
            if permission == .granted {
                RecordingLayout(
                    isRecording: take != nil,
                    startedAt: recorder.startedAt, elapsed: recorder.elapsed, levels: recorder.levels,
                    headphones: recorder.headphonesConnected, piano: piano.name, beatOrigin: beatOrigin,
                    bpm: $bpm, time: time, clicks: $clicks,
                    onTap: tapTempo, onStart: { Task { await start() } }, onStop: finish,
                    onCancel: {
                        if take == nil { starting = false; onCancel() } else if recorder.elapsed < 5 { discard() } else { confirmsDiscard = true }
                    })
            } else {
                MicrophoneExplainerView(
                    denied: permission == .denied,
                    onContinue: {
                        Task { permission = await Recorder.requestPermission() ? .granted : .denied }
                    },
                    onOpenSettings: {
                        if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                    },
                    onCancel: onCancel)
            }
        }
        .onChange(of: recorder.isRecording) { _, isRecording in
            // The system ended the recording, for a call or the like. What was played is kept.
            if !isRecording { finish() }
        }
        .onChange(of: clickInterval, initial: true) {
            beatOrigin = Date()
            click.set(interval: clickInterval)
        }
        .onChange(of: bpm) { beatOrigin = Date() }
        .onDisappear(perform: discard)
        // The screen stays awake while this one is open, also before the first note:
        // a locked device suspends the app and cuts the take off.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sensoryFeedback(.start, trigger: starts)
        .sensoryFeedback(trigger: recorder.isRecording) { _, isRecording in isRecording ? nil : .stop }
        .confirmationDialog("Discard this recording?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: discard)
            Button("Keep recording", role: .cancel) {}
        }
        .alert("Recording could not start", isPresented: .constant(failure != nil)) {
            Button("OK", action: onCancel)
        } message: {
            Text(failure ?? "")
        }
    }

    private func start() async {
        guard take == nil, !starting, !recorder.isRecording else { return }
        starting = true
        defer { starting = false }
        // The start haptic comes before the microphone opens, or its thump is the first note of the take.
        starts += 1
        try? await Task.sleep(for: .milliseconds(150))
        guard starting, take == nil, !recorder.isRecording else { return }
        let (id, url) = library.newRecordingURL()
        do {
            try await recorder.start(to: url)
            piano.begin()
            take = id
            beatOrigin = Date()
        } catch {
            library.delete(id)
            failure = error.localizedDescription
        }
    }

    private func finish() {
        guard let id = take else { return }
        take = nil
        // The click first: the recorder gives the audio session back when it stops.
        click.set(interval: nil)
        let duration = recorder.stop()
        let keys = piano.end(duration: duration)
        var settings = TranscriptionSettings(bpm: bpm, time: time.wrappedValue)
        // The beats are measured in the sound, and the microphone may not have heard a piano with a cable
        // (headphones): its take is written at the tempo that is set, until Follow the beat is turned on.
        settings.followsBeats = keys.isEmpty
        library.add(recording: id, duration: duration, settings: settings)
        guard !keys.isEmpty else { return onFinish(id) }
        // A piano was connected: its keys are the notes, kept before the take is written down.
        // No new take while they are written.
        starting = true
        Task {
            await library.saveKeys(keys, duration: duration, for: id)
            starting = false
            onFinish(id)
        }
    }

    /// Stops without keeping the take. Does nothing after `finish`.
    private func discard() {
        guard let id = take else { return }
        take = nil
        click.set(interval: nil)
        _ = piano.end(duration: recorder.stop())
        library.delete(id)
        onCancel()
    }

    /// The tempo of the last taps (up to four beats). A pause of two seconds starts over.
    private func tapTempo() {
        let now = Date()
        if let last = taps.last, now.timeIntervalSince(last) > 2 { taps = [] }
        taps = Array((taps + [now]).suffix(5))
        beatOrigin = now
        guard taps.count > 1 else { return }
        let beat = now.timeIntervalSince(taps[0]) / Double(taps.count - 1)
        // A tap is a beat of the metre; the tempo counts quarter notes.
        let tapped = (240 / (beat * Double(beatUnit))).rounded()
        bpm = Piece.clampedBPM(tapped)
    }
}

extension TimeSignature {
    /// Seconds from one beat of the metre to the next, at `bpm` quarter notes per minute.
    func beatDuration(bpm: Double) -> TimeInterval {
        240 / (bpm * Double(beatUnit))
    }
}

extension TimeInterval {
    /// "1:07"
    var clockText: String {
        let seconds = Int(max(self, 0))
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}

/// The recording screen without the recorder: what it shows comes in as values.
private struct RecordingLayout: View {
    let isRecording: Bool
    let startedAt: Date?
    let elapsed: TimeInterval
    let levels: [Float]
    let headphones: Bool
    /// The name of a piano connected with a cable.
    var piano: String?
    let beatOrigin: Date
    @Binding var bpm: Double
    @Binding var time: TimeSignature
    @Binding var clicks: Bool
    let onTap: () -> Void
    let onStart: () -> Void
    let onStop: () -> Void
    let onCancel: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass

    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        Group {
            if height == .compact {
                // A phone on its side: the clock to the left, the metronome and the button to the right.
                HStack(spacing: Spacing.s24) {
                    VStack(spacing: 0) {
                        status
                        timer.padding(.top, 6)
                        input.padding(.top, Spacing.s16)
                        pianoNote
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: Spacing.s16) {
                        metronome
                        recordButton
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Spacing.cardMargin)
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        status.padding(.top, 50)
                        timer.padding(.top, 10)
                        waveform.padding(.top, Spacing.s32)
                        input
                            .padding(.top, Spacing.s16)
                            .padding(.horizontal, Spacing.textMargin)
                        pianoNote.padding(.horizontal, Spacing.textMargin)
                        metronome
                            .padding(.top, Spacing.s32)
                            .padding(.horizontal, Spacing.cardMargin)
                    }
                    .padding(.bottom, Spacing.s24)
                    .centredColumn()
                }
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    recordButton.padding(.bottom, 10)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                GlassButton("Cancel", weight: .medium, action: onCancel)
                Spacer()
            }
            .padding(.horizontal, sizeClass == .regular ? Spacing.regularChromeMargin : Spacing.cardMargin)
            .padding(.top, 2)
        }
        .background(.snow)
    }

    private var recordButton: some View {
        RecordButton(isRecording: isRecording, action: isRecording ? onStop : onStart)
    }

    private var status: some View {
        HStack(spacing: Spacing.s8) {
            Circle().fill(isRecording ? .lingon : .mist).frame(width: 8, height: 8)
            if isRecording { Eyebrow("Recording", color: .lingon) } else { Eyebrow("Ready") }
        }
    }

    /// Says that a piano is connected with a cable.
    @ViewBuilder private var pianoNote: some View {
        if let piano {
            Label("\(piano) connected: the notes come from its keys", systemImage: "pianokeys")
                .textStyle(.footnote)
                .foregroundStyle(.fjord)
                .multilineTextAlignment(.center)
                .padding(.top, Spacing.s12)
        }
    }

    private var metronome: some View {
        MetronomeCard(headphones: headphones, beatOrigin: beatOrigin, bpm: $bpm, time: $time, clicks: $clicks, onTap: onTap)
            .equatable()
    }

    // MARK: Timer

    private var timer: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: startedAt == nil)) { context in
            let seconds = startedAt.map { max(context.date.timeIntervalSince($0), 0) } ?? elapsed
            let tenths = Text(".\(Int(seconds * 10) % 10)")
                .font(.system(size: 44, weight: TextStyle.timer.weight).monospacedDigit())
                .tracking(-0.02 * 44)
                .foregroundStyle(.stone)
            Text("\(Text(seconds.clockText))\(tenths)")
                .textStyle(.timer)
                .foregroundStyle(.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, Spacing.textMargin)
                .accessibilityLabel("Recorded")
                .accessibilityValue(Duration.seconds(Int(seconds)).formatted(.units(width: .wide)))
        }
    }

    // MARK: Sound

    /// The last seconds of input, moving left from a Lingon line.
    private var waveform: some View {
        ZStack(alignment: .trailing) {
            WaveformView(levels: levels, color: .ink, fit: .tail, step: 5, barWidth: 2.5)
                .frame(height: 120)
                .padding(.trailing, 56)
            Capsule().fill(.lingon).frame(width: 1.5, height: 140).padding(.trailing, 55)
        }
        .frame(height: 140)
        .accessibilityHidden(true)
    }

    /// The level now, the loudest of the last two seconds as a tick, and what to make of it.
    private var input: some View {
        let level = CGFloat(levels.last ?? 0)
        let peak = CGFloat(levels.suffix(20).max() ?? 0)
        let verdict: (text: LocalizedStringKey, color: Color) = peak < 0.3 ? ("Quiet", .stone) : peak > 0.9 ? ("Loud", .ink) : ("Good", .fjord)
        return HStack(spacing: Spacing.s8) {
            Eyebrow("Input")
            Capsule().fill(.mist).frame(height: 4)
                .overlay {
                    GeometryReader { geometry in
                        Capsule().fill(.ink).frame(width: geometry.size.width * level)
                        Rectangle().fill(.slate)
                            .frame(width: 1.5, height: 10)
                            .offset(x: geometry.size.width * peak, y: -3)
                    }
                }
            Eyebrow(verdict.text, color: verdict.color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Input level")
        .accessibilityValue(verdict.text)
    }
}

/// The metronome card. A view of its own, and equatable: the layout around it is drawn again for every
/// level reading, and a menu that is rebuilt twenty times a second does not take a choice.
private struct MetronomeCard: View, Equatable {
    let headphones: Bool
    let beatOrigin: Date
    @Binding var bpm: Double
    @Binding var time: TimeSignature
    @Binding var clicks: Bool
    let onTap: () -> Void

    static func == (a: MetronomeCard, b: MetronomeCard) -> Bool {
        a.headphones == b.headphones && a.beatOrigin == b.beatOrigin && a.bpm == b.bpm && a.time == b.time
            && a.clicks == b.clicks
    }

    var body: some View {
        Card {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 10) {
                        beatDots.frame(height: 14)
                        Text(clicks && headphones ? "Metronome" : "Silent metronome")
                            .textStyle(.footnote)
                            .foregroundStyle(.stone)
                    }
                    Spacer()
                    TempoStepper(bpm: $bpm, large: true)
                }
                Rectangle().fill(.ink.opacity(0.12)).frame(height: 0.5)
                    .padding(.top, 14)
                    .padding(.bottom, Spacing.s12)
                HStack(spacing: Spacing.s8) {
                    PillButton(pill: Pill("Tap tempo", foreground: .ink, background: .fog), action: onTap)
                    Menu {
                        Picker("Time", selection: $time) {
                            ForEach(TimeSignature.choices, id: \.self) { Text($0.name) }
                        }
                    } label: {
                        Pill(verbatim: time.name, foreground: .ink, background: .fog)
                            .frame(minWidth: Size.touchTarget, minHeight: Size.touchTarget)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Time, \(time.name)")
                    Spacer(minLength: 0)
                    // The switch is drawn small; its label and the 44 pt row around both take the touch too.
                    HStack(spacing: Spacing.s8) {
                        Text("Headphone click")
                            .textStyle(.footnote)
                            .foregroundStyle(.stone)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityHidden(true)
                        Toggle("Headphone click", isOn: $clicks)
                            .labelsHidden()
                            .tint(.fjord)
                            .scaleEffect(0.8)
                            .padding(.trailing, -5)
                            .disabled(!headphones)
                            .accessibilityHint(headphones ? "" : "Connect headphones to hear the metronome")
                    }
                    .frame(minHeight: Size.touchTarget)
                    .contentShape(.rect)
                    .onTapGesture { if headphones { clicks.toggle() } }
                }
                // The pills look 30 pt high and take touches over 44.
                .padding(.vertical, -7)
            }
            .padding(Spacing.s16)
        }
    }

    /// One dot for each beat of the bar; the beat that sounds now is Fjord.
    private var beatDots: some View {
        let beat = time.beatDuration(bpm: bpm)
        return TimelineView(.periodic(from: beatOrigin, by: beat)) { context in
            let count = Int((context.date.timeIntervalSince(beatOrigin) / beat).rounded())
            let current = ((count % time.beats) + time.beats) % time.beats
            // Smaller dots when the bar has many beats, so that twelve fit beside the tempo.
            let size: CGFloat = time.beats > 6 ? 8 : 14
            HStack(spacing: time.beats > 6 ? Spacing.s4 : Spacing.s8) {
                ForEach(0..<time.beats, id: \.self) { index in
                    Circle()
                        .fill(index == current ? .fjord : .mist)
                        .frame(width: size, height: size)
                        .background {
                            if index == current { Circle().fill(.fjordWash).padding(-size / 3) }
                        }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview("Recording") {
    @Previewable @State var bpm = 72.0
    @Previewable @State var time = TimeSignature(beats: 4, beatUnit: 4)
    @Previewable @State var clicks = false
    let levels: [Float] = (0..<240).map { i in
        let x = Double(i)
        return Float(0.25 + 0.75 * abs(sin(x * 0.31) * sin(x * 0.083 + 1)))
    }
    RecordingLayout(
        isRecording: true,
        startedAt: Date().addingTimeInterval(-67.4), elapsed: 67.4, levels: levels, headphones: false, beatOrigin: Date(),
        bpm: $bpm, time: $time, clicks: $clicks, onTap: {}, onStart: {}, onStop: {}, onCancel: {})
}

#Preview("Recording, asking for the microphone") {
    RecordingView(onFinish: { _ in }, onCancel: {})
        .environment(Library(folder: .temporaryDirectory.appending(path: "preview-recording")))
}
