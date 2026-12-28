import SwiftUI

@main
struct WristRemoteWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var controller = WatchSessionController()

    private static var isTestHost: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        #else
        false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            if Self.isTestHost {
                Text("智表 · 本机检查")
            } else {
                remote
            }
        }
    }

    private var remote: some View {
        WatchRemoteRootView(controller: controller)
            .tint(.wristRemoteAccent)
            #if DEBUG && targetEnvironment(simulator)
            .transformEnvironment(\.dynamicTypeSize) { size in
                if ProcessInfo.processInfo.arguments.contains("--presentation-fixture"),
                   ProcessInfo.processInfo.arguments.contains("--large-type-fixture") {
                    size = .xxxLarge
                }
                if ProcessInfo.processInfo.arguments.contains("--presentation-fixture"),
                   ProcessInfo.processInfo.arguments.contains("--largest-type-fixture") { size = .accessibility5 }
            }
            #endif
            .preferredColorScheme(.dark)
            .task {
                controller.start()
                if scenePhase == .active {
                    controller.sceneDidBecomeActive()
                } else {
                    controller.sceneDidBecomeInactive()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    controller.sceneDidBecomeActive()
                case .inactive, .background:
                    controller.sceneDidBecomeInactive()
                @unknown default:
                    controller.sceneDidBecomeInactive()
                }
            }
    }
}
