import NotchestraCore
import SwiftUI

/// Channel meter of the MASTER, driven by the lines per second of the agent. Vertical: 4 to 8
/// segments of 4×12 pt side by side (lit, dim for a partial one, track). Horizontal: a 3 to 4 pt bar.
/// Moves like a VU (`VUMeterLevel`, `MeterBallistics`): rises in 80 ms and falls in 600 ms, static
/// with "Reduzir movimento".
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

    init(reading: MeterReading, color: Color, orientation: Orientation = .vertical, segments: Int = 5,
         length: CGFloat = 64, thickness: CGFloat = 4) {
        self.reading = reading
        self.color = color
        self.orientation = orientation
        self.segments = segments
        self.length = length
        self.thickness = thickness
    }

    var body: some View {
        VUMeterLevel(reading: reading) { current in
            switch orientation {
            case .vertical: column(current)
            case .horizontal: bar(current)
            }
        }
        .accessibilityHidden(true)
    }

    private func column(_ current: MeterReading) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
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

    private func bar(_ current: MeterReading) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.track)
            Capsule().fill(color).frame(width: length * current.level)
        }
        .frame(width: length, height: thickness)
    }
}
