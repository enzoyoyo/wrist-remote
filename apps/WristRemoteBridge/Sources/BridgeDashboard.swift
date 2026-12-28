import Foundation

/// Pure projection of the bridge's independent services. Being paired, having a
/// direct Watch connection, and having permission to post events are distinct.
struct BridgeDashboard: Equatable {
    enum NextStep: Equatable {
        case resume, preparing, retryIdentity, retryNetwork, pairPhone, grantAccess, useRemote
    }

    let nextStep: NextStep
    let title: String
    let detail: String
    let button: String
    let icon: String

    static func make(
        status: WristRemoteServer.Status, paused: Bool, clients: [WristRemoteClientSnapshot],
        trusted: Bool, hasMapping: Bool, hasPairing: Bool = false
    ) -> Self {
        if paused {
            return .init(nextStep: .resume, title: "已暂停接收遥控", detail: "本次运行中不接受设备连接。恢复后，已配对的设备可以重新连接。",
                         button: "恢复连接", icon: "pause.circle")
        }
        if clients.isEmpty {
            switch status {
            case .loadingIdentity, .starting, .stopped:
                return .init(nextStep: .preparing, title: "正在准备连接", detail: "正在检查这台 Mac 的身份和局域网。", button: "", icon: "network")
            case let .identityUnavailable(detail):
                return .init(nextStep: .retryIdentity, title: "无法读取配对身份", detail: detail, button: "重新读取", icon: "lock.trianglebadge.exclamationmark")
            case let .failed(detail):
                return .init(nextStep: .retryNetwork, title: "局域网暂不可用", detail: detail, button: "重新检查", icon: "wifi.exclamationmark")
            case .ready, .connected:
                if hasPairing {
                    return .init(nextStep: .retryNetwork, title: "等待设备重新连接",
                                 detail: "在原来的 iPhone 或手表上打开「智表」。确认设备和 Mac 在同一网络，通常不用重新配对。",
                                 button: "检查连接", icon: "arrow.clockwise")
                }
                return .init(nextStep: .pairPhone, title: "连接你的 iPhone", detail: "让 iPhone 和 Mac 接入同一局域网，用相机扫码，再核对两端的六位数字。",
                             button: "显示配对码", icon: "qrcode.viewfinder")
            }
        }
        if !trusted {
            return .init(nextStep: .grantAccess, title: "允许控制这台 Mac", detail: "已连接设备。开启辅助功能后，才能移动指针、翻页和发送快捷键。",
                         button: "打开辅助功能", icon: "hand.raised")
        }
        return .init(nextStep: .useRemote, title: hasMapping ? "可以开始遥控" : "已连接这台 Mac",
                     detail: hasMapping ? "在 iPhone 或 Apple Watch 上按键，在这里检查 Mac 收到的操作。" : "触控与媒体控制已就绪。自定义遥控请先在 iPhone 的「按键与手感」中同步。",
                     button: "查看按键", icon: "checkmark.circle")
    }
}

extension WatchActionProfileWire {
    var enabledGestureCount: Int {
        bindings.values.reduce(0) { count, triggers in
            count + triggers.values.filter { $0.action != .disabled }.count
        }
    }
}

struct BridgeInputReceipt: Equatable {
    let title: String
    let accepted: Bool
    let date: Date
    init(_ title: String, accepted: Bool, date: Date = Date()) {
        self.title = title
        self.accepted = accepted
        self.date = date
    }
}

extension WristRemoteButton {
    static let layout: [Self] = [
        .power, .up, .menu,
        .left, .ok, .right,
        .back, .down, .home,
        .volumeDown, .tv, .volumeUp
    ]

    var label: String {
        switch self {
        case .power: "电源"
        case .up: "上"
        case .left: "左"
        case .ok: "确认"
        case .right: "右"
        case .down: "下"
        case .back: "返回"
        case .volumeUp: "音量加"
        case .home: "主页"
        case .volumeDown: "音量减"
        case .menu: "菜单"
        case .tv: "电视"
        }
    }

    var symbol: String {
        switch self {
        case .power: "power"
        case .up: "chevron.up"
        case .left: "chevron.left"
        case .ok: "checkmark.circle"
        case .right: "chevron.right"
        case .down: "chevron.down"
        case .back: "arrow.uturn.backward"
        case .volumeUp: "speaker.wave.3"
        case .home: "house"
        case .volumeDown: "speaker.wave.1"
        case .menu: "line.3.horizontal"
        case .tv: "tv"
        }
    }
}

extension WristRemoteTrigger {
    var label: String {
        switch self {
        case .singleClick: "单击"
        case .doubleClick: "双击"
        case .longPress: "长按"
        }
    }
}

extension WristControlCommand.Action {
    var displayTitle: String {
        switch self {
        case .pointer: "移动指针"
        case .click: "左键"
        case .secondaryClick: "右键"
        case .scroll: "滚动"
        case .volumeUp: "调高音量"
        case .volumeDown: "调低音量"
        case .mute: "静音"
        case .playPause: "播放或暂停"
        case .previousTrack: "上一首"
        case .nextTrack: "下一首"
        case .previousPage: "上一页"
        case .nextPage: "下一页"
        case .presentationStart: "开始演示"
        case .presentationStop: "退出演示"
        case .up: "向上"
        case .down: "向下"
        case .left: "向左"
        case .right: "向右"
        case .select: "确认"
        case .back: "返回"
        case .home: "主页"
        case .sessionPlayPause: "播放或暂停提词"
        case .sessionFaster: "加快提词"
        case .sessionSlower: "减慢提词"
        }
    }
}

/// The Mac panel uses the same acknowledged, session-bound actions as the
/// watch. A late completion cannot change another reader's state.
@MainActor
final class BridgeReadingCoordinator: ObservableObject {
    typealias Sender = (WristControlCommand, @escaping (WristControlReceipt) -> Void) -> Void
    @Published private(set) var targets: [WristControlTarget] = []
    @Published private(set) var pending: [String: UUID] = [:]
    @Published private(set) var receipts: [String: WristControlReceipt] = [:]
    private let send: Sender

    init(send: @escaping Sender) { self.send = send }

    #if DEBUG
    private var sample: WristReadingSessionState?

    func installSample() {
        let reader = WristReadingSessionState(id: UUID(), title: "示例提词 · iPad", page: 0,
                                              pageCount: 3, isPlaying: false, speed: 1)
        sample = reader
        update([reader.target])
    }
    #endif

    func update(_ targets: [WristControlTarget]) {
        let active = WristControlTarget.catalog(targets).filter { $0.kind == .readingSession }
        let ids = Set(active.map(\.id))
        pending = pending.filter { ids.contains($0.key) }
        receipts = receipts.filter { ids.contains($0.key) }
        self.targets = active
    }

    func perform(_ action: WristControlCommand.Action, on id: String) {
        guard WristReadingSessionState.actions.contains(action), pending[id] == nil,
              let target = targets.first(where: { $0.id == id }), target.actions.contains(action) else { return }
        let command = WristControlCommand(targetID: id, action: action)
        pending[id] = command.id
        receipts[id] = nil
        #if DEBUG
        if var reader = sample, id == reader.targetID {
            let changed = reader.perform(action)
            sample = reader
            update([reader.target])
            pending[id] = nil
            receipts[id] = .init(id: command.id, accepted: changed, detail: changed ? "模拟设备已确认" : "未执行")
            return
        }
        #endif
        send(command) { [weak self] receipt in
            Task { @MainActor in
                guard let self, self.pending[id] == command.id else { return }
                self.pending[id] = nil
                self.receipts[id] = receipt.id == command.id ? receipt :
                    .init(id: command.id, accepted: false, detail: "设备未确认本次操作")
            }
        }
    }
}

extension BridgeDashboard {
    static func deviceDetail(isPhone: Bool, names: [String], lastReturn: Date?, fallback: String,
                             disconnectedReturn: Date? = nil) -> String {
        if !names.isEmpty {
            return (isPhone ? "已连接  " : "已直连  ") + names.joined(separator: "、")
        }
        if !isPhone, let lastReturn {
            // A previous round-trip does not imply the watch is still awake.
            return "上次经 iPhone 收到手表回执  " + lastReturn.formatted(date: .omitted, time: .standard)
        }
        if !isPhone, let disconnectedReturn {
            let stamp = disconnectedReturn.formatted(date: .abbreviated, time: .standard)
            return "iPhone 中转已断开。上次手表回执  " + stamp
        }
        return fallback
    }
}
