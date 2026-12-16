import SwiftUI
import OpenRoomDSP

enum PlaylistTool: String, CaseIterable, Identifiable {
    case draw = "Draw"
    case paint = "Paint"
    case delete = "Delete"
    case mute = "Mute"
    case slip = "Slip"
    case slice = "Slice"
    case select = "Select"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .draw: return "pencil"
        case .paint: return "paintbrush.fill"
        case .delete: return "eraser.fill"
        case .mute: return "speaker.slash.fill"
        case .slip: return "arrow.left.and.right"
        case .slice: return "scissors"
        case .select: return "rectangle.dashed"
        }
    }
}

enum PlaylistTrackMode: String, CaseIterable, Identifiable {
    case free = "Free"
    case instrument = "Instrument"
    case audio = "Audio"

    var id: String { rawValue }
}

enum TimeStretchMode: String, CaseIterable, Identifiable {
    case resample = "Resample"
    case stretch = "Stretch (Pitch-Keep)"
    case proTransient = "Pro Transient"

    var id: String { rawValue }
}

enum AutomationCurveOption: Int32, CaseIterable, Identifiable {
    case singleCurve = 0
    case doubleCurve = 1
    case hold = 2
    case stairs = 3
    case smoothStairs = 4
    case pulse = 5
    case wave = 6
    case halfSine = 7

    var id: Int32 { rawValue }
    var title: String {
        switch self {
        case .singleCurve: return "Single Curve"
        case .doubleCurve: return "Double Curve"
        case .hold: return "Hold"
        case .stairs: return "Stairs"
        case .smoothStairs: return "Smooth Stairs"
        case .pulse: return "Pulse"
        case .wave: return "Wave"
        case .halfSine: return "Half Sine"
        }
    }
}

enum AutomationTargetOption: Int32, CaseIterable, Identifiable {
    case masterVolume = 0
    case masterPitch = 1
    case tempoBPM = 2
    case channelFilter = 3

    var id: Int32 { rawValue }
    var title: String {
        switch self {
        case .masterVolume: return "Master Volume"
        case .masterPitch: return "Master Pitch"
        case .tempoBPM: return "Tempo (BPM)"
        case .channelFilter: return "Filter Cutoff"
        }
    }
}

enum PickerCategory: String, CaseIterable, Identifiable {
    case all = "All"
    case patterns = "Pat"
    case audio = "Aud"
    case automation = "Auto"

    var id: String { rawValue }
}

struct PlaylistTrackModel: Identifiable {
    let id = UUID()
    var index: Int // 0-based track lane index
    var name: String
    var color: Color
    var muted: Bool = false
    var soloed: Bool = false
    var lockedToContent: Bool = false
    var mode: PlaylistTrackMode = .free
}

struct AutomationPointModel: Identifiable, Equatable {
    let id: UUID
    var beatOffset: Double // Relative to clip start [0..duration]
    var value: Float       // Normalized [0..1]
    var tension: Float     // [-1..1]
    var curveMode: AutomationCurveOption

    init(
        id: UUID = UUID(),
        beatOffset: Double,
        value: Float,
        tension: Float = 0.0,
        curveMode: AutomationCurveOption = .singleCurve
    ) {
        self.id = id
        self.beatOffset = max(0, beatOffset)
        self.value = min(max(value, 0), 1)
        self.tension = min(max(tension, -1), 1)
        self.curveMode = curveMode
    }
}

enum PlaylistClipKind: Equatable {
    case pattern(patternID: Int)
    case audio(filePath: String)
    case automation(target: AutomationTargetOption)
}

struct PlaylistClipModel: Identifiable, Equatable {
    let id: UUID
    var trackIndex: Int
    var startBeat: Double
    var durationBeats: Double
    var offsetBeats: Double // Slip offset inside clip bounds
    var title: String
    var color: Color
    var muted: Bool
    var kind: PlaylistClipKind

    // Audio Clip properties
    var fadeInBeats: Double
    var fadeOutBeats: Double
    var gain: Float
    var playbackRate: Float
    var stretchMode: TimeStretchMode
    var reverse: Bool
    var normalize: Bool
    var waveformPeaks: [Float]

    // Automation Clip properties
    var autoMinRange: Float
    var autoMaxRange: Float
    var autoPoints: [AutomationPointModel]

    init(
        id: UUID = UUID(),
        trackIndex: Int,
        startBeat: Double,
        durationBeats: Double,
        offsetBeats: Double = 0.0,
        title: String,
        color: Color,
        muted: Bool = false,
        kind: PlaylistClipKind,
        fadeInBeats: Double = 0.0,
        fadeOutBeats: Double = 0.0,
        gain: Float = 1.0,
        playbackRate: Float = 1.0,
        stretchMode: TimeStretchMode = .stretch,
        reverse: Bool = false,
        normalize: Bool = false,
        waveformPeaks: [Float] = [],
        autoMinRange: Float = 0.0,
        autoMaxRange: Float = 1.0,
        autoPoints: [AutomationPointModel] = []
    ) {
        self.id = id
        self.trackIndex = max(0, trackIndex)
        self.startBeat = max(0, startBeat)
        self.durationBeats = max(0.125, durationBeats)
        self.offsetBeats = max(0, offsetBeats)
        self.title = title
        self.color = color
        self.muted = muted
        self.kind = kind
        self.fadeInBeats = max(0, fadeInBeats)
        self.fadeOutBeats = max(0, fadeOutBeats)
        self.gain = min(max(gain, 0), 2.0)
        self.playbackRate = min(max(playbackRate, 0.25), 4.0)
        self.stretchMode = stretchMode
        self.reverse = reverse
        self.normalize = normalize
        self.waveformPeaks = waveformPeaks
        self.autoMinRange = autoMinRange
        self.autoMaxRange = autoMaxRange
        self.autoPoints = autoPoints
    }

    var endBeat: Double { startBeat + durationBeats }

    /// Evaluates normalized [0..1] curve value for UI canvas rendering (mirrors C++ PlaylistEngine).
    func evaluateCurve(atRelBeat rel: Double) -> Float {
        let pts = autoPoints.sorted { $0.beatOffset < $1.beatOffset }
        guard !pts.isEmpty else { return 0.5 }
        if pts.count == 1 || rel <= pts[0].beatOffset { return pts[0].value }
        if rel >= pts[pts.count - 1].beatOffset { return pts[pts.count - 1].value }

        var seg = 0
        for i in 0..<(pts.count - 1) {
            if rel >= pts[i].beatOffset && rel <= pts[i + 1].beatOffset {
                seg = i
                break
            }
        }
        let p0 = pts[seg]
        let p1 = pts[seg + 1]
        let span = max(1e-6, p1.beatOffset - p0.beatOffset)
        let t = min(max((rel - p0.beatOffset) / span, 0), 1)
        let shaped: Double
        switch p0.curveMode {
        case .singleCurve:
            shaped = pow(t, pow(2.0, Double(p0.tension) * 2.2))
        case .doubleCurve:
            shaped = t * t * (3.0 - 2.0 * t)
        case .hold:
            return p0.value
        case .stairs:
            shaped = floor(t * 4.0) / 4.0
        case .smoothStairs:
            let s = t * 4.0
            let idx = floor(s)
            let frac = s - idx
            shaped = (idx + frac * frac * (3.0 - 2.0 * frac)) / 4.0
        case .pulse:
            return (t * 4.0).truncatingRemainder(dividingBy: 1.0) < 0.5 ? p1.value : p0.value
        case .wave:
            shaped = 0.5 - 0.5 * cos(t * .pi * 4.0)
        case .halfSine:
            shaped = sin(t * .pi * 0.5)
        }
        return Float(Double(p0.value) + Double(p1.value - p0.value) * shaped)
    }
}

struct TimeMarkerModel: Identifiable, Equatable {
    let id = UUID()
    var beat: Double
    var name: String
    var color: Color
}
