import SwiftUI

/// Authentic matte FL Studio docked window frame (Playlist, Channel Rack, Piano Roll, Mixer).
struct StudioGlassWindow<Content: View>: View {
    let windowID: StudioWindowID
    let subtitle: String
    let isActive: Bool
    let onFocus: () -> Void
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            // Flat matte FL Studio title bar
            HStack(spacing: 6) {
                Image(systemName: windowID.systemIcon)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isActive ? OpenRoomTheme.amber : OpenRoomTheme.textSecondary)

                Text(windowID.rawValue)
                    .font(.system(size: 10.5, weight: .semibold, design: .default))
                    .foregroundStyle(OpenRoomTheme.textPrimary)

                Text("— \(subtitle)")
                    .font(.system(size: 9.5, weight: .regular, design: .default))
                    .foregroundStyle(OpenRoomTheme.textSecondary)
                    .lineLimit(1)

                Spacer()

                Text(windowID.shortcut)
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(OpenRoomTheme.textMuted)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(OpenRoomTheme.textSecondary)
                        .frame(width: 16, height: 16)
                        .background(OpenRoomTheme.glassFillDark.opacity(0.6), in: RoundedRectangle(cornerRadius: 2))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(isActive ? OpenRoomTheme.glassFillElevated : Color(red: 0.20, green: 0.23, blue: 0.26))

            Rectangle()
                .fill(OpenRoomTheme.glassBorder)
                .frame(height: 1)

            // Window Body
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OpenRoomTheme.glassFill)
        .overlay(
            Rectangle()
                .strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1)
        )
        .onTapGesture {
            onFocus()
        }
    }
}
