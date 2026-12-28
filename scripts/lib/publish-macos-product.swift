import Darwin
import Foundation

// All paths are on the destination volume. Replace an existing app in one
// operation; the exact previous bundle stays at the staging path for rollback.
func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

func identifier(_ path: String) -> String? {
    var metadata = stat()
    guard path.hasPrefix("/"), path.hasSuffix(".app"),
          lstat(path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR,
          let data = try? Data(contentsOf: URL(fileURLWithPath: path + "/Contents/Info.plist")),
          let info = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
          let id = info["CFBundleIdentifier"] as? String, !id.isEmpty else { return nil }
    return id
}

let args = CommandLine.arguments
guard args.count == 5, ["install", "exchange"].contains(args[1]),
      args[2] != args[3], identifier(args[2]) == args[4] else { fail("Invalid staged app or identifier.") }
let replace = args[1] == "exchange"
if replace && identifier(args[3]) != args[4] { fail("The installed app identity changed.") }
let result = renamex_np(args[2], args[3], UInt32(replace ? RENAME_SWAP : RENAME_EXCL))
if result != 0 { fail("App publication failed: \(String(cString: strerror(errno)))") }
