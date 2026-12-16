import SwiftUI
import AppKit

/// Kept for compatibility; renders solid matte surface instead of blurred liquid glass.
struct NativeVibrancyView: View {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow
    var state: NSVisualEffectView.State = .active

    var body: some View {
        OpenRoomTheme.glassFill
    }
}

/// Crisp, flat matte FL Studio panel surface:
/// solid slate background, sharp 2-3px corners, 1px dark hardware border, zero blur, zero glow shadows.
struct GlassPanelModifier: ViewModifier {
    var cornerRadius: CGFloat = 3
    var tint: Color = OpenRoomTheme.glassFill
    var accentGlow: Color? = nil
    var material: NSVisualEffectView.Material = .hudWindow
    var elevated: Bool = false

    func body(content: Content) -> some View {
        let clampedRadius = min(cornerRadius, 3)
        content
            .background(
                RoundedRectangle(cornerRadius: clampedRadius, style: .continuous)
                    .fill(tint)
            )
            .overlay(
                RoundedRectangle(cornerRadius: clampedRadius, style: .continuous)
                    .strokeBorder(
                        elevated ? OpenRoomTheme.glassBorderBright : OpenRoomTheme.glassBorder,
                        lineWidth: 1
                    )
            )
    }
}

extension View {
    func openRoomGlass(
        cornerRadius: CGFloat = 3,
        tint: Color = OpenRoomTheme.glassFill,
        accentGlow: Color? = nil,
        material: NSVisualEffectView.Material = .hudWindow,
        elevated: Bool = false
    ) -> some View {
        modifier(GlassPanelModifier(
            cornerRadius: cornerRadius,
            tint: tint,
            accentGlow: accentGlow,
            material: material,
            elevated: elevated
        ))
    }
}

/// Clean solid matte FL Studio workspace backdrop (zero blurred orbs, zero gradients).
struct StudioBackdropView: View {
    var isPlaying: Bool
    var beatPulse: Double

    var body: some View {
        OpenRoomTheme.canvasBg
            .ignoresSafeArea()
    }
}
