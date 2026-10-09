import Foundation
import NotchestraCore
import Observation

/// The list of tool folders in Ajustes (`AppSettings.ignoredPaths`). Edited as text, one path per
/// line, and saved when the field loses focus or "Salvar" is pressed. Runs read the saved list
/// when they start.
@MainActor
@Observable
final class IgnoredPathsModel {
    var text: String
    private(set) var saved: IgnoredPaths

    /// nil keeps the list in memory (snapshots).
    @ObservationIgnored private let url: URL?

    init(url: URL? = AppSettings.defaultURL) {
        self.url = url
        let current = url.map { AppSettings.load(from: $0).ignoredPaths } ?? .standard
        saved = current
        text = current.text
    }

    /// The text as it would be saved (blank lines, `./` and wildcards dropped).
    var parsed: IgnoredPaths { IgnoredPaths(text: text) }
    var isModified: Bool { parsed != saved }
    var isDefault: Bool { saved == .standard }

    /// Lines that will be dropped because they have wildcards.
    var droppedLines: [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && IgnoredPaths([$0]).isEmpty }
    }

    func save() {
        let value = parsed
        text = value.text
        guard value != saved else { return }
        saved = value
        guard let url else { return }
        var settings = AppSettings.load(from: url)
        settings.ignoredPaths = value
        try? settings.save(to: url)
    }

    func restoreDefault() {
        text = IgnoredPaths.standard.text
        save()
    }
}
