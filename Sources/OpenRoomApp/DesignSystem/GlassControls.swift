import SwiftUI

/// Flat matte DAW rotary knob (FL Studio style) — crisp arc, zero glow, double-click reset.
struct GlassKnob: View {
    let label: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultValue: Float
    var accent: Color = OpenRoomTheme.amber
    var size: CGFloat = 28
    var bipolar: Bool = false
    var valueFormatter: ((Float) -> String)? = nil

    @State private var dragStartValue: Float? = nil
    @State private var isHovering: Bool = false

    private var normalized: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return Double((value - range.lowerBound) / span)
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                // Recessed outer ring
                Circle()
                    .trim(from: 0.125, to: 0.875)
                    .stroke(OpenRoomTheme.glassFillDark, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt))
                    .rotationEffect(.degrees(90))

                // Active value arc
                if bipolar {
                    let mid = 0.5
                    let start = min(mid, 0.125 + normalized * 0.75)
                    let end = max(mid, 0.125 + normalized * 0.75)
                    Circle()
                        .trim(from: start, to: end)
                        .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt))
                        .rotationEffect(.degrees(90))
                } else {
                    Circle()
                        .trim(from: 0.125, to: 0.125 + normalized * 0.75)
                        .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt))
                        .rotationEffect(.degrees(90))
                }

                // Matte hardware cap
                Circle()
                    .fill(isHovering ? Color(red: 0.27, green: 0.30, blue: 0.33) : Color(red: 0.21, green: 0.24, blue: 0.27))
                    .frame(width: size - 8, height: size - 8)
                    .overlay(
                        Circle()
                            .strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1)
                    )

                // Crisp indicator line
                Rectangle()
                    .fill(OpenRoomTheme.textPrimary)
                    .frame(width: 1.5, height: (size - 12) * 0.44)
                    .offset(y: -(size - 12) * 0.22)
                    .rotationEffect(.degrees(-135 + normalized * 270))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .onHover { hovering in
                isHovering = hovering
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { gesture in
                        if dragStartValue == nil {
                            dragStartValue = value
                        }
                        let start = dragStartValue ?? value
                        let delta = Float(-gesture.translation.height) / 140.0
                        let span = range.upperBound - range.lowerBound
                        let next = min(max(start + delta * span, range.lowerBound), range.upperBound)
                        value = next
                    }
                    .onEnded { _ in
                        dragStartValue = nil
                    }
            )
            .onTapGesture(count: 2) {
                value = defaultValue
            }
            .help("\(label): \(valueFormatter?(value) ?? String(format: "%.2f", value)) (Double-click to reset)")

            Text(label)
                .font(.system(size: 8, weight: .semibold, design: .default))
                .foregroundStyle(isHovering ? OpenRoomTheme.textPrimary : OpenRoomTheme.textSecondary)
                .lineLimit(1)
        }
    }
}

/// Crisp FL Studio green/amber mute & active LED (zero bloom/shadow).
struct GlassLED: View {
    let isOn: Bool
    var color: Color = OpenRoomTheme.emerald
    var width: CGFloat = 8
    var height: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: min(width, height) * 0.35, style: .continuous)
            .fill(isOn ? color : Color(red: 0.16, green: 0.19, blue: 0.21))
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: min(width, height) * 0.35, style: .continuous)
                    .strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 0.8)
            )
    }
}

/// Flat matte DAW toolbar button (FL Studio style — crisp 2px corners, 1px hairline border).
struct GlassIconButton: View {
    let systemName: String
    var label: String? = nil
    var isActive: Bool = false
    var activeColor: Color = OpenRoomTheme.amber
    var tooltip: String = ""
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: systemName)
                    .font(.system(size: 11, weight: .medium))
                if let label {
                    Text(label)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                }
            }
            .foregroundStyle(isActive ? Color(red: 0.10, green: 0.12, blue: 0.14) : (hovered ? OpenRoomTheme.textPrimary : OpenRoomTheme.textSecondary))
            .padding(.horizontal, label == nil ? 6 : 6)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isActive ? activeColor : (hovered ? Color(red: 0.31, green: 0.35, blue: 0.39) : Color(red: 0.20, green: 0.23, blue: 0.26)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(tooltip)
    }
}
