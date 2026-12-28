import SwiftUI
import WatchConnectivity

@main
@MainActor
struct WristRemoteIOSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigationResetID = UUID()

    private static var isUIPreview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--wristremote-ui-preview")
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
            || isRemoteUIPreview || isReadingUIPreview
        #else
        false
        #endif
    }

    private static var isRemoteUIPreview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--wristremote-ui-preview-remote")
        #else
        false
        #endif
    }

    private static var isReadingUIPreview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--reading-session-preview")
        #else
        false
        #endif
    }

    @StateObject private var connection: WristBridgeConnection
    @StateObject private var layoutSettings: WatchLayoutSettings
    @StateObject private var actionProfileStore: WatchActionProfileStore
    @StateObject private var relay: WatchRelayController

    init() {
        let connection = WristBridgeConnection(networkingEnabled: !Self.isUIPreview)
        let defaults: UserDefaults
        if Self.isUIPreview {
            let domain = "dev.wristremote.ios.preview"
            defaults = UserDefaults(suiteName: domain)!
            defaults.removePersistentDomain(forName: domain)
        } else { defaults = .standard }
        let layoutSettings = WatchLayoutSettings(defaults: defaults)
        let actionProfileStore = WatchActionProfileStore(defaults: defaults)
        #if DEBUG
        if Self.isRemoteUIPreview, ProcessInfo.processInfo.arguments.contains("--simulated-receipts") {
            for button in WatchRemoteCommand.allCases {
                actionProfileStore.setAction(.commandReturn, for: button, trigger: .doubleClick)
                actionProfileStore.setAction(.playPause, for: button, trigger: .longPress)
            }
            connection.installRemoteFixture(revision: actionProfileStore.revision)
        } else if Self.isUIPreview, ProcessInfo.processInfo.arguments.contains("--mapping-fixture") {
            connection.installRemoteFixture(revision: actionProfileStore.revision, applications: [
                "AAAA0000-1111-2222-3333-444444444444": "Alpha Notes",
                "BBBB0000-1111-2222-3333-444444444444": "Beta Slides"
            ], rejectNextProfile: ProcessInfo.processInfo.arguments.contains("--reject-profile-once"))
        }
        #endif
        let relay = WatchRelayController(
            connection: connection,
            layoutSettings: layoutSettings,
            actionProfileStore: actionProfileStore,
            session: Self.isUIPreview || !WCSession.isSupported() ? nil : .default
        )
        #if DEBUG && targetEnvironment(simulator)
        if Self.isUIPreview, ProcessInfo.processInfo.arguments.contains("--watch-return-fixture") {
            connection.installRemoteFixture(revision: actionProfileStore.revision, lastWatchReturn: Date())
            relay.installWatchFixture(reachable: !ProcessInfo.processInfo.arguments.contains("--sleeping-watch"))
        }
        #endif

        _connection = StateObject(wrappedValue: connection)
        _layoutSettings = StateObject(wrappedValue: layoutSettings)
        _actionProfileStore = StateObject(wrappedValue: actionProfileStore)
        _relay = StateObject(wrappedValue: relay)

        if !Self.isUIPreview { relay.activate() }
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if Self.isReadingUIPreview {
                    Self.readingPreview
                } else if Self.isRemoteUIPreview {
                    WristPhoneRemoteView(connection: connection, profileStore: actionProfileStore)
                } else {
                    WristRemoteHomeView(
                        connection: connection,
                        relay: relay,
                        settings: layoutSettings,
                        profileStore: actionProfileStore
                    )
                }
            }
            .id(navigationResetID)
            .task {
                applyScenePhase(scenePhase)
            }
            .onChange(of: scenePhase) { _, phase in
                applyScenePhase(phase)
            }
            .onOpenURL { url in
                guard !Self.isUIPreview else { return }
                let canNavigate = connection.canChangePairing
                connection.importPairingLink(url)
                if canNavigate { navigationResetID = UUID() }
            }
        }
    }

    private static var readingPreview: some View {
        let reader = WristReadingController(dependencies: .init(isConnected: { true }, publish: { _ in }, setReceiver: { _ in }))
        reader.title = "演示提词"
        reader.text = "看向镜头，放慢语速。\n\n转动表冠调整节奏，轻点右箭头切换下一段。\n\n这一页在 iPad 上显示，手表只负责控制。"
        reader.start()
        return WristReadingView(reader: reader)
    }

    private func applyScenePhase(_ phase: ScenePhase) {
        guard !Self.isUIPreview else { return }
        if phase == .active {
            connection.sceneDidBecomeActive()
            relay.sceneDidBecomeActive()
        } else {
            connection.sceneDidBecomeInactive()
            relay.sceneDidBecomeInactive()
        }
    }
}
