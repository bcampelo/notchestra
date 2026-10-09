import NotchestraCore
import SwiftUI

/// Panel of the main window (`Janela.dc.html`): a silk-screened title ("VEREDITO · R1") with an
/// accessory on the right, on the MASTER panel style.
struct DetailPanel<Accessory: View, Content: View>: View {
    let title: String
    /// Symbol of the old panel header. The MASTER panels have no icon; kept so callers stay the same.
    var systemImage: String?
    /// Lights the border in a channel or state color (an agent playing, a decision).
    var tint: Color?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                SilkLabel(title)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                accessory
            }
            content
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card, channel: tint)
        .accessibilityElement(children: .contain)
    }
}

extension DetailPanel where Accessory == EmptyView {
    init(title: String, systemImage: String? = nil, tint: Color? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, systemImage: systemImage, tint: tint, accessory: { EmptyView() }, content: content)
    }
}

/// Quiet line used when a panel has nothing to show.
struct PanelEmptyText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
