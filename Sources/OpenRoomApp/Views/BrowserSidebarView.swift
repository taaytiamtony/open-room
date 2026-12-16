import SwiftUI

struct BrowserSidebarView: View {
    @ObservedObject var engine: AudioEngineBridge
    @State private var searchText: String = ""
    @State private var showFavoritesOnly: Bool = false
    @State private var expandedGroups: Set<String> = [
        "Packs / Samples",
        "Plugin Database",
        "Drums/Kicks",
        "Drums/Claps & Snares",
        "Drums/Hi-Hats",
        "808 & Sub Bass"
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 6) {
                Label("BROWSER", systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .tracking(1.0)
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                Spacer()

                Button {
                    showFavoritesOnly.toggle()
                } label: {
                    Image(systemName: showFavoritesOnly ? "star.fill" : "star")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(showFavoritesOnly ? OpenRoomTheme.amber : OpenRoomTheme.textSecondary)
                        .frame(width: 22, height: 20)
                        .background(showFavoritesOnly ? OpenRoomTheme.amber.opacity(0.18) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Filter Favorites")

                Button {
                    engine.addCustomSampleFolder()
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(OpenRoomTheme.cyan)
                        .frame(width: 22, height: 20)
                        .background(OpenRoomTheme.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("Add Custom Sample Folder")
            }
            .padding(.horizontal, 11)
            .padding(.top, 10)
            .padding(.bottom, 7)

            // Search box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(OpenRoomTheme.textSecondary)
                TextField("Search samples, packs...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(OpenRoomTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.8))
            .padding(.horizontal, 9)
            .padding(.bottom, 7)

            Divider().background(Color.white.opacity(0.1))

            // Directory Tree
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    // 1. Current Project
                    groupHeader(title: "Current Project", icon: "folder.fill.badge.gearshape", color: OpenRoomTheme.amber)
                    if isExpanded("Current Project") {
                        ForEach(engine.patterns) { pat in
                            HStack(spacing: 6) {
                                Circle().fill(pat.color).frame(width: 5, height: 5)
                                Text(pat.name)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(pat.id == engine.selectedPatternID ? OpenRoomTheme.amber : OpenRoomTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.leading, 22)
                            .padding(.trailing, 8)
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                            .onTapGesture { engine.selectPattern(pat.id) }
                        }
                    }

                    // 2. Plugin Database (click to add to Channel Rack or open Studio Tool!)
                    groupHeader(title: "Plugin Database", icon: "cpu.fill", color: OpenRoomTheme.cyan)
                    if isExpanded("Plugin Database") {
                        pluginRow(name: "Sampler", badge: "Add", color: OpenRoomTheme.amber) {
                            engine.addChannel(type: .sampler)
                        }
                        pluginRow(name: "3xOsc Synthesizer", badge: "Add", color: OpenRoomTheme.emerald) {
                            engine.addChannel(type: .threeOsc)
                        }
                        pluginRow(name: "Open Synth (WT+FM)", badge: "Add", color: OpenRoomTheme.cyan) {
                            engine.addChannel(type: .openSynth)
                        }
                        pluginRow(name: "Drum Pad Rack (FPC)", badge: "Add", color: OpenRoomTheme.magenta) {
                            engine.addChannel(type: .drumPadRack)
                        }
                        pluginRow(name: "Loop Slicer", badge: "Add", color: OpenRoomTheme.violet) {
                            engine.addChannel(type: .loopSlicer)
                        }
                        pluginRow(name: "Layer (Multi-Ch)", badge: "Add", color: OpenRoomTheme.emerald) {
                            engine.addChannel(type: .layer)
                        }
                        pluginRow(name: "Edison Audio Editor", badge: "Open", color: OpenRoomTheme.crimson) {
                            engine.showEdison = true
                        }
                        pluginRow(name: "Studio Analyzers", badge: "Open", color: OpenRoomTheme.cyan) {
                            engine.showAnalyzers = true
                        }
                        pluginRow(name: "AU / VST3 Manager", badge: "\(engine.pluginHost.plugins.count)", color: OpenRoomTheme.amber) {
                            engine.showPluginManager = true
                        }
                        pluginRow(name: "CoreMIDI & Learn", badge: "MIDI", color: OpenRoomTheme.emerald) {
                            engine.showMIDISettings = true
                        }
                        pluginRow(name: "Export Audio...", badge: "WAV", color: OpenRoomTheme.textSecondary) {
                            engine.showExportAudio = true
                        }
                    }

                    // 3. Packs / Samples (Live Factory WAVs from disk)
                    groupHeader(title: "Packs / Samples", icon: "waveform", color: OpenRoomTheme.emerald)
                    if isExpanded("Packs / Samples") {
                        ForEach(filteredFactoryGroups, id: \.folder) { group in
                            subFolderSection(folder: group.folder, files: group.files, color: OpenRoomTheme.emerald)
                        }
                    }

                    // 4. Custom User Folders
                    if !engine.customFilesByFolder.isEmpty {
                        groupHeader(title: "Custom Folders", icon: "externaldrive.fill", color: OpenRoomTheme.violet)
                        if isExpanded("Custom Folders") {
                            ForEach(filteredCustomGroups, id: \.folder) { group in
                                subFolderSection(folder: group.folder, files: group.files, color: OpenRoomTheme.violet)
                            }
                        }
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 7)
            }

            Divider().background(Color.white.opacity(0.1))

            // Instant Audition Waveform Strip at Bottom
            auditionFooter
        }
        .frame(width: 214)
        .background(Color(red: 0.196, green: 0.227, blue: 0.255))
        .overlay(Rectangle().strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
    }

    // MARK: - Helpers

    private func isExpanded(_ key: String) -> Bool {
        expandedGroups.contains(key) || !searchText.isEmpty || showFavoritesOnly
    }

    private func toggleGroup(_ key: String) {
        if expandedGroups.contains(key) {
            expandedGroups.remove(key)
        } else {
            expandedGroups.insert(key)
        }
    }

    private func groupHeader(title: String, icon: String, color: Color) -> some View {
        Button { toggleGroup(title) } label: {
            HStack(spacing: 6) {
                Image(systemName: isExpanded(title) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                    .frame(width: 10)
                Image(systemName: icon)
                    .font(.system(size: 10.5))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func pluginRow(name: String, badge: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 5, height: 5)
                Text(name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(OpenRoomTheme.textPrimary)
                Spacer()
                Text(badge)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(color.opacity(0.14), in: Capsule())
            }
            .padding(.leading, 22)
            .padding(.trailing, 7)
            .padding(.vertical, 3.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func subFolderSection(folder: String, files: [BrowserFileItem], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { toggleGroup(folder) } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded(folder) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                        .frame(width: 9)
                    Image(systemName: "folder.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(color.opacity(0.85))
                    Text(folder)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(files.count)")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(OpenRoomTheme.textMuted)
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)

            if isExpanded(folder) {
                ForEach(files) { file in
                    sampleRow(file: file, accent: color)
                }
            }
        }
    }

    private func sampleRow(file: BrowserFileItem, accent: Color) -> some View {
        let isAuditioning = engine.auditionFilePath == file.url.path && engine.auditionPlaying
        let isFav = engine.favoriteSamplePaths.contains(file.url.path)

        return HStack(spacing: 5) {
            Image(systemName: isAuditioning ? "speaker.wave.2.fill" : "waveform")
                .font(.system(size: 9.5))
                .foregroundStyle(isAuditioning ? OpenRoomTheme.amber : accent.opacity(0.8))
                .frame(width: 12)

            Text(file.name)
                .font(.system(size: 10, weight: isAuditioning ? .bold : .regular))
                .foregroundStyle(isAuditioning ? OpenRoomTheme.amber : OpenRoomTheme.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 2)

            Button {
                engine.toggleFavorite(path: file.url.path)
            } label: {
                Image(systemName: isFav ? "star.fill" : "star")
                    .font(.system(size: 8.5))
                    .foregroundStyle(isFav ? OpenRoomTheme.amber : OpenRoomTheme.textMuted.opacity(0.5))
            }
            .buttonStyle(.plain)

            Button {
                engine.addChannel(type: .sampler, sampleURL: file.url)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(OpenRoomTheme.cyan.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("Add sample to Channel Rack")
        }
        .padding(.leading, 26)
        .padding(.trailing, 6)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isAuditioning ? OpenRoomTheme.amber.opacity(0.14) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            engine.auditionSample(url: file.url)
        }
        .draggable(file.url.path)
        .help("Click to audition • Drag onto Channel Rack to load")
    }

    private var auditionFooter: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: engine.auditionPlaying ? "speaker.wave.3.fill" : "waveform.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(engine.auditionPlaying ? OpenRoomTheme.amber : OpenRoomTheme.textMuted)
                Text(engine.auditionFileName ?? "Click sample to preview")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(engine.auditionFileName == nil ? OpenRoomTheme.textMuted : OpenRoomTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                if engine.auditionPlaying {
                    Button {
                        engine.stopAudition()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 8.5))
                            .foregroundStyle(OpenRoomTheme.crimson)
                            .frame(width: 18, height: 18)
                            .background(OpenRoomTheme.crimson.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Live Waveform Preview with Playhead
            Canvas { ctx, size in
                let midY = size.height * 0.5
                let peaks = engine.auditionPeaks
                if peaks.isEmpty {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: midY))
                    line.addLine(to: CGPoint(x: size.width, y: midY))
                    ctx.stroke(line, with: .color(.white.opacity(0.10)), lineWidth: 1)
                    return
                }

                let barW = size.width / CGFloat(peaks.count)
                let playX = CGFloat(engine.auditionProgress) * size.width
                for i in 0..<peaks.count {
                    let x = CGFloat(i) * barW
                    let amp = CGFloat(min(1.0, peaks[i])) * (size.height * 0.46)
                    let h = max(1.5, amp * 2.0)
                    let rect = CGRect(x: x, y: midY - h * 0.5, width: max(1.2, barW - 0.8), height: h)
                    let played = engine.auditionPlaying && x <= playX
                    ctx.fill(
                        Path(roundedRect: rect, cornerRadius: 1),
                        with: .color(played ? OpenRoomTheme.amber : OpenRoomTheme.cyan.opacity(0.55))
                    )
                }

                if engine.auditionPlaying {
                    var head = Path()
                    head.move(to: CGPoint(x: playX, y: 0))
                    head.addLine(to: CGPoint(x: playX, y: size.height))
                    ctx.stroke(head, with: .color(.white), lineWidth: 1.4)
                }
            }
            .frame(height: 28)
            .background(Color.black.opacity(0.36), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.7))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
    }

    private var filteredFactoryGroups: [(folder: String, files: [BrowserFileItem])] {
        filterGroups(engine.factoryFilesByFolder)
    }

    private var filteredCustomGroups: [(folder: String, files: [BrowserFileItem])] {
        filterGroups(engine.customFilesByFolder)
    }

    private func filterGroups(_ groups: [(folder: String, files: [BrowserFileItem])]) -> [(folder: String, files: [BrowserFileItem])] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return groups.compactMap { g in
            let matching = g.files.filter { file in
                let favOK = !showFavoritesOnly || engine.favoriteSamplePaths.contains(file.url.path)
                let queryOK = q.isEmpty || file.name.lowercased().contains(q) || g.folder.lowercased().contains(q)
                return favOK && queryOK
            }
            return matching.isEmpty ? nil : (folder: g.folder, files: matching)
        }
    }
}
