import Foundation
import CoreMIDI

enum MIDILearnTarget: String, CaseIterable, Identifiable, Codable {
    case masterVolume = "Master Volume"
    case masterPitch = "Master Pitch"
    case bpm = "Tempo (BPM)"
    case globalSwing = "Global Swing"
    case channelVolume = "Selected Channel Vol"
    case channelPan = "Selected Channel Pan"
    case mixerVolume = "Selected Track Fader"
    case openSynthCutoff = "Open Synth Cutoff"

    var id: String { rawValue }
}

struct MIDIMapping: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var cc: UInt8
    var channel: UInt8
    var target: MIDILearnTarget
}

/// Real-time macOS CoreMIDI Input Manager with auto-discovery and MIDI Learn CC routing.
@MainActor
final class CoreMIDIManager: ObservableObject {
    @Published var connectedDevices: [String] = []
    @Published var lastEventSummary: String = "No MIDI input yet"
    @Published var isLearning: Bool = false
    @Published var learnTarget: MIDILearnTarget = .masterVolume
    @Published var mappings: [MIDIMapping] = []

    var onNoteOn: ((UInt8, Float) -> Void)?
    var onNoteOff: ((UInt8) -> Void)?
    var onApplyTarget: ((MIDILearnTarget, Float) -> Void)?

    private var midiClient = MIDIClientRef()
    private var inputPort = MIDIPortRef()
    private var isStarted = false

    init() {
        setupCoreMIDI()
    }

    deinit {
        if inputPort != 0 { MIDIPortDispose(inputPort) }
        if midiClient != 0 { MIDIClientDispose(midiClient) }
    }

    func setupCoreMIDI() {
        guard !isStarted else { return }
        let clientStatus = MIDIClientCreateWithBlock("OpenRoomMIDI" as CFString, &midiClient) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDevices()
            }
        }
        guard clientStatus == noErr else {
            lastEventSummary = "CoreMIDI init failed (\(clientStatus))"
            return
        }

        let portStatus = MIDIInputPortCreateWithProtocol(
            midiClient,
            "OpenRoomInput" as CFString,
            ._1_0,
            &inputPort
        ) { [weak self] eventListPtr, _ in
            self?.handleEventList(eventListPtr)
        }
        guard portStatus == noErr else {
            lastEventSummary = "CoreMIDI input port error (\(portStatus))"
            return
        }

        isStarted = true
        refreshDevices()
    }

    func refreshDevices() {
        let count = MIDIGetNumberOfSources()
        var names: [String] = []
        for i in 0..<count {
            let src = MIDIGetSource(i)
            MIDIPortConnectSource(inputPort, src, nil)
            var cfName: Unmanaged<CFString>?
            if MIDIObjectGetStringProperty(src, kMIDIPropertyDisplayName, &cfName) == noErr,
               let str = cfName?.takeRetainedValue() as String? {
                names.append(str)
            } else {
                names.append("MIDI Source \(i + 1)")
            }
        }
        connectedDevices = names
    }

    func removeMapping(_ id: UUID) {
        mappings.removeAll { $0.id == id }
    }

    nonisolated private func handleEventList(_ listPtr: UnsafePointer<MIDIEventList>) {
        var packet = listPtr.pointee.packet
        for _ in 0..<listPtr.pointee.numPackets {
            let wordCount = Int(packet.wordCount)
            withUnsafePointer(to: packet.words) { wordsPtr in
                wordsPtr.withMemoryRebound(to: UInt32.self, capacity: max(1, wordCount)) { buf in
                    for wIdx in 0..<wordCount {
                        let word = buf[wIdx]
                        let msgType = (word >> 28) & 0xF
                        if msgType == 0x2 { // MIDI 1.0 Channel Voice Message
                            let status = UInt8((word >> 16) & 0xFF)
                            let data1 = UInt8((word >> 8) & 0x7F)
                            let data2 = UInt8(word & 0x7F)
                            let cmd = status & 0xF0
                            let ch = status & 0x0F
                            Task { @MainActor in
                                self.dispatchMIDI(cmd: cmd, channel: ch, data1: data1, data2: data2)
                            }
                        }
                    }
                }
            }
            packet = MIDIEventPacketNext(&packet).pointee
        }
    }

    private func dispatchMIDI(cmd: UInt8, channel: UInt8, data1: UInt8, data2: UInt8) {
        switch cmd {
        case 0x90: // Note On (vel 0 = Note Off)
            if data2 > 0 {
                let vel = Float(data2) / 127.0
                lastEventSummary = "Note On \(midiNoteName(data1)) vel \(data2) (Ch \(channel + 1))"
                onNoteOn?(data1, vel)
            } else {
                onNoteOff?(data1)
            }
        case 0x80: // Note Off
            lastEventSummary = "Note Off \(midiNoteName(data1)) (Ch \(channel + 1))"
            onNoteOff?(data1)
        case 0xB0: // Control Change (CC)
            let norm = Float(data2) / 127.0
            lastEventSummary = "CC #\(data1) = \(data2) (Ch \(channel + 1))"
            if isLearning {
                mappings.removeAll { $0.cc == data1 && $0.channel == channel }
                mappings.append(MIDIMapping(cc: data1, channel: channel, target: learnTarget))
                isLearning = false
                lastEventSummary = "Learned CC #\(data1) -> \(learnTarget.rawValue)"
            }
            for m in mappings where m.cc == data1 {
                onApplyTarget?(m.target, norm)
            }
        default:
            break
        }
    }
}
