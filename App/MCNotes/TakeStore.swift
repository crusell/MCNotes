import AVFoundation
import Observation
import UIKit

/// Recordings ("takes") are audio files in the app's Documents folder; this lists, records and deletes them.
@MainActor
@Observable
final class TakeStore {
    private(set) var takes: [URL] = []
    // Recording keeps the screen awake: a locked phone suspends the app and cuts the take off.
    private(set) var recordingStart: Date? {
        didSet { UIApplication.shared.isIdleTimerDisabled = isRecording }
    }
    var isRecording: Bool { recordingStart != nil }
    var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var isStarting = false  // a second tap while permission is being asked is ignored
    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    init() { reload() }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        takes = files.filter { $0.pathExtension == "m4a" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func toggleRecording() async {
        if isRecording {
            recorder?.stop()
            recorder = nil
            recordingStart = nil
            reload()
            return
        }
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        guard await AVAudioApplication.requestRecordPermission() else {
            errorMessage = "Microphone access is off. Turn it on in Settings > MCNotes."
            return
        }
        do {
            try AudioSession.activate()

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let url = folder.appendingPathComponent(formatter.string(from: Date())).appendingPathExtension("m4a")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128_000,
            ])
            guard recorder.record() else {
                errorMessage = "Recording could not start."
                return
            }
            self.recorder = recorder
            recordingStart = Date()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ take: URL) {
        try? FileManager.default.removeItem(at: take)
        reload()
    }
}
