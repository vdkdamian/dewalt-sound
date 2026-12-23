import Foundation
import XCTest
@testable import PiInstaller

final class ServerReleaseTests: XCTestCase {
    let metadata = """
    {"tag_name":"v1.2.3","draft":false,"prerelease":false,"assets":[
      {"name":"server-arm64.gz","size":3,
       "digest":"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
       "browser_download_url":"https://github.com/vdkdamian/dewalt-sound-server/releases/download/v1.2.3/server-arm64.gz"}
    ]}
    """

    func testVerifiedDownloadAndTampering() throws {
        let release = try ServerRelease(metadata: Data(metadata.utf8))
        XCTAssertEqual(release.version, "v1.2.3")
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        try Data("abc".utf8).write(to: path)
        try release.verify(path)
        try Data("abd".utf8).write(to: path)
        XCTAssertThrowsError(try release.verify(path))
    }

    func testAcceptsTagWithoutPrefix() throws {
        let data = Data(metadata.replacingOccurrences(of: "v1.2.3", with: "1.2.3").utf8)
        XCTAssertEqual(try ServerRelease(metadata: data).version, "1.2.3")
    }

    func testRejectsUnexpectedOriginsVersionsAndDigests() {
        for (old, new) in [("github.com", "example.org"), ("v1.2.3", "dev"), ("sha256:", "md5:"),
                           ("false", "true"), ("server-arm64.gz", "install.py")] {
            let data = Data(metadata.replacingOccurrences(of: old, with: new).utf8)
            XCTAssertThrowsError(try ServerRelease(metadata: data))
        }
    }
}
