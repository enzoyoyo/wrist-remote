import Foundation

enum WristProductVersion {
    static var current: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        guard let build = info?["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }
}

/// Purely local feedback. Neither the profile nor any transport is available here.
struct WristPracticeHistory: Equatable {
    typealias Trigger = WristInternetRelayButtonTrigger
    private(set) var last: Trigger?
    private(set) var count = 0
    private(set) var practiced: Set<Trigger> = []

    mutating func record(_ trigger: Trigger) {
        last = trigger
        practiced.insert(trigger)
        count += 1
    }

    var summary: String {
        let name: String
        switch last {
        case .singleClick: name = "单击"
        case .doubleClick: name = "双击"
        case .longPress: name = "长按"
        case nil: return "等待试按"
        }
        return "\(name) · 第 \(count) 次"
    }
}
