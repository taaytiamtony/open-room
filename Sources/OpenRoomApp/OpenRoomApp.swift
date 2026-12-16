import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var keyDownMonitor: Any?
    var keyUpMonitor: Any?
    weak var engineBridge: AudioEngineBridge?

    // Standard FL Studio two-row Typing Keyboard to Piano mapping
    private let keyToMidi: [String: UInt8] = [
        // Lower row: C3 .. B3
        "z": 48, "s": 49, "x": 50, "d": 51, "c": 52, "v": 53,
        "g": 54, "b": 55, "h": 56, "n": 57, "j": 58, "m": 59,
        // Upper row: C4 .. E5
        "q": 60, "2": 61, "w": 62, "3": 63, "e": 64, "r": 65,
        "5": 66, "t": 67, "6": 68, "y": 69, "7": 70, "u": 71,
        "i": 72, "9": 73, "o": 74, "0": 75, "p": 76
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.main.async {
            if let window = NSApp.windows.first {
                window.title = "Open Room"
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.isOpaque = true
                window.backgroundColor = NSColor(red: 0.145, green: 0.176, blue: 0.204, alpha: 1.0)
                window.styleMask.insert(.fullSizeContentView)
                window.appearance = NSAppearance(named: .darkAqua)
                window.setContentSize(NSSize(width: 1420, height: 860))
                window.center()
            }
        }

        installKeyboardMonitors()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func installKeyboardMonitors() {
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let engine = self.engineBridge else { return event }

            // Ignore keyboard shortcuts if the user is actively typing in a text field (e.g. Browser search or BPM input)
            if let firstResponder = NSApp.keyWindow?.firstResponder, firstResponder is NSTextView {
                if event.keyCode == 53 { // Escape exits text field
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    return nil
                }
                return event
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // Function keys & Transport shortcuts
            switch event.keyCode {
            case 49: // Space -> Play/Pause
                if !event.isARepeat {
                    engine.togglePlay()
                }
                return nil
            case 53: // Escape -> close floating studio windows / panic all notes off
                if engine.showExportAudio {
                    engine.showExportAudio = false
                } else if engine.showPluginManager {
                    engine.showPluginManager = false
                } else if engine.showMIDISettings {
                    engine.showMIDISettings = false
                } else if engine.showEdison {
                    engine.showEdison = false
                } else if engine.showAnalyzers {
                    engine.showAnalyzers = false
                } else if engine.openFXEditor != nil {
                    engine.openFXEditor = nil
                } else if engine.openInstrumentChannelID != nil {
                    engine.openInstrumentChannelID = nil
                } else if engine.showPluginPicker {
                    engine.showPluginPicker = false
                } else {
                    engine.allNotesOff()
                }
                return nil
            case 96: // F5 -> Playlist
                engine.toggleWindow(.playlist)
                return nil
            case 97: // F6 -> Channel Rack
                engine.toggleWindow(.channelRack)
                return nil
            case 98: // F7 -> Piano Roll
                engine.toggleWindow(.pianoRoll)
                return nil
            case 100: // F8 or Alt+F8 -> Plugin Picker / Browser
                if flags.contains(.option) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        engine.showBrowser.toggle()
                    }
                } else {
                    engine.showPluginPicker.toggle()
                }
                return nil
            case 101: // F9 -> Mixer
                engine.toggleWindow(.mixer)
                return nil
            case 51, 117: // Delete / Forward Delete -> remove selected Piano Roll notes
                if !engine.selectedNoteIDs.isEmpty {
                    engine.deleteSelectedNotes()
                    return nil
                }
            default:
                break
            }

            // Piano Roll Tool Shortcuts (Alt+U/S/A/R/Q, Cmd+L, Cmd+Z)
            if let ch = event.charactersIgnoringModifiers?.lowercased() {
                if flags == .option {
                    switch ch {
                    case "u": engine.applyPianoChopper(); return nil
                    case "s": engine.applyPianoStrum(); return nil
                    case "a": engine.applyPianoArpeggiator(); return nil
                    case "r": engine.applyPianoRandomize(); return nil
                    case "q": engine.applyPianoQuantize(); return nil
                    default: break
                    }
                } else if flags == .command {
                    switch ch {
                    case "l": engine.applyPianoLegato(); return nil
                    case "z": engine.undoPianoEdit(); return nil
                    default: break
                    }
                } else if flags == [.command, .shift], ch == "z" {
                    engine.redoPianoEdit()
                    return nil
                }
            }

            // Typing Keyboard to Piano
            if engine.typingKeyboardEnabled && flags.isEmpty,
               let chars = event.charactersIgnoringModifiers?.lowercased(),
               let midi = self.keyToMidi[chars] {
                if !event.isARepeat {
                    let shifted = Int(midi) + engine.keyboardOctaveOffset * 12
                    if shifted >= 24 && shifted <= 108 {
                        engine.noteOn(UInt8(shifted), velocity: 0.85)
                    }
                }
                return nil
            }

            return event
        }

        keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
            guard let self, let engine = self.engineBridge else { return event }
            if engine.typingKeyboardEnabled,
               let chars = event.charactersIgnoringModifiers?.lowercased(),
               let midi = self.keyToMidi[chars] {
                let shifted = Int(midi) + engine.keyboardOctaveOffset * 12
                if shifted >= 24 && shifted <= 108 {
                    engine.noteOff(UInt8(shifted))
                }
                return nil
            }
            return event
        }
    }
}

@main
struct OpenRoomApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var engine = AudioEngineBridge()

    var body: some Scene {
        WindowGroup("Open Room") {
            MainWorkspaceView(engine: engine)
                .onAppear {
                    appDelegate.engineBridge = engine
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Pattern") {
                    engine.addPattern()
                }
                .keyboardShortcut("n", modifiers: [.command])
                Divider()
                Button("Open Project (.orp)...") {
                    engine.loadProjectInteractive()
                }
                .keyboardShortcut("o", modifiers: [.command])
                Button("Save Project") {
                    engine.saveProjectInteractive(saveAs: false)
                }
                .keyboardShortcut("s", modifiers: [.command])
                Button("Save Project As...") {
                    engine.saveProjectInteractive(saveAs: true)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                Button("Export Audio (WAV / FLAC / M4A)...") {
                    engine.showExportAudio = true
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandMenu("Transport") {
                Button(engine.isPlaying ? "Pause" : "Play") {
                    engine.togglePlay()
                }
                Button("Stop & Rewind") {
                    engine.stopTransport()
                }
                .keyboardShortcut(".", modifiers: [.command])
                Divider()
                Button("Toggle Metronome") {
                    engine.toggleMetronome()
                }
                .keyboardShortcut("m", modifiers: [.command])
                Button("Toggle Typing Keyboard to Piano") {
                    engine.typingKeyboardEnabled.toggle()
                }
                .keyboardShortcut("k", modifiers: [.command])
            }
            CommandMenu("View") {
                Button("Playlist (F5)") { engine.toggleWindow(.playlist) }
                Button("Channel Rack (F6)") { engine.toggleWindow(.channelRack) }
                Button("Piano Roll (F7)") { engine.toggleWindow(.pianoRoll) }
                Button("Plugin Picker (F8)") { engine.showPluginPicker.toggle() }
                Button("Mixer (F9)") { engine.toggleWindow(.mixer) }
                Divider()
                Button("Edison Audio Editor") {
                    engine.showEdison.toggle()
                }
                .keyboardShortcut("e", modifiers: [.command])
                Button("Studio Analyzers") {
                    engine.showAnalyzers.toggle()
                }
                Button("Plugin Manager (AU / VST3)") {
                    engine.showPluginManager.toggle()
                }
                Button("CoreMIDI & MIDI Learn") {
                    engine.showMIDISettings.toggle()
                }
                Divider()
                Button("Browser (⌥F8)") {
                    withAnimation { engine.showBrowser.toggle() }
                }
            }
        }
    }
}
