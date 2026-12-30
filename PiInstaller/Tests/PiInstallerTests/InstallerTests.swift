import NIOCore
import NIOEmbedded
import NIOSSH
import XCTest
@testable import PiInstaller

final class InstallerTests: XCTestCase {
    func testAddresses() throws {
        XCTAssertEqual(try PiInstaller(host: " Pi.local ", username: "pi").host, "pi.local")
        for host in ["", "http://host", "example.com:22", "pi/abc", "-abc", "pi local"] {
            XCTAssertThrowsError(try PiInstaller(host: host, username: "pi"))
        }
        XCTAssertThrowsError(try PiInstaller(host: "pi.local", username: ""))
    }
}

extension InstallerTests {
    /// SwiftNIO SSH passes the exit status on before output that arrived together with it.
    func testExitStatusDoesNotOvertakeTheLastOutput() async throws {
        let (stream, events) = Stream.makeStream()
        let channel = EmbeddedChannel(handler: InstallerOutput(events: events, command: "install"))
        channel.pipeline.fireUserInboundEventTriggered(SSHChannelRequestEvent.ExitStatus(exitStatus: 0))
        try channel.writeInbound(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(string: "TOKEN abc\n"))))
        _ = try channel.finish()
        var received: [String] = []
        for try await packet in stream {
            switch packet {
            case .line(let line, _): received.append(line)
            case .exit(let status): received.append("exit \(status)")
            case .key: XCTFail("Unexpected key")
            }
        }
        XCTAssertEqual(received, ["TOKEN abc", "exit 0"])
    }

    func testBundle() throws {
        let payload = try Payload()
        XCTAssertGreaterThan(payload.size, 1024 * 1024)
        XCTAssertLessThan(payload.command.utf8.count, 100000)
        XCTAssertFalse(payload.command.contains("__MANIFEST__"))
    }

    /// Opt in only with the disposable ARM64 SSH fixture. No connections in normal unit tests.
    @MainActor
    func testDisposableSSHServer() async throws {
        guard let password = ProcessInfo.processInfo.environment["DWS_FIXTURE_PASSWORD"] else {
            throw XCTSkip("No disposable SSH container")
        }
        let installer = try PiInstaller(host: "127.0.0.1", username: "tester", port: 24978)
        let key = try await installer.fingerprint()
        XCTAssertTrue(key.hasPrefix("SHA256:"))
        let script = try String(contentsOf: PiInstaller.resource("install.py"), encoding: .utf8)
            .replacingOccurrences(of: "/proc/device-tree/model", with: "/tmp/fixture-model")
        let fixture = try Payload(installerScript: script)
        do {
            _ = try await installer.run(password: password, expected: "wrong", payload: fixture, progress: { _ in })
            XCTFail("Untrusted key accepted")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("key changed"))
        }
        func install() async throws -> String {
            try await installer.run(password: password, expected: key, payload: fixture) {
                if case .stage(let text) = $0 { print(text) }
            }
        }
        let token = try await install()
        XCTAssertEqual(token.count, 64)
        let updated = try await install()
        XCTAssertTrue(updated == token)
    }
}
