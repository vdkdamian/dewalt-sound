import Foundation
import Crypto
import NIOCore

struct Payload: Sendable {
    let binary: URL
    let size: Int
    let command: String

    init(installerScript: String? = nil, download: URL? = nil, checksum: String? = nil) throws {
        binary = try download ?? PiInstaller.resource("server-arm64.gz")
        size = try binary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0 else { throw PiFailure("The bundled server package is empty.") }
        func text(_ name: String) throws -> String {
            try String(contentsOf: PiInstaller.resource(name), encoding: .utf8)
        }
        let manifest: [String: String] = [
            "size": String(size),
            "checksum": try checksum ?? text("server.sha256").trimmingCharacters(in: .whitespacesAndNewlines),
            "unit": try text("dewalt-sound-server.service"),
            "avahi": try text("dewalt-sound.service")
        ]
        let encoded = try JSONEncoder().encode(manifest).base64EncodedString()
        let script = try (installerScript ?? text("install.py")).replacingOccurrences(of: "__MANIFEST__", with: encoded)
        let quoted = script.replacingOccurrences(of: "'", with: "'\\''")
        // No user input or credentials are interpolated into the command.
        command = """
        if ! command -v sudo >/dev/null || ! test -x /usr/bin/python3; then
          echo 'FAIL Raspberry Pi OS with sudo and Python 3 is required.'; exit 1
        fi
        if sudo -n true 2>/dev/null; then
          exec sudo -n /usr/bin/python3 -I -u -c '\(quoted)'
        else
          echo SUDO
          exec sudo -k -S -p '' /usr/bin/python3 -I -u -c '\(quoted)'
        fi
        """
    }

    func upload(to channel: Channel, progress: @Sendable (InstallationEvent) -> Void) async throws {
        let handle = try FileHandle(forReadingFrom: binary)
        defer { try? handle.close() }
        var sent = 0
        while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            try await PiInstaller.send(ByteBuffer(bytes: chunk), on: channel)
            sent += chunk.count
            progress(.upload(Double(sent) / Double(size)))
        }
        guard sent == size else { throw PiFailure("The server package is incomplete.") }
    }
}
