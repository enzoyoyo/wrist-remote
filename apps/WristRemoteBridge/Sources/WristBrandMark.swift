import CoreGraphics
import Foundation

/// Shared geometry for the menu bar and app icons. The origin is the dial
/// centre, with positive y pointing down. A half-turn produces the opposing
/// lug and leaves a continuous Z in the negative space.
struct WristBrandMark {
    let face: CGPath
    let band: CGPath
    let pivot: CGPath

    /// Draw the full-bleed artwork in top-left coordinates. The system masks
    /// exported icons. The Mac window supplies its own continuous corner mask.
    static func drawTile(in context: CGContext, side: CGFloat, watch: Bool = false) {
        let pixels = Int(side.rounded())
        let magnification: CGFloat = watch ? 1.01 : (pixels <= 16 ? 1.085 : (pixels <= 32 ? 1.02 : 0.94))
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(true)
        context.setFillColor(color(0xF2F0E8))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.translateBy(x: side / 2, y: side / 2)
        let scale = side * magnification / 1024
        context.scaleBy(x: scale, y: scale)
        WristBrandMark(pixels: pixels).draw(in: context, ink: color(0x13171B), pin: color(0xFC521A))
    }

    private static func color(_ rgb: Int) -> CGColor {
        CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    init(pixels: Int) {
        // Widen the negative space and dial pin on the smallest pixel grids.
        let tiny = pixels <= 20
        let small = pixels <= 32
        let opening: CGFloat = tiny ? 115 : (small ? 96 : 81)
        let tip: CGFloat = tiny ? 3 : (small ? 19 : 28)
        let corner: CGFloat = tiny ? 84 : (small ? 108 : 122)
        let edge: CGFloat = tiny ? 329 : (small ? 321 : 318)
        let radius: CGFloat = tiny ? 47 : (small ? 39 : 30)

        let body = CGMutablePath()
        body.move(to: .init(x: -282, y: corner))
        body.addLine(to: .init(x: -282, y: -43))
        body.addCurve(to: .init(x: -59, y: -275),
                      control1: .init(x: -282, y: -195), control2: .init(x: -199, y: -275))
        body.addLine(to: .init(x: 60, y: -275))
        body.addQuadCurve(to: .init(x: 248, y: -170), control: .init(x: 191, y: -275))
        body.addLine(to: .init(x: -47, y: -170))
        body.addQuadCurve(to: .init(x: -163, y: -opening), control: .init(x: -163, y: -170))
        body.addLine(to: .init(x: tip, y: -opening))
        body.closeSubpath()
        face = body

        let strap = CGMutablePath()
        strap.addLines(between: [
            .init(x: -177, y: -edge), .init(x: -139, y: -386),
            .init(x: 139, y: -386), .init(x: 177, y: -edge)
        ])
        strap.closeSubpath()
        band = strap
        pivot = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2),
                       transform: nil)
    }

    func draw(in context: CGContext, ink: CGColor, pin: CGColor, outline: Bool = false) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(ink)
        context.setStrokeColor(ink)
        context.setLineJoin(.round)
        context.setLineWidth(44)
        for _ in 0..<2 {
            context.addPath(face)
            context.drawPath(using: outline ? .stroke : .fill)
            context.addPath(band)
            context.fillPath()
            context.scaleBy(x: -1, y: -1)
        }
        if !outline {
            context.setFillColor(pin)
            context.addPath(pivot)
            context.fillPath()
        }
    }
}
