import Foundation
import Crypto

public struct PiFailure: LocalizedError, Sendable {
    public let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

public enum InstallationEvent: Sendable {
    case stage(String)
    case upload(Double)
}

public struct PiInstaller: Sendable {
    public let host: String
    public let username: String
    let port: Int

    public init(host: String, username: String, port: Int = 22) throws {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, host.count <= 253, !host.hasPrefix("-"),
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || [45,46].contains($0) }),
              !username.isEmpty, username.count <= 64,
              username.allSatisfy({ $0.isLetter || $0.isNumber || "_-".contains($0) }) else {
            throw PiFailure("Enter the Pi hostname or IPv4 address and the username from Raspberry Pi Imager.")
        }
        self.host = host
        self.username = username
        self.port = port
    }

    static func resource(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "ServerPayload") else {
            throw PiFailure("The Pi installer payload is missing. Rebuild the app with the ARM64 server package.")
        }
        return url
    }
}
