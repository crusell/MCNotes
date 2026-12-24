import CoreMIDI
import MCNotesCore
import Observation
import os

/// Listens to a piano that is connected with a cable (USB MIDI): its keys give the notes exactly,
/// so the recording does not have to be listened to. Any MIDI source counts as the piano.
@MainActor
@Observable
final class PianoInput {
    /// The name of the connected piano. Nil when there is none.
    private(set) var name: String?

    /// The keys of the take that is running, and when it started (host time).
    private struct Take {
        var start: UInt64
        var events: [KeyEvent] = []
    }

    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var port = MIDIPortRef()
    @ObservationIgnored private var sources: Set<MIDIEndpointRef> = []
    @ObservationIgnored private let take = OSAllocatedUnfairLock<Take?>(initialState: nil)
    #if DEBUG
    @ObservationIgnored private var demo: Task<Void, Never>?
    #endif

    init() {
        MIDIClientCreateWithBlock("MCNotes" as CFString, &client) { [weak self] _ in
            // Something was plugged in or taken out.
            Task { @MainActor in self?.connect() }
        }
        let take = take
        MIDIInputPortCreateWithProtocol(client, "Keys" as CFString, ._1_0, &port) { list, _ in
            // On Core MIDI's own thread.
            Self.receive(list, into: take)
        }
        connect()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-pianoDemo") { playDemo() }
        #endif
    }

    isolated deinit {
        #if DEBUG
        demo?.cancel()
        #endif
        MIDIClientDispose(client)
    }

    /// The take starts now: the keys are kept from here.
    func begin() {
        take.withLock { $0 = Take(start: mach_absolute_time()) }
    }

    /// The take is over. Returns the notes that were played on the keys; none without a piano.
    func end(duration: Double) -> [Note] {
        let events = take.withLock { take in
            defer { take = nil }
            return take?.events ?? []
        }
        return KeyNotes.notes(events, end: duration)
    }

    private func connect() {
        var found: Set<MIDIEndpointRef> = []
        var first: String?
        for index in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(index)
            var offline: Int32 = 0
            MIDIObjectGetIntegerProperty(source, kMIDIPropertyOffline, &offline)
            // The network session is always there, with or without a piano.
            guard source != 0, offline == 0, !Self.isNetwork(source) else { continue }
            if !sources.contains(source) { MIDIPortConnectSource(port, source, nil) }
            found.insert(source)
            if first == nil {
                var value: Unmanaged<CFString>?
                MIDIObjectGetStringProperty(source, kMIDIPropertyDisplayName, &value)
                first = value?.takeRetainedValue() as String? ?? String(localized: "Piano")
            }
        }
        sources = found
        name = first
    }

    private static func isNetwork(_ source: MIDIEndpointRef) -> Bool {
        var entity = MIDIEntityRef(), device = MIDIDeviceRef()
        guard MIDIEndpointGetEntity(source, &entity) == noErr, MIDIEntityGetDevice(entity, &device) == noErr else { return false }
        var owner: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(device, kMIDIPropertyDriverOwner, &owner)
        return (owner?.takeRetainedValue() as String?) == "com.apple.AppleMIDIRTPDriver"
    }

    /// Keeps the keys of a list of MIDI messages, when a take is running.
    private nonisolated static func receive(_ list: UnsafePointer<MIDIEventList>, into take: OSAllocatedUnfairLock<Take?>) {
        let now = mach_absolute_time()
        take.withLock { take in
            guard take != nil else { return }
            for packet in list.unsafeSequence() {
                let stamp = packet.pointee.timeStamp
                let time = seconds(from: take!.start, to: stamp == 0 ? now : stamp)
                take!.events += KeyNotes.events(words: Array(packet.words()), time: time)
            }
        }
    }

    private nonisolated static let timebase: mach_timebase_info_data_t = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return base
    }()

    private nonisolated static func seconds(from start: UInt64, to stamp: UInt64) -> Double {
        (Double(stamp) - Double(start)) * Double(timebase.numer) / Double(timebase.denom) / 1e9
    }

    #if DEBUG
    /// For the simulator, which has no piano and allows no MIDI source of the app's own: messages of a
    /// scale, again and again, handed to the code that receives the piano's.
    private func playDemo() {
        name = "Demo piano"
        let take = take
        demo = Task {
            func send(_ word: UInt32) {
                var list = MIDIEventList()
                let packet = MIDIEventListInit(&list, ._1_0)
                _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, [word])
                Self.receive(&list, into: take)
            }
            while !Task.isCancelled {
                for pitch: UInt32 in [60, 62, 64, 65, 67, 69, 71, 72] {
                    send(0x2090_0050 | pitch << 8)
                    try? await Task.sleep(for: .milliseconds(450))
                    send(0x2080_0000 | pitch << 8)
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }
    }
    #endif
}
