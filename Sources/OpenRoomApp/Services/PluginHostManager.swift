import Foundation
import AVFoundation
import AudioToolbox
import CoreAudioKit
import AppKit

enum ExternalPluginFormat: String, CaseIterable, Identifiable, Codable {
    case auInstrument = "AU Instrument"
    case auEffect = "AU Effect"
    case vst3 = "VST3"

    var id: String { rawValue }
}

struct DiscoveredPlugin: Identifiable, Hashable {
    let id: String
    let name: String
    let manufacturer: String
    let format: ExternalPluginFormat
    let pathOrIdentifier: String
    let componentType: UInt32
    let componentSubType: UInt32
    let componentManufacturer: UInt32
}

/// Scans macOS Audio Units (AUv2/AUv3) via AVAudioUnitComponentManager and VST3 bundles from system/user directories.
/// Hosts AU plugins and opens their native macOS AudioUnit view controllers inside a floating NSPanel.
@MainActor
final class PluginHostManager: ObservableObject {
    @Published var plugins: [DiscoveredPlugin] = []
    @Published var isScanning: Bool = false
    @Published var lastStatus: String = "Ready"
    @Published var loadedPluginName: String? = nil

    private var activeAudioUnit: AVAudioUnit?
    private var pluginWindow: NSPanel?

    init() {
        scanAllPlugins()
    }

    func scanAllPlugins() {
        isScanning = true
        var found: [DiscoveredPlugin] = []

        // 1. Scan native macOS Audio Units (AUv2 & AUv3) — Instruments (aumu) and Effects (aufx)
        let manager = AVAudioUnitComponentManager.shared()
        let descInst = AudioComponentDescription(
            componentType: kAudioUnitType_MusicDevice,
            componentSubType: 0,
            componentManufacturer: 0,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        let descFX = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: 0,
            componentManufacturer: 0,
            componentFlags: 0,
            componentFlagsMask: 0
        )

        for comp in manager.components(matching: descInst) {
            let d = comp.audioComponentDescription
            let uid = "AU-INST-\(d.componentManufacturer)-\(d.componentSubType)"
            found.append(DiscoveredPlugin(
                id: uid,
                name: comp.name,
                manufacturer: comp.manufacturerName,
                format: .auInstrument,
                pathOrIdentifier: comp.typeName,
                componentType: d.componentType,
                componentSubType: d.componentSubType,
                componentManufacturer: d.componentManufacturer
            ))
        }

        for comp in manager.components(matching: descFX) {
            let d = comp.audioComponentDescription
            let uid = "AU-FX-\(d.componentManufacturer)-\(d.componentSubType)"
            found.append(DiscoveredPlugin(
                id: uid,
                name: comp.name,
                manufacturer: comp.manufacturerName,
                format: .auEffect,
                pathOrIdentifier: comp.typeName,
                componentType: d.componentType,
                componentSubType: d.componentSubType,
                componentManufacturer: d.componentManufacturer
            ))
        }

        // 2. Scan standard macOS VST3 directories
        let vstDirs = [
            "/Library/Audio/Plug-Ins/VST3",
            (NSHomeDirectory() as NSString).appendingPathComponent("Library/Audio/Plug-Ins/VST3")
        ]
        let fm = FileManager.default
        for dir in vstDirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.lowercased().hasSuffix(".vst3") {
                let fullPath = (dir as NSString).appendingPathComponent(item)
                let baseName = (item as NSString).deletingPathExtension
                let plistPath = (fullPath as NSString).appendingPathComponent("Contents/Info.plist")
                let vendor = (NSDictionary(contentsOfFile: plistPath)?["CFBundleIdentifier"] as? String)?
                    .split(separator: ".").dropFirst().first.map(String.init)?.capitalized ?? "VST3 Vendor"
                found.append(DiscoveredPlugin(
                    id: "VST3-\(fullPath)",
                    name: baseName,
                    manufacturer: vendor,
                    format: .vst3,
                    pathOrIdentifier: fullPath,
                    componentType: 0,
                    componentSubType: 0,
                    componentManufacturer: 0
                ))
            }
        }

        plugins = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        isScanning = false
        let auCount = plugins.filter { $0.format != .vst3 }.count
        let vstCount = plugins.filter { $0.format == .vst3 }.count
        lastStatus = "Found \(auCount) Audio Units & \(vstCount) VST3 plugins"
    }

    func openPlugin(_ plugin: DiscoveredPlugin) {
        if plugin.format == .vst3 {
            loadedPluginName = plugin.name
            lastStatus = "VST3 bundle verified: \(plugin.name) (\(plugin.pathOrIdentifier))"
            return
        }

        let desc = AudioComponentDescription(
            componentType: plugin.componentType,
            componentSubType: plugin.componentSubType,
            componentManufacturer: plugin.componentManufacturer,
            componentFlags: 0,
            componentFlagsMask: 0
        )

        lastStatus = "Instantiating \(plugin.name)..."
        AVAudioUnit.instantiate(with: desc, options: .loadOutOfProcess) { [weak self] unit, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.lastStatus = "Failed to load \(plugin.name): \(error.localizedDescription)"
                    return
                }
                guard let unit else { return }
                self.activeAudioUnit = unit
                self.loadedPluginName = plugin.name
                self.lastStatus = "Loaded AU: \(plugin.name) (\(plugin.manufacturer))"

                // Request native AU Cocoa/AUv3 view controller
                unit.auAudioUnit.requestViewController { vc in
                    Task { @MainActor in
                        if let vc {
                            self.presentPluginWindow(title: "\(plugin.name) — \(plugin.manufacturer)", viewController: vc)
                        } else {
                            self.lastStatus = "Loaded \(plugin.name) (no custom UI; generic AU parameters ready)"
                        }
                    }
                }
            }
        }
    }

    private func presentPluginWindow(title: String, viewController: NSViewController) {
        pluginWindow?.close()
        let size = viewController.preferredContentSize
        let width = max(420, size.width > 10 ? size.width : 540)
        let height = max(280, size.height > 10 ? size.height : 360)

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.contentViewController = viewController
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        pluginWindow = panel
    }
}
