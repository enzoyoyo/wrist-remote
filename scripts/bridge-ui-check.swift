import AppKit
import ApplicationServices
import Foundation

// This test is deliberately locked to the isolated, ad-hoc debug application.
// It never targets the installed bridge, System Settings or another process.
let previewID = "dev.wristremote.control-center-preview"
let arguments = Array(CommandLine.arguments.dropFirst())
func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("UI check failed: " + message + "\n").utf8))
    exit(1)
}
guard arguments.count == 2, AXIsProcessTrusted() else {
    stop("Run locally from an Accessibility-authorized terminal with the preview path and case.")
}
let url = URL(fileURLWithPath: arguments[0]).resolvingSymlinksInPath()
guard Bundle(url: url)?.bundleIdentifier == previewID else { stop("Unexpected app identity") }
func wait(_ detail: String, for seconds: TimeInterval = 8, _ predicate: () -> Bool) {
    let deadline = ProcessInfo.processInfo.systemUptime + seconds
    repeat {
        if predicate() { return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.09))
    } while ProcessInfo.processInfo.systemUptime < deadline
    stop(detail)
}
func candidate() -> NSRunningApplication? {
    let peers = NSRunningApplication.runningApplications(withBundleIdentifier: previewID)
    guard peers.count == 1, let app = peers.first,
          app.bundleURL?.resolvingSymlinksInPath().path == url.path else { return nil }
    return app
}
wait("Missing or ambiguous preview process", for: 20) { candidate() != nil }
guard let instance = candidate() else { stop("Preview closed") }
let app = AXUIElementCreateApplication(instance.processIdentifier)
AXUIElementSetMessagingTimeout(app, 2)
func value(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
    return result as AnyObject?
}
func attr(_ item: AXUIElement, _ key: String) -> String { value(item, key) as? String ?? "" }
func text(_ item: AXUIElement) -> String {
    ["AXDescription","AXTitle","AXValue","AXValueDescription"].map { attr(item, $0) }.joined(separator: " ")
}
func windows() -> [AXUIElement] {
    (value(app, "AXWindows") as? [AXUIElement] ?? []).filter { attr($0, "AXRole") == "AXWindow" }
}
func menuBars() -> [AXUIElement] {
    ["AXExtrasMenuBar", "AXMenuBar"].compactMap { key in
        guard let bar = value(app, key) else { return nil }
        return (bar as! AXUIElement)
    }
}
func find(_ name: String, in elements: [AXUIElement], depth: Int = 0) -> AXUIElement? {
    guard depth < 21 else { return nil }
    for item in elements {
        if ["AXIdentifier","AXTitle","AXDescription","AXValue"].contains(where: { attr(item, $0) == name }) {
            return item
        }
        if let found = find(name, in: value(item, "AXChildren") as? [AXUIElement] ?? [], depth: depth + 1) {
            return found
        }
    }
    return nil
}
@discardableResult func element(_ name: String, menu: Bool = false) -> AXUIElement {
    var selected: AXUIElement?
    wait("Missing " + name) {
        selected = find(name, in: menu ? menuBars() : windows())
        return selected != nil
    }
    return selected!
}
func check(_ name: String, contains label: String) {
    wait(name + " should display " + label) {
        guard let item = find(name, in: windows()) else { return false }
        return text(item).contains(label)
    }
}
func press(_ name: String, menu: Bool = false) {
    // A new sheet can expose its label before the button is actionable.
    // Wait for a stable press target. Never repeat a submitted action.
    var previous: AXUIElement?
    wait("No actionable button " + name) {
        guard let item = find(name, in: menu ? menuBars() : windows()),
              value(item, "AXEnabled") as? Bool != false else { previous = nil; return false }
        var names: CFArray?
        guard AXUIElementCopyActionNames(item, &names) == .success,
              (names as? [String])?.contains("AXPress") == true else { previous = nil; return false }
        defer { previous = item }
        return previous.map { CFEqual($0, item) } ?? false
    }
    guard let item = previous else { stop("Button disappeared " + name) }
    let result = AXUIElementPerformAction(item, "AXPress" as CFString)
    guard result == .success else { stop("Press \(name): \(result.rawValue)") }
}
func disabled(_ name: String) {
    guard value(element(name), "AXEnabled") as? Bool == false else { stop("Unexpectedly enabled " + name) }
}
func toggleTwice(_ name: String) {
    let item = element(name)
    let before = value(item, "AXValue") as? Int
    guard before != nil else { stop("No toggle value " + name) }
    for change in [true, false] {
        press(name)
        wait("Toggle did not change " + name) {
            let next = value(element(name), "AXValue") as? Int
            return change ? next != before : next == before
        }
    }
}
func go(_ panel: String) {
    press(panel, menu: true)
    wait("Multiple windows or wrong destination " + panel) {
        let items = windows()
        return items.count == 1 && attr(items[0], "AXTitle") == panel
    }
}
func closeAndReopen() {
    guard let window = windows().first, let close = value(window, "AXCloseButton"),
          AXUIElementPerformAction(close as! AXUIElement, "AXPress" as CFString) == .success else { stop("Cannot close") }
    wait("Window stayed open") { windows().isEmpty }
    element("bridge-status-item", menu: true)
    press("打开智表", menu: true)
    wait("Menu didn't restore exactly one window") { windows().count == 1 }
    guard candidate()?.processIdentifier == instance.processIdentifier else { stop("Runtime was replaced") }
}
wait("Main window didn't open", for: 30) { windows().count == 1 }
go("设备连接")
element("隔离预览")
switch arguments[1] {
case "empty":
    press("open-help")
    element("help-done")
    for panel in ["overview", "remote", "audio", "reading", "television", "settings"] {
        element("help-" + panel)
    }
    press("help-remote")
    element("binding-ok")
    press("智表使用说明", menu: true)
    press("help-done")
    wait("Help did not close") { find("help-done", in: windows()) == nil }
    go("设备连接")
    check("next-step", contains: "显示配对码")
    press("next-step")
    element("pairing-qr")
    press("copy-pairing")
    check("copy-pairing", contains: "已复制")
    check("copy-pairing", contains: "复制配对链接")
    press("pairing-done")
    wait("Sheet did not close") { find("pairing-done", in: windows()) == nil }
    press("check-connection")
    wait("No refresh acknowledgement") {
        guard let item = find("check-connection", in: windows()) else { return false }
        return value(item,"AXEnabled") as? Bool == true
    }
    press("pause-connections")
    check("service-summary", contains: "已暂停")
    disabled("pairIPhone")
    disabled("pairAppleWatch")
    go("提词与阅读")
    check("reader-pair", contains: "恢复连接")
    press("reader-pair")
    check("reader-pair", contains: "显示配对码")
    go("设备连接")
    check("next-step", contains: "显示配对码")
    press("allow-accessibility")
    go("语音与录音")
    press("speech-access")
    check("speech-access", contains: "打开设置")
    press("refresh-audio")
    go("提词与阅读")
    press("reader-pair")
    element("pairing-qr")
    press("pairing-done")
    wait("Sheet did not close") { find("pairing-done", in: windows()) == nil }
    go("电视遥控")
    let address = element("tv-address")
    for input in ["203.0.113.45:5555", "192.168.1.10:5555"] {
        guard AXUIElementSetAttributeValue(address, "AXFocused" as CFString, kCFBooleanTrue) == .success else { stop("TV focus") }
        var range = CFRange(location: 0, length: (attr(address, "AXValue") as NSString).length)
        guard let selected = AXValueCreate(.cfRange, &range),
              AXUIElementSetAttributeValue(address, "AXSelectedTextRange" as CFString, selected) == .success,
              AXUIElementSetAttributeValue(address, "AXSelectedText" as CFString, input as CFString) == .success else { stop("TV address") }
        check("tv-validation", contains: input.hasPrefix("203") ? "地址格式有误" : "请选择本机")
        disabled("connect-tv")
    }
    go("设置")
    toggleTwice("launch-at-login")
    toggleTwice("tailnet-access")
    press("manage-trust")
    press("取消")
    wait("Revocation was not cancelled") { find("撤销授权并暂停", in: windows()) == nil }
    guard find("trust-cleared", in: windows()) == nil else { stop("Cancel changed pairing state") }
    press("manage-trust")
    press("撤销授权并暂停")
    check("trust-cleared", contains: "已撤销")
    check("service-summary", contains: "已暂停")
    press("pause-connections")
    wait("Resume kept a stale reset message") { find("trust-cleared", in: windows()) == nil }
    closeAndReopen()
    go("电视遥控")
    // The temporary TV form belongs to a window and must never be auto-connected.
    disabled("connect-tv")
case "approval":
    disabled("open-help")
    element("deny-request")
    press("approve-request")
    check("next-step", contains: "打开辅助功能")
    press("next-step")
    check("next-step", contains: "查看按键")
    press("pause-connections")
    press("next-step")
    press("deny-request")
    check("next-step", contains: "显示配对码")
    wait("Denial left a stale prompt") { find("approve-request", in: windows()) == nil }
case "connected":
    press("pairAppleWatch")
    element("手机端已连接")
    press("pairing-done")
    wait("Sheet did not close") { find("pairing-done", in: windows()) == nil }
    press("next-step")
    let keys = ["power","up","menu","left","ok","right","back","down","home","volume_down","tv","volume_up"]
    for gesture in ["单击", "双击", "长按"] {
        press(gesture)
        for key in keys {
            let name = "binding-" + key
            check(name, contains: gesture)
            press(name)
            let identifier = text(element(name)).trimmingCharacters(in: .whitespaces).components(separatedBy: "，")[0]
            element("「" + identifier + "」的全部动作")
        }
    }
    print("Verified 36 mapping selections")
    go("提词与阅读")
    check("reader-progress", contains: "第 1 / 3 段")
    disabled("reader-previousPage")
    check("reader-sessionPlayPause", contains: "播放")
    check("reader-position", contains: "共 3 段")
    press("reader-sessionPlayPause")
    check("reader-progress", contains: "播放中")
    check("reader-sessionPlayPause", contains: "暂停")
    check("reader-outcome", contains: "模拟设备已确认")
    press("reader-sessionPlayPause")
    check("reader-progress", contains: "已暂停")
    press("reader-sessionFaster")
    check("reader-progress", contains: "1.1×")
    check("reader-rate", contains: "1.1×")
    press("reader-sessionSlower")
    check("reader-progress", contains: "1.0×")
    press("reader-nextPage")
    check("reader-progress", contains: "第 2 / 3 段")
    press("reader-previousPage")
    check("reader-progress", contains: "第 1 / 3 段")
    press("reader-nextPage")
    check("reader-progress", contains: "第 2 / 3 段")
    press("reader-nextPage")
    check("reader-progress", contains: "已结束")
    disabled("reader-nextPage")
    check("reader-sessionPlayPause", contains: "从头播放")
    press("reader-sessionPlayPause")
    check("reader-progress", contains: "第 1 / 3 段 · 播放中")
    print("Verified two-way simulated page turns, replay and speed")
    go("电视遥控")
    for key in ["up","down","left","right","select","back","home","playPause","volumeDown","volumeUp","mute","nextTrack","previousTrack"] {
        let name = "tv-" + key
        let label = text(element(name)).trimmingCharacters(in: .whitespaces)
        press(name)
        check("tv-result", contains: label + " · ")
    }
    print("Verified 13 simulated TV actions")
    press("stop-tv")
    disabled("connect-tv")
    for _ in 1...2 { closeAndReopen() }
    go("按键与动作")
    go("设备连接")
    check("service-summary", contains: "已连接 1 台设备")
default:
    stop("Unknown fixture")
}
press("退出智表", menu: true)
wait("Preview did not terminate", for: 15) {
    instance.isTerminated || (Darwin.kill(instance.processIdentifier, 0) == -1 && errno == ESRCH)
}
print("PASSED " + arguments[1] + " preview")
