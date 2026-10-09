import SwiftUI

extension View {
    /// Panel of the MASTER: `panel` background, hairline border, 1 pt inner highlight on top in dark
    /// mode and a 1 to 2 pt shadow in light mode. `channel` lights the border in the agent's color.
    func themePanel(radius: CGFloat = Theme.Radius.tile, padding: CGFloat? = Theme.Spacing.panelPadding,
                    background: Color = Theme.panel, channel: Color? = nil) -> some View {
        modifier(ThemePanel(radius: radius, padding: padding, background: background, channel: channel))
    }
}

private struct ThemePanel: ViewModifier {
    let radius: CGFloat
    let padding: CGFloat?
    let background: Color
    let channel: Color?

    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding ?? 0)
            .background(background, in: shape)
            .overlay {
                if scheme == .dark {
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.05), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.12)),
                        lineWidth: 1
                    )
                }
            }
            .overlay(shape.strokeBorder(channel.map { $0.opacity(0.4) } ?? Theme.hairline, lineWidth: 1))
            .background(channel.map { shape.inset(by: -4).stroke($0.opacity(0.06), lineWidth: 4) })
            .shadow(color: scheme == .dark ? .clear : Color(hex: 0x281E14, opacity: 0.08), radius: 1.5, y: 1)
    }
}

extension View {
    /// The light theme's 1 to 2 pt shadow under a panel; nothing in dark mode.
    func themeShadow() -> some View { modifier(ThemeShadow()) }
}

private struct ThemeShadow: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.shadow(color: scheme == .dark ? .clear : Color(hex: 0x281E14, opacity: 0.12), radius: 2, y: 1)
    }
}

/// A vertical scroll view whose content fills the viewport on `background`, so no empty part of
/// the scroll view shows another color (the snapshots and the light theme both showed white there).
struct FilledScrollView<Content: View>: View {
    var background: Color = Theme.window
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(minWidth: proxy.size.width, minHeight: proxy.size.height, alignment: .top)
                    .background(background)
            }
            .background(background.ignoresSafeArea())
            .flatScrollEdges()
        }
        // A scroll view touching the top safe area grows under the title bar, and its scroll pocket
        // clears that strip (it came out transparent, white, above the agent detail). 1 pt keeps it
        // off the edge; the strip above is the plain window background, as in the other columns.
        .padding(.top, 1)
        .background(background.ignoresSafeArea())
    }
}

extension View {
    /// No scroll edge effect (macOS 26): the columns have no toolbar to blur under, and the MASTER
    /// surfaces stay flat up to the title bar.
    @ViewBuilder
    func flatScrollEdges() -> some View {
        if #available(macOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}
