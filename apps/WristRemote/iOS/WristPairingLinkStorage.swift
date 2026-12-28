import Foundation

extension WristPairingLink {
    private static let storageKey = "WristRemote.pairedMacAddress.v1"

    static func load(defaults: UserDefaults = .standard) -> WristPairingLink? {
        guard let data = defaults.data(forKey: storageKey),
              let target = try? JSONDecoder().decode(Self.self, from: data)
        else { return nil }
        return try? validated(host: target.host, publicKey: target.serverIdentityPublicKey,
                              serverName: target.serverName)
    }

    func save(defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
    }
}

/// A saved numeric address is a one-shot connection hint. It must not suppress
/// Bonjour indefinitely after DHCP or a Wi-Fi change; the identity pin is kept
/// independently by the connection and applies to every discovered endpoint.
struct WristPairingRoutePolicy {
    private(set) var hasTriedAddress = false

    mutating func takeAddressAttempt() -> Bool {
        guard !hasTriedAddress else { return false }
        hasTriedAddress = true
        return true
    }

    mutating func resetForImportedLink() {
        hasTriedAddress = false
    }
}
