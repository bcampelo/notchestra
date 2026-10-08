import Foundation

/// Saved templates in `templates.json`: `{"templates": [...]}`.
public struct TemplateStore: Sendable {
    public let url: URL

    public static var defaultURL: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("templates.json")
    }

    public init(url: URL = TemplateStore.defaultURL) {
        self.url = url
    }

    private struct File: Codable {
        var templates: [RunTemplate]
    }

    /// Sorted by name. Empty when the file does not exist yet.
    public func load() throws(ConfigError) -> [RunTemplate] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try ConfigFile.read(url)
        let file: File = try ConfigFile.decode(data, path: url.path)
        return file.templates.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Adds or replaces. A template with the same name (ignoring case) is replaced, so "save" twice updates it.
    /// Returns the saved template (with the id of the one it replaced).
    @discardableResult
    public func save(_ template: RunTemplate) throws -> RunTemplate {
        var templates = try load()
        var saved = template
        saved.name = template.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !saved.name.isEmpty else { throw ConfigError.invalid(path: url.path, problems: ["Template name is empty."]) }
        if let index = templates.firstIndex(where: { $0.id == saved.id || $0.name.lowercased() == saved.name.lowercased() }) {
            saved.id = templates[index].id
            templates[index] = saved
        } else {
            templates.append(saved)
        }
        try JSONFiles.write(File(templates: templates), to: url)
        return saved
    }

    public func delete(id: String) throws {
        let templates = try load().filter { $0.id != id }
        try JSONFiles.write(File(templates: templates), to: url)
    }
}
