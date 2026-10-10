import NotchestraCore
import SwiftUI

/// The top of the stage (Palco): a stage drawn with a `Canvas`, the maestro in front of the middle
/// and every agent of this orchestra seated on its fixed place of the semicircle (`MusicianLayout`).
/// The maestro's baton beats with the lines of all the agents together. Collapsed, it becomes one
/// line with a LED per musician, to leave room for the tiles.
struct OrchestraPitView: View {
    let state: OrchestraState
    let stage: OrchestraStage
    let catalog: AgentCatalog?
    let now: Date
    @Binding var isOpen: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var baton = BatonMotion()
    @State private var hovered: String?

    static let height: CGFloat = 340

    var body: some View {
        let layout = MusicianLayout(state: state, stage: stage, catalog: catalog?.agents.map(\.id) ?? [], now: now)
        VStack(alignment: .leading, spacing: 0) {
            header(layout)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            if isOpen {
                scene(layout)
                    .frame(height: Self.height)
                    .transition(.opacity)
            }
        }
        .background(Theme.card, in: shape)
        .overlay {
            if scheme == .dark {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.04), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
            }
        }
        .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
        .themeShadow()
        .zIndex(1)
        .onAppear { baton = BatonMotion(lineCount: stage.lineCount) }
        .onChange(of: stage.lineCount) { _, count in baton.update(lineCount: count, at: Date()) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous) }

    // MARK: Header

    private func header(_ layout: MusicianLayout) -> some View {
        HStack(spacing: 12) {
            SilkLabel("Orquestra")
            Text(countText(layout))
                .font(Theme.mono)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
            if !isOpen {
                // Collapsed: one LED per musician, in seat order, with the names when they fit.
                ViewThatFits(in: .horizontal) {
                    collapsedRow(layout, names: true)
                    collapsedRow(layout, names: false)
                }
            }
            Spacer(minLength: 0)
            Button {
                withThemeAnimation(.entrada, reduceMotion: reduceMotion) { isOpen.toggle() }
            } label: {
                Label(isOpen ? "Recolher" : "Mostrar palco", systemImage: isOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .medium))
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textTertiary)
            .help(isOpen ? "Recolher o palco para dar espaço às estantes" : "Mostrar os músicos no palco")
        }
    }

    private func collapsedRow(_ layout: MusicianLayout, names: Bool) -> some View {
        HStack(spacing: names ? 10 : 6) {
            ForEach(layout.musicians) { musician in
                HStack(spacing: 5) {
                    LED(color: ledColor(musician), isOn: musician.pose.isLit, size: 6)
                    if names {
                        SilkLabel(name(musician.agentId), color: musician.pose.isLit ? channelText(musician.agentId) : nil, size: 9.5)
                            .fixedSize()
                    }
                }
                .help("\(name(musician.agentId)) · \(musician.pose.title)")
            }
        }
    }

    private func countText(_ layout: MusicianLayout) -> String {
        let count = layout.musicians.count
        guard count > 0 else { return "sem músicos ainda" }
        let playing = layout.musicians.filter { $0.pose == .playing }.count
        let asking = layout.musicians.filter { $0.pose == .handRaised }.count
        var parts = ["\(count) \(count == 1 ? "músico" : "músicos")"]
        if playing > 0 { parts.append("\(playing) tocando") }
        if asking > 0 { parts.append("\(asking) \(asking == 1 ? "pede" : "pedem") decisão") }
        return parts.joined(separator: " · ")
    }

    // MARK: Scene

    private static let inset = (x: CGFloat(80), top: CGFloat(62), bottom: CGFloat(30))

    private func scene(_ layout: MusicianLayout) -> some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                floor
                maestro
                    .position(point(SeatChart.maestro, in: size))
                ForEach(layout.musicians) { musician in
                    MusicianView(
                        musician: musician, name: name(musician.agentId),
                        channel: Theme.channel(agentId: musician.agentId, catalog: catalog),
                        channelText: channelText(musician.agentId),
                        terminal: { terminalTarget($0) },
                        hovered: $hovered
                    )
                    .position(point(musician.position, in: size))
                    .zIndex(hovered == musician.id ? 2 : 0)
                }
                if layout.musicians.isEmpty {
                    Text("Os músicos sobem ao palco quando o plano for aprovado.")
                        .font(Theme.bodyFont)
                        .foregroundStyle(Theme.textTertiary)
                        .position(x: size.width / 2, y: size.height * 0.42)
                }
            }
        }
    }

    private var maestro: some View {
        MascotView(pose: MascotPose.of(orchestra: state), baton: baton, width: 58)
    }

    private func point(_ p: SeatChart.Point, in size: CGSize) -> CGPoint {
        let inset = Self.inset
        return CGPoint(
            x: inset.x + p.x * max(0, size.width - 2 * inset.x),
            y: inset.top + p.y * max(0, size.height - inset.top - inset.bottom)
        )
    }

    /// The boards: a half ellipse open to the audience, two risers for the rows and the maestro's podium.
    private var floor: some View {
        let dark = scheme == .dark
        let boards = dark ? Color.white.opacity(0.025) : Color(hex: 0x281E14).opacity(0.035)
        let rim = dark ? Color.white.opacity(0.08) : Color(hex: 0x281E14).opacity(0.12)
        let riser = dark ? Color.white.opacity(0.05) : Color(hex: 0x281E14).opacity(0.07)
        let podium = MascotPose.of(orchestra: state) == .asking || state.isFinished ? Theme.idle.opacity(0.12) : Theme.accent.opacity(0.10)
        return Canvas { context, size in
            let front = size.height - 14
            let center = CGPoint(x: size.width / 2, y: front)
            func halfEllipse(rx: CGFloat, ry: CGFloat) -> Path {
                var path = Path()
                path.move(to: CGPoint(x: center.x - rx, y: front))
                path.addCurve(to: CGPoint(x: center.x, y: front - ry),
                              control1: CGPoint(x: center.x - rx, y: front - ry * 0.55), control2: CGPoint(x: center.x - rx * 0.55, y: front - ry))
                path.addCurve(to: CGPoint(x: center.x + rx, y: front),
                              control1: CGPoint(x: center.x + rx * 0.55, y: front - ry), control2: CGPoint(x: center.x + rx, y: front - ry * 0.55))
                return path
            }
            var stage = halfEllipse(rx: size.width / 2 - 16, ry: size.height - 26)
            stage.closeSubpath()
            context.fill(stage, with: .color(boards))
            context.stroke(stage, with: .color(rim), lineWidth: 1)
            for factor in [0.72, 0.46] {
                context.stroke(halfEllipse(rx: (size.width / 2 - 16) * factor, ry: (size.height - 26) * factor),
                               with: .color(riser), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            let podiumRect = CGRect(x: center.x - 52, y: front - 22, width: 104, height: 26)
            context.fill(Path(ellipseIn: podiumRect), with: .color(podium))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Helpers

    private func name(_ agentId: String) -> String {
        AgentLabel.text(agentId: agentId, catalog: catalog)
    }

    private func channelText(_ agentId: String) -> Color {
        Theme.channelText(agentId: agentId, catalog: catalog)
    }

    private func ledColor(_ musician: Musician) -> Color {
        switch musician.pose {
        case .handRaised: Theme.accent
        case .bowing: Theme.success
        default: Theme.channel(agentId: musician.agentId, catalog: catalog)
        }
    }

    /// The task's terminal window, once it has a run.
    private func terminalTarget(_ taskId: String) -> TaskTerminalTarget? {
        guard let id = state.orchestraId, state.progress(of: taskId).currentRunId != nil else { return nil }
        return TaskTerminalTarget(orchestraId: id, taskId: taskId)
    }
}
