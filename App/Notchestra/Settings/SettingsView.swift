import NotchestraCore
import SwiftUI

/// App settings (⌘,).
struct SettingsView: View {
    let shortcuts: ShortcutSettingsModel
    /// Nil in the shortcut snapshots, which do not show the limits section.
    var claudeLimits: ClaudeLimitsModel?
    /// Nil in the older snapshots, which do not show the protection section.
    var ignoredPaths: IgnoredPathsModel?
    /// Nil in the older snapshots, which do not show the pull request section.
    var pullRequests: PullRequestSettingsModel?
    /// "Configurar agentes de novo": opens the first use assistant. Nil hides the button (snapshots).
    var onConfigureAgents: (() -> Void)?
    /// Off for snapshots, where the window is not a real scene.
    var managesDock = true

    static let windowID = "settings"

    var body: some View {
        Form {
            Section {
                Toggle("Abrir o Notchestra de qualquer app", isOn: Binding(
                    get: { shortcuts.isEnabled },
                    set: { shortcuts.setEnabled($0) }
                ))
                LabeledContent("Atalho") {
                    HStack(spacing: 8) {
                        ShortcutField(model: shortcuts)
                        Button("Restaurar padrão") { shortcuts.restoreDefault() }
                            .disabled(shortcuts.isDefault && shortcuts.isEnabled)
                            .help("Volta para \(HotKey.defaultOpenWindow.displayString)")
                    }
                }
                .disabled(!shortcuts.isEnabled)
            } header: {
                SilkLabel("Atalho global")
            } footer: {
                ShortcutStatus(model: shortcuts)
            }

            if let claudeLimits {
                ClaudeLimitsSection(model: claudeLimits)
            }

            if let ignoredPaths {
                IgnoredPathsSection(model: ignoredPaths)
            }

            if let pullRequests {
                PullRequestSettingsSection(model: pullRequests)
            }

            Section {
                LabeledContent("Agentes") {
                    HStack(spacing: 8) {
                        if let onConfigureAgents {
                            Button("Configurar agentes de novo…", action: onConfigureAgents)
                                .help("Procura os CLIs instalados e monta agents.json, routing.json e models.json, com cópia do que existe")
                        }
                        Button("Mostrar agents.json") {
                            NSWorkspace.shared.activateFileViewerSelecting([AgentCatalog.defaultURL])
                        }
                    }
                }
                LabeledContent("Execuções") {
                    Button("Abrir pasta") {
                        try? FileManager.default.createDirectory(at: NotchestraPaths.runs, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(NotchestraPaths.runs)
                    }
                }
            } header: {
                SilkLabel("Arquivos")
            }
        }
        .formStyle(.grouped)
        // MASTER surfaces: the window color behind, panels for the groups, the hardware buttons.
        .scrollContentBackground(.hidden)
        .listRowBackground(Theme.panel)
        .buttonStyle(.themeSecondary)
        .tint(Theme.accent)
        .background(Theme.window)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            claudeLimits?.refresh()
            if managesDock { DockPolicy.windowOpened(Self.windowID) }
        }
        .onDisappear {
            shortcuts.cancelRecording()
            if managesDock { DockPolicy.windowClosed(Self.windowID) }
        }
    }
}

/// The recorder: shows the shortcut; click and press the new combination.
private struct ShortcutField: View {
    let model: ShortcutSettingsModel

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            model.isRecording ? model.cancelRecording() : model.startRecording()
        } label: {
            Text(label)
                .font(model.isRecording ? .body : .body.weight(.medium))
                .foregroundStyle(model.isRecording || !isEnabled ? .secondary : .primary)
                .frame(minWidth: 132)
                .padding(.vertical, 4)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.window)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            model.isRecording ? Theme.accent : Theme.hairline,
                            lineWidth: model.isRecording ? 2 : 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.isRecording ? "Pressione a combinação de teclas. Esc cancela." : "Clique para gravar outro atalho")
        .accessibilityLabel("Atalho para abrir o Notchestra")
        .accessibilityValue(model.isRecording ? "Gravando" : model.shortcut.displayString)
        .accessibilityHint("Clique e pressione a nova combinação")
        .checkAnchor("shortcut-field")
    }

    private var label: String {
        model.isRecording ? "Digite o atalho…" : model.shortcut.displayString
    }
}

/// Footer of the shortcut section: hint while recording, why a key was refused, or a conflict.
private struct ShortcutStatus: View {
    let model: ShortcutSettingsModel

    var body: some View {
        if model.isRecording, let problem = model.recordingProblem {
            warning(problem.message)
        } else if model.isRecording {
            Text("Pressione a combinação com ⌘, ⌥ ou ⌃. Esc cancela.")
                .foregroundStyle(Theme.textTertiary)
        } else if let error = model.registrationError {
            warning(error)
        } else if model.isEnabled {
            Text("Abre a janela principal mesmo com outro app na frente. Na barra de menu, “Abrir Notchestra” também tem ⌘0.")
                .foregroundStyle(Theme.textTertiary)
        } else {
            Text("Desligado. A janela abre pela barra de menu ou clicando na ilha do notch.")
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func warning(_ text: String) -> some View {
        Label {
            Text(text).foregroundStyle(Theme.textPrimary)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StatusColor.warning)
        }
    }
}
