import Security
import XCTest
@testable import WristRemoteBridge

private final class InMemoryTrustedIdentityFingerprintStore:
    TrustedIdentityFingerprintStoring
{
    var loadResult: TrustedIdentityFingerprintLoadResult = .notFound
    var allowsSaving = true
    private(set) var saveCallCount = 0

    var fingerprints: Set<String> {
        get {
            guard case let .loaded(fingerprints) = loadResult else { return [] }
            return fingerprints
        }
        set {
            loadResult = .loaded(newValue)
        }
    }

    func load() -> TrustedIdentityFingerprintLoadResult {
        loadResult
    }

    func save(_ fingerprints: Set<String>) -> Bool {
        saveCallCount += 1
        guard allowsSaving else { return false }
        self.fingerprints = fingerprints
        return true
    }
}

final class BridgePreferencesTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let suite = try temporaryBridgeDefaults()
        suiteName = suite.name
        defaults = suite.store
    }

    func testPreferenceFixturePersistsOnlyInsideItsTemporaryDirectory() throws {
        defaults.set("temporary", forKey: "probe")
        XCTAssertTrue(defaults.synchronize())
        let path = URL(fileURLWithPath: suiteName)
        let directory = path.deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertEqual(directory.resolvingSymlinksInPath(), FileManager.default.temporaryDirectory.resolvingSymlinksInPath())
        XCTAssertEqual(UserDefaults(suiteName: suiteName)?.string(forKey: "probe"), "temporary")
        XCTAssertTrue(FileManager.default.fileExists(atPath: path.appendingPathExtension("plist").path))
    }

    func testRevokingAfterStopClearsOnlyTrustAndPreventsLegacyReimport() async {
        let identities = InMemoryTrustedIdentityFingerprintStore()
        identities.fingerprints = ["first", "second"]
        let prefs = BridgePreferences(defaults: defaults, trustedIdentityStore: identities)
        prefs.tailnetAccessEnabled = true
        defaults.set(["legacy"], forKey: BridgePreferences.trustedIdentityFingerprintsKey)
        let server = WristRemoteServer()
        server.stop()
        let cleared = await withCheckedContinuation { continuation in
            server.revokePairingsWhenStopped(using: prefs) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(cleared)
        XCTAssertEqual(identities.saveCallCount, 1)
        XCTAssertTrue(identities.fingerprints.isEmpty)
        XCTAssertTrue(prefs.tailnetAccessEnabled)
        let nextLaunch = BridgePreferences(defaults: defaults, trustedIdentityStore: identities)
        XCTAssertTrue(nextLaunch.trustedIdentityFingerprints.isEmpty)
        XCTAssertNil(defaults.object(forKey: BridgePreferences.trustedIdentityFingerprintsKey))
    }

    func testRevocationFailsClosedWhenKeychainIsUnavailableOrWriteFails() {
        let identities = InMemoryTrustedIdentityFingerprintStore()
        identities.loadResult = .unavailable
        let prefs = BridgePreferences(defaults: defaults, trustedIdentityStore: identities)
        XCTAssertFalse(prefs.revokePairedDevices())
        XCTAssertEqual(identities.saveCallCount, 0)
        identities.fingerprints = ["trusted"]
        identities.allowsSaving = false
        XCTAssertFalse(prefs.revokePairedDevices())
        XCTAssertTrue(prefs.trusts("trusted"))
        identities.allowsSaving = true
        XCTAssertTrue(prefs.revokePairedDevices())
        XCTAssertTrue(prefs.trustedIdentityFingerprints.isEmpty)
    }

    func testPersistsOnlyBridgeOwnedKeys() {
        let trustedIdentityStore = InMemoryTrustedIdentityFingerprintStore()
        let store = BridgePreferences(
            defaults: defaults,
            trustedIdentityStore: trustedIdentityStore
        )
        let app = BridgeApplicationProfile(
            title: "  Example  ",
            bundleIdentifier: "com.example.App",
            applicationPath: "/Applications/Example.app"
        )
        XCTAssertTrue(store.trust("fingerprint"))
        store.applicationProfiles = [app]
        store.codexPinnedThreadID = "11111111-1111-4111-8111-111111111111"
        XCTAssertEqual(store.trustedIdentityFingerprints, ["fingerprint"])
        XCTAssertEqual(trustedIdentityStore.fingerprints, ["fingerprint"])
        XCTAssertEqual(store.applicationProfiles.first?.title, "Example")
        XCTAssertEqual(
            Set(defaults.persistentDomain(forName: suiteName)?.keys.map { $0 } ?? []),
            [
                BridgePreferences.applicationProfilesKey,
                BridgePreferences.codexPinnedThreadIDKey,
            ]
        )
        XCTAssertEqual(
            store.codexPinnedThreadID,
            "11111111-1111-4111-8111-111111111111"
        )
    }

    func testTrustedIdentityFingerprintsAreNotPersistedInUserDefaults() {
        let trustedIdentityStore = InMemoryTrustedIdentityFingerprintStore()
        let store = BridgePreferences(
            defaults: defaults,
            trustedIdentityStore: trustedIdentityStore
        )

        XCTAssertTrue(store.trust("fingerprint"))

        XCTAssertNil(defaults.object(forKey: BridgePreferences.trustedIdentityFingerprintsKey))
        XCTAssertEqual(trustedIdentityStore.fingerprints, ["fingerprint"])
    }

    func testTrustFailsClosedWhenSecureStoreCannotSave() {
        let trustedIdentityStore = InMemoryTrustedIdentityFingerprintStore()
        trustedIdentityStore.allowsSaving = false
        let store = BridgePreferences(
            defaults: defaults,
            trustedIdentityStore: trustedIdentityStore
        )

        XCTAssertFalse(store.trust("fingerprint"))
        XCTAssertFalse(store.trusts("fingerprint"))
        XCTAssertTrue(trustedIdentityStore.fingerprints.isEmpty)
    }

    func testTrustDoesNotOverwriteUnavailableSecureStore() {
        let trustedIdentityStore = InMemoryTrustedIdentityFingerprintStore()
        trustedIdentityStore.loadResult = .unavailable
        let store = BridgePreferences(
            defaults: defaults,
            trustedIdentityStore: trustedIdentityStore
        )

        XCTAssertFalse(store.trust("fingerprint"))
        XCTAssertFalse(store.trusts("fingerprint"))
        XCTAssertEqual(trustedIdentityStore.saveCallCount, 0)
        XCTAssertEqual(trustedIdentityStore.loadResult, .unavailable)
    }

    func testMigratesLegacyTrustedFingerprintsIntoSecureStore() {
        defaults.set(
            ["legacy-b", "legacy-a"],
            forKey: BridgePreferences.trustedIdentityFingerprintsKey
        )
        let trustedIdentityStore = InMemoryTrustedIdentityFingerprintStore()
        trustedIdentityStore.fingerprints = ["existing"]

        _ = BridgePreferences(
            defaults: defaults,
            trustedIdentityStore: trustedIdentityStore
        )

        XCTAssertEqual(
            trustedIdentityStore.fingerprints,
            ["existing", "legacy-a", "legacy-b"]
        )
        XCTAssertNil(defaults.object(forKey: BridgePreferences.trustedIdentityFingerprintsKey))
    }

    func testKeepsLegacyTrustedFingerprintsWhenSecureMigrationFails() {
        defaults.set(
            ["legacy"],
            forKey: BridgePreferences.trustedIdentityFingerprintsKey
        )
        let trustedIdentityStore = InMemoryTrustedIdentityFingerprintStore()
        trustedIdentityStore.allowsSaving = false

        _ = BridgePreferences(
            defaults: defaults,
            trustedIdentityStore: trustedIdentityStore
        )

        XCTAssertEqual(
            defaults.stringArray(forKey: BridgePreferences.trustedIdentityFingerprintsKey),
            ["legacy"]
        )
        XCTAssertTrue(trustedIdentityStore.fingerprints.isEmpty)
    }

    func testKeepsLegacyTrustedFingerprintsWhenSecureStoreIsUnavailable() {
        defaults.set(
            ["legacy"],
            forKey: BridgePreferences.trustedIdentityFingerprintsKey
        )
        let trustedIdentityStore = InMemoryTrustedIdentityFingerprintStore()
        trustedIdentityStore.loadResult = .unavailable

        _ = BridgePreferences(
            defaults: defaults,
            trustedIdentityStore: trustedIdentityStore
        )

        XCTAssertEqual(
            defaults.stringArray(forKey: BridgePreferences.trustedIdentityFingerprintsKey),
            ["legacy"]
        )
        XCTAssertEqual(trustedIdentityStore.saveCallCount, 0)
        XCTAssertEqual(trustedIdentityStore.loadResult, .unavailable)
    }

    func testKeychainLoadClassificationDistinguishesMissingCorruptAndLoaded() throws {
        let expected = ["fingerprint-a", "fingerprint-b"]
        let encoded = try JSONEncoder().encode(expected)

        switch WristInternetRelayKeychain.classifyLoad(
            [String].self,
            copyStatus: errSecItemNotFound,
            data: nil
        ) {
        case .notFound:
            break
        case .loaded, .unavailable:
            XCTFail("A genuinely missing item must remain distinguishable")
        }

        switch WristInternetRelayKeychain.classifyLoad(
            [String].self,
            copyStatus: errSecSuccess,
            data: Data("not-json".utf8)
        ) {
        case .unavailable:
            break
        case .loaded, .notFound:
            XCTFail("Corrupt JSON must fail closed")
        }

        switch WristInternetRelayKeychain.classifyLoad(
            [String].self,
            copyStatus: errSecInteractionNotAllowed,
            data: encoded
        ) {
        case .unavailable:
            break
        case .loaded, .notFound:
            XCTFail("A Keychain read error must fail closed")
        }

        for unavailableStatus in [errSecNotAvailable, errSecAuthFailed, OSStatus(-1)] {
            switch WristInternetRelayKeychain.classifyLoad(
                [String].self,
                copyStatus: unavailableStatus,
                data: encoded
            ) {
            case .unavailable:
                break
            case .loaded, .notFound:
                XCTFail("Every non-success Keychain status except item-not-found must fail closed")
            }
        }

        switch WristInternetRelayKeychain.classifyLoad(
            [String].self,
            copyStatus: errSecSuccess,
            data: nil
        ) {
        case .unavailable:
            break
        case .loaded, .notFound:
            XCTFail("A non-Data Keychain value must fail closed")
        }

        switch WristInternetRelayKeychain.classifyLoad(
            [String].self,
            copyStatus: errSecSuccess,
            data: encoded
        ) {
        case let .loaded(fingerprints):
            XCTAssertEqual(fingerprints, expected)
        case .notFound, .unavailable:
            XCTFail("Valid JSON from Keychain must remain readable")
        }
    }

    func testSelectingAnApplicationKeepsStableIDsAndDoesNotEraseExistingBindings() throws {
        let original = try XCTUnwrap(BridgePreferences.applicationSelection(
            displayName: "studio.apple.app", bundleIdentifier: "org.example.studio",
            path: "/Applications/studio.apple.app", existing: []))
        XCTAssertEqual(original.first?.title, "studio.apple")
        let moved = try XCTUnwrap(BridgePreferences.applicationSelection(
            displayName: "Studio", bundleIdentifier: "org.example.studio",
            path: "/Applications/Studio.app", existing: original))
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(moved.first?.id, original.first?.id)
        XCTAssertEqual(moved.first?.title, "Studio")
        XCTAssertEqual(BridgePreferences.applicationSelection(
            displayName: "Studio", bundleIdentifier: "org.example.studio",
            path: "/Applications/Studio.app", existing: moved), moved)
        for invalid in [".app", "Bad\nTitle", String(repeating: "x", count: 81)] {
            XCTAssertNil(BridgePreferences.applicationSelection(
                displayName: invalid, bundleIdentifier: "org.example.studio",
                path: "/Applications/Studio.app", existing: moved))
        }
    }

    func testNormalizesAndDeduplicatesApplicationProfiles() {
        let id = UUID()
        let profiles = BridgePreferences.normalizedProfiles([
            BridgeApplicationProfile(
                id: id,
                title: "  Example App ",
                bundleIdentifier: " org.example.primary ",
                applicationPath: " /Applications/Example App.app "
            ),
            BridgeApplicationProfile(
                id: id,
                title: "Duplicate",
                bundleIdentifier: "com.example.duplicate",
                applicationPath: "/Applications/Duplicate.app"
            ),
        ])
        XCTAssertEqual(profiles.count, 1)
        XCTAssertEqual(profiles[0].title, "Example App")
        XCTAssertEqual(profiles[0].bundleIdentifier, "org.example.primary")
        XCTAssertEqual(profiles[0].applicationPath, "/Applications/Example App.app")
    }

    func testCodexTaskStateRevisionPersistsAndAdvancesAcrossInstances() {
        let first = BridgePreferences(defaults: defaults)
        XCTAssertEqual(first.nextCodexTaskStateRevision(), 1)
        XCTAssertEqual(first.nextCodexTaskStateRevision(), 2)

        let relaunched = BridgePreferences(defaults: defaults)
        XCTAssertEqual(relaunched.nextCodexTaskStateRevision(), 3)
    }

    func testTailnetAccessIsDefaultOffAndUsesOnlyBridgeOwnedPreference() {
        let store = BridgePreferences(defaults: defaults)
        XCTAssertFalse(store.tailnetAccessEnabled)
        XCTAssertNil(defaults.object(forKey: BridgePreferences.tailnetAccessEnabledKey))

        store.tailnetAccessEnabled = true

        XCTAssertTrue(BridgePreferences(defaults: defaults).tailnetAccessEnabled)
        XCTAssertEqual(
            Set(defaults.persistentDomain(forName: suiteName)?.keys.map { $0 } ?? []),
            [BridgePreferences.tailnetAccessEnabledKey]
        )
    }

    func testPersistsValidatedWatchProfileAndRejectsCorruptData() throws {
        let store = BridgePreferences(defaults: defaults)
        let disabled = WatchActionBindingWire(action: .disabled)
        let bindings = Dictionary(
            uniqueKeysWithValues: WatchActionProfileWire.buttonIDs.map { buttonID in
                (
                    buttonID,
                    Dictionary(
                        uniqueKeysWithValues: WatchActionProfileWire.triggerIDs.map {
                            ($0, disabled)
                        }
                    )
                )
            }
        )
        let profile = WatchActionProfileWire(revision: 7, bindings: bindings)

        store.watchActionProfile = profile
        XCTAssertEqual(store.watchActionProfile, try profile.validatedAndNormalized())

        defaults.set(Data("not-json".utf8), forKey: BridgePreferences.watchActionProfileKey)
        XCTAssertNil(store.watchActionProfile)
    }
}
