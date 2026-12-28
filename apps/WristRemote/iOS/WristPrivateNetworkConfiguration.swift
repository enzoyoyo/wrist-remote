import Foundation
import Network

struct WristPrivateNetworkConfiguration: Codable, Equatable, Sendable {
    static let port: UInt16 = 60_927
    static let disabled = WristPrivateNetworkConfiguration(isEnabled: false, host: "")

    let isEnabled: Bool
    let host: String

    private init(isEnabled: Bool, host: String) {
        self.isEnabled = isEnabled
        self.host = host
    }

    static func validated(
        isEnabled: Bool,
        host rawHost: String,
        privateOnly: Bool = WristInternetRelayConfiguration.isPrivateOnlyBuild
    ) -> Result<WristPrivateNetworkConfiguration, WristPrivateNetworkConfigurationError> {
        let trimmed = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return isEnabled ? .failure(.hostRequired) : .success(.disabled)
        }
        guard let host = WristPrivateNetworkHostValidator.normalizedHost(
            trimmed,
            allowMagicDNS: !privateOnly
        ) else {
            if !isEnabled { return .success(.disabled) }
            return .failure(.invalidHost)
        }
        return .success(WristPrivateNetworkConfiguration(
            isEnabled: isEnabled,
            host: host
        ))
    }

    var endpoint: NWEndpoint? {
        guard isEnabled,
              let port = NWEndpoint.Port(rawValue: Self.port)
        else { return nil }
        return .hostPort(host: NWEndpoint.Host(host), port: port)
    }
}

enum WristPrivateNetworkConfigurationError: LocalizedError, Equatable {
    case hostRequired
    case invalidHost
    case storageFailed

    var errorDescription: String? {
        switch self {
        case .hostRequired:
            return "请输入 Mac 的 Tailscale 专用 IP。"
        case .invalidHost:
            return "私有版本只接受 Tailscale 专用 IP，不接受公网地址、端口、URL 或 DNS 名称。"
        case .storageFailed:
            return "无法把私有网络设置安全保存到本机钥匙串。"
        }
    }
}

enum WristPrivateNetworkConfigurationStore {
    private static let account = "private-network-configuration-v1"
    private static var service: String {
        "\(Bundle.main.bundleIdentifier ?? "dev.wristremote.ios").private-network"
    }

    static func load() -> WristPrivateNetworkConfiguration {
        guard let stored = WristInternetRelayKeychain.load(
            WristPrivateNetworkConfiguration.self,
            account: account,
            service: service
        ) else { return .disabled }
        return (try? stored.revalidated().get()) ?? .disabled
    }

    @discardableResult
    static func save(_ configuration: WristPrivateNetworkConfiguration) -> Bool {
        WristInternetRelayKeychain.save(
            configuration,
            account: account,
            service: service
        )
    }
}

private extension WristPrivateNetworkConfiguration {
    func revalidated() -> Result<Self, WristPrivateNetworkConfigurationError> {
        Self.validated(isEnabled: isEnabled, host: host)
    }
}
