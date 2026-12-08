import SwiftUI
import CoreGraphics

/// NextUp's own look: night blues, a violet-to-mint gradient, and a glyph of two stacked
/// cards with a play mark. scripts/make-icon.swift and docs/wordmark.svg use the same values.
enum Brand {
    static let night = Color(red: 0x12 / 255, green: 0x11 / 255, blue: 0x1F / 255) // #12111F
    static let dusk = Color(red: 0x2A / 255, green: 0x21 / 255, blue: 0x50 / 255)  // #2A2150
    static let violet = Color(red: 0x8B / 255, green: 0x6C / 255, blue: 0xFF / 255) // #8B6CFF
    static let mint = Color(red: 0x3D / 255, green: 0xDC / 255, blue: 0xB4 / 255)   // #3DDCB4
    static let mist = Color(red: 0xDC / 255, green: 0xD9 / 255, blue: 0xF2 / 255)   // #DCD9F2

    static var gradient: LinearGradient {
        LinearGradient(colors: [violet, mint], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The glyph's shapes in a unit square, y pointing down.
enum Glyph {
    static let backCard = CGRect(x: 0.34, y: 0.08, width: 0.56, height: 0.70)
    static let frontCard = CGRect(x: 0.10, y: 0.22, width: 0.56, height: 0.70)
    static let cornerRadius: CGFloat = 0.10
    static let play: [CGPoint] = [CGPoint(x: 0.31, y: 0.44), CGPoint(x: 0.31, y: 0.70), CGPoint(x: 0.52, y: 0.57)]

    static func card(_ r: CGRect, in size: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: r.minX * size, y: r.minY * size, width: r.width * size, height: r.height * size),
             cornerRadius: cornerRadius * size, style: .continuous)
    }

    static func playPath(in size: CGFloat) -> Path {
        var p = Path()
        p.addLines(play.map { CGPoint(x: $0.x * size, y: $0.y * size) })
        p.closeSubpath()
        return p
    }
}

struct GlyphView: View {
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                Glyph.card(Glyph.backCard, in: s).fill(Brand.violet.opacity(0.55))
                Glyph.card(Glyph.frontCard, in: s).fill(Brand.gradient)
                Glyph.playPath(in: s).fill(Color.white)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// "NextUp" with the glyph; "Up" in mint.
struct Wordmark: View {
    var size: CGFloat = 14
    var body: some View {
        HStack(spacing: size * 0.25) {
            GlyphView().frame(width: size * 1.15, height: size * 1.15)
            (Text("Next").foregroundStyle(.primary) + Text("Up").foregroundStyle(Brand.mint))
                .font(.system(size: size, weight: .heavy, design: .rounded))
        }
    }
}
