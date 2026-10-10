import NotchestraCore
import SwiftUI

/// One agent seated on the stage: a small graphite pill like the maestro, LED eyes and an
/// instrument in its channel color, on a chair, with its silk-screened name and model below and a
/// badge per task above (`T2` `T5`). The pose comes from the core (`Musician.Pose`); while it plays,
/// the instrument beats with the agent's lines (`BatonMotion`, never a fixed loop). With "Reduzir
/// movimento" it stays still and the pose and the LED tell the state.
///
/// Click opens the terminal window of its main task; each badge opens its own task. Hover shows
/// the tasks and the last action.
struct MusicianView: View {
    let musician: Musician
    let name: String
    let channel: Color
    let channelText: Color
    /// The terminal window of a task, nil when it cannot open (no run yet, not live).
    let terminal: (String) -> TaskTerminalTarget?
    @Binding var hovered: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var scheme
    @State private var baton = BatonMotion()
    /// Refreshed on every beat and once more when the instrument should rest.
    @State private var now = Date()

    static let box = CGSize(width: 72, height: 66)
    /// The figure is drawn in `box` and shown this much bigger.
    static let scale: CGFloat = 1.15

    private var pose: Musician.Pose { musician.pose }
    private var isHovered: Bool { hovered == musician.id }

    var body: some View {
        VStack(spacing: 3) {
            badges
            Button { open(musician.mainPart) } label: {
                figure
                    .scaleEffect(Self.scale, anchor: .topLeading)
                    .frame(width: Self.box.width * Self.scale, height: Self.box.height * Self.scale, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .disabled(musician.mainPart.flatMap { terminal($0.taskId) } == nil)
            label
        }
        .scaleEffect(isHovered && !reduceMotion ? 1.04 : 1)
        .themeAnimation(.resposta, value: isHovered)
        .onHover { inside in
            if inside { hovered = musician.id } else if hovered == musician.id { hovered = nil }
        }
        .overlay(alignment: .top) {
            if isHovered { callout.alignmentGuide(.top) { $0[.bottom] + 6 } }
        }
        .onAppear { baton = BatonMotion(lineCount: musician.lineCount) }
        .onChange(of: musician.lineCount) { _, count in baton.update(lineCount: count, at: Date()) }
        .task(id: baton.beat) {
            now = Date()
            guard pose.followsOutput, !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(BatonMotion.restAfter))
            guard !Task.isCancelled else { return }
            now = Date()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Figure

    private var figure: some View {
        let swing = baton.swing(follows: pose.followsOutput, at: now, reduceMotion: reduceMotion)
        return ZStack(alignment: .topLeading) {
            chair
            ZStack(alignment: .topLeading) {
                pill
                eyes
            }
            .rotationEffect(.degrees(bodyTilt), anchor: UnitPoint(x: 0.5, y: 50 / Self.box.height))
            .offset(y: pose == .bowing ? 3 : 0)
            if pose == .handRaised { hand }
            instrument(swing: swing)
        }
        .frame(width: Self.box.width, height: Self.box.height, alignment: .topLeading)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: pose)
    }

    /// Head tilted listening, a bow forward, upright otherwise.
    private var bodyTilt: Double {
        switch pose {
        case .listening: -10
        case .bowing: 24
        default: 0
        }
    }

    private var chairColor: Color { scheme == .dark ? Color.white.opacity(0.16) : Color(hex: 0x281E14).opacity(0.22) }

    private var chair: some View {
        Path { p in
            p.addRoundedRect(in: CGRect(x: 18, y: 50, width: 36, height: 3.5), cornerSize: CGSize(width: 1.75, height: 1.75))
            p.move(to: CGPoint(x: 22, y: 53)); p.addLine(to: CGPoint(x: 20, y: 64))
            p.move(to: CGPoint(x: 50, y: 53)); p.addLine(to: CGPoint(x: 52, y: 64))
        }
        .stroke(chairColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    private var pill: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .circular)
        let outline: Color = switch pose {
        case .handRaised: Theme.accent
        case .idle: Color.white.opacity(0.12)
        default: channel.opacity(0.55)
        }
        return shape.fill(Color(hex: 0x141418))
            .overlay(shape.strokeBorder(outline, lineWidth: pose == .handRaised ? 1.4 : 1))
            .shadow(color: pose == .handRaised ? Theme.accent.opacity(0.55) : .clear, radius: 6)
            .frame(width: 34, height: 24)
            .offset(x: 19, y: 26)
    }

    private var eyeColor: Color { pose.isLit ? channel : Color(hex: 0x3A3A42) }

    @ViewBuilder
    private var eyes: some View {
        switch pose {
        case .playing:
            // Looking at the instrument.
            ForEach([31.0, 39.0], id: \.self) { x in
                RoundedRectangle(cornerRadius: 1.5).fill(eyeColor).frame(width: 3.5, height: 7).offset(x: x, y: 34)
            }
        case .listening, .idle:
            ForEach([27.0, 37.0], id: \.self) { x in
                RoundedRectangle(cornerRadius: 1).fill(eyeColor).frame(width: 5.5, height: 2.2).offset(x: x, y: 37)
            }
        case .handRaised:
            ForEach([29.0, 38.0], id: \.self) { x in
                Circle().fill(eyeColor).frame(width: 6, height: 6).offset(x: x, y: 34)
            }
        case .bowing:
            Path { p in
                for x in [27.0, 37.0] {
                    p.move(to: CGPoint(x: x, y: 40)); p.addLine(to: CGPoint(x: x + 2.75, y: 36.5)); p.addLine(to: CGPoint(x: x + 5.5, y: 40))
                }
            }
            .stroke(eyeColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }

    /// The hand up, asking: an arm out of the left of the body, amber.
    private var hand: some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 22, y: 32)); p.addLine(to: CGPoint(x: 11, y: 12))
            }
            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            Circle().fill(Theme.accent).frame(width: 6.5, height: 6.5).offset(x: 7.75, y: 6.5)
                .shadow(color: Theme.accent.opacity(0.8), radius: 4)
        }
        .transition(.opacity)
    }

    /// Up and beating while playing, lowered while listening or asking, resting when idle.
    private func instrument(swing: Double) -> some View {
        let lowered: (angle: Double, y: CGFloat) = switch pose {
        case .playing: (swing * 0.6, 0)
        case .listening: (38, 9)
        case .handRaised: (30, 8)
        case .bowing: (34, 10)
        case .idle: (24, 6)
        }
        let color = pose.isLit ? channel : Theme.idle
        return ZStack {
            InstrumentShape(instrument: musician.instrument, layer: .body).fill(color.opacity(0.22))
            InstrumentShape(instrument: musician.instrument, layer: .lines)
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 28, height: 28)
        .rotationEffect(.degrees(lowered.angle))
        .offset(x: 42, y: 22 + lowered.y)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.62), value: swing)
    }

    // MARK: Label and badges

    private var label: some View {
        HStack(spacing: 5) {
            LED(color: pose == .handRaised ? Theme.accent : pose == .bowing ? Theme.success : channel, isOn: pose.isLit, size: 6)
            SilkLabel(name, color: pose.isLit ? channelText : Theme.textLabel, size: 9.5)
        }
        .fixedSize()
    }

    private var badges: some View {
        HStack(spacing: 4) {
            ForEach(musician.parts) { part in
                Button { open(part) } label: {
                    Text(part.badge)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(part.pose == .handRaised ? Theme.accentText : channelText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background((part.pose == .handRaised ? Theme.accent : channel).opacity(0.14), in: Capsule())
                        .overlay(Capsule().strokeBorder((part.pose == .handRaised ? Theme.accent : channel).opacity(0.45)))
                }
                .buttonStyle(PressableStyle())
                .disabled(terminal(part.taskId) == nil)
                .help("Abrir o terminal de \(part.badge)")
            }
        }
        .frame(height: 15)
    }

    // MARK: Hover

    private var callout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SilkLabel(name, color: channelText)
                Text("· \(pose.title) · \(musician.instrument.title)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            if musician.parts.isEmpty {
                Text("Sem tarefa agora")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(musician.parts) { part in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        SilkLabel(part.label, color: part.pose == .handRaised ? Theme.accentText : nil, size: 9.5)
                        Text(part.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    Text(part.lastAction ?? "Sem ação ainda")
                        .font(Theme.mono)
                        .foregroundStyle(part.lastAction == nil ? Theme.textLabel : Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            if musician.mainPart.flatMap({ terminal($0.taskId) }) != nil {
                Text("Clique para abrir o terminal")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textLabel)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 260, alignment: .leading)
        .themePanel(radius: Theme.Radius.card, padding: nil)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private var accessibilityText: String {
        let tasks = musician.parts.map(\.badge).joined(separator: ", ")
        return [name, pose.title.lowercased(), tasks.isEmpty ? nil : tasks].compactMap { $0 }.joined(separator: ", ")
    }

    private func open(_ part: Musician.Part?) {
        guard let part, let target = terminal(part.taskId) else { return }
        openWindow(id: TaskTerminalWindow.windowID, value: target)
        NSApp.activate(ignoringOtherApps: true)
    }
}
