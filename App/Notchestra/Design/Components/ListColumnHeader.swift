import SwiftUI

/// Top of a middle column (`Janela.dc.html`): the 17 pt title, a count in SF Mono and an optional
/// small action (refresh, new session). The window has no toolbar, so this is the column's title.
struct ListColumnHeader<Accessory: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(Theme.sectionFont)
                .tracking(-0.17)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let count {
                Text("\(count)")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textLabel)
                    .accessibilityLabel("\(count) itens")
            }
            accessory
        }
    }
}

extension ListColumnHeader where Accessory == EmptyView {
    init(title: String, count: Int? = nil) {
        self.init(title: title, count: count) { EmptyView() }
    }
}

/// Small icon button of a column header ("arrow.clockwise", "plus").
struct HeaderIconButton: View {
    let systemImage: String
    let label: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textLabel)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

extension View {
    /// A system `List` on the MASTER `list` color, without its own background.
    func themeList() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.list)
    }
}
