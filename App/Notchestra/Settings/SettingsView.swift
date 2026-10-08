import NotchestraCore
import SwiftUI

/// App settings (⌘,).
struct SettingsView: View {
    var body: some View {
        Form {
            Section("Arquivos") {
                LabeledContent("Agentes") {
                    Button("Mostrar agents.json") {
                        NSWorkspace.shared.activateFileViewerSelecting([AgentCatalog.defaultURL])
                    }
                }
                LabeledContent("Execuções") {
                    Button("Abrir pasta") {
                        try? FileManager.default.createDirectory(at: NotchestraPaths.runs, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(NotchestraPaths.runs)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
