import SwiftUI

/// Matte FL Studio-style oscilloscope & stereo peak meter in the top toolbar.
struct OscilloscopeMeterView: View {
    let samples: [Float]
    let peakL: Float
    let peakR: Float
    let peakHoldL: Float
    let peakHoldR: Float
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 4) {
            // Recessed Waveform Monitor
            Canvas { context, size in
                let midY = size.height * 0.5

                var centerLine = Path()
                centerLine.move(to: CGPoint(x: 0, y: midY))
                centerLine.addLine(to: CGPoint(x: size.width, y: midY))
                context.stroke(centerLine, with: .color(.white.opacity(0.08)), lineWidth: 0.75)

                guard samples.count > 1 else { return }

                var wavePath = Path()
                let stepX = size.width / CGFloat(samples.count - 1)
                for i in 0..<samples.count {
                    let x = CGFloat(i) * stepX
                    let clamped = max(-1.0, min(1.0, Double(samples[i])))
                    let y = midY - CGFloat(clamped) * (size.height * 0.42)
                    if i == 0 {
                        wavePath.move(to: CGPoint(x: x, y: y))
                    } else {
                        wavePath.addLine(to: CGPoint(x: x, y: y))
                    }
                }

                context.stroke(
                    wavePath,
                    with: .color(OpenRoomTheme.emerald),
                    style: StrokeStyle(lineWidth: 1.25, lineCap: .butt, lineJoin: .miter)
                )
            }
            .frame(width: 78, height: 26)
            .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))

            // Stereo Peak Meter (L / R)
            HStack(spacing: 2) {
                SinglePeakBar(level: peakL, hold: peakHoldL)
                SinglePeakBar(level: peakR, hold: peakHoldR)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 2)
            .frame(height: 26)
            .background(OpenRoomTheme.glassFillDark, in: RoundedRectangle(cornerRadius: 2))
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(OpenRoomTheme.glassBorder, lineWidth: 1))
        }
    }
}

struct SinglePeakBar: View {
    let level: Float
    let hold: Float

    private func meterRatio(_ linear: Float) -> CGFloat {
        guard linear > 0.0005 else { return 0 }
        let db = 20.0 * log10(Double(linear))
        let normalized = (db + 54.0) / 54.0
        return CGFloat(min(max(normalized, 0.0), 1.0))
    }

    var body: some View {
        GeometryReader { geo in
            let ratio = meterRatio(level)
            let fillH = geo.size.height * ratio
            let holdY = geo.size.height * (1.0 - meterRatio(hold))
            let barColor: Color = level >= 0.96 ? OpenRoomTheme.crimson : (level >= 0.72 ? OpenRoomTheme.amber : OpenRoomTheme.emerald)

            ZStack(alignment: .bottom) {
                Rectangle()
                    .fill(Color.black.opacity(0.32))

                Rectangle()
                    .fill(barColor)
                    .frame(height: fillH)

                if hold > 0.01 {
                    Rectangle()
                        .fill(hold >= 0.96 ? OpenRoomTheme.crimson : OpenRoomTheme.textPrimary)
                        .frame(height: 1.5)
                        .position(x: geo.size.width / 2, y: max(1, min(geo.size.height - 1, holdY)))
                }
            }
        }
        .frame(width: 5)
    }
}
