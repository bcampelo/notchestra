import SwiftUI

/// Silk-screened label of the MASTER: 10.5 pt semibold, upper case, tracking +0.14 em, in
/// `textLabel` or a channel color. Panel headers and channel names (`KIRO · EXEC`, `T3 · TESTES`).
struct SilkLabel: View {
    let text: String
    var color: Color?
    var size: CGFloat = 10.5

    init(_ text: String, color: Color? = nil, size: CGFloat = 10.5) {
        self.text = text
        self.color = color
        self.size = size
    }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: size, weight: .semibold))
            .tracking(size * 0.14)
            .foregroundStyle(color ?? Theme.textLabel)
            .lineLimit(1)
    }
}
