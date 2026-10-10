#if DEBUG
import AppKit
import NotchestraCore
import SwiftUI

/// Debug only: the background of the DMG window (`scripts/release.sh`), drawn with the mascot and
/// the MASTER tokens, no image. `--render-dmg-background <dir>` writes `background.png` (1x) and
/// `background@2x.png`, committed in `packaging/dmg/`.
///
/// The Finder window of the DMG is `size` points; release.sh puts the app icon at `appIcon` and the
/// Applications link at `applicationsIcon` (icon centers), on both sides of the arrow.
struct DMGBackgroundView: View {
    static let size = CGSize(width: 640, height: 400)
    static let appIcon = CGPoint(x: 170, y: 250)
    static let applicationsIcon = CGPoint(x: 470, y: 250)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(hex: 0xF4F1EA)
            VStack(spacing: 10) {
                MascotView(pose: .conducting, width: 84)
                Text("Notchestra")
                    .font(.system(size: 25, weight: .bold))
                    .tracking(-0.5)
                    .foregroundStyle(Color(hex: 0x1A1A1C))
                HStack(spacing: 8) {
                    ForEach(Array(AgentChannel.defaults.enumerated()), id: \.offset) { _, channel in
                        Circle()
                            .fill(Color(hex: channel.hex))
                            .frame(width: 7, height: 7)
                            .shadow(color: Color(hex: channel.hex).opacity(0.6), radius: 4)
                    }
                }
            }
            .frame(width: Self.size.width)
            .padding(.top, 34)

            // The two icon wells, so the icons sit on something when Finder draws them.
            ForEach([Self.appIcon, Self.applicationsIcon], id: \.x) { center in
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(hex: 0xFBFAF6))
                    .shadow(color: Color(hex: 0x281E14).opacity(0.10), radius: 1.5, y: 1)
                    .frame(width: 150, height: 150)
                    .position(x: center.x, y: center.y + 4)
            }
            DMGArrow()
                .stroke(Color(hex: 0xF5A524), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .frame(width: 96, height: 22)
                .position(x: (Self.appIcon.x + Self.applicationsIcon.x) / 2, y: Self.appIcon.y - 8)
            Text("ARRASTE PARA APLICATIVOS")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(10.5 * 0.14)
                .foregroundStyle(Color(hex: 0x8A867E))
                .frame(width: Self.size.width)
                .position(x: Self.size.width / 2, y: Self.size.height - 30)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .light)
    }

    /// Writes the 1x and 2x PNGs to `directory`.
    @MainActor
    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (scale, name) in [(1.0, "background.png"), (2.0, "background@2x.png")] {
            let renderer = ImageRenderer(content: DMGBackgroundView())
            renderer.scale = scale
            guard let image = renderer.cgImage else { continue }
            let rep = NSBitmapImageRep(cgImage: image)
            // 72 dpi at 1x, 144 at 2x: Finder (and tiffutil) read the size in points from it.
            rep.size = size
            guard let png = rep.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: directory.appendingPathComponent(name))
        }
    }
}

/// A long arrow pointing right, from the app to Applications.
private struct DMGArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.move(to: CGPoint(x: rect.maxX - rect.height / 2, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.height / 2, y: rect.maxY))
        return path
    }
}
#endif
