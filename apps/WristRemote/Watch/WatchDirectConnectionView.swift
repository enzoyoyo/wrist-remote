import SwiftUI
import UserNotifications

struct WatchDirectConnectionView: View {
    @ObservedObject var controller: WatchSessionController

    var body: some View {
        Form {
            Section("当前遥控路径") {
                Label(controller.remoteConnectionPathText, systemImage: "laptopcomputer")
                    .accessibilityIdentifier("remote-connection-path")
                if let delay = controller.companionRoundTripMS {
                    Text("上次经 iPhone 往返 \(delay) 毫秒")
                        .monospacedDigit().font(.footnote)
                        .accessibilityIdentifier("watch-bridge-latency")
                }
                Text(controller.directBridgeStatusText)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                if let result = controller.remoteButtonOutcome {
                    Text(result)
                        .font(.footnote)
                        .accessibilityIdentifier("direct-button-result")
                }
            }
            Section {
                Toggle("直接连接 Mac", isOn: Binding(
                    get: { controller.directBridgeEnabled },
                    set: { controller.setDirectBridgeEnabled($0) }
                ))
                .accessibilityIdentifier("direct-bridge-enabled")
                Button("重新连接", systemImage: "arrow.clockwise") {
                    controller.reconnectRemoteControl()
                }
                .accessibilityIdentifier("direct-bridge-reconnect")
            } footer: {
                Text("首次先连接 iPhone 与 Mac 同步配置，再在 Mac 批准手表。关闭直连不影响经 iPhone 遥控。")
            }
            WatchCompletionAlerts()
            Section("语音") {
                Text(controller.remoteVoiceAvailabilityText)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                LabeledContent("智表", value: WristProductVersion.current)
                    .font(.footnote)
                    .accessibilityIdentifier("product-version")
            }
        }
        .task { controller.refreshControlTargets() }
        .navigationTitle("遥控连接")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WatchCompletionAlerts: View {
    @Environment(\.scenePhase) private var phase
    @State private var authorization: UNAuthorizationStatus?
    @State private var requesting = false
    @State private var failed = false

    var body: some View {
        Section("Codex 任务提醒") {
            switch authorization {
            case .notDetermined:
                Button("开启完成提醒") {
                    guard !requesting else { return }
                    requesting = true
                    Task { @MainActor in
                        let center = UNUserNotificationCenter.current()
                        do {
                            _ = try await center.requestAuthorization(options: [.alert, .sound])
                            failed = false
                        } catch { failed = true }
                        authorization = await center.notificationSettings().authorizationStatus
                        requesting = false
                    }
                }
                .disabled(requesting)
                .accessibilityIdentifier("request-task-alerts")
                Text(failed ? "请求失败，请稍后再试。" : "只提示任务已完成，不显示任务内容。")
                    .font(.footnote)
            case .denied:
                Text("提醒已关闭。可在系统的通知设置中开启「智表」。").font(.footnote)
            case .authorized, .provisional, .ephemeral:
                Label("已允许通知", systemImage: "bell.badge")
            default:
                Text("正在检查通知权限").font(.footnote)
            }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }
}
