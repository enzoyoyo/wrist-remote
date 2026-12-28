import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

enum BridgePairingDevice: String, Identifiable {
    case iphone
    case watch
    var id: Self { self }
}

enum BridgePhonePairingLink {
    static func make(configuration: WristDirectBridgeConfiguration?) -> URL? {
        guard let configuration, configuration.validated() != nil,
              let endpoint = URLComponents(string: configuration.endpoint),
              let host = endpoint.host
        else { return nil }
        return make(host: host, publicKey: configuration.serverIdentityPublicKey, name: configuration.serverName)
    }

    static func make(host: String, publicKey: String, name: String) -> URL? {
        guard WristDirectBridgeConfiguration.isPrivateLiteral(host) else { return nil }
        return WristPairingLink(host: host, serverIdentityPublicKey: publicKey, serverName: name).pairingURL
    }

    private static let context = CIContext()

    static func qrImage(for url: URL) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = context.createCGImage(output, from: output.extent)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

struct BridgeApprovalView: View {
    @ObservedObject var model: BridgeAppModel
    let request: BridgeAppModel.PairingRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(request.deviceName) 请求连接").font(.headline).lineLimit(2)
            Text("核对设备上的六位数字。只有两边一致时才允许连接。")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            HStack {
                Text(request.pairingCode)
                    .font(.system(size: 26, weight: .medium, design: .monospaced)).tracking(3)
                    .accessibilityLabel(request.pairingCode.map(String.init).joined(separator: " "))
                Spacer()
                Button("拒绝") { model.resolvePairing(false, requestID: request.id) }
                    .accessibilityIdentifier("deny-request")
                Button("数字一致，允许连接") { model.resolvePairing(true, requestID: request.id) }
                    .accessibilityIdentifier("approve-request").buttonStyle(.borderedProminent)
            }
        }.id(request.id)
    }
}

struct BridgePairingSheet: View {
    @ObservedObject var model: BridgeAppModel
    let device: BridgePairingDevice
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var copyError = false
    @State private var displayedCode: NSImage?
    @State private var initialClients: Set<String>?
    private var link: URL? { model.phonePairingLink }
    private var isPhone: Bool { device == .iphone }
    private var newlyConnected: WristRemoteClientSnapshot? {
        guard let initialClients else { return nil }
        return model.connectedClients.first {
            $0.transport == (isPhone ? "TCP" : "HTTP") && !initialClients.contains($0.id)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(isPhone ? "连接 iPhone 或 iPad" : "连接 Apple Watch").font(.title2.weight(.medium))
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("pairing-done")
            }
            Divider()
            if let request = model.pairingRequest {
                BridgeApprovalView(model: model, request: request)
            } else if let client = newlyConnected {
                Label("已连接 \(client.name)", systemImage: "checkmark.circle")
                    .font(.title2).accessibilityIdentifier("pairing-success")
                Text(isPhone ? "现在可以打开手机遥控，或在 Apple Watch 上选择这台 Mac。" : "现在可以在手表选择触控板、媒体或演示。")
            } else if !isPhone && model.hasPhone {
                watchInstructions
            } else if let link {
                if !isPhone { Text("先把与手表配对的 iPhone 连到这台 Mac。").font(.headline) }
                HStack(alignment: .center, spacing: 22) {
                    if let displayedCode {
                        Image(nsImage: displayedCode).interpolation(.none).resizable()
                            .frame(width: 204, height: 204).padding(14)
                            .background(Color.white)
                            .accessibilityLabel("用 iPhone 相机扫描的配对二维码")
                            .accessibilityIdentifier("pairing-qr")
                    }
                    VStack(alignment: .leading, spacing: 13) {
                        if model.isPreview { Text("演示二维码，不能用于连接。").font(.headline) }
                        Text("1.  在同一局域网内，用相机扫描二维码，打开「智表」。")
                        Text("2.  核对两端显示的六位数字，再允许连接。")
                        Text("也可以直接在手机上选择自动发现的 Mac。").foregroundStyle(.secondary)
                        Button(copied ? "已复制" : "复制配对链接") {
                            let pasteboard = model.isPreview ? NSPasteboard(name: .init("wristremote.preview")) : .general
                            pasteboard.clearContents()
                            copied = pasteboard.setString(link.absoluteString, forType: .string)
                            copyError = !copied
                        }.accessibilityIdentifier("copy-pairing")
                        if copyError { Text("未能复制，请重试。").foregroundStyle(.secondary) }
                    }.fixedSize(horizontal: false, vertical: true)
                }
                Text("扫码不会自动授权。链接含本机地址和公开身份，请只给自己的设备使用。")
                    .foregroundStyle(.secondary).font(.callout)
            } else {
                Text(model.isPaused ? "已暂停连接" : model.statusTitle).font(.headline)
                Text(model.isPaused ? "恢复服务后可重新配对。" : model.statusDetail).foregroundStyle(.secondary)
                if model.isPaused { Button("恢复连接") { model.setPaused(false) } }
                else { retry }
            }
            if let time = model.checkedConnectionAt {
                Text("上次检查 \(time.formatted(date: .omitted, time: .standard))").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(26)
        .frame(width: 590)
        .onAppear { initialClients = Set(model.connectedClients.map(\.id)) }
        .task(id: link) {
            copied = false
            copyError = false
            displayedCode = link.flatMap { BridgePhonePairingLink.qrImage(for: $0) }
        }
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
    }

    private var watchInstructions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("手机端已连接", systemImage: "checkmark.circle").font(.headline)
            if model.directBridgeConfiguration != nil {
                Text("打开手表上的「智表」，在左上角的设备列表中进入「连接设置」，打开「直接连接 Mac」。")
                Text("首次直连时，请在这里核对手表上的六位数字。")
            } else {
                Text("手表直连服务暂不可用。请让手表和 Mac 连接同一局域网。")
                retry
            }
            Text("触控板和媒体可以直连。录音仍需打开配对的 iPhone App。")
                .font(.callout).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var retry: some View {
        Button(model.checkingConnection ? "正在检查…" : "重新检查", action: model.checkConnection)
            .disabled(model.checkingConnection)
    }
}
