import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

struct WristPhoneRemoteView: View {
    @ObservedObject var connection: WristBridgeConnection
    @ObservedObject var profileStore: WatchActionProfileStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var lastRequestToken: UUID?
    @State private var resultTitle = "尚未发送操作"
    @State private var resultDetail = "单击、双击或长按按键，执行相应映射。"
    @State private var waitingForReceipt = false

    private let commands: [WatchRemoteCommand] = [
        .power, .up, .menu,
        .left, .ok, .right,
        .back, .down, .home,
        .volumeDown, .tv, .volumeUp,
    ]

    private var isReady: Bool {
        scenePhase == .active && connection.isPhoneRemoteReady(revision: profileStore.revision)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(connection.isConnected ? connection.macName : "Mac 未连接",
                          systemImage: "laptopcomputer")
                        .font(.headline)
                    Text(connectionStatus)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)

                if !connection.isConnected {
                    if connection.canRestartDiscovery {
                        Button("重新查找 Mac", systemImage: "arrow.clockwise") {
                            connection.restartDiscovery(reason: "phone_remote_manual")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("remote-retry")
                    }
                    if connection.canChangePairing {
                        NavigationLink {
                            WristPairingHelpView(connection: connection)
                        } label: { Label("扫码或从链接连接", systemImage: "qrcode.viewfinder") }
                        .accessibilityIdentifier("remote-pair")
                    }
                } else {
                    WristProfileRecovery(profileStore: profileStore, connection: connection)
                        .buttonStyle(.bordered)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                         count: dynamicTypeSize.isAccessibilitySize ? 2 : 3),
                          spacing: 10) {
                    ForEach(commands) { command in
                        WristPhoneRemoteKey(
                            command: command, title: command.displayTitle,
                            subtitle: profileStore.title(
                                for: command, applicationTitles: connection.watchApplicationTitles
                            ),
                            symbol: command.systemImage,
                            isEnabled: isReady && hasBinding(command),
                            supportsSingleClick: bindingEnabled(command, .singleClick),
                            supportsDoubleClick: bindingEnabled(command, .doubleClick),
                            supportsLongPress: bindingEnabled(command, .longPress),
                            identifier: "phone-remote-\(command.rawValue)",
                            onTrigger: { trigger in commit(command, trigger: trigger) }
                        )
                        .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? 148 : 102)
                        .disabled(!isReady || !hasBinding(command))
                        .id("\(command.rawValue)-\(profileStore.revision)-\(isReady)")
                    }
                }

                Text("长按或双击可执行已设置的额外动作。在「按键与手感」中查看或修改。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if waitingForReceipt { ProgressView().controlSize(.small).accessibilityHidden(true) }
                    Text(resultTitle).font(.headline)
                }
                Text(resultDetail).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.bar)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(resultTitle + "，" + resultDetail)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("phone-remote-receipt")
        }
        .navigationTitle("手机遥控")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink("试按") { WristPhonePracticeView(feedback: profileStore.phoneFeedbackEnabled) }
                    .accessibilityIdentifier("remote-practice")
                    .accessibilityHint("不会执行已设置的操作")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { finishWaiting() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { finishWaiting() }
        }
    }

    private func finishWaiting() {
        // Leave the transport to settle, but never present a stale reply as the
        // next interaction or keep an off-screen progress indicator running.
        lastRequestToken = nil
        if waitingForReceipt {
            waitingForReceipt = false
            resultTitle = "未确认上次操作"
            resultDetail = "请查看 Mac 上的结果，操作不会自动重发。"
        }
    }

    private var connectionStatus: String {
        if connection.displayedPairingCode != nil { return "请返回首页核对 Mac 确认码。" }
        if !connection.isConnected { return "请先连接 Mac，离线操作不会补发。" }
        if !connection.supportsPhoneButtonTriggers { return "请更新 Mac 上的「智表」以启用手机遥控。" }
        if !connection.isWatchActionProfileReady(revision: profileStore.revision) {
            return connection.watchActionProfileError ?? "正在等待 Mac 确认按键配置…"
        }
        return "\(connection.directRouteStatusText) · 配置版本 \(profileStore.revision)"
    }

    private func bindingEnabled(_ command: WatchRemoteCommand, _ trigger: WatchActionTrigger) -> Bool {
        profileStore.binding(for: command, trigger: trigger).action != .disabled
    }

    private func hasBinding(_ command: WatchRemoteCommand) -> Bool {
        WatchActionTrigger.allCases.contains { bindingEnabled(command, $0) }
    }

    private func commit(_ command: WatchRemoteCommand, trigger: WatchActionTrigger) {
        guard isReady else { return }
        guard bindingEnabled(command, trigger) else {
            guard !waitingForReceipt else { return }
            lastRequestToken = nil
            resultTitle = "\(command.displayTitle) · \(trigger.displayTitle)未设置"
            resultDetail = "可在首页的“按键与手感”中设置这个动作。"
            return
        }
        let token = UUID()
        let revision = profileStore.revision
        lastRequestToken = token
        resultTitle = "\(command.displayTitle) · \(trigger.displayTitle)等待回执"
        resultDetail = "已发送请求，正在等待 Mac 确认。"
        waitingForReceipt = true
        Task { @MainActor in
            guard scenePhase == .active, isReady, revision == profileStore.revision else {
                if lastRequestToken == token {
                    waitingForReceipt = false
                    resultTitle = "未发送操作"
                    resultDetail = "连接或按键配置已变化。"
                }
                return
            }
            let receipt = await connection.sendPhoneButtonTrigger(
                command.remoteCommand, trigger: trigger, profileRevision: revision
            )
            guard lastRequestToken == token else { return }
            waitingForReceipt = false
            switch receipt.outcome {
            case .executed: resultTitle = "\(command.displayTitle) · \(trigger.displayTitle)已执行"
            case .rejected: resultTitle = "\(command.displayTitle) · \(trigger.displayTitle)未执行"
            case .unconfirmed: resultTitle = "\(command.displayTitle) · 执行结果未知"
            }
            resultDetail = receipt.detail
            if profileStore.phoneFeedbackEnabled && scenePhase == .active {
                if receipt.accepted { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                else { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
            }
        }
    }
}

/// Phone and Watch use the same gesture timing and cancellation policy.
private struct WristPhoneRemoteKey: UIViewRepresentable {
    let command: WatchRemoteCommand
    let title: String
    let subtitle: String
    let symbol: String
    let isEnabled: Bool
    let supportsSingleClick: Bool
    let supportsDoubleClick: Bool
    let supportsLongPress: Bool
    let identifier: String
    let onTrigger: (WatchActionTrigger) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AccessibleButton {
        let button = AccessibleButton(type: .system)
        button.configuration = .tinted()
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.install(on: button)
        return button
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: AccessibleButton,
        context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        guard width > 0 else { return .zero }
        // A long shortcut name must never expand its grid column. UIKit may
        // measure a wider intrinsic size, but SwiftUI owns this button's width.
        let fitted = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        let target = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? 0
        let measured = fitted.height.isFinite ? fitted.height : 0
        return CGSize(width: width, height: max(0, target, measured))
    }

    func updateUIView(_ button: AccessibleButton, context: Context) {
        var configuration = isEnabled ? UIButton.Configuration.tinted() : .gray()
        if !isEnabled {
            configuration.baseForegroundColor = .secondaryLabel
            configuration.background.backgroundColor = .secondarySystemFill
        }
        configuration.title = title
        configuration.subtitle = subtitle
        configuration.image = UIImage(systemName: symbol)
        configuration.imagePlacement = .top
        configuration.imagePadding = 8
        configuration.titlePadding = 5
        configuration.titleAlignment = .center
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.subtitleLineBreakMode = .byTruncatingTail
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 6,
                                                               bottom: 12, trailing: 6)
        button.configuration = configuration
        button.isEnabled = isEnabled
        button.isUserInteractionEnabled = isEnabled
        button.accessibilityLabel = supportsSingleClick ? "\(title)，单击\(subtitle)" : "\(title)，\(subtitle)"
        if !isEnabled {
            button.accessibilityHint = nil
        } else if supportsSingleClick {
            button.accessibilityHint = supportsDoubleClick || supportsLongPress
                ? "轻点两下执行单击，其他已设置的手势可在操作中选择" : "轻点两下执行"
        } else {
            button.accessibilityHint = "单击未设置，请在操作中选择其他手势"
        }
        button.accessibilityIdentifier = identifier
        context.coordinator.configure(self)
        button.onAccessibilityActivate = isEnabled && supportsSingleClick ? { onTrigger(.singleClick) } : nil
        var actions: [UIAccessibilityCustomAction] = []
        if supportsDoubleClick {
            actions.append(UIAccessibilityCustomAction(name: "双击动作") { _ in
                guard isEnabled else { return false }
                onTrigger(.doubleClick)
                return true
            })
        }
        if supportsLongPress {
            actions.append(UIAccessibilityCustomAction(name: "长按动作") { _ in
                guard isEnabled else { return false }
                onTrigger(.longPress)
                return true
            })
        }
        button.accessibilityCustomActions = actions
    }

    static func dismantleUIView(_ uiView: AccessibleButton, coordinator: Coordinator) {
        coordinator.reset()
        uiView.onAccessibilityActivate = nil
        uiView.onDetached = nil
    }

    final class AccessibleButton: UIButton {
        var onAccessibilityActivate: (() -> Void)?
        var onDetached: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { onDetached?() }
        }

        override func accessibilityActivate() -> Bool {
            guard isEnabled, let onAccessibilityActivate else { return false }
            onAccessibilityActivate()
            return true
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        typealias Trigger = WristInternetRelayButtonTrigger
        private var onTrigger: ((WatchActionTrigger) -> Void)?
        private let contact = WristPhoneContactRecognizer(target: nil, action: nil)
        private var key: WatchRemoteCommand = .ok
        private var enabled: Set<Trigger> = []
        private weak var button: UIButton?
        private lazy var gestures = WristResolvedButtonGestures { [weak self] command, action, _ in
            guard let self, self.button?.window != nil, self.button?.isEnabled == true,
                  self.key == command, let trigger = WatchActionTrigger(rawValue: action.rawValue) else { return }
            self.onTrigger?(trigger)
        }

        func install(on button: AccessibleButton) {
            self.button = button
            button.onDetached = { [weak self] in self?.reset() }
            button.addTarget(self, action: #selector(activateFromKeyboard(_:event:)), for: .primaryActionTriggered)
            contact.pressed = { [weak self] timestamp in
                guard let self else { return false }
                return self.gestures.press(self.key, revision: 0, enabled: self.enabled, timestamp: timestamp)
            }
            contact.released = { [weak self] timestamp in
                guard let self else { return }
                self.gestures.release(self.key, timestamp: timestamp)
            }
            contact.cancelled = { [weak self] in
                guard let self else { return }
                self.gestures.cancel(self.key)
            }
            button.addGestureRecognizer(contact)
        }

        func configure(_ view: WristPhoneRemoteKey) {
            var next: Set<Trigger> = []
            if view.isEnabled {
                if view.supportsSingleClick { next.insert(.singleClick) }
                if view.supportsDoubleClick { next.insert(.doubleClick) }
                if view.supportsLongPress { next.insert(.longPress) }
            }
            if next != enabled || key != view.command {
                reset()
                key = view.command
                enabled = next
            }
            onTrigger = view.onTrigger
            if contact.isEnabled != !next.isEmpty { contact.isEnabled = !next.isEmpty }
        }

        func reset() {
            gestures.reset()
            contact.interrupt()
        }

        @objc private func activateFromKeyboard(_ sender: UIButton, event: UIEvent?) {
            guard event?.type == .presses, sender.isEnabled, enabled.contains(.singleClick) else { return }
            onTrigger?(.singleClick)
        }
    }
}

/// Keep scrolling native. A pan, second finger, or slide out cancels the whole
/// contact. The resolver sees UITouch timestamps even when rendering stalls.
@MainActor
private final class WristPhoneContactRecognizer: UIGestureRecognizer {
    var pressed: ((TimeInterval) -> Bool)?
    var released: ((TimeInterval) -> Void)?
    var cancelled: (() -> Void)?
    private var contact = WristButtonContact()
    private weak var finger: UITouch?
    private var startPoint = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !contact.hasContact, touches.count == 1, let touch = touches.first,
              let button = view as? UIButton, button.isEnabled, state == .possible else {
            interrupt()
            state = .failed
            return
        }
        startPoint = touch.location(in: button)
        guard contact.update(enabled: true, travel: 0) == .pressed, pressed?(touch.timestamp) == true else {
            interrupt()
            state = .failed
            return
        }
        finger = touch
        button.isHighlighted = true
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger), let button = view as? UIButton else {
            interrupt()
            state = .failed
            return
        }
        let point = finger.location(in: button)
        let distance = hypot(point.x - startPoint.x, point.y - startPoint.y)
        if contact.update(enabled: button.isEnabled && button.bounds.contains(point),
                          travel: Double(distance)) == .cancelled {
            cancelled?()
            interrupt()
            state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger), let button = view as? UIButton else {
            interrupt()
            state = .failed
            return
        }
        let point = finger.location(in: button)
        let distance = hypot(point.x - startPoint.x, point.y - startPoint.y)
        let result = contact.end(enabled: button.isEnabled && button.bounds.contains(point), travel: Double(distance))
        self.finger = nil
        button.isHighlighted = false
        if result == .released {
            released?(finger.timestamp)
            state = .recognized
        } else {
            if result == .cancelled { cancelled?() }
            state = .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        interrupt()
        state = .failed
    }

    override func reset() {
        interrupt()
        super.reset()
    }

    func interrupt() {
        if contact.interrupt(generation: contact.generation) == .cancelled { cancelled?() }
        finger = nil
        (view as? UIButton)?.isHighlighted = false
    }
}

struct WristPhonePracticeView: View {
    let feedback: Bool
    @Environment(\.scenePhase) private var phase
    @State private var history = WristPracticeHistory()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Label("只在本机试按，不会控制 Mac", systemImage: "hand.raised")
                    .font(.subheadline).foregroundStyle(.secondary)
                WristPhoneRemoteKey(command: .ok, title: "在这里试按", subtitle: "单击、双击或长按",
                                    symbol: "hand.tap", isEnabled: phase == .active,
                                    supportsSingleClick: true, supportsDoubleClick: true, supportsLongPress: true,
                                    identifier: "practice-pad") { action in
                    guard phase == .active,
                          let trigger = WristPracticeHistory.Trigger(rawValue: action.rawValue) else { return }
                    history.record(trigger)
                    if feedback { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                }
                .frame(minHeight: 150)
                .id(phase)
                Text(history.summary).font(.title2.weight(.medium))
                    .accessibilityIdentifier("practice-result")
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(WatchActionTrigger.allCases) { action in
                        let done = history.practiced.contains { $0.rawValue == action.rawValue }
                        Label {
                            Text(action.displayTitle)
                            if action == .longPress {
                                Text("按住约 0.6 秒").font(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done ? Color.accentColor : Color.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(done ? "已试过" : "未试过")
                    }
                }
                Button("重新试按") { history = .init() }
                    .buttonStyle(.bordered).disabled(history.count == 0)
                    .accessibilityIdentifier("practice-reset")
            }
            .frame(maxWidth: 480, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("试按按键")
        .navigationBarTitleDisplayMode(.inline)
    }
}
