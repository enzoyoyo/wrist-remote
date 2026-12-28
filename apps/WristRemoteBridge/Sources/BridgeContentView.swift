import ServiceManagement
import Speech
import SwiftUI

struct BridgeConnectionSettingsView: View {
    @ObservedObject var model: BridgeAppModel
    @State private var confirmNext = false
    @State private var confirmRevocation = false

    var body: some View {
        Form {
            Section("常规") {
                Toggle("登录时启动", isOn: Binding(get: { model.launchAtLoginEnabled }, set: model.setLaunchAtLogin))
                    .accessibilityIdentifier("launch-at-login")
                if model.launchAtLoginStatus == .requiresApproval {
                    Button("打开登录项设置", action: SMAppService.openSystemSettingsLoginItems)
                }
                LabeledContent("辅助功能") {
                    HStack {
                        Text(model.isAccessibilityTrusted ? "已允许" : "需要授权").foregroundStyle(.secondary)
                        Button("打开设置", action: model.requestAccessibility)
                    }
                }
                BridgeSpeechPermission(model: model)
            }
            Section("连接") {
                LabeledContent("本机服务", value: model.statusTitle)
                if !model.isPaused {
                    Text(model.statusDetail).font(.callout).foregroundStyle(.secondary)
                    LabeledContent("Apple Watch 直连", value: model.directBridgeConfiguration == nil ? "尚未就绪" : "可连接")
                    LabeledContent("iPhone 扫码配对", value: model.phonePairingLink == nil ? "尚未就绪" : "可连接")
                }
                Toggle("允许 Tailscale 私有网络连接",
                       isOn: Binding(get: { model.tailnetAccessEnabled }, set: model.setTailnetAccessEnabled))
                    .accessibilityIdentifier("tailnet-access")
                if model.tailnetAccessEnabled && !model.isPaused {
                    LabeledContent("Tailscale", value: model.tailnetStatusTitle)
                    Text(model.tailnetStatusDetail).font(.callout).foregroundStyle(.secondary)
                }
                Text("仅供 iPhone 或 iPad 跨网络连接。手表直连仍需局域网。")
                    .font(.callout).foregroundStyle(.secondary)
                LabeledContent("公网中继", value: model.internetRelayStatusTitle)
                if !WristInternetRelayConfiguration.isEnabledForCurrentBuild {
                    HStack {
                        Text("设备配对")
                        Spacer()
                        if model.revokingDevices { ProgressView().controlSize(.small) }
                        Button("撤销所有设备授权…", role: .destructive) { confirmRevocation = true }
                            .accessibilityIdentifier("manage-trust")
                            .disabled(model.revokingDevices || (!model.isPaused && !model.canPause))
                            .confirmationDialog("撤销所有设备授权并暂停连接？",
                                                isPresented: $confirmRevocation, titleVisibility: .visible) {
                                Button("撤销授权并暂停", role: .destructive) {
                                    Task { await model.revokePairedDevices() }
                                }
                                Button("取消", role: .cancel) {}
                            } message: {
                                Text("已连接的设备会断开。恢复连接后，iPhone、iPad 和手表需要重新核对配对码。按键设置和本机录音会保留。")
                            }
                    }
                    if model.didRevokeDevices {
                        Text("已撤销所有设备授权。恢复连接后请重新配对。")
                            .font(.callout).accessibilityIdentifier("trust-cleared")
                    }
                }
            }
            Section("Codex") {
                LabeledContent("任务同步", value: model.codexHookStatusTitle)
                LabeledContent("跟随的会话") {
                    HStack {
                        Text(threadLabel).foregroundStyle(.secondary)
                        Button("跟随下一条任务…") { confirmNext = true }
                            .disabled(model.isWaitingForNextCodexThread)
                            .accessibilityIdentifier("follow-next")
                    }
                }
                LabeledContent("最近投递", value: model.codexDeliveryStatus)
                Text("在手表选择「Codex 会话」，确认目标后再说话。音频由已登录的 Codex 账号转写。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("停止跟随当前会话？", isPresented: $confirmNext) {
            Button("跟随下一条任务") { model.followNextCodexThread() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前任务会从手表上清除。收到新的 Codex 任务后，手表会改为跟随它。")
        }
    }

    private var threadLabel: String {
        if model.isWaitingForNextCodexThread { return "等待下一条任务" }
        guard let thread = model.codexPinnedThreadID else { return "还没有任务" }
        return String(thread.prefix(8)) + "…"
    }
}

struct BridgeSpeechPermission: View {
    @ObservedObject var model: BridgeAppModel
    var body: some View {
        LabeledContent("语音识别") {
            HStack(spacing: 12) {
                Text(model.speechAuthorizationTitle).foregroundStyle(.secondary)
                if model.speechRequestInProgress { ProgressView().controlSize(.small) }
                Button(model.speechAuthorization == .notDetermined ? "请求权限" : "打开设置",
                       action: model.requestSpeechAuthorization)
                    .disabled(model.speechRequestInProgress)
                    .accessibilityIdentifier("speech-access")
            }
        }
    }
}

struct BridgeButtonView: View {
    @ObservedObject var model: BridgeAppModel
    @State private var trigger: WristRemoteTrigger = .singleClick
    @State private var selected: WristRemoteButton = .ok
    @State private var removing: BridgeApplicationProfile?

    var body: some View {
        BridgePage {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("按键映射").font(.title2.weight(.medium))
                    Spacer()
                    Picker("手势", selection: $trigger) {
                        ForEach(WristRemoteTrigger.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 212)
                        .accessibilityIdentifier("gesture-picker")
                }
                Text(model.activeProfile == nil ? "在 iPhone 的「按键与手感」同步配置。这里可先查看键位。" :
                     "点选键位查看三种手势。此处只预览，不会操作电脑。")
                    .font(.callout).foregroundStyle(.secondary)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 3), spacing: 9) {
                ForEach(WristRemoteButton.layout) { button in
                    let mapping = model.mappedAction(button, trigger: trigger)
                    Button { selected = button } label: {
                        HStack(spacing: 10) {
                            Image(systemName: button.symbol)
                                .font(.body.weight(.medium)).frame(width: 21)
                                .foregroundStyle(button == selected ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(button.label).font(.body.weight(.medium))
                                Text(mapping).font(.callout).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 13)
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                        .background(button == selected ? Color.accentColor.opacity(0.11) : Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(button == selected ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: button == selected ? 1.5 : 0.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(button.label)，\(trigger.label)，\(mapping)")
                    .accessibilityAddTraits(button == selected ? .isSelected : [])
                    .accessibilityIdentifier("binding-" + button.rawValue)
                    .help(mapping)
                }
            }

            BridgeSection("「\(selected.label)」的全部动作") {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(WristRemoteTrigger.allCases, id: \.self) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.label).font(.callout).foregroundStyle(.secondary)
                            Text(model.mappedAction(selected, trigger: item))
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                .accessibilityIdentifier("selected-" + item.rawValue)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let receipt = model.inputReceipt { BridgeReceiptView(receipt: receipt) }
            Divider()
            BridgeSection("允许遥控打开的 App") {
                ForEach(model.applicationProfiles) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.applicationPath)).resizable().frame(width: 26, height: 26)
                        Text(app.title).lineLimit(1)
                        Spacer()
                        Button("移除…") { removing = app }.accessibilityLabel("移除 " + app.title)
                    }.padding(.vertical, 6)
                }
                HStack {
                    Text("添加后，可在 iPhone 中把打开此 App 绑定到按键。").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("添加 App…", action: model.addApplication).accessibilityIdentifier("add-app")
                }
            }
        }
        .alert(item: $removing) { app in
            Alert(title: Text("移除「\(app.title)」？"), message: Text("已绑定这个 App 的动作需要在 iPhone 上重新设置。原应用会保留。"),
                  primaryButton: .destructive(Text("移除")) { model.removeApplication(id: app.id) },
                  secondaryButton: .cancel(Text("取消")))
        }
    }
}
