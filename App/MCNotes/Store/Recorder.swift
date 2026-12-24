import AVFoundation
import Observation
import UIKit

/// Records the microphone into a file and reports the clock and the input level.
@MainActor
@Observable
final class Recorder {
    enum Failure: LocalizedError {
        case noPermission, couldNotStart

        var errorDescription: String? {
            switch self {
            case .noPermission: String(localized: "Microphone access is off. Turn it on in Settings > MCNotes.")
            case .couldNotStart: String(localized: "Recording could not start.")
            }
        }
    }

    /// Recording keeps the screen awake: a locked device suspends the app and cuts the take off.
    private(set) var isRecording = false {
        didSet { UIApplication.shared.isIdleTimerDisabled = isRecording }
    }
    /// Seconds recorded. Stays after `stop()`.
    private(set) var elapsed: TimeInterval = 0
    /// When the current recording started, for a clock that runs between level samples.
    private(set) var startedAt: Date?
    /// Input level 0...1, one value for each tenth of a second of the take.
    private(set) var levels: [Float] = []
    private(set) var headphonesConnected = AudioSetup.headphonesConnected

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var route: Task<Void, Never>?

    static var permission: AVAudioApplication.recordPermission { AVAudioApplication.shared.recordPermission }

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    init() {
        route = Task { [weak self] in
            let changes = NotificationCenter.default
                .notifications(named: AVAudioSession.routeChangeNotification).map { _ in () }
            for await _ in changes {
                self?.headphonesConnected = AudioSetup.headphonesConnected
            }
        }
    }

    isolated deinit {
        route?.cancel()
        stop()
    }

    /// Starts recording into `url`. Does nothing while a recording runs.
    /// Throws when microphone access has not been given; ask with `requestPermission()` first.
    func start(to url: URL) async throws {
        guard !isRecording else { return }
        guard Self.permission == .granted else { throw Failure.noPermission }
        try AudioSetup.activate()
        let recorder: AVAudioRecorder
        do {
            recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128_000,
            ])
            recorder.isMeteringEnabled = true
            guard recorder.record() else { throw Failure.couldNotStart }
        } catch {
            AudioSetup.deactivate()
            throw error
        }
        self.recorder = recorder
        headphonesConnected = AudioSetup.headphonesConnected
        levels = []
        elapsed = 0
        startedAt = Date()
        isRecording = true
        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                self.sample()
            }
        }
    }

    /// Stops and closes the file. Returns the seconds recorded.
    @discardableResult
    func stop() -> TimeInterval {
        meter?.cancel()
        meter = nil
        guard let recorder else { return elapsed }
        if recorder.isRecording { elapsed = recorder.currentTime }
        recorder.stop()
        self.recorder = nil
        AudioSetup.deactivate()
        startedAt = nil
        isRecording = false
        return elapsed
    }

    private func sample() {
        // The system stops the recorder when something else takes the microphone, such as a call.
        guard let recorder, recorder.isRecording else {
            stop()
            return
        }
        recorder.updateMeters()
        elapsed = recorder.currentTime
        levels.append(Self.level(decibels: recorder.averagePower(forChannel: 0)))
    }

    /// -50 dB and below is 0, full scale is 1.
    private static func level(decibels: Float) -> Float {
        min(max((decibels + 50) / 50, 0), 1)
    }
}
