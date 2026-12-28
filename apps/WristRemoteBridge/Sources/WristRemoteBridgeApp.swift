import AppKit
import SwiftUI

@main
@MainActor
struct WristRemoteBridgeApp: App {
    @NSApplicationDelegateAdaptor(BridgeApplicationDelegate.self) private var delegate
    @StateObject private var navigation = BridgeNavigation()
    @StateObject private var runtimeOwner = BridgeRuntimeOwner(
        isUnitTestHost: BridgeLaunchPolicy.isUnitTestHost(
            environment: ProcessInfo.processInfo.environment,
            bundleIdentifier: Bundle.main.bundleIdentifier,
            xctestLoaded: NSClassFromString("XCTestCase") != nil
        ),
        makeRuntime: {
            #if DEBUG
            if BridgeLaunchPolicy.isPresentationPreview {
                return BridgeAppModel(
                    preferences: BridgePreferences(
                        defaults: UserDefaults(suiteName: "dev.wristremote.presentation-preview")!,
                        trustedIdentityStore: PreviewIdentityStore()),
                    isPresentationPreview: true)
            }
            #endif
            // A login item can launch with all windows closed.
            let model = BridgeAppModel()
            model.start()
            return model
        }
    )

    init() {
        // Before any window appears and before the runtime binds 60927/60928/60929.
        // A second copy cannot serve, so it hands off to the running bridge.
        guard !BridgeLaunchPolicy.isUnitTestHost(
            environment: ProcessInfo.processInfo.environment,
            bundleIdentifier: Bundle.main.bundleIdentifier,
            xctestLoaded: NSClassFromString("XCTestCase") != nil
        ) else { return }
        #if DEBUG
        if BridgeLaunchPolicy.isPresentationPreview { return }
        #endif
        SingleInstanceGate.enforceAtLaunch()
    }

    var body: some Scene {
        // A lone Window scene exits on close. Use one value-addressed group
        // so reopening does not create another bridge or another window.
        WindowGroup("智表", id: BridgeNavigation.windowID, for: String.self) { _ in
            if let model = runtimeOwner.runtime {
                BridgeRuntimeView(model: model, navigation: navigation)
            } else {
                // XCTest hosts must not instantiate production Keychain,
                // listeners, login-item handling or user-facing error alerts.
                Color.clear
            }
        } defaultValue: { BridgeNavigation.windowID }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            if let model = runtimeOwner.runtime {
                BridgeCommands(navigation: navigation, model: model)
            }
        }

        MenuBarExtra(isInserted: .constant(runtimeOwner.runtime != nil)) {
            if let model = runtimeOwner.runtime {
                BridgeMenu(model: model, navigation: navigation)
            }
        } label: {
            if let model = runtimeOwner.runtime { BridgeMenuLabel(model: model) }
        }
    }
}

@MainActor
private final class BridgeApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

private struct BridgeMenuLabel: View {
    @ObservedObject var model: BridgeAppModel
    var body: some View {
        Group {
            if model.pairingRequest != nil {
                Image(systemName: "person.badge.plus")
            } else if model.isPaused {
                Image(systemName: "pause.circle")
            } else {
                Image(nsImage: model.connectedClients.isEmpty ? BridgeMenuIcon.idle : BridgeMenuIcon.connected)
            }
        }
            .accessibilityLabel("智表")
            .accessibilityIdentifier("bridge-status-item")
            .help(model.pairingRequest == nil ? model.statusTitle : "有设备请求连接")
    }
}

private struct BridgeMenu: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var navigation: BridgeNavigation

    var body: some View {
        Text(model.isPreview ? "隔离预览 · " + model.statusTitle : model.statusTitle)
        if model.pairingRequest != nil {
            Button("核对配对请求…") { navigation.select(.overview); showWindow() }
        }
        Button("打开智表") { showWindow() }
        Button("配对 iPhone 或 iPad…") { navigation.select(.overview, pairing: .iphone); showWindow() }
            .disabled(model.isPaused)
        Divider()
        if !WristInternetRelayConfiguration.isEnabledForCurrentBuild {
            Button(model.isPaused ? "恢复连接" : "暂停接收遥控") { model.setPaused(!model.isPaused) }
                .disabled(model.revokingDevices || (!model.isPaused && !model.canPause))
        }
        Button("设置…") { navigation.select(.settings); showWindow() }
        Divider()
        Button("退出智表") { NSApp.terminate(nil) }
    }

    private func showWindow() {
        openWindow(id: BridgeNavigation.windowID, value: BridgeNavigation.windowID)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct BridgeCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var navigation: BridgeNavigation
    @ObservedObject var model: BridgeAppModel

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("设置…") { show(.settings) }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .help) {
            Button("智表使用说明") {
                navigation.showingHelp = true
                openWindow(id: BridgeNavigation.windowID, value: BridgeNavigation.windowID)
                NSApp.activate(ignoringOtherApps: true)
            }
            .disabled(navigation.pairing != nil || model.pairingRequest != nil)
            .keyboardShortcut("/", modifiers: [.command, .shift])
        }
        CommandMenu("前往") {
            ForEach(Array(BridgePanel.allCases.enumerated()), id: \.element) { index, panel in
                Button(panel.rawValue) { show(panel) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
            }
        }
    }

    private func show(_ panel: BridgePanel) {
        navigation.select(panel)
        openWindow(id: BridgeNavigation.windowID, value: BridgeNavigation.windowID)
        NSApp.activate(ignoringOtherApps: true)
    }
}

#if DEBUG
private struct PreviewIdentityStore: TrustedIdentityFingerprintStoring {
    func load() -> TrustedIdentityFingerprintLoadResult { .loaded([]) }
    func save(_ fingerprints: Set<String>) -> Bool { false }
}
#endif

enum BridgeLaunchPolicy {
    static var isPresentationPreview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--control-center-preview")
            || Bundle.main.bundleIdentifier == "dev.wristremote.control-center-preview"
        #else
        false
        #endif
    }

    static func isUnitTestHost(
        environment: [String: String], bundleIdentifier: String?, xctestLoaded: Bool
    ) -> Bool {
        xctestLoaded || bundleIdentifier?.hasSuffix(".testsession") == true
            || environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
    }
}

private struct BridgeRuntimeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var navigation: BridgeNavigation

    var body: some View {
        BridgeContentView(model: model, navigation: navigation)
            #if DEBUG
            .preferredColorScheme(model.isPreview ? (ProcessInfo.processInfo.arguments.contains("--preview-dark") ? .dark : .light) : nil)
            #endif
            .onChange(of: scenePhase) { phase in
                if phase == .active { model.refreshSystemStatus() }
            }
    }
}
