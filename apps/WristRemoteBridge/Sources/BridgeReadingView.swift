import SwiftUI

struct BridgeReadingView: View {
    @ObservedObject var reader: BridgeReadingCoordinator
    let connected: Bool
    let paused: Bool
    let pair: () -> Void

    var body: some View {
        BridgePage {
            VStack(alignment: .leading, spacing: 9) {
                Text(reader.targets.isEmpty ? "在 iPad 或 iPhone 上开始提词" : "正在进行的提词")
                    .font(.title2.weight(.medium))
                Text("Mac 和 Apple Watch 可以切段、播放和调速。正文留在阅读设备上。")
                    .foregroundStyle(.secondary)
            }
            if reader.targets.isEmpty {
                BridgeSection("准备阅读设备") {
                    BridgeRow(icon: "ipad.and.iphone",
                              title: paused ? "连接已暂停" : (connected ? "手机端已连接" : "连接到这台 Mac"),
                              detail: paused ? "恢复后，在阅读设备上打开「智表」。" : "在阅读设备上打开「智表」。") {
                        Button(paused ? "恢复连接" : (connected ? "添加设备" : "显示配对码"), action: pair)
                            .accessibilityIdentifier("reader-pair")
                    }
                    Divider()
                    BridgeRow(icon: "doc.plaintext", title: "准备内容", detail: "进入「提词与阅读会话」，粘贴文字或导入 UTF-8 文本，段落之间空一行。") { EmptyView() }
                    Divider()
                    BridgeRow(icon: "play.circle", title: "点击「开始会话」", detail: "保持阅读页面在前台。开始后，这里会自动出现操作按钮。") { EmptyView() }
                }
            }
            ForEach(reader.targets) { target in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(target.name).font(.headline).lineLimit(2)
                        Spacer(minLength: 8)
                        if reader.pending[target.id] != nil {
                            ProgressView().controlSize(.small).accessibilityLabel("正在等待阅读设备确认")
                        }
                    }
                    Text(target.detail).monospacedDigit().foregroundStyle(.secondary)
                        .accessibilityIdentifier("reader-progress")
                    if let progress = target.reading, progress.count > 1 {
                        ProgressView(value: Double(progress.page + 1), total: Double(progress.count))
                            .progressViewStyle(.linear)
                            .accessibilityLabel("提词进度")
                            .accessibilityValue("第 \(progress.page + 1) 段，共 \(progress.count) 段")
                            .accessibilityIdentifier("reader-position")
                    }
                    if target.actions.isEmpty {
                        Text("只有一段内容，请在阅读设备上滑动查看。").font(.callout)
                    } else {
                        let restart = target.reading?.atEnd ?? !target.actions.contains(.nextPage)
                        let playing = target.reading?.playing
                        let playLabel = restart ? "从头播放" : playing.map { $0 ? "暂停" : "播放" } ?? "播放或暂停"
                        let playIcon = restart ? "arrow.counterclockwise" : playing.map { $0 ? "pause.fill" : "play.fill" } ?? "playpause"
                        HStack(spacing: 10) {
                            action(.previousPage, "上一段", "backward.end", target)
                            action(.sessionPlayPause, playLabel, playIcon, target)
                                .buttonStyle(.borderedProminent)
                            action(.nextPage, "下一段", "forward.end", target)
                        }.controlSize(.large)
                        HStack(spacing: 10) {
                            action(.sessionSlower, "减慢", "minus", target)
                            if let progress = target.reading {
                                Text(String(format: "%.1f×", progress.speed))
                                    .monospacedDigit()
                                    .accessibilityIdentifier("reader-rate")
                            }
                            action(.sessionFaster, "加快", "plus", target)
                        }
                        if let receipt = reader.receipts[target.id] {
                            Label(receipt.detail, systemImage: receipt.accepted ? "checkmark.circle" : "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.secondary)
                                .accessibilityIdentifier("reader-outcome")
                        }
                    }
                    Divider()
                }
            }
        }
    }

    private func action(_ action: WristControlCommand.Action, _ title: String, _ icon: String, _ target: WristControlTarget) -> some View {
        Button { reader.perform(action, on: target.id) } label: { Label(title, systemImage: icon) }
            .disabled(reader.pending[target.id] != nil || !target.actions.contains(action))
            .accessibilityIdentifier("reader-" + action.rawValue)
    }
}
