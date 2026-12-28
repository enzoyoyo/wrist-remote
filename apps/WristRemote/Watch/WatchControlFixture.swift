#if DEBUG && targetEnvironment(simulator)
import Foundation

/// A deterministic receiver for UI tests only. No session is activated and
/// no system action is executed. A reply records the actual command received.
@MainActor
final class WatchControlFixture {
    private let mac = WristControlTarget(
        id: "mac", name: "模拟 Mac", kind: .mac, detail: "本机测试",
        actions: [.pointer, .click, .secondaryClick, .scroll, .volumeUp, .volumeDown,
                  .mute, .playPause, .previousTrack, .nextTrack, .previousPage, .nextPage,
                  .presentationStart, .presentationStop])
    private let television = WristControlTarget(
        id: "tv-sample", name: "模拟电视", kind: .television, detail: "本机测试",
        actions: [.up, .left, .select, .right, .down, .back, .home, .playPause, .mute, .volumeUp, .volumeDown])
    private var reader = WristReadingSessionState(id: UUID(), title: "模拟提词", page: 0, pageCount: 3,
                                                 isPlaying: false, speed: 1)
    private var replay = WristControlReplayGate()
    private var count = 0
    private var taps = 0
    var targets: [WristControlTarget] { [mac, television, reader.target] }

    func receive(_ command: WristControlCommand) -> WristControlReceipt {
        let now = Int64(Date().timeIntervalSince1970 * 1_000)
        guard command.isValid(now: now) else {
            return .init(id: command.id, accepted: false, detail: "模拟指令无效或超时")
        }
        guard replay.accept(command, now: now) else {
            return .init(id: command.id, accepted: false, detail: "模拟指令重复或过多")
        }
        guard let target = targets.first(where: { $0.id == command.targetID }),
              target.actions.contains(command.action),
              target.kind != .readingSession || reader.perform(command.action) else {
            return .init(id: command.id, accepted: false, detail: "模拟设备拒绝了操作")
        }
        count += 1
        if command.action == .click { taps += 1 }
        return .init(id: command.id, accepted: true,
                     detail: "模拟 \(count) \(target.kind.rawValue) \(command.action.rawValue) taps=\(taps)")
    }
}
#endif
