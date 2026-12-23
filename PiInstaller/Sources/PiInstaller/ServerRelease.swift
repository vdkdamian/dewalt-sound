import Foundation
import Crypto

/// Only the compressed ARM64 executable comes from GitHub. The privileged
/// installer, service definitions and SSH checks stay in the signed app.
public struct ServerRelease: Sendable {
    public let version: String
    let asset: URL
    let size: Int
    let checksum: String

    private struct Release: Decodable {
        let tag_name: String
        let draft, prerelease: Bool
        let assets: [Asset]
    }

    private struct Asset: Decodable {
        let name: String
        let size: Int
        let digest: String?
        let browser_download_url: String
    }

    init(metadata: Data) throws {
        let release = try JSONDecoder().decode(Release.self, from: metadata)
        let tag = release.tag_name
        guard !release.draft, !release.prerelease,
              tag.wholeMatch(of: /v?[0-9]+\.[0-9]+\.[0-9]+/) != nil,
              let file = release.assets.first(where: { $0.name == "server-arm64.gz" }),
              (1...67_108_864).contains(file.size),
              let digest = file.digest, digest.wholeMatch(of: /sha256:[a-f0-9]{64}/) != nil,
              file.browser_download_url == "https://github.com/vdkdamian/dewalt-sound-server/releases/download/\(tag)/server-arm64.gz",
              let url = URL(string: file.browser_download_url) else {
            throw PiFailure("No compatible, verifiable Raspberry Pi package in this release.")
        }
        version = tag
        asset = url
        size = file.size
        checksum = String(digest.dropFirst(7))
    }

    public static func latest() async throws -> Self {
        let url = URL(string: "https://api.github.com/repos/vdkdamian/dewalt-sound-server/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url else {
            throw PiFailure("No published server update available. You can use the bundled version.")
        }
        return try Self(metadata: data)
    }

    func verify(_ file: URL) throws {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard data.count == size,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == checksum else {
            throw PiFailure("Server download failed verification. Nothing was installed.")
        }
    }

    func download() async throws -> URL {
        let (file, response) = try await URLSession.shared.download(from: asset)
        do {
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.scheme == "https",
                  ["github.com", "release-assets.githubusercontent.com"].contains(http.url?.host ?? "") else {
                throw PiFailure("Could not download the GitHub release.")
            }
            try verify(file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }
}
