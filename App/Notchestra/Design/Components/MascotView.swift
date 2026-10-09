import NotchestraCore
import SwiftUI

/// The maestro mascot of the MASTER, drawn with shapes (no image): a graphite pill in the shape of
/// the notch, LED eyes, a bow tie and a baton. The pose comes from the core (`MascotPose`); while it
/// conducts, the baton beats with the agent's output (`BatonMotion`) and rests when the agent is
/// quiet. With "Reduzir movimento" it stays still.
///
/// Drawn in the 64×48 box of the canvas (`Notch.dc.html`) and scaled to `width`.
struct MascotView: View {
    let pose: MascotPose
    var baton = BatonMotion()
    var width: CGFloat = 46
    /// The compact island (26 pt) leaves the bow tie out, like the canvas.
    var showsBowTie = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Refreshed on every beat and once more when the baton should rest.
    @State private var now = Date()

    static let box = CGSize(width: 64, height: 48)

    var body: some View {
        let swing = baton.swing(pose: pose, at: now, reduceMotion: reduceMotion)
        let geometry = MascotGeometry(pose: pose)
        ZStack(alignment: .topLeading) {
            pill(geometry)
            eyes(geometry)
            if showsBowTie { bowTie(geometry) }
            batonShape(geometry, swing: swing)
        }
        .frame(width: Self.box.width, height: Self.box.height, alignment: .topLeading)
        .scaleEffect(width / Self.box.width, anchor: .topLeading)
        .frame(width: width, height: width * Self.box.height / Self.box.width, alignment: .topLeading)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1), value: pose)
        .task(id: baton.beat) {
            now = Date()
            guard pose.followsOutput, !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(BatonMotion.restAfter))
            guard !Task.isCancelled else { return }
            now = Date()
        }
        .accessibilityElement()
        .accessibilityLabel("\(Mascot.name), \(pose.title.lowercased())")
    }

    // MARK: Parts

    private func pill(_ g: MascotGeometry) -> some View {
        let shape = MascotPill(top: g.bodyTop)
        return ZStack {
            shape.fill(Color(hex: 0x141418))
            shape.stroke(g.outline, lineWidth: pose == .asking ? 1.2 : 1)
        }
    }

    @ViewBuilder
    private func eyes(_ g: MascotGeometry) -> some View {
        let color = g.ink
        let top: CGFloat = 0
        switch pose {
        case .conducting:
            // Looking to the side.
            ForEach([27.0, 37.0], id: \.self) { x in
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 8).offset(x: x, y: 18 + top)
            }
        case .listening:
            ForEach([24.0, 34.0], id: \.self) { x in
                RoundedRectangle(cornerRadius: 1.25).fill(color).frame(width: 6, height: 2.5).offset(x: x, y: 21 + top)
            }
        case .asking:
            ForEach([27.0, 37.0], id: \.self) { x in
                ZStack(alignment: .topLeading) {
                    Circle().fill(color).frame(width: 7.2, height: 7.2)
                    Circle().fill(Color(hex: 0x141418)).frame(width: 2.2, height: 2.2).offset(x: 3.7, y: 2.9)
                }
                .offset(x: x - 3.6, y: 22 - 3.6 + top)
            }
        case .bravo:
            MascotStroke(points: [[(24, 24), (27, 19.5), (30, 24)], [(34, 24), (37, 19.5), (40, 24)]])
                .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .offset(y: top)
        case .offKey:
            MascotStroke(points: [[(24, 23), (30, 25)], [(40, 23), (34, 25)]])
                .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .offset(y: top)
        }
    }

    private func bowTie(_ g: MascotGeometry) -> some View {
        MascotBowTie()
            .fill(g.ink)
            .offset(y: g.bodyTop - 10)
    }

    private func batonShape(_ g: MascotGeometry, swing: Double) -> some View {
        MascotStroke(points: [[g.batonFrom, g.batonTo]])
            .stroke(Theme.textPrimary, style: StrokeStyle(lineWidth: showsBowTie ? 2 : 2.6, lineCap: .round))
            .rotationEffect(.degrees(swing), anchor: UnitPoint(x: g.batonFrom.0 / Self.box.width, y: g.batonFrom.1 / Self.box.height))
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.62), value: swing)
    }
}

/// Positions of the canvas for each pose (64×48 box).
struct MascotGeometry {
    let pose: MascotPose

    /// The body droops 2 pt when off key.
    var bodyTop: CGFloat { pose == .offKey ? 12 : 10 }

    var batonFrom: (CGFloat, CGFloat) {
        switch pose {
        case .conducting, .asking, .bravo: (50, pose == .conducting ? 16 : pose == .asking ? 14 : 12)
        case .listening: (51, 26)
        case .offKey: (51, 32)
        }
    }

    /// Up while conducting, down while listening, raised asking, very high for bravo, dropped off key.
    var batonTo: (CGFloat, CGFloat) {
        switch pose {
        case .conducting: (59, 4)
        case .listening: (60, 31)
        case .asking: (54, 2)
        case .bravo: (57, 1.5)
        case .offKey: (58, 42)
        }
    }

    /// Eyes and bow tie.
    var ink: Color {
        switch pose {
        case .bravo: Theme.success
        case .offKey: Theme.danger
        default: Theme.accent
        }
    }

    var outline: Color {
        switch pose {
        case .asking: Theme.accent
        case .bravo: Theme.success.opacity(0.7)
        case .offKey: Theme.danger.opacity(0.6)
        case .conducting, .listening: Color.white.opacity(0.22)
        }
    }
}

/// The body: a 44×26 pill with full radius, like the notch (canvas: `rect x=8 y=10 rx=13`).
private struct MascotPill: Shape {
    let top: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: CGRect(x: 8, y: top, width: 44, height: 26), cornerRadius: 13, style: .circular)
    }
}

/// Open polylines in the 64×48 box.
private struct MascotStroke: Shape {
    let points: [[(CGFloat, CGFloat)]]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for line in points {
            guard let first = line.first else { continue }
            path.move(to: CGPoint(x: first.0, y: first.1))
            for point in line.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
        }
        return path
    }
}

/// Two triangles under the eyes (canvas: `M27 38 L32 40.5 L27 43 Z M37 38 L32 40.5 L37 43 Z`).
private struct MascotBowTie: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 27, y: 38))
        path.addLine(to: CGPoint(x: 32, y: 40.5))
        path.addLine(to: CGPoint(x: 27, y: 43))
        path.closeSubpath()
        path.move(to: CGPoint(x: 37, y: 38))
        path.addLine(to: CGPoint(x: 32, y: 40.5))
        path.addLine(to: CGPoint(x: 37, y: 43))
        path.closeSubpath()
        return path
    }
}

/// Label of an empty state (`ContentUnavailableView`): the mascot at rest above the title.
struct MascotLabel: View {
    let title: String
    var pose: MascotPose = .listening

    init(_ title: String, pose: MascotPose = .listening) {
        self.title = title
        self.pose = pose
    }

    var body: some View {
        VStack(spacing: 12) {
            MascotView(pose: pose, width: 72)
            Text(title)
        }
    }
}
