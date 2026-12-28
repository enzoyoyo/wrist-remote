import AppKit
import CryptoKit
import Vision
import XCTest
@testable import WristRemoteBridge

final class BridgePhonePairingLinkTests: XCTestCase {
    func testPairingLinkContainsOnlyPublicMacCoordinates() throws {
        let key = P256.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let configuration = WristDirectBridgeConfiguration(
            endpoint: "http://192.168.1.42:60929/v1/bridge",
            serverIdentityPublicKey: key,
            serverName: "测试用 Mac & 桥"
        )
        let link = try XCTUnwrap(BridgePhonePairingLink.make(configuration: configuration))
        let components = try XCTUnwrap(URLComponents(url: link, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "wristremote")
        XCTAssertEqual(components.host, "pair")
        let items = try XCTUnwrap(components.queryItems)
        XCTAssertEqual(items.count, 5)
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) })
        XCTAssertEqual(values["host"], "192.168.1.42")
        XCTAssertEqual(values["port"], "60927")
        XCTAssertEqual(values["identity"], key)
        XCTAssertEqual(values["name"], configuration.serverName)
        XCTAssertEqual(values["version"], "1")
        XCTAssertNotNil(BridgePhonePairingLink.qrImage(for: link))
    }

    func testMacQRCodeDecodesThroughThePhoneParser() throws {
        let key = P256.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let name = "会议室 + 导演 & Mac #1"
        let link = try XCTUnwrap(BridgePhonePairingLink.make(host: "192.168.1.42", publicKey: key, name: name))
        let code = try XCTUnwrap(BridgePhonePairingLink.qrImage(for: link))
        let source = try XCTUnwrap(code.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let side = (source.width + 8) * 6
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: side, height: side,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(bounds)
        bitmap.interpolationQuality = .none
        bitmap.draw(source, in: bounds.insetBy(dx: 24, dy: 24))
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: XCTUnwrap(bitmap.makeImage()), options: [:]).perform([request])
        let payload = try XCTUnwrap(request.results?.first?.payloadStringValue)
        let parsed = try WristPairingLink.parse(XCTUnwrap(URL(string: payload)))
        XCTAssertEqual(parsed.host, "192.168.1.42")
        XCTAssertEqual(parsed.serverName, name)
        XCTAssertEqual(parsed.serverIdentityPublicKey, key)
        XCTAssertEqual(parsed.pairingURL, link)
    }

    func testLiteralIPv6AndMalformedAddressesUseTheSamePairingRules() throws {
        let key = P256.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let url = try XCTUnwrap(BridgePhonePairingLink.make(host: "[fd01::2]", publicKey: key, name: "Studio"))
        XCTAssertEqual(try WristPairingLink.parse(url).host, "fd01::2")
        for host in ["10.0.0.1\0extra", "[10.0.0.1]", "[[fd01::1]]", "10.0.0.1\n"] {
            XCTAssertNil(BridgePhonePairingLink.make(host: host, publicKey: key, name: "Studio"))
            XCTAssertThrowsError(try WristPairingLink.validated(host: host, publicKey: key, serverName: "Studio"))
        }
    }

    func testUnavailableOrPublicEndpointHasNoPairingLink() {
        XCTAssertNil(BridgePhonePairingLink.make(configuration: nil))
        let configuration = WristDirectBridgeConfiguration(
            endpoint: "http://192.0.2.42:60929/v1/bridge",
            serverIdentityPublicKey: P256.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString(),
            serverName: "Mac"
        )
        XCTAssertNil(BridgePhonePairingLink.make(configuration: configuration))
    }
}
