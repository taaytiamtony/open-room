import SwiftUI

enum TransportMode: Int, CaseIterable, Identifiable {
    case pattern = 0
    case song = 1

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .pattern: return "PAT"
        case .song: return "SONG"
        }
    }
}

enum MetronomeSoundOption: Int, CaseIterable, Identifiable {
    case tick = 0
    case woodblock = 1
    case beep = 2
    case rim = 3

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .tick: return "Hi-Tick (FL)"
        case .woodblock: return "Woodblock"
        case .beep: return "Studio Beep"
        case .rim: return "Rim Click"
        }
    }
}

enum TimeSignaturePreset: String, CaseIterable, Identifiable {
    case fourFour = "4/4"
    case threeFour = "3/4"
    case sixEight = "6/8"
    case fiveFour = "5/4"
    case sevenEight = "7/8"

    var id: String { rawValue }
    var numerator: Int32 {
        switch self {
        case .fourFour: return 4
        case .threeFour: return 3
        case .sixEight: return 6
        case .fiveFour: return 5
        case .sevenEight: return 7
        }
    }
    var denominator: Int32 {
        switch self {
        case .fourFour, .threeFour, .fiveFour: return 4
        case .sixEight, .sevenEight: return 8
        }
    }
}

enum StudioWindowID: String, CaseIterable, Identifiable {
    case playlist = "Playlist"
    case channelRack = "Channel Rack"
    case pianoRoll = "Piano Roll"
    case mixer = "Mixer"

    var id: String { rawValue }

    var shortcut: String {
        switch self {
        case .playlist: return "F5"
        case .channelRack: return "F6"
        case .pianoRoll: return "F7"
        case .mixer: return "F9"
        }
    }

    var accentColor: Color {
        switch self {
        case .playlist: return OpenRoomTheme.cyan
        case .channelRack: return OpenRoomTheme.amber
        case .pianoRoll: return OpenRoomTheme.emerald
        case .mixer: return OpenRoomTheme.violet
        }
    }

    var systemIcon: String {
        switch self {
        case .playlist: return "rectangle.split.3x1"
        case .channelRack: return "square.grid.4x3.fill"
        case .pianoRoll: return "pianokeys"
        case .mixer: return "slider.vertical.3"
        }
    }
}

struct PatternItem: Identifiable, Hashable {
    let id: Int
    var name: String
    var color: Color
}

enum WorkspaceLayoutMode: String, CaseIterable {
    case studioGrid = "Docked Grid"
    case floating = "Floating"
}
