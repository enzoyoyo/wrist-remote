#if os(iOS)
import XCTest
@testable import WristRemote

@MainActor
final class WatchActionProfileStoreTests: XCTestCase {
    func testDefaultProfileContainsTwelveButtonsAndThirtySixBindings() throws {
        let store = makeStore()
        let legacyFunctionFlag = UInt(1 << 23)

        XCTAssertEqual(store.profile.bindings.count, 12)
        XCTAssertEqual(
            store.profile.bindings.values.reduce(0) { $0 + $1.count },
            36
        )
        XCTAssertEqual(
            store.binding(for: .power, trigger: .singleClick).action,
            .escape
        )
        XCTAssertEqual(
            store.binding(for: .tv, trigger: .singleClick).action,
            .appSwitcher
        )
        XCTAssertEqual(
            store.binding(for: .ok, trigger: .doubleClick).action,
            .disabled
        )
        XCTAssertNoThrow(try store.profile.validatedAndNormalized())
        XCTAssertTrue(
            store.profile.bindings.values
                .flatMap(\.values)
                .allSatisfy {
                    ($0.shortcut?.modifierFlagsRawValue ?? 0) & legacyFunctionFlag == 0
                }
        )
        XCTAssertTrue(
            WatchShortcutModifier.allCases.allSatisfy {
                $0.rawValue & legacyFunctionFlag == 0
            }
        )
    }

    func testLegacyFunctionModifierIsRemovedWithoutChangingOtherModifiers() throws {
        let suiteName = "WristRemote.tests.legacy-modifier.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let legacyFunctionFlag = UInt(1 << 23)
        let expectedFlags = WatchShortcutModifier.command.rawValue
            | WatchShortcutModifier.option.rawValue
        var profile = WatchActionProfileStore.defaultProfile(revision: 14)
        profile.bindings["tv"]?["longPress"] = WatchActionBindingWire(
            action: .customShortcut,
            shortcut: WatchShortcutWire(
                keyCode: 8,
                modifierFlagsRawValue: expectedFlags | legacyFunctionFlag,
                keyLabel: "C"
            )
        )
        defaults.set(try JSONEncoder().encode(profile), forKey: WatchActionProfileStore.storageKey)

        let store = WatchActionProfileStore(defaults: defaults)
        let shortcut = try XCTUnwrap(
            store.binding(for: .tv, trigger: .longPress).shortcut
        )
        XCTAssertEqual(store.revision, 15)
        XCTAssertEqual(shortcut.modifierFlagsRawValue, expectedFlags)
        XCTAssertEqual(shortcut.modifierFlagsRawValue & legacyFunctionFlag, 0)

        let persistedData = try XCTUnwrap(
            defaults.data(forKey: WatchActionProfileStore.storageKey)
        )
        let persisted = try JSONDecoder().decode(
            WatchActionProfileWire.self,
            from: persistedData
        )
        XCTAssertEqual(
            persisted.bindings["tv"]?["longPress"]?.shortcut?.modifierFlagsRawValue,
            expectedFlags
        )
    }

    func testEveryEditAdvancesRevisionAndPersistsTheIndependentProfile() throws {
        let suiteName = "WristRemote.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = WatchActionProfileStore(defaults: defaults)
        let initialRevision = store.revision
        store.setAction(.playPause, for: .menu, trigger: .doubleClick)
        XCTAssertEqual(store.revision, initialRevision + 1)

        store.setAction(.customShortcut, for: .tv, trigger: .longPress, shortcut: WatchShortcutKeyOption.returnKey.shortcut)
        let shortcutRevision = store.revision
        store.setShortcut(
            WatchShortcutWire(
                keyCode: 8,
                modifierFlagsRawValue: WatchShortcutModifier.command.rawValue,
                keyLabel: "C"
            ),
            for: .tv,
            trigger: .longPress
        )
        XCTAssertEqual(store.revision, shortcutRevision + 1)

        let restored = WatchActionProfileStore(defaults: defaults)
        XCTAssertEqual(restored.profile, store.profile)
        XCTAssertEqual(
            restored.binding(for: .tv, trigger: .longPress).shortcut?.displayTitle,
            "⌘C"
        )
    }

    func testPersistenceDoesNotTouchAnotherDefaultsDomain() throws {
        let localSuite = "WristRemote.tests.local.\(UUID().uuidString)"
        let protectedSuite = "org.example.unrelated.tests.\(UUID().uuidString)"
        let localDefaults = try XCTUnwrap(UserDefaults(suiteName: localSuite))
        let protectedDefaults = try XCTUnwrap(UserDefaults(suiteName: protectedSuite))
        localDefaults.removePersistentDomain(forName: localSuite)
        protectedDefaults.removePersistentDomain(forName: protectedSuite)
        defer {
            localDefaults.removePersistentDomain(forName: localSuite)
            protectedDefaults.removePersistentDomain(forName: protectedSuite)
        }

        protectedDefaults.set(Data([0x01, 0x02, 0x03]), forKey: "unrelatedSettings")
        let protectedSnapshot = protectedDefaults.persistentDomain(forName: protectedSuite)

        let store = WatchActionProfileStore(defaults: localDefaults)
        store.setAction(.commandCopy, for: .home, trigger: .doubleClick)

        XCTAssertEqual(
            protectedDefaults.persistentDomain(forName: protectedSuite) as NSDictionary?,
            protectedSnapshot as NSDictionary?
        )
        XCTAssertNotNil(localDefaults.data(forKey: WatchActionProfileStore.storageKey))
        XCTAssertTrue(WatchActionProfileStore.storageKey.hasPrefix("WristRemote."))
    }

    func testShortcutKeySearchDistinguishesLettersAndDigitsFromNamesAndFunctions() {
        let options = WatchShortcutKeyOption.all
        let keys: (String) -> [String] = { WatchShortcutKeyOption.matching(options, search: $0).map(\.label) }
        XCTAssertEqual(Set(options.map(\.keyCode)).count, options.count)
        XCTAssertEqual(WatchShortcutKeyOption.matching(options, search: " \n"), options)
        XCTAssertEqual(keys("a"), ["A"])
        XCTAssertEqual(keys("１"), ["1"])
        XCTAssertEqual(keys(" f12 "), ["F12"])
        XCTAssertEqual(keys("F13"), [])
        XCTAssertEqual(keys("Enter"), ["Return"])
        XCTAssertEqual(keys("回车"), ["Return"])
        XCTAssertEqual(keys("空格"), ["Space"])
        XCTAssertEqual(keys("退格"), ["⌫"])
        XCTAssertEqual(keys("删除"), ["⌫", "⌦"])
        XCTAssertEqual(keys("LEFT"), ["←"])
        XCTAssertEqual(keys("方向键"), ["←", "→", "↓", "↑"])
        XCTAssertEqual(keys("上箭头"), ["↑"])
        XCTAssertEqual(keys("→"), ["→"])
        XCTAssertEqual(WatchShortcutKeyOption.matching([.init(keyCode: 135, label: "Intl")], search: "intl").first?.keyCode, 135)
    }

    func testOnlyBridgeSupportedActionsAppearInExactlyOneSelectionCategory() {
        let categorized = WatchActionCategory.allCases.flatMap { category in
            WatchActionKindWire.wristRemoteBridgeActions.filter { $0.category == category }
        }
        XCTAssertEqual(categorized.count, WatchActionKindWire.allCases.count)
        XCTAssertEqual(Set(categorized.map(\.rawValue)).count, categorized.count)
    }

    func testRelayNeverRelabelsDelayedWatchEventsWithTheCurrentRevision() {
        let oldEvent = WatchRemoteProtocol.buttonMessage(
            command: .home,
            phase: .release,
            profileRevision: 3
        )
        XCTAssertNil(WatchRelayController.validatedButtonEvent(
            from: oldEvent,
            currentProfileRevision: 4,
            acceptedProfileRevision: 4
        ))
        XCTAssertNil(WatchRelayController.validatedButtonEvent(
            from: oldEvent,
            currentProfileRevision: 3,
            acceptedProfileRevision: nil
        ))

        let accepted = WatchRelayController.validatedButtonEvent(
            from: oldEvent,
            currentProfileRevision: 3,
            acceptedProfileRevision: 3
        )
        XCTAssertEqual(accepted?.command, .home)
        XCTAssertEqual(accepted?.phase, .release)
        XCTAssertEqual(accepted?.profileRevision, 3)
    }

    func testRelayNeverRelabelsDelayedWatchVoiceWithTheCurrentRevision() throws {
        let streamID = UUID()
        let oldStart = try XCTUnwrap(WatchRemoteProtocol.voiceStartMessage(
            streamID: streamID,
            profileRevision: 3
        ))
        XCTAssertNil(WatchRelayController.validatedVoiceEvent(
            from: oldStart,
            kind: .voiceStart,
            currentProfileRevision: 4,
            acceptedProfileRevision: 4
        ))
        XCTAssertNil(WatchRelayController.validatedVoiceEvent(
            from: oldStart,
            kind: .voiceStart,
            currentProfileRevision: 3,
            acceptedProfileRevision: nil
        ))
        let accepted = WatchRelayController.validatedVoiceEvent(
            from: oldStart,
            kind: .voiceStart,
            currentProfileRevision: 3,
            acceptedProfileRevision: 3
        )
        XCTAssertEqual(accepted?.streamID, streamID)
        XCTAssertEqual(accepted?.profileRevision, 3)
        XCTAssertEqual(accepted?.intent, .foregroundDictation)
        XCTAssertNil(accepted?.codexTaskIdentity)
        XCTAssertNil(accepted?.codexConversationTarget)
        XCTAssertNil(accepted?.finalSequence)

        let codexIdentity = try XCTUnwrap(WatchCodexTaskIdentity(
            threadID: "thr_action_123",
            turnID: "turn_action_123",
            revision: 5
        ))
        let codexStop = try XCTUnwrap(WatchRemoteProtocol.voiceStopMessage(
            streamID: streamID,
            profileRevision: 3,
            intent: .codexTask,
            codexTaskIdentity: codexIdentity,
            finalSequence: 19
        ))
        let acceptedCodexStop = WatchRelayController.validatedVoiceEvent(
            from: codexStop,
            kind: .voiceStop,
            currentProfileRevision: 3,
            acceptedProfileRevision: 3
        )
        XCTAssertEqual(acceptedCodexStop?.streamID, streamID)
        XCTAssertEqual(acceptedCodexStop?.intent, .codexTask)
        XCTAssertEqual(acceptedCodexStop?.codexTaskIdentity, codexIdentity)
        XCTAssertEqual(acceptedCodexStop?.finalSequence, 19)
    }

    func testRelayAcceptsOnlyTheExactMacIssuedConversationTarget() throws {
        let threadID = UUID().uuidString.lowercased()
        let target = try XCTUnwrap(WatchCodexConversationTarget(
            leaseID: UUID(),
            kind: .existing,
            serverEpoch: UUID(),
            catalogRevision: 4,
            entryRevision: 9,
            threadID: threadID,
            displayTitle: "Example conversation",
            workspaceID: "workspace-example",
            workspaceLabel: "Example workspace",
            expiresAtEpochMilliseconds: 2_000
        ))
        let entry = try XCTUnwrap(WatchCodexConversationEntry(
            threadID: threadID,
            title: target.displayTitle,
            workspaceLabel: target.workspaceLabel,
            state: .idle,
            updatedAtEpochMilliseconds: 9,
            canAcceptInput: true,
            entryRevision: target.entryRevision,
            target: target
        ))
        let catalog = try XCTUnwrap(WatchCodexConversationCatalog(
            serverEpoch: target.serverEpoch,
            revision: target.catalogRevision,
            entries: [entry],
            hasMore: false,
            refreshedAtEpochMilliseconds: 1
        ))

        XCTAssertTrue(WatchRelayController.acceptsVoiceDestination(
            intent: .codexConversation,
            codexTaskIdentity: nil,
            codexConversationTarget: target,
            currentTask: nil,
            catalog: catalog,
            nowEpochMilliseconds: 1_000
        ))
        XCTAssertFalse(WatchRelayController.acceptsVoiceDestination(
            intent: .codexConversation,
            codexTaskIdentity: nil,
            codexConversationTarget: target,
            currentTask: nil,
            catalog: catalog,
            nowEpochMilliseconds: 2_000
        ))
        XCTAssertFalse(WatchRelayController.acceptsVoiceDestination(
            intent: .codexConversation,
            codexTaskIdentity: nil,
            codexConversationTarget: nil,
            currentTask: nil,
            catalog: catalog,
            nowEpochMilliseconds: 1_000
        ))

        let renewal = try XCTUnwrap(WatchCodexConversationTarget(
            leaseID: UUID(), kind: .existing, serverEpoch: target.serverEpoch,
            catalogRevision: 5, entryRevision: 10, threadID: threadID,
            displayTitle: target.displayTitle, workspaceID: target.workspaceID,
            workspaceLabel: target.workspaceLabel, expiresAtEpochMilliseconds: 3_000
        ))
        let renewedEntry = try XCTUnwrap(WatchCodexConversationEntry(
            threadID: threadID, title: renewal.displayTitle, workspaceLabel: renewal.workspaceLabel,
            state: .idle, updatedAtEpochMilliseconds: 10, canAcceptInput: true,
            entryRevision: 10, target: renewal
        ))
        let renewedCatalog = try XCTUnwrap(WatchCodexConversationCatalog(
            serverEpoch: target.serverEpoch, revision: 5, entries: [renewedEntry],
            hasMore: false, refreshedAtEpochMilliseconds: 10
        ))
        XCTAssertFalse(WatchRelayController.acceptsVoiceDestination(
            intent: .codexConversation, codexTaskIdentity: nil, codexConversationTarget: target,
            currentTask: nil, catalog: renewedCatalog, nowEpochMilliseconds: 1_000
        ), "A new recording cannot use an old capability")
        XCTAssertTrue(WatchRelayController.acceptsVoiceDestination(
            intent: .codexConversation, codexTaskIdentity: nil, codexConversationTarget: target,
            currentTask: nil, catalog: renewedCatalog, continuingAcceptedRecording: true,
            nowEpochMilliseconds: 1_000
        ), "A Mac-accepted start must survive a same-task catalog renewal before its reply")
        XCTAssertFalse(WatchRelayController.acceptsVoiceDestination(
            intent: .codexConversation, codexTaskIdentity: nil, codexConversationTarget: target,
            currentTask: nil, catalog: renewedCatalog, continuingAcceptedRecording: true,
            nowEpochMilliseconds: 2_000
        ), "A renewal does not extend the original recording capability's lifetime")
    }

    func testRelayClearsHeldInteractionsAsSoonAsProfileBecomesUnready() {
        XCTAssertTrue(WatchRelayController.shouldClearInteractions(
            wasReady: true,
            isReady: false
        ))
        XCTAssertFalse(WatchRelayController.shouldClearInteractions(
            wasReady: false,
            isReady: false
        ))
        XCTAssertFalse(WatchRelayController.shouldClearInteractions(
            wasReady: false,
            isReady: true
        ))
    }

    func testProfileSyncRouteSelectsExactlyOneTransport() {
        XCTAssertEqual(
            WatchRelayController.profileSyncRoute(
                localChannelAvailable: true,
                localAcceptedRevision: 6,
                internetProvisioned: true,
                internetAcceptedRevision: nil,
                failedInternetRevision: nil,
                desiredRevision: 7,
                internetRequestInFlight: false
            ),
            .local
        )
        XCTAssertEqual(
            WatchRelayController.profileSyncRoute(
                localChannelAvailable: true,
                localAcceptedRevision: 7,
                internetProvisioned: true,
                internetAcceptedRevision: nil,
                failedInternetRevision: nil,
                desiredRevision: 7,
                internetRequestInFlight: false
            ),
            .internetVerification
        )
        XCTAssertEqual(
            WatchRelayController.profileSyncRoute(
                localChannelAvailable: false,
                localAcceptedRevision: nil,
                internetProvisioned: true,
                internetAcceptedRevision: nil,
                failedInternetRevision: nil,
                desiredRevision: 7,
                internetRequestInFlight: false
            ),
            .internetUpdate
        )
        XCTAssertEqual(
            WatchRelayController.profileSyncRoute(
                localChannelAvailable: false,
                localAcceptedRevision: nil,
                internetProvisioned: true,
                internetAcceptedRevision: nil,
                failedInternetRevision: nil,
                desiredRevision: 7,
                internetRequestInFlight: true
            ),
            .none
        )
        XCTAssertEqual(
            WatchRelayController.profileSyncRoute(
                localChannelAvailable: false,
                localAcceptedRevision: nil,
                internetProvisioned: true,
                internetAcceptedRevision: nil,
                failedInternetRevision: 7,
                desiredRevision: 7,
                internetRequestInFlight: false
            ),
            .none
        )
    }

    func testInternetProfileReadyRequiresAcceptedMatchingRevision() {
        let operationID = UUID()
        let expectedStatus = makeInternetStatus(profileRevision: 7)
        XCTAssertEqual(
            WatchRelayController.acceptedInternetProfileRevision(
                from: WristInternetRelayResult(
                    operationID: operationID,
                    accepted: true,
                    status: expectedStatus
                ),
                expectedRevision: 7
            ),
            7
        )
        XCTAssertNil(WatchRelayController.acceptedInternetProfileRevision(
            from: WristInternetRelayResult(
                operationID: operationID,
                accepted: false,
                status: expectedStatus
            ),
            expectedRevision: 7
        ))
        XCTAssertNil(WatchRelayController.acceptedInternetProfileRevision(
            from: WristInternetRelayResult(
                operationID: operationID,
                accepted: true,
                status: makeInternetStatus(profileRevision: 6)
            ),
            expectedRevision: 7
        ))
        XCTAssertNil(WatchRelayController.acceptedInternetProfileRevision(
            from: WristInternetRelayResult(
                operationID: operationID,
                accepted: true,
                status: nil
            ),
            expectedRevision: 7
        ))
    }

    func testInternetVoiceBusyRetryUsesOnlyBoundedExplicitReason() {
        XCTAssertEqual(
            WatchRelayController.profileBusyRetryDelayMilliseconds(
                reason: .voiceActive,
                failureCount: 0
            ),
            WatchProfileBusyRetryPolicy.retryDelayMilliseconds
        )
        XCTAssertNil(WatchRelayController.profileBusyRetryDelayMilliseconds(
            reason: nil,
            failureCount: 0
        ))
        XCTAssertEqual(
            WatchRelayController.profileBusyRetryDelayMilliseconds(
                reason: .voiceActive,
                failureCount: WatchProfileBusyRetryPolicy.fastAttemptCount
            ),
            WatchProfileBusyRetryPolicy.sustainedRetryDelayMilliseconds
        )
        XCTAssertNil(WatchRelayController.profileBusyRetryDelayMilliseconds(
            reason: .voiceActive,
            failureCount: WatchProfileBusyRetryPolicy.maximumAttemptCount
        ))
        XCTAssertTrue(WatchRelayController.busyResultMatchesCurrentProfile(
            expectedRevision: 7,
            currentRevision: 7
        ))
        XCTAssertFalse(WatchRelayController.busyResultMatchesCurrentProfile(
            expectedRevision: 7,
            currentRevision: 8
        ))
    }

    func testIndependentTitlesUseShortcutAndCustomApplicationNames() throws {
        let store = makeStore()
        store.setAction(.customShortcut, for: .menu, trigger: .singleClick, shortcut: WatchShortcutKeyOption.returnKey.shortcut)
        store.setShortcut(
            WatchShortcutWire(
                keyCode: 1,
                modifierFlagsRawValue: WatchShortcutModifier.command.rawValue,
                keyLabel: "S"
            ),
            for: .menu,
            trigger: .singleClick
        )
        XCTAssertEqual(store.title(for: .menu, applicationTitles: [:]), "⌘S")

        let profileID = UUID().uuidString
        store.setAction(
            .openCustomApplication,
            for: .tv,
            trigger: .singleClick,
            applicationProfileID: profileID
        )
        XCTAssertEqual(
            store.title(for: .tv, applicationTitles: [profileID: "Example App"]),
            "Example App"
        )
    }

    func testOnlyFullySpecifiedCustomBindingsCommitOneRevision() {
        let store = makeStore()
        let original = store.profile
        store.reset()
        store.setAction(.customShortcut, for: .power, trigger: .singleClick)
        store.setAction(.openCustomApplication, for: .power, trigger: .singleClick)
        store.setAction(.openCustomApplication, for: .power, trigger: .singleClick, applicationProfileID: "invalid")
        XCTAssertEqual(store.profile, original)

        let id = UUID().uuidString
        for value in [id, id.lowercased()] {
            store.setAction(.openCustomApplication, for: .power, trigger: .singleClick, applicationProfileID: value)
        }
        XCTAssertEqual(store.revision, original.revision + 1)
        XCTAssertEqual(store.binding(for: .power, trigger: .singleClick).applicationProfileID, id)
        let shortcut = WatchShortcutWire(keyCode: 48, modifierFlagsRawValue: 1 << 20, keyLabel: "Tab")
        store.setAction(.customShortcut, for: .power, trigger: .singleClick, shortcut: shortcut)
        XCTAssertEqual(store.revision, original.revision + 2)
        XCTAssertEqual(store.binding(for: .power, trigger: .singleClick).shortcut, shortcut)
        XCTAssertNil(store.binding(for: .power, trigger: .singleClick).applicationProfileID)
    }

    func testButtonTitleFallsBackToTheFirstUsableGestureAcrossRoutes() {
        let store = makeStore()
        store.setAction(.disabled, for: .power, trigger: .singleClick)
        XCTAssertEqual(store.title(for: .power, applicationTitles: [:]), "未设置")
        store.setAction(.arrowLeft, for: .power, trigger: .longPress)
        XCTAssertEqual(store.title(for: .power, applicationTitles: [:]), "长按 · 左箭头")
        store.setAction(.arrowRight, for: .power, trigger: .doubleClick)
        XCTAssertEqual(store.title(for: .power, applicationTitles: [:]), "双击 · 右箭头")
        store.setAction(.arrowDown, for: .power, trigger: .singleClick)
        XCTAssertEqual(store.title(for: .power, applicationTitles: [:]), "下箭头")
    }

    func testFavoritesAndFeedbackPersistAndResetIndependentlyOfButtonMappings() throws {
        let domain = "WristRemote.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let settings = WatchLayoutSettings(defaults: defaults)
        let store = WatchActionProfileStore(defaults: defaults)
        let baseline = store.profile
        XCTAssertTrue(store.phoneFeedbackEnabled)
        store.phoneFeedbackEnabled = false
        settings.setFavorite(.home, at: 0)
        settings.setFavorite(.menu, at: 20)
        let swapped: [WatchRemoteCommand] = [.home, .back, .volumeUp, .volumeDown]
        XCTAssertEqual(WatchLayoutSettings(defaults: defaults).favorites, swapped)
        XCTAssertFalse(WatchActionProfileStore(defaults: defaults).phoneFeedbackEnabled)
        XCTAssertEqual(store.profile, baseline)

        store.setAction(.commandPaste, for: .home, trigger: .doubleClick)
        let edited = store.profile
        settings.reset()
        XCTAssertEqual(WatchLayoutSettings(defaults: defaults).favorites, WatchRemoteCommand.defaultFavorites)
        XCTAssertEqual(store.profile, edited)
        settings.setFavorite(.home, at: 0)
        store.reset()
        let restored = WatchActionProfileStore(defaults: defaults)
        XCTAssertEqual(restored.profile.bindings, baseline.bindings)
        XCTAssertEqual(restored.revision, edited.revision + 1)
        XCTAssertFalse(restored.phoneFeedbackEnabled)
        XCTAssertEqual(WatchLayoutSettings(defaults: defaults).favorites, swapped)
    }

    #if DEBUG
    func testRetryResendsOnlyProfileAndNeverMarksRejectedButtonsReady() {
        let store = makeStore()
        let connection = WristBridgeConnection(networkingEnabled: false)
        XCTAssertFalse(connection.retryProfileSync(store.profile))
        connection.installRemoteFixture(revision: store.revision, rejectNextProfile: true)
        let old = store.revision
        store.setAction(.arrowDown, for: .power, trigger: .longPress)
        XCTAssertTrue(connection.syncWatchActionProfile(store.profile))
        XCTAssertFalse(connection.isPhoneRemoteReady(revision: store.revision))
        XCTAssertFalse(connection.isPhoneRemoteReady(revision: old))
        XCTAssertTrue(connection.canRetryProfileSync)
        XCTAssertTrue(connection.retryProfileSync(store.profile))
        XCTAssertTrue(connection.isPhoneRemoteReady(revision: store.revision))
        XCTAssertNil(connection.watchActionProfileError)
        XCTAssertFalse(connection.canRetryProfileSync)
        XCTAssertFalse(connection.retryProfileSync(store.profile))
    }
    #endif

    func testMissingAppsPointToTheExactButtonAndGestureUntilReassigned() {
        let store = makeStore()
        let id = UUID().uuidString
        store.setAction(.openCustomApplication, for: .menu, trigger: .doubleClick, applicationProfileID: id)
        XCTAssertNil(store.firstUnavailableApp(in: [id: "Slides"]))
        let missing = store.firstUnavailableApp(in: [:])
        XCTAssertEqual(missing?.command, .menu)
        XCTAssertEqual(missing?.trigger, .doubleClick)
        store.setAction(.disabled, for: .menu, trigger: .doubleClick)
        XCTAssertNil(store.firstUnavailableApp(in: [:]))
    }

    private func makeStore() -> WatchActionProfileStore {
        let suiteName = "WristRemote.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return WatchActionProfileStore(defaults: defaults)
    }

    private func makeInternetStatus(profileRevision: Int?) -> WristInternetRelayStatus {
        WristInternetRelayStatus(
            macName: "Example Mac",
            profileRevision: profileRevision,
            buttonTitles: [:],
            buttonTriggers: [:],
            voiceOwner: .none,
            codexTask: nil,
            codexTaskStateRevision: 0,
            voiceOutcome: nil,
            speechLocaleIdentifier: "zh-CN"
        )
    }
}
#endif
