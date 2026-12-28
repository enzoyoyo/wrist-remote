import Darwin
import Foundation

struct WristTelevisionConfiguration: Codable, Equatable {
    var id = UUID()
    var name: String
    var address: String
    var executablePath: String

    static func validAddress(_ address: String) -> Bool {
        let pieces = address.split(separator: ":", omittingEmptySubsequences: false)
        guard pieces.count == 2, let port = UInt16(pieces[1]), port > 0,
              String(port) == pieces[1], !pieces[0].contains("["),
              WristDirectBridgeConfiguration.isPrivateLiteral(String(pieces[0])) else { return false }
        return true
    }

    var isValid: Bool {
        Self.validAddress(address) &&
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) &&
            name.count <= 64 && executablePath.hasPrefix("/") && executablePath.count < 1024 &&
            URL(fileURLWithPath: executablePath).lastPathComponent == "adb"
    }
}

struct WristProcessResult: Equatable, Sendable { let status: Int32; let output: String }

enum WristTVCommandPolicy {
    static func keyCode(_ action: WristControlCommand.Action) -> Int? {
        switch action {
        case .up: 19
        case .down: 20
        case .left: 21
        case .right: 22
        case .select: 23
        case .back: 4
        case .home: 3
        case .playPause: 85
        case .volumeUp: 24
        case .volumeDown: 25
        case .mute: 164
        case .nextTrack: 87
        case .previousTrack: 88
        default: nil
        }
    }
    static let actions = WristControlCommand.Action.allCases.filter { keyCode($0) != nil }
}

/// One bounded child, fixed argument arrays and a single reader. An adb
/// server can inherit the pipe: never block on EOF after the client exits.
enum WristBoundedProcess {
    static func run(path: String, arguments: [String]) async throws -> WristProcessResult {
        try await run(path: path, arguments: arguments, timeout: .seconds(3))
    }

    static func run(path: String, arguments: [String], timeout: Duration) async throws -> WristProcessResult {
        try Task.checkCancellation()
        let child = Process()
        let output = Pipe()
        child.executableURL = URL(fileURLWithPath: path)
        child.arguments = arguments
        child.standardOutput = output
        child.standardError = output
        child.standardInput = FileHandle.nullDevice
        let handle = output.fileHandleForReading
        let fd = handle.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        try child.run()
        defer {
            if child.isRunning { child.terminate() }
            try? handle.close()
        }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            try Task.checkCancellation()
            if ContinuousClock.now >= deadline {
                // Only the child started above may be stopped. Never target
                // an existing adb daemon, process group or another session.
                if child.isRunning {
                    child.terminate()
                    try? await Task.sleep(for: .milliseconds(120))
                    if child.isRunning { _ = kill(child.processIdentifier, SIGKILL) }
                }
                return .init(status: -1, output: "")
            }
            let running = child.isRunning
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                guard data.count + count <= 65_536 else { return .init(status: -2, output: "") }
                data.append(contentsOf: buffer.prefix(count))
                continue
            }
            if count < 0 {
                if errno == EINTR { continue }
                guard errno == EAGAIN || errno == EWOULDBLOCK else { throw CocoaError(.fileReadUnknown) }
            }
            if !running {
                return .init(status: child.terminationStatus, output: String(decoding: data, as: UTF8.self))
            }
            try await Task.sleep(for: .milliseconds(15))
        }
    }
}

@MainActor
final class WristTelevisionAdapter: ObservableObject {
    typealias Runner = (String, [String]) async throws -> WristProcessResult
    @Published private(set) var status = "尚未连接电视"
    @Published private(set) var configuration: WristTelevisionConfiguration?
    @Published private(set) var isConnected = false
    @Published private(set) var isBusy = false
    var onChange: (() -> Void)?
    private let runner: Runner
    private var generation = 0
    private var task: Task<WristProcessResult, Error>?
    @Published private(set) var lastInput: WristControlReceipt?

    private func run(_ path: String, _ arguments: [String]) async throws -> WristProcessResult {
        let runner = runner
        let ticket = generation
        let work = Task { try await runner(path, arguments) }
        task = work
        defer { if ticket == generation { task = nil } }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: { work.cancel() }
    }

    init(runner: @escaping Runner = WristBoundedProcess.run) { self.runner = runner }

    var target: WristControlTarget? {
        guard let configuration, isConnected else { return nil }
        return .init(id: "tv-" + configuration.id.uuidString, name: configuration.name, kind: .television,
                     detail: "Android TV · 已授权连接", actions: WristTVCommandPolicy.actions)
    }

    func connect(_ configuration: WristTelevisionConfiguration) async {
        guard !isBusy else { return }
        guard configuration.isValid else {
            disconnect()
            status = "请输入局域网地址与端口，并选择 adb 程序"
            onChange?()
            return
        }
        generation += 1; let ticket = generation
        lastInput = nil
        self.configuration = configuration; isConnected = false; isBusy = true
        status = "正在连接电视"; onChange?()
        defer { if generation == ticket { isBusy = false }; onChange?() }
        do {
            let connected = try await run(configuration.executablePath, ["connect", configuration.address])
            guard generation == ticket else { return }
            guard connected.status == 0 else { status = "电视连接失败，请检查网络与电视授权"; return }
            let state = try await run(configuration.executablePath, ["-s", configuration.address, "get-state"])
            guard generation == ticket else { return }
            isConnected = state.status == 0 && state.output.trimmingCharacters(in: .whitespacesAndNewlines) == "device"
            status = isConnected ? "电视已连接" : "电视尚未授权或离线，请在电视确认"
        } catch { if generation == ticket { status = "电视连接失败，请检查 adb 和网络" } }
    }

    func disconnect() {
        task?.cancel()
        task = nil
        lastInput = nil
        generation += 1; isConnected = false; isBusy = false
        configuration = nil; status = "电视控制已停用"; onChange?()
    }

    func press(_ action: WristControlCommand.Action) async {
        guard let target, !isBusy, target.actions.contains(action) else { return }
        let ticket = generation
        let receipt = await perform(.init(targetID: target.id, action: action))
        guard ticket == generation else { return }
        lastInput = .init(id: receipt.id, accepted: receipt.accepted,
                          detail: action.displayTitle + " · " + receipt.detail)
    }

    func perform(_ command: WristControlCommand) async -> WristControlReceipt {
        guard !isBusy, let configuration, let target, command.targetID == target.id,
              command.isValid(now: Int64(Date().timeIntervalSince1970 * 1_000)),
              let code = WristTVCommandPolicy.keyCode(command.action) else {
            return .init(id: command.id, accepted: false, detail: "电视不可用或操作不支持")
        }
        let ticket = generation; isBusy = true
        defer { if generation == ticket { isBusy = false } }
        do {
            let result = try await run(configuration.executablePath, ["-s", configuration.address, "shell", "input", "keyevent", String(code)])
            guard generation == ticket else { return .init(id: command.id, accepted: false, detail: "设备已切换，结果未确认") }
            if result.status != 0 { isConnected = false; status = "电视连接中断，请重新连接"; onChange?() }
            return .init(id: command.id, accepted: result.status == 0,
                         detail: result.status == 0 ? "已提交电视，请以画面为准" : status)
        } catch {
            if generation == ticket { isConnected = false; status = "电视连接中断"; onChange?() }
            return .init(id: command.id, accepted: false, detail: "电视结果未确认，不会重发")
        }
    }
}
