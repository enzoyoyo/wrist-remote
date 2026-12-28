import Foundation
import Network

enum WristPrivateNetworkHostValidator {
    static func normalizedHost(
        _ rawHost: String,
        allowMagicDNS: Bool = true
    ) -> String? {
        var candidate = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while candidate.hasSuffix(".") { candidate.removeLast() }
        guard !candidate.isEmpty,
              candidate.utf8.count <= 253, !candidate.utf8.contains(0),
              !candidate.contains(where: { $0.isWhitespace }),
              !candidate.contains("://"),
              !candidate.contains("/"),
              !candidate.contains("@"),
              !candidate.contains("%")
        else { return nil }

        if let address = IPv4Address(candidate) {
            return isTailscaleIPv4([UInt8](address.rawValue)) ? candidate : nil
        }
        if let address = IPv6Address(candidate) {
            return isTailscaleIPv6([UInt8](address.rawValue)) ? candidate : nil
        }
        guard allowMagicDNS,
              candidate.hasSuffix(".ts.net"),
              isValidDNSName(candidate)
        else {
            return nil
        }
        // A full MagicDNS name contains at least a machine label, a tailnet
        // label, and the fixed `ts.net` suffix. Requiring the FQDN avoids
        // ambiguous public DNS and can trigger Tailscale VPN On Demand.
        guard candidate.split(separator: ".", omittingEmptySubsequences: false).count >= 4 else {
            return nil
        }
        return candidate
    }

    static func isTailscaleIPv4(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 4 else { return false }
        return bytes[0] == 100 && (64 ... 127).contains(bytes[1])
    }

    static func isTailscaleIPv6(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 16 else { return false }
        return bytes[0] == 0xfd
            && bytes[1] == 0x7a
            && bytes[2] == 0x11
            && bytes[3] == 0x5c
            && bytes[4] == 0xa1
            && bytes[5] == 0xe0
    }

    private static func isValidDNSName(_ host: String) -> Bool {
        host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            guard !label.isEmpty,
                  label.utf8.count <= 63,
                  label.first != "-",
                  label.last != "-"
            else { return false }
            return label.utf8.allSatisfy {
                ($0 >= 97 && $0 <= 122)
                    || ($0 >= 48 && $0 <= 57)
                    || $0 == 45
            }
        }
    }
}
