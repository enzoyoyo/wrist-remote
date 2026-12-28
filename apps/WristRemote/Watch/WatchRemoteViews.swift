import SwiftUI
import WatchKit

extension Color {
    static let wristRemoteAccent = Color(red: 0.89, green: 0.73, blue: 0.43)
    static let wristRemoteBackground = Color(red: 0.035, green: 0.055, blue: 0.09)
    static let wristRemoteSurface = Color(red: 0.075, green: 0.105, blue: 0.155)
    static let wristRemoteMuted = Color(red: 0.66, green: 0.70, blue: 0.77)
}

struct WatchRemoteRootView: View {
    @ObservedObject var controller: WatchSessionController

    var body: some View {
        NavigationStack {
            WatchControlCenterView(controller: controller)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: WatchControlDestination.self) { [controller] destination in
                    switch destination {
                    case .more:
                        WatchControlMoreView(controller: controller)
                    case .codex:
                        WatchCodexConversationHomeView(controller: controller)
                            .navigationTitle("Codex")
                    case .remote:
                        RemoteDeckView(controller: controller)
                    case .connection:
                        WatchDirectConnectionView(controller: controller)
                    }
                }
        }
        .background(Color.black.ignoresSafeArea())
    }
}

/// Keep destinations independent of the control center's focus and layout state.
/// The root stack owns navigation even while the control center is off screen.
enum WatchControlDestination: Hashable {
    case more, codex, remote, connection
}

struct WatchControlMoreView: View {
    @ObservedObject var controller: WatchSessionController

    var body: some View {
        List {
            if let outcome = controller.controlOutcome { Text(outcome).font(.caption) }
            NavigationLink("自定义遥控", value: WatchControlDestination.remote)
            NavigationLink("Codex", value: WatchControlDestination.codex)
                .accessibilityIdentifier("control-codex-entry")
            NavigationLink("连接设置", value: WatchControlDestination.connection)
            NavigationLink("试按按键") { WatchPracticeView() }
                .accessibilityIdentifier("practice-watch")
        }
        .navigationTitle("更多")
    }
}


private enum RemoteDeckPage: Int, CaseIterable, Identifiable {
    case direction
    case controls
    case favorites

    var id: Self { self }

    var title: String {
        switch self {
        case .direction: return "方向"
        case .controls: return "功能"
        case .favorites: return "收藏"
        }
    }

    var systemImage: String {
        switch self {
        case .direction: return "circle.grid.cross"
        case .controls: return "rectangle.grid.3x2"
        case .favorites: return "star.fill"
        }
    }
}

struct RemoteDeckView: View {
    @ObservedObject var controller: WatchSessionController
    @State private var selectedPage = RemoteDeckPage.direction
    @State private var feedbackTitle: String?

    var body: some View {
        selectedRemotePage
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .navigationTitle(feedbackTitle ?? selectedPage.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: controller.buttonFeedback) {
            guard let state = controller.buttonFeedback else { feedbackTitle = nil; return }
            feedbackTitle = state.summary
            guard state != .waiting else { return }
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            feedbackTitle = nil
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    RemoteDeckPageSelectionView(controller: controller, selectedPage: $selectedPage)
                } label: {
                    Image(systemName: "square.grid.2x2.fill")
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(.white)
                }
                .tint(.wristRemoteSurface)
                .accessibilityIdentifier("remote-page-picker")
                .accessibilityLabel("选择遥控页")
                .accessibilityValue("\(selectedPage.title)，\(controller.remoteConnectionPathText)")
                .accessibilityHint("切换方向、功能、收藏或查看连接与执行结果")
            }
        }
    }

    @ViewBuilder
    private var selectedRemotePage: some View {
        // Page selection remains explicit so a swipe that begins on a remote
        // button can never also become a remote press.
        switch selectedPage {
        case .direction:
            DirectionRemotePage(controller: controller)
        case .controls:
            FunctionRemotePage(controller: controller)
        case .favorites:
            FavoritesRemotePage(controller: controller)
        }
    }
}

private struct RemoteDeckPageSelectionView: View {
    @ObservedObject var controller: WatchSessionController
    @Binding var selectedPage: RemoteDeckPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(RemoteDeckPage.allCases) { page in
                Button {
                    if page != selectedPage {
                        WatchHaptics.play(page.rawValue > selectedPage.rawValue ? .directionDown : .directionUp)
                        selectedPage = page
                    }
                    dismiss()
                } label: {
                    HStack {
                        Label(page.title, systemImage: page.systemImage)
                        Spacer()
                        if page == selectedPage {
                            Image(systemName: "checkmark").foregroundStyle(Color.wristRemoteAccent)
                        }
                    }
                }
                .accessibilityLabel("\(page.title)页")
            }
            NavigationLink {
                WatchDirectConnectionView(controller: controller)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Label(controller.remoteConnectionPathText, systemImage: "link")
                    if let result = controller.remoteButtonOutcome {
                        Text(result).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("remote-connection-settings")
            .accessibilityLabel("连接状态：\(controller.remoteConnectionPathText)")
            .accessibilityValue(controller.remoteButtonOutcome ?? controller.statusDetail)
        }
        .navigationTitle("遥控页")
    }
}

private struct DirectionRemotePage: View {
    @ObservedObject var controller: WatchSessionController

    var body: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = proxy.size.height < 162 ? 4 : 8
            let widthBound = (proxy.size.width - spacing * 2) / 3
            let heightBound = (proxy.size.height - spacing * 2) / 3
            let buttonSize = min(58, max(44, min(widthBound, heightBound)))
            VStack(spacing: spacing) {
                DirectionButton(command: .up, controller: controller)
                    .frame(width: buttonSize, height: buttonSize)

                HStack(spacing: spacing) {
                    DirectionButton(command: .left, controller: controller)
                        .frame(width: buttonSize, height: buttonSize)
                    DirectionButton(command: .ok, controller: controller, isConfirm: true)
                        .frame(width: buttonSize, height: buttonSize)
                    DirectionButton(command: .right, controller: controller)
                        .frame(width: buttonSize, height: buttonSize)
                }
                .frame(height: buttonSize)

                DirectionButton(command: .down, controller: controller)
                    .frame(width: buttonSize, height: buttonSize)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("方向盘")
    }
}

private struct DirectionButton: View {
    let command: WatchRemoteCommand
    @ObservedObject var controller: WatchSessionController
    var isConfirm = false

    var body: some View {
        RemotePressButton(
            isEnabled: !controller.buttonTriggers(command).isEmpty,
            accessibilityLabel: command.accessibilityTitle,
            accessibilityHint: controller.title(for: command),
            cancel: { controller.cancelButton(command) },
            doubleClick: controller.buttonTriggers(command).contains(.doubleClick)
                ? { controller.activateButton(command, trigger: .doubleClick) } : nil,
            longPress: controller.buttonTriggers(command).contains(.longPress)
                ? { controller.activateButton(command, trigger: .longPress) } : nil
        ) { isPressed in
            controller.setButton(command, isPressed: isPressed)
        } activate: {
            controller.activateButton(command)
        } label: {
            VStack(spacing: 1) {
                Image(systemName: command.systemImage)
                    .font(.system(size: isConfirm ? 17 : 19, weight: .semibold))
                if let title = controller.title(for: command) {
                    Text(title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                isConfirm
                    ? Color.wristRemoteAccent.opacity(0.24)
                    : Color.secondary.opacity(0.18),
                ignoresSafeAreaEdges: []
            )
            .clipShape(Circle())
        }
        .accessibilityValue(controller.feedbackCommand == command ? controller.remoteButtonOutcome ?? "" : "")
    }
}

private struct FunctionRemotePage: View {
    @ObservedObject var controller: WatchSessionController

    var body: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = proxy.size.height < 162 ? 4 : 8
            let rowHeight = min(
                58,
                max(44, (proxy.size.height - spacing * 2) / 3)
            )
            VStack(spacing: spacing) {
                HStack(spacing: spacing) {
                    FunctionButton(command: .power, controller: controller)
                    FunctionButton(command: .back, controller: controller)
                    FunctionButton(command: .home, controller: controller)
                }
                .frame(height: rowHeight)

                HStack(spacing: spacing) {
                    FunctionButton(command: .menu, controller: controller)
                    FunctionButton(command: .tv, controller: controller)
                    VoiceRemoteButton(controller: controller)
                }
                .frame(height: rowHeight)

                HStack(spacing: spacing) {
                    FunctionButton(command: .volumeDown, controller: controller)
                    FunctionButton(command: .volumeUp, controller: controller)
                }
                .frame(height: rowHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The system toolbar's hit target extends below its round glyph.
            .offset(y: proxy.size.height < 162 ? 4 : 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("功能键")
    }
}

private struct FunctionButton: View {
    let command: WatchRemoteCommand
    @ObservedObject var controller: WatchSessionController

    var body: some View {
        RemotePressButton(
            isEnabled: !controller.buttonTriggers(command).isEmpty,
            accessibilityLabel: command.accessibilityTitle,
            accessibilityHint: controller.title(for: command),
            cancel: { controller.cancelButton(command) },
            doubleClick: controller.buttonTriggers(command).contains(.doubleClick)
                ? { controller.activateButton(command, trigger: .doubleClick) } : nil,
            longPress: controller.buttonTriggers(command).contains(.longPress)
                ? { controller.activateButton(command, trigger: .longPress) } : nil
        ) { isPressed in
            controller.setButton(command, isPressed: isPressed)
        } activate: {
            controller.activateButton(command)
        } label: {
            RemoteButtonLabel(
                command: command,
                customTitle: controller.title(for: command)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityValue(controller.feedbackCommand == command ? controller.remoteButtonOutcome ?? "" : "")
    }
}

private struct VoiceRemoteButton: View {
    @ObservedObject var controller: WatchSessionController
    @State private var accessibilityVoiceHeld = false

    var body: some View {
        RemotePressButton(
            // Keep the press surface enabled while a voice gesture is pending or
            // active. Disabling it mid-press can make SwiftUI drop the real release.
            isEnabled: controller.isVoiceControlEnabled,
            accessibilityLabel: "语音",
            accessibilityHint: "直接触控时按住说话；VoiceOver 可分别开始和结束"
        ) { isPressed in
            controller.setVoicePressed(isPressed)
        } activate: {
            accessibilityVoiceHeld ? endAccessibilityVoice() : beginAccessibilityVoice()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: controller.isVoiceActive ? "waveform" : "mic.fill")
                    .font(.system(size: 17, weight: .semibold))
                Text(controller.isVoiceActive ? "正在说话" : "语音")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                controller.isVoiceActive
                    ? Color.wristRemoteAccent.opacity(0.35)
                    : Color.secondary.opacity(0.18),
                ignoresSafeAreaEdges: []
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityAction(named: Text("开始语音")) {
            beginAccessibilityVoice()
        }
        .accessibilityAction(named: Text("结束语音")) {
            endAccessibilityVoice()
        }
        .onDisappear {
            endAccessibilityVoice()
        }
    }

    private func beginAccessibilityVoice() {
        guard !accessibilityVoiceHeld, controller.isVoiceControlEnabled else { return }
        accessibilityVoiceHeld = true
        controller.setVoicePressed(true)
    }

    private func endAccessibilityVoice() {
        guard accessibilityVoiceHeld else { return }
        accessibilityVoiceHeld = false
        controller.setVoicePressed(false)
    }
}

private struct FavoritesRemotePage: View {
    @ObservedObject var controller: WatchSessionController

    var body: some View {
        VStack(spacing: 4) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                ForEach(controller.favorites) { command in
                    FunctionButton(command: command, controller: controller)
                        .frame(height: 44)
                }
            }

            NavigationLink {
                FavoriteEditorView(controller: controller)
            } label: {
                Label("收藏与手感", systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .frame(minHeight: 44)
            .buttonStyle(.bordered)
            .accessibilityHint("调整四个收藏按钮与遥控、语音和会话的触觉反馈")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("收藏键")
    }
}

private struct FavoriteEditorView: View {
    @ObservedObject var controller: WatchSessionController
    @AppStorage(WatchHaptics.isEnabledDefaultsKey) private var hapticsEnabled = true

    var body: some View {
        List {
            Section("收藏位置") {
                ForEach(Array(controller.favorites.enumerated()), id: \.offset) { index, command in
                    NavigationLink {
                        FavoriteCommandSelectionView(controller: controller, index: index)
                    } label: {
                        HStack {
                            Text("位置 \(index + 1)")
                                .font(.caption)
                            Spacer()
                            Label(command.accessibilityTitle, systemImage: command.systemImage)
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
            }

            Section("手感") {
                Toggle("触觉反馈", isOn: $hapticsEnabled)
                    .font(.caption.weight(.semibold))
                    .onChange(of: hapticsEnabled) { oldValue, newValue in
                        guard !oldValue, newValue else { return }
                        WatchHaptics.play(.click)
                    }

                Text("用于遥控按键、语音与会话操作")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct FavoriteCommandSelectionView: View {
    @ObservedObject var controller: WatchSessionController
    let index: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(WatchRemoteCommand.allCases) { command in
            Button {
                controller.updateFavorite(at: index, to: command)
                WatchHaptics.play(.click)
                dismiss()
            } label: {
                HStack {
                    Label(command.accessibilityTitle, systemImage: command.systemImage)
                        .font(.caption.weight(.medium))
                    Spacer()
                    if controller.favorites[index] == command {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Color.wristRemoteAccent)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("将位置 \(index + 1) 设为\(command.accessibilityTitle)")
        }
        .navigationTitle("选择按键")
    }
}

private struct RemoteButtonLabel: View {
    let command: WatchRemoteCommand
    let customTitle: String?

    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: command.systemImage)
                .font(.system(size: 17, weight: .semibold))
            Text(customTitle ?? command.shortTitle)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.secondary.opacity(0.18), ignoresSafeAreaEdges: [])
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct RemotePressButton<Label: View>: View {
    let isEnabled: Bool
    let accessibilityLabel: String
    let accessibilityHint: String?
    let onPressChanged: (Bool) -> Void
    let activate: () -> Void
    let cancel: (() -> Void)?
    let doubleClick: (() -> Void)?
    let longPress: (() -> Void)?
    @ViewBuilder let label: Label

    init(
        isEnabled: Bool,
        accessibilityLabel: String,
        accessibilityHint: String? = nil,
        cancel: (() -> Void)? = nil,
        doubleClick: (() -> Void)? = nil,
        longPress: (() -> Void)? = nil,
        onPressChanged: @escaping (Bool) -> Void,
        activate: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.isEnabled = isEnabled
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityHint = accessibilityHint
        self.onPressChanged = onPressChanged
        self.activate = activate
        self.cancel = cancel
        self.doubleClick = doubleClick
        self.longPress = longPress
        self.label = label()
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isEnabled) private var parentEnabled
    @GestureState private var fingerIsDown = false
    @State private var contact = WristButtonContact()

    private var acceptsInput: Bool { isEnabled && parentEnabled && scenePhase == .active }

    var body: some View {
        label
            .scaleEffect(!reduceMotion && contact.isPressed ? 0.96 : 1)
            .opacity(!isEnabled ? 0.45 : contact.isPressed ? 0.76 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: contact.isPressed)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(pressGesture)
            .disabled(!isEnabled)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint(accessibilityHint ?? "使用手机与手表共用的按键设置")
            .accessibilityAction {
                if acceptsInput { activate() }
            }
            .accessibilityActions {
                if acceptsInput, let doubleClick { Button("双击动作", action: doubleClick) }
                if acceptsInput, let longPress { Button("长按动作", action: longPress) }
            }
            .onChange(of: acceptsInput) { _, enabled in
                if !enabled { cancelPending(waitForLift: true) }
            }
            .onChange(of: fingerIsDown) { _, down in
                guard !down, contact.hasContact else { return }
                // A cancelled system gesture resets GestureState without an
                // onEnded. Let normal lifts finish first, even on a busy Watch.
                let generation = contact.generation
                Task { @MainActor in
                    await Task.yield()
                    guard !fingerIsDown else { return }
                    forward(contact.interrupt(generation: generation))
                }
            }
            .onDisappear { cancelPending() }
    }

    // ButtonStyle.isPressed is a rendering value. During a fast double tap
    // two edges can occur in a single frame, hiding the lift between presses.
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($fingerIsDown) { _, down, _ in down = true }
            .onChanged { value in
                forward(contact.update(enabled: acceptsInput, travel: travel(value)))
            }
            .onEnded { value in
                forward(contact.end(enabled: acceptsInput, travel: travel(value)))
            }
    }

    private func travel(_ value: DragGesture.Value) -> Double {
        // Push-to-talk continues until lift. Only command keys cancel on drift.
        guard cancel != nil else { return 0 }
        return Double(hypot(value.translation.width, value.translation.height))
    }

    private func forward(_ event: WristButtonContact.Event?) {
        switch event {
        case .pressed: onPressChanged(true)
        case .released: onPressChanged(false)
        case .cancelled:
            if let cancel { cancel() } else { onPressChanged(false) }
        case nil: break
        }
    }

    private func cancelPending(waitForLift: Bool = false) {
        // A route that reconnects mid-contact must not turn the ongoing drag
        // into a second press. A disappearing page has no further lift.
        let interrupted = waitForLift && contact.hasContact
            ? contact.update(enabled: false, travel: 0)
            : contact.interrupt(generation: contact.generation)
        if let cancel {
            // Also invalidate a first tap waiting for its double-click window.
            cancel()
        } else if interrupted != nil {
            onPressChanged(false)
        }
    }
}

private extension WatchRemoteCommand {
    var shortTitle: String {
        switch self {
        case .power: return "电源"
        case .up: return "上"
        case .down: return "下"
        case .left: return "左"
        case .right: return "右"
        case .ok: return "确定"
        case .back: return "返回"
        case .home: return "主页"
        case .menu: return "菜单"
        case .tv: return "TV"
        case .volumeUp: return "音量+"
        case .volumeDown: return "音量−"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .power: return "电源键"
        case .up: return "上键"
        case .down: return "下键"
        case .left: return "左键"
        case .right: return "右键"
        case .ok: return "确定键"
        case .back: return "返回键"
        case .home: return "主页键"
        case .menu: return "菜单键"
        case .tv: return "TV 键"
        case .volumeUp: return "音量加键"
        case .volumeDown: return "音量减键"
        }
    }

    var systemImage: String {
        switch self {
        case .power: return "power"
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .ok: return "circle.inset.filled"
        case .back: return "arrow.uturn.backward"
        case .home: return "house.fill"
        case .menu: return "line.3.horizontal"
        case .tv: return "tv"
        case .volumeUp: return "speaker.plus.fill"
        case .volumeDown: return "speaker.minus.fill"
        }
    }
}

#Preview("已连接") {
    WatchRemoteRootView(controller: WatchSessionController(
        initialStatus: WatchRemoteStatus(
            isMacConnected: true,
            macName: "Developer Mac",
            voiceOwner: .none,
            detail: nil,
            buttonTitles: [.home: "显示桌面", .tv: "切换窗口"],
            isActionProfileReady: true,
            profileRevision: 1
        ),
        initialFavorites: WatchRemoteCommand.defaultFavorites
    ))
}

#Preview("未连接") {
    WatchRemoteRootView(controller: WatchSessionController())
}

/// Use the regular Watch contact and timing code with a local-only destination.
@MainActor
private final class WatchPracticeModel: ObservableObject {
    @Published private(set) var history = WristPracticeHistory()
    private lazy var gestures = WristResolvedButtonGestures { [weak self] _, trigger, _ in
        self?.record(trigger)
    }

    func record(_ trigger: WristPracticeHistory.Trigger) {
        history.record(trigger)
        WatchHaptics.play(.click)
    }

    func contact(_ down: Bool) {
        if down { gestures.press(.ok, revision: 0, enabled: Set(WristPracticeHistory.Trigger.allCases)) }
        else { gestures.release(.ok) }
    }

    func cancel() { gestures.reset() }
}

struct WatchPracticeView: View {
    @StateObject private var model = WatchPracticeModel()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 4) {
            Text(model.history.summary)
                .font(.headline).lineLimit(1).minimumScaleFactor(0.68)
                .accessibilityIdentifier("practice-result")
            RemotePressButton(
                isEnabled: phase == .active, accessibilityLabel: "在这里试按",
                accessibilityHint: "单击、双击或长按。只在手表上反馈。",
                cancel: model.cancel,
                doubleClick: { model.record(.doubleClick) },
                longPress: { model.record(.longPress) },
                onPressChanged: model.contact, activate: { model.record(.singleClick) }
            ) {
                Image(systemName: "hand.tap.fill").font(.title2)
                    .foregroundStyle(Color.wristRemoteAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.wristRemoteSurface, in: RoundedRectangle(cornerRadius: 18))
            }
            .frame(minHeight: 44)
            Text("不会控制 Mac")
                .foregroundStyle(.secondary).font(.caption2).lineLimit(1).minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 8)
        .navigationTitle("试按按键")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: phase) { _, value in if value != .active { model.cancel() } }
        .onDisappear { model.cancel() }
    }
}
