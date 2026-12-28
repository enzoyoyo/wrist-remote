import SwiftUI
import Speech

struct BridgeAudioView: View {
    @ObservedObject var model: BridgeAppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingText = false

    private var audioState: String {
        switch model.speechState {
        case .listening: return "正在接收手表语音"
        case .finalizing: return "正在处理尾音"
        case let .failed(detail): return detail
        case .idle: return model.audioModeStatus
        }
    }

    var body: some View {
        BridgePage {
            VStack(alignment: .leading, spacing: 8) {
                Label(audioState, systemImage: model.speechState == .listening ? "waveform" : "mic")
                    .font(.title2.weight(.medium)).accessibilityIdentifier("audio-status")
                Text(model.hasPhone ? "手机端已连接。保持 iPhone App 在前台，手表震动后再开口。" :
                        "录音和语音输入需要 iPhone 中转。请在配对的手机上打开「智表」 并连接这台 Mac。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            BridgeSection("语音输入") {
                BridgeRow(icon: "text.cursor", title: "写入前台文本框", detail: "手表选「语音输入」。停止后，识别出的文字会输入当前光标位置。") {
                    if !model.isAccessibilityTrusted {
                        Button("允许电脑控制", action: model.requestAccessibility)
                    }
                }
                BridgeSpeechPermission(model: model).padding(.vertical, 6)
                LabeledContent("识别语言", value: Locale(identifier: "zh-Hans").localizedString(forIdentifier: model.speechLocaleIdentifier)
                               ?? model.speechLocaleIdentifier).padding(.vertical, 6)
                if !model.lastTranscription.isEmpty {
                    HStack {
                        Button(showingText ? "隐藏最近一次听写" : "查看最近一次听写") { showingText.toggle() }
                        Button("清除") { model.clearLastTranscription(); showingText = false }
                    }.padding(.vertical, 6)
                    if showingText { Text(model.lastTranscription).textSelection(.enabled) }
                }
            }
            Divider()
            BridgeRecordingList(shelf: model.recordings, canPlay: model.speechState.acceptsNewSession)
            Divider()
            BridgeSection("无线麦") {
                Text("在会议软件中选择同一个虚拟设备作为输入。不会更改 Mac 的默认声音设备。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.audioOutputDevices.isEmpty {
                    Text("未发现可用的独立虚拟音频设备。BlackHole 2ch 留给原遥控器使用。")
                        .padding(.top, 12).fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(model.audioOutputDevices) { device in
                            let selected = model.selectedAudioOutputUID == device.id
                            Button { model.selectedAudioOutputUID = selected ? "" : device.id } label: {
                                Label(device.name, systemImage: selected ? "checkmark.circle.fill" : "circle")
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .disabled(!model.speechState.acceptsNewSession)
                        }
                    }.padding(.top, 8)
                }
                if !model.selectedAudioOutputUID.isEmpty && !model.audioOutputDevices.contains(where: { $0.id == model.selectedAudioOutputUID }) {
                    HStack {
                        Text("上次选的设备已离线。").foregroundStyle(.secondary)
                        Button("清除选择") { model.selectedAudioOutputUID = "" }
                            .disabled(!model.speechState.acceptsNewSession)
                    }.padding(.top, 10)
                }
                HStack {
                    Button("刷新设备", action: model.refreshAudioOutputs).accessibilityIdentifier("refresh-audio")
                    if let time = model.audioCheckedAt {
                        Text("已检查 \(time.formatted(date: .omitted, time: .standard))").font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(.top, 12)
            }
        }
        .onAppear { model.refreshAudioOutputs(); model.recordings.refresh() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { model.refreshAudioOutputs(); model.recordings.refresh() }
            else { showingText = false }
        }
        .onDisappear { model.recordings.stop() }
    }
}

private struct BridgeRecordingList: View {
    @ObservedObject var shelf: BridgeRecordings
    let canPlay: Bool

    var body: some View {
        BridgeSection("本机录音") {
            Text("手表选「保存录音」，每段最长 115 秒。停止后等 Mac 确认。文件以 M4A 保存，仅留在本机。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(shelf.items) { item in
                HStack(spacing: 14) {
                    let active = shelf.playing == item.url
                    Button { shelf.toggle(item) } label: {
                        Image(systemName: active ? "stop.circle.fill" : "play.circle").font(.title2)
                    }.buttonStyle(.plain).accessibilityLabel(active ? "停止回听" : "播放录音").disabled(!canPlay)
                    Text(item.modified.formatted(date: .abbreviated, time: .standard))
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: item.byteCount, countStyle: .file))
                        .font(.callout).foregroundStyle(.secondary)
                    Button("在访达中显示") { shelf.reveal(item) }
                }.padding(.top, 12)
            }
            if let error = shelf.error { Text(error).padding(.top, 8) }
            HStack {
                Button("打开录音文件夹", action: shelf.openFolder).accessibilityIdentifier("open-recordings")
                Button("刷新列表", action: shelf.refresh).accessibilityIdentifier("refresh-recordings")
                if shelf.items.isEmpty && shelf.error == nil {
                    Text("还没有完成的录音").font(.callout).foregroundStyle(.secondary)
                }
            }.padding(.top, 13)
        }
    }
}
