import SwiftUI

struct BridgeHelpSheet: View {
    @ObservedObject var navigation: BridgeNavigation

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("智表使用说明").font(.title2.weight(.medium))
                Spacer()
                Button("完成") { navigation.showingHelp = false }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("help-done")
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(BridgePanel.allCases.enumerated()), id: \.element) { index, panel in
                        if index > 0 { Divider() }
                        BridgeRow(icon: panel.icon, title: panel.rawValue, detail: guide(panel)) {
                            Button { navigation.select(panel) } label: {
                                HStack(spacing: 8) {
                                    Text("前往")
                                    Text("⌘\(index + 1)").foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityLabel("前往" + panel.rawValue)
                            .accessibilityIdentifier("help-" + String(describing: panel))
                        }
                    }
                }
                .padding(.trailing, 12)
            }
            Divider()
            Text("关掉窗口后，遥控仍在运行。点菜单栏的手表图标重新打开。需要临时停用时，选「暂停接收遥控」。退出会停止服务。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 590, height: 476)
    }

    private func guide(_ panel: BridgePanel) -> String {
        switch panel {
        case .overview:
            return "让 iPhone 和 Mac 接入同一局域网。用相机扫码，核对两端六位数字再允许。手表直连要先通过配对的 iPhone 同步配置。"
        case .remote:
            return "在 iPhone 的「按键与手感」里改动作。Mac 上点按键可预览映射。若按键无效，先检查「辅助功能」权限。"
        case .audio:
            return "打开 iPhone 上的「智表」。手表选语音输入、保存录音或无线麦。无线麦需要独立的虚拟音频设备。"
        case .reading:
            return "在 iPad 或 iPhone 上导入文本，段落间空一行。点「开始会话」并保持页面打开。Mac 只接收标题和进度。"
        case .television:
            return "使用电视提供的调试地址和本机 adb 连接，在电视上确认。只允许固定按键。用完可在电视上撤销调试授权。"
        case .settings:
            return "设置登录启动、私有网络和权限。连接中断时按 ⌘R 重新检查。如果未收到回执，先确认设备状态再重试。"
        }
    }
}
