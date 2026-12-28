import CoreGraphics
import Foundation
import XCTest

/// The middle of a toolbar control must include both the glyph and its
/// background. Ignore the glass rim, rounded corners and isolated highlights.
enum WatchToolbarPixels {
    static func foregroundRange(png: Data) -> Int? {
        guard let provider = CGDataProvider(data: png as CFData),
              let image = CGImage(pngDataProviderSource: provider, decode: nil,
                                  shouldInterpolate: false, intent: .defaultIntent),
              image.width >= 12, image.height >= 12,
              image.width <= 1024, image.height <= 1024 else { return nil }
        let width = image.width
        let height = image.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }
        var brightness = [Int]()
        for y in (height / 5)..<(height - height / 5) {
            for x in (width / 5)..<(width - width / 5) {
                let i = (y * width + x) * 4
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                brightness.append((299 * r + 587 * g + 114 * b) / 1000)
            }
        }
        brightness.sort()
        let skip = brightness.count / 20
        return brightness[brightness.count - 1 - skip] - brightness[skip]
    }
}

@MainActor
func assertToolbarGlyphIsVisible(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    guard element.exists, element.isHittable else {
        return XCTFail("Toolbar control is not hittable", file: file, line: line)
    }
    let range = WatchToolbarPixels.foregroundRange(png: element.screenshot().pngRepresentation)
    XCTAssertGreaterThanOrEqual(range ?? 0, 105,
                                "Low or missing glyph contrast in \(element.label)", file: file, line: line)
}
