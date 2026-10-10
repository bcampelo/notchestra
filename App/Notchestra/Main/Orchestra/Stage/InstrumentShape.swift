import NotchestraCore
import SwiftUI

/// The simple instruments of the stage, drawn with paths in a 30×30 box (no image), in the
/// channel color of the musician: the closed parts filled lightly, every line stroked.
struct InstrumentShape: Shape {
    enum Layer { case body, lines }

    let instrument: Instrument
    let layer: Layer

    static let box: CGFloat = 30

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / Self.box
        var path = layer == .body ? bodyPath : linesPath
        path = path.applying(CGAffineTransform(scaleX: scale, y: scale))
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }

    /// Closed parts (the wooden body, the bell, the drum).
    private var bodyPath: Path {
        var p = Path()
        switch instrument {
        case .violin:
            p.addEllipse(in: CGRect(x: 3, y: 15, width: 12, height: 10))
            p.addEllipse(in: CGRect(x: 7, y: 9, width: 10, height: 9))
        case .cello:
            p.addEllipse(in: CGRect(x: 8, y: 7, width: 14, height: 19))
        case .flute:
            p.addRoundedRect(in: CGRect(x: 0, y: 13, width: 30, height: 4), cornerSize: CGSize(width: 2, height: 2))
        case .trumpet:
            p.move(to: CGPoint(x: 18, y: 15))
            p.addLine(to: CGPoint(x: 28, y: 8))
            p.addLine(to: CGPoint(x: 28, y: 22))
            p.closeSubpath()
        case .harp:
            p.move(to: CGPoint(x: 5, y: 28))
            p.addLine(to: CGPoint(x: 5, y: 4))
            p.addQuadCurve(to: CGPoint(x: 26, y: 9), control: CGPoint(x: 16, y: 0))
            p.closeSubpath()
        case .drum:
            p.addEllipse(in: CGRect(x: 3, y: 12, width: 24, height: 8))
            p.addRect(CGRect(x: 3, y: 16, width: 24, height: 9))
        case .horn:
            p.move(to: CGPoint(x: 19, y: 12))
            p.addLine(to: CGPoint(x: 29, y: 6))
            p.addLine(to: CGPoint(x: 29, y: 21))
            p.addLine(to: CGPoint(x: 19, y: 17))
            p.closeSubpath()
        case .clarinet:
            p.move(to: CGPoint(x: 18, y: 24))
            p.addLine(to: CGPoint(x: 26, y: 29))
            p.addLine(to: CGPoint(x: 17, y: 30))
            p.closeSubpath()
        }
        return p
    }

    /// Outlines, strings, bows and keys.
    private var linesPath: Path {
        var p = bodyPath
        switch instrument {
        case .violin:
            p.move(to: CGPoint(x: 14, y: 11)); p.addLine(to: CGPoint(x: 26, y: 2))
            // The bow across the strings.
            p.move(to: CGPoint(x: 1, y: 8)); p.addLine(to: CGPoint(x: 22, y: 27))
        case .cello:
            p.move(to: CGPoint(x: 15, y: 7)); p.addLine(to: CGPoint(x: 15, y: 0))
            p.move(to: CGPoint(x: 15, y: 26)); p.addLine(to: CGPoint(x: 15, y: 30))
            p.move(to: CGPoint(x: 1, y: 14)); p.addLine(to: CGPoint(x: 29, y: 19))
        case .flute:
            for x in [12.0, 17, 22] { p.addEllipse(in: CGRect(x: x - 0.9, y: 14.1, width: 1.8, height: 1.8)) }
        case .trumpet:
            p.addRect(CGRect(x: 2, y: 13, width: 16, height: 4))
            for x in [7.0, 10, 13] { p.move(to: CGPoint(x: x, y: 13)); p.addLine(to: CGPoint(x: x, y: 9)) }
        case .harp:
            for x in [9.0, 13, 17, 21] {
                // From the curved top (the quad curve above) to the diagonal pillar.
                let t = (x - 5) / 21
                let top = (1 - t) * (1 - t) * 4 + t * t * 9
                let bottom = 28 - 19 * t
                p.move(to: CGPoint(x: x, y: top + 1)); p.addLine(to: CGPoint(x: x, y: bottom - 1))
            }
        case .drum:
            p.move(to: CGPoint(x: 8, y: 2)); p.addLine(to: CGPoint(x: 14, y: 13))
            p.move(to: CGPoint(x: 24, y: 2)); p.addLine(to: CGPoint(x: 17, y: 13))
        case .horn:
            p.addEllipse(in: CGRect(x: 4, y: 6, width: 16, height: 16))
            p.addEllipse(in: CGRect(x: 9, y: 11, width: 6, height: 6))
        case .clarinet:
            p.move(to: CGPoint(x: 5, y: 1)); p.addLine(to: CGPoint(x: 21, y: 26))
            for t in [0.3, 0.45, 0.6] {
                let x = 5 + 16 * t, y = 1 + 25 * t
                p.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
            }
        }
        return p
    }
}
