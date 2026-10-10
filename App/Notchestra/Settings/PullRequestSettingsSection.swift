import Foundation
import NotchestraCore
import Observation
import SwiftUI

/// \"Abrir o PR sozinho\" in Ajustes (`AppSettings.autoOpenPullRequest`), off by default.
@MainActor
@Observable
final class PullRequestSettingsModel {
    private(set) var autoOpen: Bool

    /// nil keeps the choice in memory (snapshots).
    @ObservationIgnored private let url: URL?

    init(url: URL? = AppSettings.defaultURL) {
        self.url = url
        autoOpen = url.map { AppSettings.load(from: $0).autoOpenPullRequest } ?? false
    }

    func setAutoOpen(_ value: Bool) {
        autoOpen = value
        guard let url else { return }
        var settings = AppSettings.load(from: url)
        settings.autoOpenPullRequest = value
        try? settings.save(to: url)
    }
}

/// The pull request at the end of an orchestra: by the click (default) or by itself.
struct PullRequestSettingsSection: View {
    let model: PullRequestSettingsModel

    var body: some View {
        Section {
            Toggle("Abrir o PR sozinho no fim da orquestra", isOn: Binding(
                get: { model.autoOpen },
                set: { model.setAutoOpen($0) }
            ))
        } header: {
            SilkLabel("Pull request")
        } footer: {
            Text(model.autoOpen
                ? "Quando a orquestra termina com tarefas mescladas, o Notchestra envia o branch de integração e abre o PR com o gh, sem perguntar."
                : "Desligado: nada é enviado sem você clicar em “Abrir PR” no resumo da orquestra. Precisa do gh instalado e logado e de um remoto no GitHub.")
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
