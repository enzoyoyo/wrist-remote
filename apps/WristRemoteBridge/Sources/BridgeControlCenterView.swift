import AppKit
import SwiftUI

enum BridgePanel: String, CaseIterable, Identifiable {
    case overview = "设备连接"
    case remote = "按键与动作"
    case audio = "语音与录音"
    case reading = "提词与阅读"
    case television = "电视遥控"
    case settings = "设置"

    var id: Self { self }
    var icon: String {
        switch self {
        case .overview: "iphone.and.arrow.forward"
        case .remote: "rectangle.grid.3x3"
        case .audio: "waveform"
        case .reading: "text.book.closed"
        case .television: "tv"
        case .settings: "gearshape"
        }
    }
}

/// The menu, commands and window share one destination, even while closed.
@MainActor
final class BridgeNavigation: ObservableObject {
    static let windowID = "bridge"
    @Published var panel: BridgePanel? = .overview
    @Published var pairing: BridgePairingDevice?
    @Published var showingHelp = false

    func select(_ panel: BridgePanel, pairing: BridgePairingDevice? = nil) {
        showingHelp = false
        self.panel = panel
        self.pairing = pairing
    }
}

struct BridgeContentView: View {
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var navigation: BridgeNavigation
    @StateObject private var tvDraft = BridgeTelevisionDraft()

    private var selected: BridgePanel { navigation.panel ?? .overview }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: $navigation.panel) {
                    ForEach(BridgePanel.allCases) { item in
                        Label(item.rawValue, systemImage: item.icon)
                            .padding(.vertical, 4)
                            .tag(item)
                            .accessibilityIdentifier("panel-" + String(describing: item))
                    }
                }
                .listStyle(.sidebar)
                .scrollDisabled(false)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 8) {
                    Button { navigation.showingHelp = true } label: {
                        Label("使用说明", systemImage: "questionmark.circle")
                    }
                    .buttonStyle(.link)
                    .accessibilityIdentifier("open-help")
                    .disabled(model.pairingRequest != nil)
                    Divider().padding(.vertical, 4)
                    if model.isPreview {
                        Label("隔离预览", systemImage: "testtube.2").font(.callout)
                    }
                    Label(model.isPaused ? "已暂停" : model.connectedClients.isEmpty ? model.statusTitle :
                            "已连接 \(model.connectedClients.count) 台设备",
                          systemImage: model.isPaused ? "pause.circle" : model.connectedClients.isEmpty ? "link.badge.plus" : "link")
                        .font(.callout)
                        .lineLimit(2)
                        .accessibilityIdentifier("service-summary")
                    Text("智表  \(WristProductVersion.current)")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .navigationSplitViewColumnWidth(min: 165, ideal: 195, max: 245)
            .navigationTitle("智表")
        } detail: {
            VStack(spacing: 0) {
                if let request = model.pairingRequest, navigation.pairing == nil {
                    BridgeApprovalView(model: model, request: request)
                        .padding(.horizontal, 24).padding(.vertical, 16)
                    Divider()
                } else if let error = model.operationError {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                        Text(error).textSelection(.enabled).lineLimit(4)
                        Spacer()
                        Button { model.operationError = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("关闭提示")
                    }.padding(.horizontal, 24).padding(.vertical, 12)
                    Divider()
                }
                Group {
                    switch selected {
                    case .overview:
                        BridgeOverview(model: model, panel: $navigation.panel, pairing: $navigation.pairing)
                    case .remote:
                        BridgeButtonView(model: model)
                    case .audio:
                        BridgeAudioView(model: model)
                    case .reading:
                        BridgeReadingView(reader: model.reading, connected: model.hasPhone, paused: model.isPaused) {
                            if model.isPaused { model.setPaused(false) }
                            else { navigation.pairing = .iphone }
                        }
                    case .television:
                        BridgeTelevisionView(adapter: model.television, draft: tvDraft, preview: model.isPreview, paused: model.isPaused)
                    case .settings:
                        BridgeConnectionSettingsView(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .navigationTitle(selected.rawValue)
            .toolbar {
                ToolbarItemGroup {
                    Button { model.checkConnection() } label: {
                        if model.checkingConnection { ProgressView().controlSize(.small) }
                        else { Label("重新检查连接", systemImage: "arrow.clockwise") }
                    }
                    .accessibilityIdentifier("check-connection")
                    .keyboardShortcut("r")
                    .disabled(model.isPaused || model.checkingConnection)
                    .help("重新检查连接和权限 (⌘R)")
                    if !WristInternetRelayConfiguration.isEnabledForCurrentBuild {
                        Button { model.setPaused(!model.isPaused) } label: {
                            Label(model.isPaused ? "恢复连接" : "暂停连接", systemImage: model.isPaused ? "play.circle" : "pause.circle")
                        }
                        .accessibilityIdentifier("pause-connections")
                        .disabled(model.revokingDevices || (!model.isPaused && !model.canPause))
                        .help(model.isPaused ? "恢复连接" : (model.canPause ? "暂停接收遥控，断开当前设备" : "请先结束语音"))
                    }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 780, idealWidth: 910, minHeight: 540, idealHeight: 635)
        .sheet(item: $navigation.pairing) { device in BridgePairingSheet(model: model, device: device) }
        .sheet(isPresented: $navigation.showingHelp) {
            BridgeHelpSheet(navigation: navigation)
        }
        .onChange(of: model.pairingRequest?.id) { id in
            if id != nil { navigation.showingHelp = false }
        }
        .onChange(of: model.isPaused) { paused in
            if paused {
                navigation.pairing = nil
                if selected != .settings { navigation.select(.overview) }
            }
        }
        .onDisappear { navigation.pairing = nil; navigation.showingHelp = false }
    }
}

/// All pages use a common readable column. The native sidebar and toolbar
/// continue to adapt to system appearance, text and contrast preferences.
struct BridgePage<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24, content: content)
                .frame(maxWidth: 770, alignment: .leading)
                .padding(.horizontal, 30).padding(.vertical, 26)
                .frame(maxWidth: .infinity)
        }
    }
}

struct BridgeSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct BridgeRow<Trailing: View>: View {
    let icon: String
    let title: String
    let detail: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 13) {
            Image(systemName: icon).font(.title2).foregroundStyle(.secondary)
                .frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            trailing().fixedSize(horizontal: true, vertical: false)
        }.padding(.vertical, 11)
    }
}

private struct BridgeOverview: View {
    @ObservedObject var model: BridgeAppModel
    @Binding var panel: BridgePanel?
    @Binding var pairing: BridgePairingDevice?

    var body: some View {
        BridgePage {
            nextStep
            if model.didRevokeDevices {
                Label("已撤销所有设备授权，恢复后请重新配对。", systemImage: "checkmark.circle")
                    .accessibilityIdentifier("trust-cleared")
            }
            if let receipt = model.inputReceipt { BridgeReceiptView(receipt: receipt) }
            Divider()
            BridgeSection("设备") {
                device(.iphone)
                Divider()
                device(.watch)
            }
            BridgeSection("这台 Mac") {
                BridgeRow(icon: "hand.raised", title: "电脑控制",
                          detail: model.isAccessibilityTrusted ? "辅助功能已允许" : "移动指针和发送按键需要辅助功能权限") {
                    if model.isAccessibilityTrusted {
                        Label("已允许", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                    } else {
                        Button("去授权", action: model.requestAccessibility).accessibilityIdentifier("allow-accessibility")
                    }
                }
                Divider()
                BridgeRow(icon: "rectangle.grid.3x3", title: "按键映射",
                          detail: model.activeProfile.map { "已启用 \($0.enabledGestureCount) / 36 个手势，在 iPhone 的「按键与手感」中修改。" } ?? "在 iPhone 的「按键与手感」中设置并同步。") {
                    Button("查看按键") { panel = .remote }.accessibilityIdentifier("show-bindings")
                }
            }
            if let timestamp = model.checkedConnectionAt, !model.isPaused {
                Text("上次检查 \(timestamp.formatted(date: .omitted, time: .standard))")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var nextStep: some View {
        let step = model.dashboard
        return HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 9) {
                Text(step.title).font(.system(size: 25, weight: .medium)).accessibilityAddTraits(.isHeader)
                Text(model.didRevokeDevices ? "恢复服务后，给自己的设备重新配对。" : step.detail)
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if step.nextStep == .preparing {
                    ProgressView().controlSize(.small)
                } else {
                    Button(action: { perform(step.nextStep) }) {
                        if model.checkingConnection && [.retryNetwork, .retryIdentity].contains(step.nextStep) {
                            HStack { ProgressView().controlSize(.small); Text("正在检查") }
                        } else {
                            Label(step.button, systemImage: step.icon)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 5)
                    .accessibilityIdentifier("next-step")
                    .disabled(model.revokingDevices || (model.checkingConnection && [.retryNetwork, .retryIdentity].contains(step.nextStep)))
                }
            }
            Spacer(minLength: 0)
            // Launch Services can still return the previous version's artwork
            // after an in-place update. Draw from the same paths as the icons.
            Canvas { context, size in
                context.withCGContext { WristBrandMark.drawTile(in: $0, side: size.width) }
            }
            .frame(width: 80, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
            .frame(width: 98, height: 98)
            .accessibilityHidden(true)
        }
    }

    private func perform(_ step: BridgeDashboard.NextStep) {
        switch step {
        case .resume: model.setPaused(false)
        case .preparing: break
        case .retryIdentity, .retryNetwork: model.checkConnection()
        case .pairPhone: pairing = .iphone
        case .grantAccess: model.requestAccessibility()
        case .useRemote: panel = .remote
        }
    }

    private func device(_ device: BridgePairingDevice) -> some View {
        let phone = device == .iphone
        let clients = model.connectedClients.filter { $0.transport == (phone ? "TCP" : "HTTP") }
        let lastReturn = model.connectedClients.compactMap(\.watchReturnAt).max()
        let subtitle = phone ? "已配对的设备可自动连接。新设备请用相机扫码。" :
            (model.directBridgeConfiguration != nil ? (model.hasPhone ? "在手表的「连接设置」中打开直连。" : "先连接 iPhone，再在手表上开启直连。") :
             "直连服务暂不可用，语音和中转控制请使用 iPhone。")
        return BridgeRow(icon: phone ? "iphone" : "applewatch",
                         title: phone ? "iPhone 或 iPad" : "Apple Watch",
                         detail: model.isPaused ? "服务已暂停" : BridgeDashboard.deviceDetail(
                            isPhone: phone, names: clients.map(\.name), lastReturn: lastReturn, fallback: subtitle,
                            disconnectedReturn: model.hasPhone ? nil : model.lastRelayedWatchReturn)) {
            Button(clients.isEmpty ? (phone ? "配对 iPhone" : (lastReturn == nil ? "连接手表" : "设置直连")) : "添加设备") { pairing = device }
                .accessibilityIdentifier(phone ? "pairIPhone" : "pairAppleWatch")
                .disabled(model.isPaused)
        }
    }
}

struct BridgeReceiptView: View {
    let receipt: BridgeInputReceipt
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: receipt.accepted ? "checkmark.circle" : "exclamationmark.circle")
            Text(receipt.title)
            Text(receipt.accepted ? "已提交" : "未执行，请检查映射和权限").foregroundStyle(.secondary)
            Spacer()
            Text(receipt.date, style: .time).foregroundStyle(.secondary)
        }.font(.callout).accessibilityElement(children: .combine)
    }
}
