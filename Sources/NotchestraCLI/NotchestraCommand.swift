import ArgumentParser
import NotchestraCore

@main
struct NotchestraCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "notchestra",
        abstract: "Coordinate command-line AI agents.",
        version: Notchestra.version
    )
}
