import Foundation
import XCTest

extension XCTestCase {
    /// Exercise real persistence in a unique temporary directory. Using a named
    /// suite would leave a plist in ~/Library/Preferences after each test.
    func temporaryBridgeDefaults() throws -> (name: String, store: UserDefaults) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WristBridgeTests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let name = directory.appendingPathComponent("Preferences").path
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { store.removePersistentDomain(forName: name) }
        return (name, store)
    }
}
