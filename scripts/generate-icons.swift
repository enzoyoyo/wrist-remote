import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

private struct IconOutput {
    let path: String
    let pixels: Int
}

private let outputs: [IconOutput] = [
    .init(path: "apps/WristRemote/iOS/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png", pixels: 1024),
    .init(path: "apps/WristRemote/Watch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png", pixels: 1024),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-16.png", pixels: 16),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-16@2x.png", pixels: 32),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-32.png", pixels: 32),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-32@2x.png", pixels: 64),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-128.png", pixels: 128),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-128@2x.png", pixels: 256),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-256.png", pixels: 256),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-256@2x.png", pixels: 512),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-512.png", pixels: 512),
    .init(path: "apps/WristRemoteBridge/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png", pixels: 1024),
]

private func removePNGMetadata(_ data: Data) throws -> Data {
    let bytes = [UInt8](data)
    let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
    guard bytes.starts(with: signature) else {
        throw CocoaError(.fileReadCorruptFile)
    }

    var output = Data(signature)
    var offset = signature.count
    var sawEnd = false
    let retainedChunks = Set(["IHDR", "sRGB", "IDAT", "IEND"])

    while offset + 12 <= bytes.count {
        let length =
            Int(bytes[offset]) << 24
            | Int(bytes[offset + 1]) << 16
            | Int(bytes[offset + 2]) << 8
            | Int(bytes[offset + 3])
        let end = offset + 12 + length
        guard end <= bytes.count,
              let type = String(
                  bytes: bytes[(offset + 4)..<(offset + 8)],
                  encoding: .ascii
              )
        else {
            throw CocoaError(.fileReadCorruptFile)
        }

        if retainedChunks.contains(type) {
            output.append(contentsOf: bytes[offset..<end])
        } else if type != "eXIf" {
            throw CocoaError(.fileReadUnknown)
        }

        offset = end
        if type == "IEND" {
            sawEnd = true
            break
        }
    }

    guard sawEnd, offset == bytes.count else {
        throw CocoaError(.fileReadCorruptFile)
    }
    return output
}

private func drawIcon(size: Int, watch: Bool) throws -> Data {
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }

    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: 1, y: -1)
    WristBrandMark.drawTile(in: context, side: CGFloat(size), watch: watch)

    guard let image = context.makeImage() else {
        throw CocoaError(.fileWriteUnknown)
    }
    let encoded = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        encoded,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return try removePNGMetadata(encoded as Data)
}

@main
private enum IconGenerator {
    static func main() throws {
        let checking = CommandLine.arguments.dropFirst().elementsEqual(["--check"])
        guard checking || CommandLine.arguments.count == 1 else {
            fputs("Use make icons or make check-icons.\n", stderr)
            exit(64)
        }
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("Makefile").path) else {
            fputs("Run make from the repository root.\n", stderr)
            exit(64)
        }
        for output in outputs {
            let url = root.appendingPathComponent(output.path)
            let bytes = try drawIcon(size: output.pixels, watch: output.path.contains("/Watch/"))
            if checking {
                guard let existing = try? Data(contentsOf: url), existing == bytes else {
                    fputs("Stale or missing icon at \(output.path). Run make icons.\n", stderr)
                    exit(1)
                }
            } else {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try bytes.write(to: url, options: .atomic)
            }
        }
        let action = checking ? "Verified" : "Generated"
        print("\(action) \(outputs.count) icon files.")
    }
}
