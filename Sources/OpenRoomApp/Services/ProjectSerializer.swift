import Foundation
import SwiftUI

/// Serializable `.orp` (Open Room Project) schema — stored inside ZIP+JSON archive or JSON file.
struct ORProjectDocument: Codable {
    var schemaVersion: Int = 1
    var savedAtISO: String
    var bpm: Double
    var timeSignatureRaw: String
    var globalSwing: Float
    var masterVolume: Float
    var masterPitch: Float
    var transportModeRaw: Int
    var selectedPatternID: Int
    var rackVisibleSteps: Int

    var patterns: [SavedPattern]
    var channels: [SavedChannel]
    var playlistClips: [SavedPlaylistClip]
    var playlistMarkers: [SavedMarker]
    var mixerTracks: [SavedMixerTrack]
    var midiMappings: [MIDIMapping]

    struct SavedPattern: Codable {
        var id: Int
        var name: String
    }

    struct SavedStep: Codable {
        var active: Bool
        var note: UInt8
        var velocity: Float
        var pan: Float
        var releaseScale: Float
        var modX: Float
        var finePitch: Float
        var shift: Float
    }

    struct SavedPianoNote: Codable {
        var startBeat: Double
        var durationBeats: Double
        var midiNote: UInt8
        var velocity: Float
        var pan: Float
        var releaseScale: Float
        var modX: Float
        var modY: Float
        var finePitchCents: Float
        var colorGroup: Int
        var isSlide: Bool
        var isPorta: Bool
        var muted: Bool
    }

    struct SavedChannel: Codable {
        var name: String
        var typeRaw: Int32
        var muted: Bool
        var soloed: Bool
        var volume: Float
        var pan: Float
        var mixerTrack: Int
        var stepLength: Int
        var cutGroup: Int
        var cutByGroup: Int
        var swingMix: Float
        var samplePath: String?
        var stepsByPattern: [Int: [SavedStep]]
        var pianoNotesByPattern: [Int: [SavedPianoNote]]
    }

    struct SavedPlaylistClip: Codable {
        var kindRaw: String
        var title: String
        var trackIndex: Int
        var startBeat: Double
        var durationBeats: Double
        var patternID: Int?
        var audioFilePath: String?
        var gain: Float
        var fadeInBeats: Double
        var fadeOutBeats: Double
        var playbackRate: Float
        var reverse: Bool
        var muted: Bool
    }

    struct SavedMarker: Codable {
        var name: String
        var beat: Double
    }

    struct SavedMixerTrack: Codable {
        var index: Int
        var name: String
        var volume: Float
        var pan: Float
        var stereoSep: Float
        var polarityInvert: Bool
        var swapLR: Bool
        var muted: Bool
        var soloed: Bool
        var routeToMaster: Bool
        var eqLowDB: Float
        var eqMidDB: Float
        var eqHighDB: Float
        var pdcMs: Float
    }
}

enum ProjectSerializer {
    static let backupDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("OpenRoom/Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    /// Saves project as `.orp` ZIP archive containing `project.json` (with direct JSON fallback).
    static func save(_ doc: ORProjectDocument, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let jsonData = try encoder.encode(doc)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("orp_save_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let jsonURL = tmpDir.appendingPathComponent("project.json")
        try jsonData.write(to: jsonURL)

        let tmpZip = tmpDir.appendingPathComponent("archive.zip")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = tmpDir
        proc.arguments = ["-q", "-j", tmpZip.path, jsonURL.path]
        try proc.run()
        proc.waitUntilExit()

        if proc.terminationStatus == 0, FileManager.default.fileExists(atPath: tmpZip.path) {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            try FileManager.default.moveItem(at: tmpZip, to: url)
        } else {
            // Fallback to raw JSON if zip unavailable
            try jsonData.write(to: url, options: .atomic)
        }
    }

    /// Loads `.orp` whether packaged as ZIP+JSON or plain JSON.
    static func load(from url: URL) throws -> ORProjectDocument {
        let raw = try Data(contentsOf: url)
        let decoder = JSONDecoder()

        // Check ZIP magic bytes ("PK")
        if raw.count >= 2 && raw[0] == 0x50 && raw[1] == 0x4B {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("orp_load_\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            proc.arguments = ["-qq", "-o", url.path, "project.json", "-d", tmpDir.path]
            try proc.run()
            proc.waitUntilExit()

            let jsonURL = tmpDir.appendingPathComponent("project.json")
            let jsonData = try Data(contentsOf: jsonURL)
            return try decoder.decode(ORProjectDocument.self, from: jsonData)
        }

        return try decoder.decode(ORProjectDocument.self, from: raw)
    }

    static func writeAutoBackup(_ doc: ORProjectDocument) -> URL? {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = backupDirectory.appendingPathComponent("AutoBackup_\(fmt.string(from: Date())).orp")
        do {
            try save(doc, to: url)
            // Keep last 10 backups
            let files = (try? FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: [.creationDateKey]))?
                .filter { $0.pathExtension == "orp" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent } ?? []
            if files.count > 10 {
                for old in files.dropFirst(10) {
                    try? FileManager.default.removeItem(at: old)
                }
            }
            return url
        } catch {
            return nil
        }
    }
}
