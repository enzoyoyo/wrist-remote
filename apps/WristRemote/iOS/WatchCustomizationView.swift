import SwiftUI

/// Provide one target across the title and the switch. This keeps Form rows,
/// keyboard activation and VoiceOver from dispatching separate toggles.
struct WristFormSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Toggle("", isOn: .constant(configuration.isOn))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "已开启" : "已关闭")
    }
}

struct WristProfileRecovery: View {
    @ObservedObject var profileStore: WatchActionProfileStore
    @ObservedObject var connection: WristBridgeConnection

    var body: some View {
        if connection.isConnected, connection.supportsWatchActionProfiles,
           let missing = profileStore.firstUnavailableApp(in: connection.watchApplicationTitles) {
            NavigationLink {
                WatchButtonCustomizationView(command: missing.command, profileStore: profileStore,
                                             connection: connection)
            } label: {
                Label("重新设置「\(missing.command.displayTitle)」\(missing.trigger.displayTitle)的 App",
                      systemImage: "exclamationmark.triangle")
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("repair-binding")
        } else if connection.canRetryProfileSync {
            Button("重新同步按键", systemImage: "arrow.triangle.2.circlepath") {
                connection.retryProfileSync(profileStore.profile)
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("retry-profile")
        }
    }
}

struct WatchCustomizationView: View {
    @ObservedObject var settings: WatchLayoutSettings
    @ObservedObject var profileStore: WatchActionProfileStore
    @ObservedObject var connection: WristBridgeConnection
    @ObservedObject var relay: WatchRelayController

    @State private var pendingReset: ResetTarget?

    private enum ResetTarget: String, Identifiable {
        case favorites
        case mappings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .favorites: return "恢复默认收藏？"
            case .mappings: return "恢复默认按键映射？"
            }
        }

        var message: String {
            switch self {
            case .favorites:
                return "仅恢复 Apple Watch 的四个收藏位置，不会改动其他输入设备。"
            case .mappings:
                return "将恢复手机与 Apple Watch 共用的所有单击、双击和长按动作。"
            }
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Mac 按键同步") {
                    Text(relay.isActionProfileReady ? "已同步 · \(profileStore.revision)" :
                            (connection.isConnected ? connection.watchActionProfileError ?? "等待确认" : "连接后同步"))
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("profile-sync-status")
                WristProfileRecovery(profileStore: profileStore, connection: connection)
                if WristInternetRelayConfiguration.isEnabledForCurrentBuild {
                    LabeledContent("公网中继", value: relay.internetRelayStatusDetail)
                }
                Toggle("手机按键触感", isOn: $profileStore.phoneFeedbackEnabled)
                    .toggleStyle(WristFormSwitchStyle())
                    .accessibilityIdentifier("phone-feedback")
            } header: {
                Text("按键与反馈")
            } footer: {
                Text("收到 Mac 回执后，手机用轻震表示已执行，用提醒震动表示失败或未确认。手表触感在手表的「收藏与手感」里设置。")
            }

            Section {
                ForEach(0..<WatchLayoutSettings.favoriteCount, id: \.self) { index in
                    NavigationLink {
                        WatchFavoriteSelectionView(
                            index: index,
                            settings: settings
                        )
                    } label: {
                        SettingsSelectionRow(
                            title: "快捷键 \(index + 1)",
                            value: settings.favorites[index].displayTitle,
                            systemImage: settings.favorites[index].systemImage
                        )
                    }
                    .accessibilityIdentifier("favorite-slot-\(index)")
                }
            } header: {
                Text("Apple Watch 收藏键")
            } footer: {
                Text("四个位置保持唯一。选择已使用的按键时，两个位置会自动互换。")
            }

            Section {
                ForEach(WatchRemoteCommand.allCases) { command in
                    NavigationLink {
                        WatchButtonCustomizationView(
                            command: command,
                            profileStore: profileStore,
                            connection: connection
                        )
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(command.displayTitle)
                                Text(profileStore.title(
                                    for: command,
                                    applicationTitles: connection.watchApplicationTitles
                                ))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: command.systemImage)
                        }
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("mapping-\(command.rawValue)")
                }
            } header: {
                Text("手机与手表共用按键")
            } footer: {
                Text("每个按键可分别设置单击、双击和长按。")
            }

            Section("恢复默认") {
                Button("恢复默认收藏", role: .destructive) {
                    pendingReset = .favorites
                }
                .frame(minHeight: 44)

                Button("恢复默认按键映射", role: .destructive) {
                    pendingReset = .mappings
                }
                .frame(minHeight: 44)
            }

            Section {
                Text("Mac 确认新设置后，手机和手表才可以发送按键。")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("按键与手感")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $pendingReset) { target in
            Alert(
                title: Text(target.title),
                message: Text(target.message),
                primaryButton: .destructive(Text("确认恢复")) {
                    switch target {
                    case .favorites: settings.reset()
                    case .mappings: profileStore.reset()
                    }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
    }
}

private struct WatchFavoriteSelectionView: View {
    let index: Int
    @ObservedObject var settings: WatchLayoutSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(WatchRemoteCommand.allCases) { command in
            Button {
                settings.setFavorite(command, at: index)
                dismiss()
            } label: {
                SettingsChoiceRow(
                    title: command.displayTitle,
                    systemImage: command.systemImage,
                    isSelected: settings.favorites[index] == command
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("favorite-choice-\(command.rawValue)")
        }
        .navigationTitle("快捷键 \(index + 1)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WatchButtonCustomizationView: View {
    let command: WatchRemoteCommand
    @ObservedObject var profileStore: WatchActionProfileStore
    @ObservedObject var connection: WristBridgeConnection
    @State private var editingTrigger: WatchActionTrigger?

    var body: some View {
        Form {
            ForEach(WatchActionTrigger.allCases) { trigger in
                let binding = profileStore.binding(for: command, trigger: trigger)
                Section {
                    NavigationLink {
                        WatchActionSelectionView(
                            command: command, trigger: trigger, profileStore: profileStore, connection: connection
                        )
                    } label: {
                        SettingsSelectionRow(title: "动作", value: binding.action.displayTitle, systemImage: "bolt")
                    }
                    .accessibilityIdentifier("edit-action-\(trigger.rawValue)")

                    if binding.action == .customShortcut || binding.action == .openCustomApplication {
                        let isShortcut = binding.action == .customShortcut
                        Button {
                            editingTrigger = trigger
                        } label: {
                            SettingsSelectionRow(
                                title: isShortcut ? "快捷键" : "Mac App",
                                value: isShortcut ? binding.shortcut?.displayTitle ?? "未设置"
                                    : binding.applicationProfileID.flatMap { connection.watchApplicationTitles[$0] }
                                        ?? "不可用的 App",
                                systemImage: isShortcut ? "keyboard" : "macwindow"
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("edit-value-\(trigger.rawValue)")
                        .accessibilityHint("打开编辑器")
                    }
                } header: {
                    Text(trigger.displayTitle)
                } footer: {
                    if trigger == .longPress {
                        Text("手机与 Apple Watch 共用这组按键。更改会在 Mac 确认后生效。")
                    }
                }
            }
        }
        .navigationTitle(command.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingTrigger) { trigger in
            WatchBindingEditor(
                command: command, trigger: trigger,
                action: profileStore.binding(for: command, trigger: trigger).action,
                profileStore: profileStore, connection: connection
            )
        }
    }
}

private struct WatchActionSelectionView: View {
    let command: WatchRemoteCommand
    let trigger: WatchActionTrigger
    @ObservedObject var profileStore: WatchActionProfileStore
    @ObservedObject var connection: WristBridgeConnection
    @Environment(\.dismiss) private var dismiss
    @State private var editor: Editor?
    @State private var saved = false
    @State private var search = ""

    private enum Editor: String, Identifiable {
        case shortcut, application
        var id: Self { self }
    }

    var body: some View {
        List {
            ForEach(WatchActionCategory.allCases) { category in
                let actions = matchingActions.filter { $0.category == category }
                if !actions.isEmpty {
                    Section {
                        ForEach(actions, id: \.self) { action in
                            Button {
                                switch action {
                                case .openCustomApplication: editor = .application
                                case .customShortcut: editor = .shortcut
                                default:
                                    profileStore.setAction(action, for: command, trigger: trigger)
                                    dismiss()
                                }
                            } label: {
                                SettingsChoiceRow(
                                    title: action.displayTitle,
                                    systemImage: action == .customShortcut ? "keyboard"
                                        : action == .openCustomApplication ? "macwindow" : nil,
                                    isSelected: profileStore.binding(for: command, trigger: trigger).action == action,
                                    opensEditor: category == .custom
                                )
                            }
                            .accessibilityIdentifier("choose-action-\(action.rawValue)")
                            .buttonStyle(.plain)
                            .disabled(action == .openCustomApplication && connection.watchApplicationTitles.isEmpty)
                        }
                    } header: {
                        Text(category.displayTitle)
                    } footer: {
                        if actions.contains(.openCustomApplication) && connection.watchApplicationTitles.isEmpty {
                            Text("先在 Mac 的「按键与动作」里添加 App，再连接手机。")
                        }
                    }
                }
            }
        }
        // A floating bottom search bar can intercept the final action on iPhone.
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索动作或快捷键")
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if matchingActions.isEmpty {
                ContentUnavailableView("找不到动作", systemImage: "magnifyingglass",
                                       description: Text("试试「音量」「复制」或「App」。"))
            }
        }
        .navigationTitle(trigger.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor, onDismiss: {
            if saved { dismiss() }
        }) { editor in
            WatchBindingEditor(
                command: command, trigger: trigger,
                action: editor == .application ? .openCustomApplication : .customShortcut,
                profileStore: profileStore, connection: connection,
                didSave: { saved = true }
            )
        }
    }

    private var matchingActions: [WatchActionKindWire] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return WatchActionKindWire.wristRemoteBridgeActions.filter {
            query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query)
                || $0.category.displayTitle.localizedCaseInsensitiveContains(query)
                || ($0 == .openCustomApplication && "打开 App".localizedCaseInsensitiveContains(query))
        }
    }
}

/// All changes stay in a draft until explicitly confirmed, even when a list refreshes.
private struct WatchBindingEditor: View {
    let command: WatchRemoteCommand
    let trigger: WatchActionTrigger
    let action: WatchActionKindWire
    @ObservedObject var profileStore: WatchActionProfileStore
    @ObservedObject var connection: WristBridgeConnection
    let didSave: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss
    @State private var shortcut: WatchShortcutWire
    @State private var applicationID: String?
    @State private var failed = false

    init(command: WatchRemoteCommand, trigger: WatchActionTrigger, action: WatchActionKindWire,
         profileStore: WatchActionProfileStore, connection: WristBridgeConnection,
         didSave: @escaping () -> Void = {}) {
        self.command = command
        self.trigger = trigger
        self.action = action
        self.profileStore = profileStore
        self.connection = connection
        self.didSave = didSave
        let current = profileStore.binding(for: command, trigger: trigger)
        _shortcut = State(initialValue: current.shortcut ?? WatchShortcutKeyOption.returnKey.shortcut)
        _applicationID = State(initialValue: current.applicationProfileID)
    }

    var body: some View {
        NavigationStack {
            Form {
                if action == .customShortcut {
                    Section("按键") {
                        NavigationLink {
                            WatchShortcutKeySelectionView(currentShortcut: $shortcut)
                        } label: {
                            SettingsSelectionRow(title: "键", value: shortcut.keyLabel, systemImage: "keyboard")
                        }
                        .accessibilityIdentifier("shortcut-key")
                    }
                    Section("修饰键") {
                        ForEach(WatchShortcutModifier.allCases) { modifier in
                            Toggle(modifier.displayTitle, isOn: modifierBinding(modifier))
                                .toggleStyle(WristFormSwitchStyle())
                                .accessibilityIdentifier("shortcut-modifier-\(modifier.rawValue)")
                        }
                    }
                    Section {
                        LabeledContent("结果", value: shortcut.displayTitle)
                            .accessibilityIdentifier("shortcut-result")
                    }
                } else {
                    Section("选择 Mac App") {
                        ForEach(sortedApplications, id: \.key) { item in
                            Button { applicationID = item.key } label: {
                                SettingsChoiceRow(title: item.value, systemImage: "macwindow",
                                                  isSelected: applicationID == item.key)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("choose-app-\(item.key)")
                        }
                        if connection.watchApplicationTitles.isEmpty {
                            Text("连接 Mac 后，请在「按键与动作」里添加 App。")
                        } else if applicationID != nil && !canSave {
                            Text("所选 App 已不可用，请重新选择。")
                        }
                    }
                }
            }
            .navigationTitle("\(command.displayTitle) · \(trigger.displayTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("binding-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(!canSave)
                        .accessibilityIdentifier("binding-save")
                }
            }
            .alert("按键未保存", isPresented: $failed) {
                Button("好", role: .cancel) {}
            } message: {
                Text("暂时无法使用这组设置，请重新选择。")
            }
        }
        .presentationDetents(editorDetents)
        .presentationDragIndicator(.visible)
    }

    private var editorDetents: Set<PresentationDetent> {
        if action == .openCustomApplication, connection.watchApplicationTitles.count <= 4,
           !dynamicTypeSize.isAccessibilitySize {
            return [.medium, .large]
        }
        return [.large]
    }

    private var sortedApplications: [(key: String, value: String)] {
        connection.watchApplicationTitles.sorted {
            $0.value.localizedStandardCompare($1.value) == .orderedAscending
        }
    }

    private var canSave: Bool {
        if action == .customShortcut { return true }
        guard action == .openCustomApplication, let applicationID else { return false }
        return connection.watchApplicationTitles[applicationID] != nil
    }

    private func save() {
        guard canSave else { return }
        profileStore.setAction(action, for: command, trigger: trigger,
                               applicationProfileID: applicationID, shortcut: shortcut)
        let result = profileStore.binding(for: command, trigger: trigger)
        guard result.action == action,
              action == .customShortcut ? result.shortcut == shortcut : result.applicationProfileID == applicationID
        else { failed = true; return }
        didSave()
        dismiss()
    }

    private func modifierBinding(_ modifier: WatchShortcutModifier) -> Binding<Bool> {
        Binding(
            get: { shortcut.modifierFlagsRawValue & modifier.rawValue != 0 },
            set: { isEnabled in
                let flags = shortcut.modifierFlagsRawValue
                shortcut = WatchShortcutWire(
                    keyCode: shortcut.keyCode,
                    modifierFlagsRawValue: isEnabled ? flags | modifier.rawValue : flags & ~modifier.rawValue,
                    keyLabel: shortcut.keyLabel
                )
            }
        )
    }
}

private struct WatchShortcutKeySelectionView: View {
    @Binding var currentShortcut: WatchShortcutWire
    @Environment(\.dismiss) private var dismiss

    @State private var search = ""

    var body: some View {
        let matches = WatchShortcutKeyOption.matching(keyOptions, search: search)
        List(matches) { option in
            Button {
                currentShortcut = WatchShortcutWire(
                    keyCode: option.keyCode,
                    modifierFlagsRawValue: currentShortcut.modifierFlagsRawValue,
                    keyLabel: option.label
                )
                dismiss()
            } label: {
                SettingsChoiceRow(
                    title: option.selectionTitle, systemImage: nil,
                    isSelected: option.keyCode == currentShortcut.keyCode
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("shortcut-option-\(option.keyCode)")
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索按键，如 F12、回车、方向键")
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if matches.isEmpty {
                ContentUnavailableView("找不到按键", systemImage: "keyboard",
                                       description: Text("试试单个字母、数字或键名。"))
            }
        }
        .navigationTitle("选择按键")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var keyOptions: [WatchShortcutKeyOption] {
        if WatchShortcutKeyOption.all.contains(where: { $0.keyCode == currentShortcut.keyCode }) {
            return WatchShortcutKeyOption.all
        }
        return [
            WatchShortcutKeyOption(
                keyCode: currentShortcut.keyCode,
                label: currentShortcut.keyLabel
            )
        ] + WatchShortcutKeyOption.all
    }
}

private struct SettingsSelectionRow: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: 24)
            Text(title)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct SettingsChoiceRow: View {
    let title: String
    let systemImage: String?
    let isSelected: Bool
    var opensEditor = false

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .frame(width: 24)
            }
            Text(title)
            Spacer()
            if isSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            if opensEditor {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension WatchRemoteCommand {
    var displayTitle: String {
        switch self {
        case .power: return "电源"
        case .up: return "上"
        case .down: return "下"
        case .left: return "左"
        case .right: return "右"
        case .ok: return "确认"
        case .back: return "返回"
        case .home: return "主页"
        case .menu: return "菜单"
        case .tv: return "TV"
        case .volumeUp: return "音量加"
        case .volumeDown: return "音量减"
        }
    }

    var systemImage: String {
        switch self {
        case .power: return "power"
        case .up: return "arrow.up"
        case .down: return "arrow.down"
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .ok: return "checkmark"
        case .back: return "arrow.uturn.backward"
        case .home: return "house"
        case .menu: return "line.3.horizontal"
        case .tv: return "tv"
        case .volumeUp: return "speaker.plus"
        case .volumeDown: return "speaker.minus"
        }
    }
}
