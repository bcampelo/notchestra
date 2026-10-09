import SwiftUI

/// Limit bar of the MASTER: 3 to 4 pt, `control` track, fill in the channel color, the value in
/// SF Mono on the right and the reset time below.
struct LimitBar: View {
    /// 0...1.
    let fraction: Double
    let color: Color
    /// "62%". Empty hides it (the value is shown elsewhere, as in the sidebar).
    let value: String
    /// "reinicia às 22:00". Nil hides the line.
    var caption: String?
    var valueColor: Color = Theme.textPrimary
    var height: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                GeometryReader { proxy in
                    let filled = min(1, max(0, fraction))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.control)
                        Capsule().fill(color)
                            .frame(width: max(filled > 0 ? height : 0, proxy.size.width * filled))
                    }
                }
                .frame(height: height)
                if !value.isEmpty {
                    Text(value)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(valueColor)
                        .frame(minWidth: 34, alignment: .trailing)
                }
            }
            if let caption {
                Text(caption)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textLabel)
                    .lineLimit(1)
            }
        }
    }
}
