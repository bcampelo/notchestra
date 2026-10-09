import NotchestraCore
import SwiftUI

/// Channel meter of the MASTER, driven by the lines per second of the agent. Vertical: 4 to 8
/// segments of 4×12 pt side by side (lit, dim for a partial one, track). Horizontal: a 3 to 4 pt bar.
/// Rises in 80 ms and falls in 600 ms (`MeterReading.curve`); static with "Reduzir movimento".
struct ChannelMeter: View {
    enum Orientation {
        case vertical, horizontal
    }

    let reading: MeterReading
    let color: Color
    var orientation: Orientation = .vertical
    /// Segments of the vertical meter.
    var segments = 5
    /// Width of the horizontal bar.
    var length: CGFloat = 64
    /// Height of the horizontal bar.
    var thickness: CGFloat = 4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double

    init(reading: MeterReading, color: Color, orientation: Orientation = .vertical, segments: Int = 5,
         length: CGFloat = 64, thickness: CGFloat = 4) {
        self.reading = reading
        self.color = color
        self.orientation = orientation
        self.segments = segments
        self.length = length
        self.thickness = thickness
        _shown = State(initialValue: reading.level)
    }

    var body: some View {
        Group {
            switch orientation {
            case .vertical: column
            case .horizontal: bar
            }
        }
        .onChange(of: reading.level) { _, level in
            withAnimation(Animation(MeterReading.curve(from: shown, to: level, reduceMotion: reduceMotion))) {
                shown = level
            }
        }
        .accessibilityHidden(true)
    }

    private var column: some View {
        let current = MeterReading(level: shown)
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<segments, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(fill(current.segment(index, of: segments)))
                    .frame(width: 4, height: 12)
            }
        }
    }

    private func fill(_ segment: MeterReading.Segment) -> Color {
        switch segment {
        case .lit: color
        case .partial: color.opacity(0.4)
        case .off: Theme.track
        }
    }

    private var bar: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.track)
            Capsule().fill(color).frame(width: length * shown)
        }
        .frame(width: length, height: thickness)
    }
}
