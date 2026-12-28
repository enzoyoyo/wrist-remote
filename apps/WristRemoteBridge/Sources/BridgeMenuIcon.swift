import AppKit

/// AppKit tints both states for the current menu bar and selection contrast.
@MainActor
enum BridgeMenuIcon {
    static let idle = make(connected: false)
    static let connected = make(connected: true)

    private static func make(connected: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 19), flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: bounds.midX, y: bounds.midY)
            let scale = bounds.height / 862
            context.scaleBy(x: scale, y: scale)
            let ink = CGColor(gray: 0, alpha: 1)
            WristBrandMark(pixels: 19).draw(in: context, ink: ink, pin: ink, outline: !connected)
            return true
        }
        image.isTemplate = true
        return image
    }
}
