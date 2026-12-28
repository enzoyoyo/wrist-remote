import Foundation

/// One instance per route. An in-progress double click stays on that route,
/// even if a faster connection becomes available between taps.
@MainActor
final class WristResolvedButtonGestures {
    typealias Trigger = WristInternetRelayButtonTrigger
    typealias Commit = (WatchRemoteCommand, Trigger, Int) -> Void

    private var resolver = WristInternetButtonGestureResolver()
    private var triggers: [WatchRemoteCommand: Set<Trigger>] = [:]
    private var timers: [WatchRemoteCommand: Task<Void, Never>] = [:]
    // UIKit may deliver both edges after a long main-thread stall. Keep their
    // original monotonic timestamps so the order of timer callbacks cannot
    // turn a completed hold into a tap, or two independent taps into a double.
    private var pressedAt: [WatchRemoteCommand: TimeInterval] = [:]
    private var releasedAt: [WatchRemoteCommand: TimeInterval] = [:]
    private let singleDelay: Duration
    private let longDelay: Duration
    private let commit: Commit
    private let onIdle: () -> Void

    init(singleDelay: Duration = .milliseconds(WristInternetButtonGesturePolicy.doubleClickCommitDelayMilliseconds),
         longDelay: Duration = .milliseconds(WristInternetButtonGesturePolicy.longPressCommitDelayMilliseconds),
         onIdle: @escaping () -> Void = {}, commit: @escaping Commit) {
        self.singleDelay = singleDelay
        self.longDelay = longDelay
        self.onIdle = onIdle
        self.commit = commit
    }

    var isIdle: Bool { triggers.isEmpty }

    func owns(_ command: WatchRemoteCommand) -> Bool {
        resolver.pendingRevision(for: command) != nil
    }

    @discardableResult
    func press(_ command: WatchRemoteCommand, revision: Int, enabled: Set<Trigger>,
               timestamp: TimeInterval? = nil) -> Bool {
        if let timestamp, !timestamp.isFinite || timestamp < 0 {
            cancel(command)
            return false
        }
        if let previous = resolver.pendingRevision(for: command),
           previous != revision || triggers[command] != enabled {
            cancel(command)
            return false
        }
        if let timestamp, let previous = releasedAt[command] {
            guard timestamp >= previous else { cancel(command); return false }
            if elapsed(timestamp - previous, exceeds: singleDelay),
               let trigger = resolver.singleClickTimedOut(command, profileRevision: revision) {
                timers.removeValue(forKey: command)?.cancel()
                deliver(command, trigger: trigger, revision: revision)
            }
        }
        guard revision >= 0, !enabled.isEmpty, let outcome = resolver.press(
            command, profileRevision: revision, recognizesDoubleClick: enabled.contains(.doubleClick),
            recognizesLongPress: enabled.contains(.longPress)
        ) else { return false }
        pressedAt[command] = timestamp
        releasedAt[command] = nil
        triggers[command] = enabled
        if outcome.shouldCancelSingleClick { timers.removeValue(forKey: command)?.cancel() }
        if outcome.shouldScheduleLongPress { schedule(command, revision: revision, long: true) }
        return true
    }

    func release(_ command: WatchRemoteCommand, timestamp: TimeInterval? = nil) {
        guard let revision = resolver.pendingRevision(for: command) else { return }
        if let start = pressedAt.removeValue(forKey: command) {
            guard let timestamp, timestamp.isFinite, timestamp >= start else { cancel(command); return }
            if elapsed(timestamp - start, exceeds: longDelay),
               let trigger = resolver.longPressTimedOut(command, profileRevision: revision) {
                deliver(command, trigger: trigger, revision: revision)
            }
        }
        guard let result = resolver.release(command, profileRevision: revision) else { return }
        timers.removeValue(forKey: command)?.cancel()
        switch result {
        case .none: finish(command)
        case .scheduleSingleClick:
            releasedAt[command] = timestamp
            schedule(command, revision: revision, long: false)
        case let .commit(trigger): deliver(command, trigger: trigger, revision: revision)
        }
    }

    func cancel(_ command: WatchRemoteCommand) {
        guard owns(command) else { return }
        timers.removeValue(forKey: command)?.cancel()
        resolver.cancel(command)
        finish(command)
    }

    func reset() {
        timers.values.forEach { $0.cancel() }
        timers.removeAll()
        resolver.reset()
        triggers.removeAll()
        pressedAt.removeAll()
        releasedAt.removeAll()
    }

    private func elapsed(_ seconds: TimeInterval, exceeds threshold: Duration) -> Bool {
        // Bound the conversion for malformed timestamps and round to a microsecond.
        .microseconds(Int64((min(seconds, 60) * 1_000_000).rounded())) >= threshold
    }

    private func schedule(_ command: WatchRemoteCommand, revision: Int, long: Bool) {
        let delay = long ? longDelay : singleDelay
        timers[command] = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            timers[command] = nil
            let trigger = long
                ? resolver.longPressTimedOut(command, profileRevision: revision)
                : resolver.singleClickTimedOut(command, profileRevision: revision)
            if let trigger { deliver(command, trigger: trigger, revision: revision) }
        }
    }

    private func deliver(_ command: WatchRemoteCommand, trigger: Trigger, revision: Int) {
        // A button may be mapped only for double-click or long press.
        if triggers[command]?.contains(trigger) == true { commit(command, trigger, revision) }
        if !owns(command) { finish(command) }
    }

    private func finish(_ command: WatchRemoteCommand) {
        triggers[command] = nil
        pressedAt[command] = nil
        releasedAt[command] = nil
        if isIdle { onIdle() }
    }
}
