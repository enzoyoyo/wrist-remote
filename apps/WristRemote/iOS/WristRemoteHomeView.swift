import SwiftUI

struct WristRemoteHomeView: View {
    @ObservedObject var connection: WristBridgeConnection
    @ObservedObject var relay: WatchRelayController
    @ObservedObject var settings: WatchLayoutSettings
    @ObservedObject var profileStore: WatchActionProfileStore

    var body: some View {
        Form {
            Section {
                statusRow(connection.isConnected ? connection.macName : "Mac",
                          detail: connection.isConnected ? connection.directRouteStatusText : connection.statusText,
                          image: "laptopcomputer", ready: connection.isConnected)
                if UIDevice.current.userInterfaceIdiom == .phone {
                    statusRow("Apple Watch", detail: watchStatusDetail,
                              image: "applewatch", ready: relay.isWatchReachable,
                              lastReturn: connection.isConnected && relay.isWatchPaired && relay.isWatchAppInstalled
                                  ? connection.lastWatchReturnAt : nil)
                }
                if let code = connection.displayedPairingCode {
                    LabeledContent("Mac 确认码") {
                        Text(code.map(String.init).joined(separator: " "))
                            .font(.system(.title3, design: .monospaced, weight: .semibold))
                    }
                }
                if connection.requiresServerTrustConfirmation { trustConfirmation }
                if let error = connection.pairingLinkError {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("pairing-link-error")
                }
                if !connection.guidanceText.isEmpty {
                    Text(connection.guidanceText)
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("connection-guidance")
                }
                if UIDevice.current.userInterfaceIdiom == .phone, let error = relay.lastErrorText {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                }
                if connection.canRestartDiscovery {
                    Button("重新查找 Mac", systemImage: "arrow.clockwise") {
                        relay.refreshStatus()
                        connection.restartDiscovery(reason: "wrist_remote_manual")
                    }
                    .accessibilityIdentifier("retry-connection")
                }
                if connection.isConnected {
                    WristPhoneLinkCheck(connection: connection)
                } else if connection.displayedPairingCode == nil && !connection.requiresServerTrustConfirmation {
                    pairingLink
                }
            } header: {
                Text("设备")
            }

            Section {
                NavigationLink {
                    WristPhoneRemoteView(connection: connection, profileStore: profileStore)
                } label: {
                    homeAction("打开手机遥控", symbol: "rectangle.grid.3x3.fill", color: .blue)
                }
                .accessibilityIdentifier("open-phone-remote")
                NavigationLink {
                    WatchCustomizationView(settings: settings, profileStore: profileStore,
                                           connection: connection, relay: relay)
                } label: {
                    homeAction("按键与手感", symbol: "slider.horizontal.3", color: .indigo)
                }
                .accessibilityIdentifier("open-customization")
                NavigationLink { WristReadingView(connection: connection) } label: {
                    homeAction("提词与阅读会话", symbol: "text.book.closed.fill", color: .teal)
                }
                .accessibilityIdentifier("open-reader")
            } header: {
                Text("常用功能")
            } footer: {
                Text(connection.isConnected ? mappingStatusDetail : "连接后才能遥控。离线时可以试按和设置按键。")
            }

            Section {
                DisclosureGroup {
                    ForEach(Array(settings.favorites.enumerated()), id: \.offset) { index, command in
                        LabeledContent("收藏 \(index + 1)") {
                            Label(command.displayTitle, systemImage: command.systemImage)
                        }
                    }
                } label: {
                    Label("手表收藏按键", systemImage: "star").frame(minHeight: 44)
                }
                if connection.isConnected { pairingLink }
                NavigationLink {
                    WristPrivateNetworkView(connection: connection)
                } label: {
                    Label("私有网络", systemImage: "lock.shield")
                        .frame(minHeight: 44)
                }
                .disabled(!connection.canChangePairing)
                .accessibilityIdentifier("open-private-network")
                NavigationLink {
                    WristPairingMaintenanceView(connection: connection)
                } label: {
                    Label("配对管理", systemImage: "key")
                        .frame(minHeight: 44)
                }
                .disabled(!connection.canChangePairing)
            } header: {
                Text("设置")
            } footer: {
                Text(WristInternetRelayConfiguration.isEnabledForCurrentBuild
                     ? "可在私有网络设置中查看连接方式。"
                     : "仅局域网或 Tailscale 私有直连，公共中继已禁用。")
            }

            Section("语音与隐私") {
                Text("发给 Codex：手表录音经私有桥交给 Mac，再由 Codex 处理。\n遥控器听写：在 Mac 本地转写后输入前台 App。")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("按键设置仅用于「智表」，不影响其他遥控器。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("智表", value: WristProductVersion.current)
                    .accessibilityIdentifier("product-version")
            }
        }
        .navigationTitle("智表")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    WristPhonePracticeView(feedback: profileStore.phoneFeedbackEnabled)
                } label: { Text("试按") }
                .accessibilityIdentifier("practice-phone")
                .accessibilityHint("只在本机练习，不会控制 Mac")
            }
        }
    }

    private var pairingLink: some View {
        NavigationLink {
            WristPairingHelpView(connection: connection)
        } label: {
            Label("扫码或从链接连接", systemImage: "qrcode.viewfinder")
                .frame(minHeight: 44)
        }
        .disabled(!connection.canChangePairing)
        .accessibilityIdentifier("open-pairing")
    }

    private func homeAction(_ name: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            Text(name).foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var trustConfirmation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("首次信任这台 Mac").font(.headline)
            Text("请核对六位码，并在 Mac 上批准同一个码。两边确认前不会同步任务、映射或遥控凭证。")
                .font(.footnote).foregroundStyle(.secondary)
            if let fingerprint = connection.displayedServerIdentityFingerprint {
                Text("身份指纹 \(fingerprint)…")
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            HStack {
                Button("拒绝", role: .destructive) { connection.resolveServerTrust(false) }
                    .buttonStyle(.bordered)
                Spacer()
                Button("信任这台 Mac") { connection.resolveServerTrust(true) }
                    .buttonStyle(.borderedProminent)
            }.frame(minHeight: 44)
        }.padding(.vertical, 4)
    }

    private func statusRow(_ title: String, detail: String, image: String, ready: Bool,
                           lastReturn: Date? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: image).font(.title3).frame(width: 34)
                .foregroundStyle(ready ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
                if let lastReturn {
                    Text("上次与 Mac 往返  \(lastReturn.formatted(date: Calendar.current.isDateInToday(lastReturn) ? .omitted : .abbreviated, time: .standard))")
                        .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                        .accessibilityIdentifier("watch-last-return")
                }
            }
            Spacer(minLength: 8)
            Image(systemName: ready ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(ready ? Color.green : .secondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }

    private var watchStatusDetail: String {
        if relay.activationState != .activated { return "正在检查手表连接" }
        if !relay.isWatchPaired { return "请先在系统 Watch App 配对" }
        if !relay.isWatchAppInstalled { return "请在 iPhone 的 Watch App 中安装「智表」" }
        if !relay.isWatchReachable { return "请解锁手表并打开「智表」" }
        if !connection.isConnected { return "已连接 iPhone，等待 Mac" }
        return relay.isActionProfileReady ? "已连接，按键已同步" : "已连接 iPhone，等待按键同步"
    }

    private var mappingStatusDetail: String {
        if relay.isActionProfileReady { return "按键配置已同步 · 版本 \(profileStore.revision)" }
        if !connection.isConnected { return "连接 Mac 后同步按键配置" }
        if !connection.supportsWatchActionProfiles { return "Mac 端需要更新" }
        return connection.watchActionProfileError ?? "正在同步按键配置"
    }
}

private struct WristPrivateNetworkView: View {
    @ObservedObject var connection: WristBridgeConnection
    @State private var isEnabled = false
    @State private var host = ""
    @State private var error: String?
    @State private var saved = false
    @FocusState private var isHostFocused: Bool

    var body: some View {
        Form {
            Section("当前路径") {
                Label(connection.directRouteStatusText, systemImage: "lock.shield")
            }
            Section {
                Toggle("Tailscale 私有直连", isOn: $isEnabled)
                    .toggleStyle(WristFormSwitchStyle())
                    .accessibilityIdentifier("private-path-toggle")
                TextField("Mac 的 Tailscale IP", text: $host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .focused($isHostFocused)
                    .submitLabel(.done)
                    .onSubmit { isHostFocused = false }
                    .disabled(!isEnabled)
                    .accessibilityIdentifier("private-network-host")
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                        .accessibilityIdentifier("private-network-error")
                }
                Button("保存并重新连接") {
                    isHostFocused = false
                    error = connection.updatePrivateNetwork(isEnabled: isEnabled, host: host)?.localizedDescription
                    saved = error == nil
                }
                .accessibilityIdentifier("private-network-save")
                if saved {
                    Label("设置已保存，正在按可用路径连接", systemImage: "checkmark")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("非局域网连接")
            } footer: {
                Text("iPhone 与 Mac 需加入同一个私有网络。只接受 100.x 或 fd7a… 的 Tailscale 地址，端口固定为 60927。")
            }
            Section("安全边界") {
                Text("先尝试局域网，未连上再尝试 Tailscale；不会抢占已建立的连接。")
                Text("不会开启 Funnel、公共中继或路由器端口映射。Mac 仍会验证配对身份并加密传输。")
            }.font(.subheadline).foregroundStyle(.secondary)
        }
        .navigationTitle("私有网络")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            isEnabled = connection.isPrivateNetworkEnabled
            host = connection.privateNetworkHost
        }
        .onChange(of: host) { _, _ in saved = false; error = nil }
        .onChange(of: isEnabled) { _, _ in saved = false; error = nil }
    }
}

private struct WristPairingMaintenanceView: View {
    enum Operation: String, Identifiable {
        case forgetMac = "忘记已信任的 Mac？"
        case resetPhone = "重置此 iPhone 的配对身份？"
        var id: Self { self }
    }
    @ObservedObject var connection: WristBridgeConnection
    @State private var operation: Operation?
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                if let identity = connection.trustedMacIdentitySummary {
                    LabeledContent("已信任 Mac") {
                        Text("\(identity)…").font(.system(.caption, design: .monospaced))
                    }
                } else {
                    Text("尚未信任 Mac")
                }
                Text("普通断连只需返回首页重新连接，不需要重置身份。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                if connection.hasTrustedMacIdentity {
                    Button("忘记已信任的 Mac", role: .destructive) { operation = .forgetMac }
                }
                Button("重置此 iPhone 身份", role: .destructive) { operation = .resetPhone }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            } header: {
                Text("故障恢复")
            } footer: {
                Text("仅在重装 Bridge、身份钥匙串损坏或确实需要更换设备时使用。不修改按键映射，也不影响其他遥控器。")
            }
        }
        .navigationTitle("配对管理")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(operation?.rawValue ?? "", isPresented: Binding(
            get: { operation != nil }, set: { if !$0 { operation = nil } }
        ), titleVisibility: .visible, presenting: operation) { selected in
            Button("确认并重新配对", role: .destructive) {
                let succeeded = selected == .forgetMac
                    ? connection.forgetTrustedMacIdentity()
                    : connection.resetInstallationIdentity()
                error = succeeded ? nil : "无法安全更新钥匙串身份，请稍后重试"
                operation = nil
            }
            Button("取消", role: .cancel) { operation = nil }
        } message: { _ in
            Text("下次连接需要重新核对六位码，并在 iPhone 与 Mac 两端批准。")
        }
    }
}

private struct WristPhoneLinkCheck: View {
    @ObservedObject var connection: WristBridgeConnection
    @Environment(\.scenePhase) private var phase
    @State private var request: UUID?
    @State private var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                request = UUID()
                detail = nil
            } label: {
                HStack(spacing: 10) {
                    if request != nil { ProgressView().controlSize(.small) }
                    Label(request == nil ? "检测连接" : "等待 Mac 回应", systemImage: "wave.3.right")
                }.frame(minHeight: 44)
            }
            .accessibilityIdentifier("phone-link-check")
            .disabled(request != nil || phase != .active)
            if let detail {
                Text(detail).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("phone-link-result")
            }
        }
        .task(id: request) {
            guard let ticket = request else { return }
            let delay = await connection.checkPhoneLink()
            guard !Task.isCancelled, request == ticket, phase == .active else { return }
            detail = delay.map { "上次检测往返 \($0) 毫秒，没有发送遥控动作。" }
                ?? "没有收到 Mac 回应。请检查网络或重新查找 Mac。"
            request = nil
        }
        .onChange(of: phase) { _, value in if value != .active { request = nil; detail = nil } }
        .onDisappear { request = nil; detail = nil }
    }
}
