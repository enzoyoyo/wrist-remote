import Foundation

/// Small optional extension for clients that can show position and speed
/// inline. The reading text never leaves the presenting device.
struct WristReadingProgress: Codable, Equatable, Sendable {
    let page: Int
    let count: Int
    let playing: Bool
    let speed: Double

    var isValid: Bool {
        (1...1_000).contains(count) && (0..<count).contains(page) && speed.isFinite && (0.5...2).contains(speed)
    }
    var atEnd: Bool { isValid && page == count - 1 }
    var label: String { isValid ? "\(page + 1) / \(count) · \(String(format: "%.1f", speed))×" : "等待更新" }
}

struct WristReadingSessionState: Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var page: Int
    var pageCount: Int
    var isPlaying: Bool
    var speed: Double

    var targetID: String { "reading-" + id.uuidString }
    var isValid: Bool {
        !title.isEmpty && title.count <= 80 && !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            && (1 ... 1_000).contains(pageCount) && (0 ..< pageCount).contains(page)
            && speed.isFinite && (0.5 ... 2).contains(speed)
    }
    static let actions: [WristControlCommand.Action] = [.previousPage, .nextPage, .sessionPlayPause, .sessionFaster, .sessionSlower]
    var availableActions: [WristControlCommand.Action] {
        guard isValid else { return [] }
        return Self.actions.filter { action in
            switch action {
            case .previousPage: return page > 0
            case .nextPage: return page + 1 < pageCount
            case .sessionPlayPause: return pageCount > 1
            case .sessionFaster: return pageCount > 1 && speed < 2
            case .sessionSlower: return pageCount > 1 && speed > 0.5
            default: return false
            }
        }
    }

    var isAtEnd: Bool { page + 1 == pageCount }

    var target: WristControlTarget {
        let progress = WristReadingProgress(page: page, count: pageCount, playing: isPlaying, speed: speed)
        if pageCount == 1 {
            return .init(id: targetID, name: title, kind: .readingSession, detail: "第 1 / 1 段 · 手动阅读", actions: [], reading: progress)
        }
        let status = isPlaying ? "播放中" : (isAtEnd && pageCount > 1 ? "已结束，再按播放重来" : "已暂停")
        return .init(id: targetID, name: title, kind: .readingSession,
                     detail: "第 \(page + 1) / \(pageCount) 段 · \(status) · \(String(format: "%.1f", speed))×",
                     actions: availableActions, reading: progress)
    }

    /// User input can explicitly restart a finished script. Automatic advance
    /// continues to stop on the last paragraph and never loops on its own.
    mutating func perform(_ action: WristControlCommand.Action) -> Bool {
        guard availableActions.contains(action) else { return false }
        if action == .sessionPlayPause, isAtEnd {
            page = 0
            isPlaying = true
            return true
        }
        return apply(action)
    }
    mutating func apply(_ action: WristControlCommand.Action) -> Bool {
        guard isValid else { return false }
        switch action {
        case .previousPage: page = max(0, page - 1)
        case .nextPage:
            page = min(pageCount - 1, page + 1)
            if page == pageCount - 1 { isPlaying = false }
        case .sessionPlayPause:
            if page == pageCount - 1 { isPlaying = false } else { isPlaying.toggle() }
        case .sessionFaster: speed = min(2, ((speed + 0.1) * 10).rounded() / 10)
        case .sessionSlower: speed = max(0.5, ((speed - 0.1) * 10).rounded() / 10)
        default: return false
        }
        return true
    }
}
