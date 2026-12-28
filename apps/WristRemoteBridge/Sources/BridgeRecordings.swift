import AppKit
import AVFoundation
import Foundation
import Darwin

struct BridgeRecording: Identifiable, Equatable {
    let url: URL
    let modified: Date
    let byteCount: Int64
    let device: dev_t
    let inode: ino_t
    var id: URL { url }

    static func list(in folder: URL, limit: Int = 5) throws -> [Self] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        try checkDirectory(folder)
        let urls = try FileManager.default.contentsOfDirectory(at: folder,
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        return Array(urls.compactMap { url -> Self? in
            var info = stat()
            guard url.lastPathComponent.range(of: #"^Wrist-[0-9]{8}-[0-9]{6}-[A-Fa-f0-9]{8}\.m4a$"#,
                                              options: .regularExpression) != nil,
                  lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_size > 0, info.st_nlink == 1 else { return nil }
            let date = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
            return .init(url: url, modified: date, byteCount: info.st_size, device: info.st_dev, inode: info.st_ino)
        }.sorted {
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.url.lastPathComponent > $1.url.lastPathComponent
        }.prefix(max(0, limit)))
    }

    static func checkDirectory(_ directory: URL) throws {
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
            throw CocoaError(.fileReadNoPermission)
        }
    }

    // URLs from a directory listing cache resource values. Resolve the file
    // again at activation and read through that exact descriptor, never via
    // a replacement path. Recordings are capped at two minutes of mono AAC.
    private func openRecording(in directory: URL) throws -> FileHandle {
        guard url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path else {
            throw CocoaError(.fileReadNoPermission)
        }
        let dir = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard dir >= 0 else { throw CocoaError(.fileReadNoPermission) }
        defer { Darwin.close(dir) }
        let fd = openat(dir, url.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_ino == inode, info.st_dev == device, info.st_nlink == 1,
              info.st_size == byteCount, byteCount > 0 else {
            try? handle.close()
            throw CocoaError(.fileReadNoPermission)
        }
        return handle
    }

    func isAvailable(in directory: URL) -> Bool {
        guard let handle = try? openRecording(in: directory) else { return false }
        try? handle.close()
        return true
    }

    func playbackData(in directory: URL) throws -> Data {
        guard byteCount <= 4_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let handle = try openRecording(in: directory)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: Int(byteCount) + 1), bytes.count == byteCount else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return bytes
    }
}

@MainActor
final class BridgeRecordings: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var items: [BridgeRecording] = []
    @Published private(set) var playing: URL?
    @Published private(set) var error: String?
    private var player: AVAudioPlayer?
    private var refreshWork: Task<Void, Never>?
    private let directory: URL
    private let preview: Bool

    init(directory: URL, preview: Bool = false) {
        self.directory = directory
        self.preview = preview
    }

    func refresh() {
        guard !preview else { return }
        refreshWork?.cancel()
        let folder = directory
        refreshWork = Task { [weak self] in
            let list = await Task.detached(priority: .utility) { try? BridgeRecording.list(in: folder) }.value
            guard let self, !Task.isCancelled else { return }
            self.items = list ?? []
            self.error = list == nil ? "无法读取录音文件夹，请检查目录和访问权限。" : nil
            if let playing = self.playing, !self.items.contains(where: { $0.url == playing }) { self.stop() }
        }
    }

    func openFolder() {
        guard !preview else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try BridgeRecording.checkDirectory(directory)
            guard NSWorkspace.shared.open(directory) else { throw CocoaError(.fileReadUnknown) }
            error = nil
        } catch { self.error = "无法打开录音文件夹，请检查磁盘空间和访问权限。" }
    }

    func reveal(_ item: BridgeRecording) {
        guard !preview, contains(item) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    private func contains(_ item: BridgeRecording) -> Bool {
        guard items.contains(item), item.isAvailable(in: directory) else {
            items.removeAll { $0.id == item.id }
            if playing == item.url { stop() }
            error = "这段录音已移走或无法读取，请刷新列表。"
            return false
        }
        error = nil
        return true
    }

    func toggle(_ item: BridgeRecording) {
        let wasPlaying = playing == item.url
        stop()
        guard !wasPlaying, !preview, contains(item) else { return }
        do {
            let audio = try AVAudioPlayer(data: item.playbackData(in: directory), fileTypeHint: AVFileType.m4a.rawValue)
            audio.delegate = self
            guard audio.play() else { throw CocoaError(.fileReadCorruptFile) }
            player = audio
            playing = item.url
        } catch { self.error = "无法播放这段录音，可在访达中检查原文件。" }
    }

    func stop() {
        player?.delegate = nil
        player?.stop()
        player = nil
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.finish(id, success: flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.finish(id, success: false) }
    }

    private func finish(_ id: ObjectIdentifier, success: Bool) {
        guard let player, ObjectIdentifier(player) == id else { return }
        stop()
        if !success { error = "录音播放中断，请检查文件。" }
    }
}
