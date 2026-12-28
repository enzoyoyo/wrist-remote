import AppKit
import SwiftUI

@MainActor
final class BridgeTelevisionDraft: ObservableObject {
    @Published var name = "客厅电视"
    @Published var address = ""
    @Published var executable = ""
    @Published var selectionError: String?

    var configuration: WristTelevisionConfiguration {
        .init(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
              address: address.trimmingCharacters(in: .whitespacesAndNewlines),
              executablePath: executable)
    }

    var validation: String? {
        if configuration.name.isEmpty || name.count > 64 { return "名称请填写 1 至 64 个字符。" }
        if configuration.address.isEmpty { return "请输入电视显示的局域网 IPv4 地址和端口。" }
        if !WristTelevisionConfiguration.validAddress(configuration.address) { return "地址格式有误，需要局域网 IPv4 地址、英文冒号和有效端口。" }
        if executable.isEmpty { return "请选择本机的 adb 可执行文件。" }
        if !Self.canRun(executable) { return "所选程序已移走或不可执行，请重新选择。" }
        if !configuration.isValid { return "请检查名称、地址和程序路径。" }
        return nil
    }

    static func canRun(_ path: String) -> Bool {
        let file = URL(fileURLWithPath: path)
        return file.lastPathComponent == "adb" && FileManager.default.isExecutableFile(atPath: path)
            && (try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }

    func choose() {
        let picker = NSOpenPanel()
        picker.title = "选择 Android Platform Tools 中的 adb"
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.prompt = "选择"
        guard picker.runModal() == .OK, let path = picker.url?.path else { return }
        guard Self.canRun(path) else {
            selectionError = "请选择名称为 adb 的可执行文件。"
            return
        }
        selectionError = nil
        executable = path
    }
}

struct BridgeTelevisionView: View {
    @ObservedObject var adapter: WristTelevisionAdapter
    @ObservedObject var draft: BridgeTelevisionDraft
    let preview: Bool
    let paused: Bool

    var body: some View {
        BridgePage {
            VStack(alignment: .leading, spacing: 9) {
                Text("Android TV 与 Google TV").font(.title2.weight(.medium))
                Text(adapter.isConnected ? "先确认电视名称。按下遥控键后，请在电视画面上查看结果。" :
                     "打开电视的网络调试，连接后在电视上确认这台 Mac。只支持固定遥控按键。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let target = adapter.target {
                BridgeSection(target.name) {
                    controls.padding(.vertical, 8)
                    if let input = adapter.lastInput {
                        Text(input.detail).font(.callout).foregroundStyle(.secondary)
                            .accessibilityIdentifier("tv-result")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 18) {
                if !adapter.isConnected {
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 16) {
                        GridRow {
                            Text("电视名称")
                            TextField("例如客厅电视", text: $draft.name).labelsHidden().accessibilityLabel("电视名称")
                        }
                        GridRow {
                            Text("地址与端口")
                            TextField("例如 192.168.1.20:5555", text: $draft.address).labelsHidden()
                                .accessibilityLabel("地址与端口").accessibilityIdentifier("tv-address")
                        }
                        GridRow {
                            Text("adb 程序")
                            HStack {
                                Text(draft.executable.isEmpty ? "尚未选择" : draft.executable)
                                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                                Spacer()
                                Button("选择程序…", action: draft.choose).accessibilityIdentifier("choose-adb")
                            }
                        }
                    }.disabled(adapter.isBusy || adapter.isConnected)
                    if let error = draft.selectionError { Text(error) }
                    if let validation = draft.validation, !adapter.isConnected {
                        Text(validation).font(.callout).foregroundStyle(.secondary)
                            .accessibilityIdentifier("tv-validation")
                    }
                }
                if paused { Text("请先在工具栏恢复连接。").foregroundStyle(.secondary) }
                HStack {
                    if !adapter.isConnected {
                        Button(adapter.configuration == nil ? "连接电视" : "重新连接") {
                            let configuration = draft.configuration
                            guard !preview, !paused, draft.validation == nil else { return }
                            Task { await adapter.connect(configuration) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(draft.validation != nil || adapter.isBusy || preview || paused)
                        .accessibilityIdentifier("connect-tv")
                    }
                    if adapter.isBusy || adapter.configuration != nil {
                        Button(adapter.isBusy && !adapter.isConnected ? "取消连接" : "停用遥控") {
                            adapter.disconnect()
                        }.accessibilityIdentifier("stop-tv")
                    }
                    if adapter.isBusy { ProgressView().controlSize(.small) }
                    Text(adapter.status).foregroundStyle(.secondary)
                }
            }
            Divider()
            Text("连接后也可以在 Apple Watch 左上角选择电视。停用遥控会移除设备列表里的电视，可在电视上单独撤销调试授权。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("方向与导航").foregroundStyle(.secondary)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow { key(.back, "arrow.uturn.backward"); key(.up, "chevron.up"); key(.home, "house") }
                    GridRow {
                        key(.left, "chevron.left")
                        key(.select, "checkmark.circle").buttonStyle(.borderedProminent)
                        key(.right, "chevron.right")
                    }
                    GridRow { Color.clear.frame(width: 1, height: 1); key(.down, "chevron.down") }
                }
            }
            Divider().frame(height: 150)
            VStack(alignment: .leading, spacing: 10) {
                Text("播放与音量").foregroundStyle(.secondary)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow { key(.previousTrack, "backward.end"); key(.playPause, "playpause"); key(.nextTrack, "forward.end") }
                    GridRow { key(.volumeDown, "speaker.minus"); key(.mute, "speaker.slash"); key(.volumeUp, "speaker.plus") }
                }
            }
        }
        .disabled(paused || adapter.isBusy)
    }

    private func key(_ action: WristControlCommand.Action, _ icon: String) -> some View {
        Button { Task { await adapter.press(action) } } label: {
            Image(systemName: icon).font(.title3)
                .frame(width: 42, height: 36).contentShape(Rectangle())
        }
        .accessibilityLabel(action.displayTitle)
        .accessibilityIdentifier("tv-" + action.rawValue)
        .help(action.displayTitle)
    }
}
