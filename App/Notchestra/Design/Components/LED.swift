import SwiftUI

/// LED of the MASTER: a 7 to 8 pt circle. Lit, it glows in its own color; unlit, it is the
/// `ledOff` grey (or beige) without glow.
struct LED: View {
    let color: Color
    var isOn = true
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(isOn ? color : Theme.ledOff)
            .frame(width: size, height: size)
            .shadow(color: isOn ? color.opacity(0.9) : .clear, radius: size * 0.6)
            .accessibilityHidden(true)
    }
}
