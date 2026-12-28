import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WristReadingController: ObservableObject {
    @Published var title = "我的提词"
    @Published var text = "把要讲的内容放在这里。\n\n每段之间空一行，手表可以切换段落。\n\n开始会话后，保持此页面打开。"
    @Published private(set) var state: WristReadingSessionState?
    @Published private(set) var pages: [String] = []
    @Published private(set) var detail: String?
    struct Dependencies {
        var isConnected: () -> Bool
        var publish: (WristReadingSessionState?) -> Void
        var setReceiver: (((WristControlCommand) -> WristControlReceipt)?) -> Void
    }
    private let dependencies: Dependencies
    private var heartbeat: Task<Void, Never>?
    private var gate = WristControlReplayGate()
    private var lastAdvance = ContinuousClock.now

    init(dependencies: Dependencies) { self.dependencies = dependencies }
    convenience init(connection: WristBridgeConnection) {
        self.init(dependencies: .init(
            isConnected: { connection.isConnected },
            publish: { connection.publishReadingSession($0) },
            setReceiver: { connection.onReadingControl = $0 }))
    }
    static func paragraphs(in text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var result: [String] = []
        var lines: [String] = []
        func flush() {
            let paragraph = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !paragraph.isEmpty { result.append(paragraph) }
            lines.removeAll(keepingCapacity: true)
        }
        for line in normalized.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { flush() }
            else { lines.append(line) }
        }
        flush()
        return result
    }

    func start() {
        guard state == nil else { return }
        guard dependencies.isConnected() else { detail = "请先连接 Mac"; return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, cleanTitle.count <= 80, text.utf8.count <= 200_000 else {
            detail = "标题限 80 字，正文限 200 KB"; return
        }
        let paragraphs = Self.paragraphs(in: text)
        guard !paragraphs.isEmpty, paragraphs.count <= 1_000 else { detail = "请输入 1 至 1000 段文字"; return }
        let state = WristReadingSessionState(id: UUID(), title: cleanTitle, page: 0, pageCount: paragraphs.count, isPlaying: false, speed: 1)
        guard state.isValid else { detail = "标题包含无效字符"; return }
        pages = paragraphs
        gate = WristControlReplayGate()
        self.state = state
        detail = nil
        lastAdvance = .now
        dependencies.setReceiver { [weak self] command in self?.receive(command) ?? .init(id: command.id, accepted: false, detail: "会话已结束") }
        dependencies.publish(state)
        heartbeat?.cancel()
        heartbeat = Task { @MainActor [weak self] in
            var lastPublish = ContinuousClock.now
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard let self, !Task.isCancelled, var state = self.state else { return }
                guard self.verifyConnection() else { return }
                let now = ContinuousClock.now
                let advance = state.isPlaying && now - self.lastAdvance >= .milliseconds(Int64(6_000 / state.speed))
                if advance {
                    _ = state.apply(.nextPage)
                    self.state = state
                    self.lastAdvance = now
                }
                if advance || now - lastPublish >= .seconds(1) {
                    self.dependencies.publish(state)
                    lastPublish = now
                }
            }
        }
    }

    private func verifyConnection() -> Bool {
        guard dependencies.isConnected() else {
            stop()
            detail = "Mac 连接中断，会话已停止"
            return false
        }
        return true
    }

    func stop() {
        guard state != nil else { return }
        heartbeat?.cancel()
        heartbeat = nil
        state = nil
        pages = []
        dependencies.setReceiver(nil)
        dependencies.publish(nil)
    }

    @discardableResult
    func local(_ action: WristControlCommand.Action) -> Bool {
        guard var state, verifyConnection(), state.perform(action) else { return false }
        if action != .sessionSlower && action != .sessionFaster { lastAdvance = .now }
        self.state = state
        dependencies.publish(state)
        return true
    }

    private func receive(_ command: WristControlCommand) -> WristControlReceipt {
        guard let state, command.targetID == state.targetID,
              gate.accept(command, now: Int64(Date().timeIntervalSince1970 * 1_000)) else {
            return .init(id: command.id, accepted: false, detail: "会话已变化或操作过期")
        }
        guard local(command.action), let updated = self.state else {
            return .init(id: command.id, accepted: false, detail: "设备已断开或到达段落、速度边界")
        }
        return .init(id: command.id, accepted: true, detail: "已确认 · 第 \(updated.page + 1) 段")
    }

    func handleImportFailure(_ error: Error) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        detail = "无法导入文件，请选择本机可读取的 UTF-8 文本。"
    }

    func importText(_ url: URL) {
        guard state == nil else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else {
                detail = "请选择普通文本文件"
                return
            }
            guard (info.fileSize ?? 0) <= 200_000 else { detail = "文件超过 200 KB"; return }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: 200_001) ?? Data()
            guard data.count <= 200_000 else { detail = "文件超过 200 KB"; return }
            guard var imported = String(data: data, encoding: .utf8), !imported.contains("\0") else {
                detail = "无法读取 UTF-8 文本文件"
                return
            }
            if imported.first == "\u{FEFF}" { imported.removeFirst() }
            let count = Self.paragraphs(in: imported).count
            guard (1...1_000).contains(count) else { detail = "请输入 1 至 1000 段文字"; return }
            text = imported
            title = String(url.deletingPathExtension().lastPathComponent.prefix(80))
            detail = nil
        } catch { detail = "无法读取 UTF-8 文本文件" }
    }
}

struct WristReadingView: View {
    @StateObject private var reader: WristReadingController
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var importing = false
    @State private var mirrored = false
    @State private var previousIdlePolicy: Bool?

    init(connection: WristBridgeConnection) {
        _reader = StateObject(wrappedValue: WristReadingController(connection: connection))
    }
    init(reader: WristReadingController) { _reader = StateObject(wrappedValue: reader) }

    var body: some View {
        Group {
            if let state = reader.state {
                presentation(state)
                    .onAppear { keepAwake() }
                    .onDisappear { restoreIdlePolicy() }
            } else {
                editor
            }
        }
        .navigationTitle("提词与阅读")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(reader.state == nil ? nil : .dark)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText]) { result in
            switch result {
            case let .success(url): reader.importText(url)
            case let .failure(error): reader.handleImportFailure(error)
            }
        }
        .onDisappear { endSession() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { endSession() }
        }
    }

    private var editor: some View {
        Form {
            Section {
                TextField("会话名称", text: $reader.title)
                    .accessibilityIdentifier("reading-title")
                TextEditor(text: $reader.text)
                    .frame(minHeight: horizontalSize == .compact ? 170 : 250)
                    .accessibilityLabel("提词正文")
                    .accessibilityIdentifier("reading-body")
                Button("导入文本文件", systemImage: "doc.badge.plus") { importing = true }
            } header: {
                Text("准备内容")
            } footer: {
                Text("每段之间空一行。连接 Mac 后开始，在手表的设备列表中选择本次会话。仅同步标题和播放进度，正文保留在这台设备。离开页面或断线即结束。")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let detail = reader.detail {
                    Label(detail, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("reading-detail")
                }
                Button { reader.start() } label: {
                    Label("开始会话", systemImage: "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("reading-start")
            }
            .frame(maxWidth: 500)
            .padding(.vertical, 10)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    private func presentation(_ state: WristReadingSessionState) -> some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 640
            let compact = proxy.size.height < 455
            VStack(spacing: compact ? 6 : (wide ? 20 : 14)) {
                HStack(spacing: 12) {
                    Text(state.title).font(.headline).lineLimit(1)
                    Spacer()
                    Text("\(state.page + 1) / \(state.pageCount)")
                        .font(.body.monospacedDigit()).fixedSize()
                    if compact { endButton }
                }
                ScrollView {
                    Text(reader.pages.indices.contains(state.page) ? reader.pages[state.page] : "")
                        .font(.system(size: wide ? 48 : (typeSize.isAccessibilitySize ? 40 : 32),
                                      weight: .medium, design: .rounded))
                        .lineSpacing(wide ? 16 : 10)
                        .frame(maxWidth: 900, alignment: .leading)
                        .padding(.vertical, compact ? 6 : 18)
                        .padding(.horizontal, wide ? 20 : 4)
                        .frame(maxWidth: .infinity)
                        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("reading-paragraph")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(state.page)
                Divider()
                if state.pageCount == 1 {
                    Text("只有一段，滑动正文即可阅读。段落间空一行即可分段。")
                        .font(.callout).foregroundStyle(.secondary)
                        .accessibilityIdentifier("reading-single-paragraph")
                } else if wide && !typeSize.isAccessibilitySize {
                    HStack(spacing: 32) { transport(state); speed(state) }
                } else {
                    transport(state)
                    speed(state)
                }
                HStack(spacing: 12) {
                    Button {
                        mirrored.toggle()
                    } label: {
                        Label(mirrored ? "取消镜像" : "镜像提词", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .tint(mirrored ? .blue : .white)
                    .accessibilityLabel("镜像提词")
                    .accessibilityValue(mirrored ? "已开启" : "已关闭")
                    .accessibilityAddTraits(mirrored ? .isSelected : [])
                    .accessibilityIdentifier("reading-mirror")
                    if !compact { Spacer(minLength: 8); endButton }
                }
                .frame(maxWidth: 440)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .padding(.horizontal, wide ? 36 : 18)
            .padding(.vertical, compact ? 4 : (wide ? 28 : 12))
            .background(Color.black)
            .tint(.white)
        }
    }

    private func transport(_ state: WristReadingSessionState) -> some View {
        HStack(spacing: 20) {
            transportButton("上一段", "backward.end.fill", "reading-previous", .previousPage, state)
            let label = state.isPlaying ? "暂停" : (state.isAtEnd && state.pageCount > 1 ? "从头播放" : "播放")
            let icon = state.isPlaying ? "pause.fill" : (state.isAtEnd && state.pageCount > 1 ? "arrow.counterclockwise" : "play.fill")
            transportButton(label, icon, "reading-play", .sessionPlayPause, state)
            transportButton("下一段", "forward.end.fill", "reading-next", .nextPage, state)
        }
    }

    private func transportButton(_ title: String, _ icon: String, _ identifier: String,
                                 _ action: WristControlCommand.Action, _ state: WristReadingSessionState) -> some View {
        Button { reader.local(action) } label: {
            Image(systemName: icon).font(.system(size: 21, weight: .medium))
                .frame(width: 50, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .disabled(!state.availableActions.contains(action))
        .accessibilityLabel(title).accessibilityIdentifier(identifier)
    }

    private func speed(_ state: WristReadingSessionState) -> some View {
        HStack(spacing: 10) {
            Button { reader.local(.sessionSlower) } label: {
                Image(systemName: "minus").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("减慢").accessibilityIdentifier("reading-slower")
            .disabled(!state.availableActions.contains(.sessionSlower))
            Text(String(format: "%.1f×", state.speed))
                .font(.body.monospacedDigit()).frame(minWidth: 68)
                .accessibilityIdentifier("reading-speed")
            Button { reader.local(.sessionFaster) } label: {
                Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("加快").accessibilityIdentifier("reading-faster")
            .disabled(!state.availableActions.contains(.sessionFaster))
        }
        .buttonStyle(.borderless)
    }

    private var endButton: some View {
        Button("结束会话", role: .destructive, action: endSession)
            .buttonStyle(.bordered).frame(minHeight: 44)
    }

    private func keepAwake() {
        guard previousIdlePolicy == nil, reader.state != nil else { return }
        previousIdlePolicy = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func restoreIdlePolicy() {
        guard let previousIdlePolicy else { return }
        UIApplication.shared.isIdleTimerDisabled = previousIdlePolicy
        self.previousIdlePolicy = nil
    }

    private func endSession() {
        reader.stop()
        restoreIdlePolicy()
    }
}
