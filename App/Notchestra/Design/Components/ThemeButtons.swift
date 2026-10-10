import SwiftUI

/// Buttons of the main window (`Janela.dc.html`): 9 pt radius, 12.5 pt text.
/// - `secondary`: `panel` with a hairline ("Abrir pasta", "Terminal").
/// - `danger`: red text on a red tint ("Cancelar").
/// - `primary`: the amber accent with dark text and an inner highlight ("Iniciar").
/// - `ink`: the main button of the sidebar, amber in dark mode and ink with beige text in light mode.
struct ThemeButtonStyle: ButtonStyle {
    enum Kind {
        case secondary, danger, primary, ink
    }

    var kind: Kind = .secondary
    var size: ControlSize = .regular

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: kind == .ink ? 10 : Theme.Radius.control, style: .continuous)
        configuration.label
            .font(.system(size: size == .small ? 11.5 : 12.5, weight: kind == .primary || kind == .ink ? .semibold : .regular))
            .foregroundStyle(isEnabled ? foreground : Theme.textLabel)
            .padding(.horizontal, size == .small ? 10 : 12)
            .padding(.vertical, size == .small ? 5 : 8)
            .background(isEnabled ? background : Theme.control.opacity(0.6), in: shape)
            .overlay {
                if isEnabled, kind == .primary || kind == .ink {
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(highlight), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.25)),
                        lineWidth: 1
                    )
                }
            }
            .overlay(shape.strokeBorder(border, lineWidth: 1))
            .brightness(configuration.isPressed ? (scheme == .dark ? 0.06 : -0.06) : 0)
            .contentShape(shape)
            // Press and release with `resposta`.
            .pressMotion(configuration.isPressed)
    }

    private var isInk: Bool { kind == .ink && scheme == .light }

    private var foreground: Color {
        switch kind {
        case .secondary: Theme.textPrimary
        case .danger: Theme.dangerText
        case .primary: Theme.onAccent
        case .ink: isInk ? Theme.window : Theme.onAccent
        }
    }

    private var background: Color {
        switch kind {
        case .secondary: Theme.panel
        case .danger: Theme.danger.opacity(0.08)
        case .primary: Theme.accent
        case .ink: isInk ? Theme.textPrimary : Theme.accent
        }
    }

    private var border: Color {
        switch kind {
        case .secondary: Theme.buttonBorder
        case .danger: Theme.danger.opacity(isEnabled ? 0.35 : 0.15)
        case .primary, .ink: .clear
        }
    }

    private var highlight: Double { isInk ? 0.12 : 0.35 }
}

extension ButtonStyle where Self == ThemeButtonStyle {
    static var themeSecondary: ThemeButtonStyle { ThemeButtonStyle(kind: .secondary) }
    static var themeDanger: ThemeButtonStyle { ThemeButtonStyle(kind: .danger) }
    static var themePrimary: ThemeButtonStyle { ThemeButtonStyle(kind: .primary) }
    static func theme(_ kind: ThemeButtonStyle.Kind, size: ControlSize = .regular) -> ThemeButtonStyle {
        ThemeButtonStyle(kind: kind, size: size)
    }
}

/// Filter chip above a list ("Todas", "Rodando"): full radius, `control` when picked (ink in light
/// mode), a hairline when not.
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(isSelected ? (scheme == .dark ? Theme.textPrimary : Theme.window) : Theme.textTertiary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? (scheme == .dark ? Theme.control : Theme.textPrimary) : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(isSelected ? .clear : Theme.buttonBorder, lineWidth: 1))
                .contentShape(Capsule())
                .themeAnimation(.resposta, value: isSelected)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Quiet text field of the main window: `control` fill (the list color in dark mode), hairline,
/// amber border when focused.
struct ThemeFieldBackground: ViewModifier {
    var isFocused = false
    var radius: CGFloat = Theme.Radius.control

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(Theme.field, in: shape)
            .overlay(shape.strokeBorder(isFocused ? Theme.accent.opacity(0.6) : Theme.hairline, lineWidth: isFocused ? 1.5 : 1))
    }
}

extension View {
    func themeField(isFocused: Bool = false, radius: CGFloat = Theme.Radius.control) -> some View {
        modifier(ThemeFieldBackground(isFocused: isFocused, radius: radius))
    }
}

/// Plain button that sinks a little while pressed (`resposta`), for cards, chips and rows.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressMotion(configuration.isPressed)
    }
}
