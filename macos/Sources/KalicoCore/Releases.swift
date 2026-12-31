import Foundation

public struct Releases: Sendable {
    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
        }

        let tagName: String
        let assets: [Asset]
    }

    public static let gitHub = Releases(api: "https://api.github.com", site: "https://github.com")
    private static let checkTimeout: TimeInterval = 15

    let page: String
    private let latestRelease: String
    private let downloads: String

    public init(api: String, site: String) {
        page = "\(site)/httpepo/Kalicat/releases"
        latestRelease = "\(api)/repos/httpepo/Kalicat/releases/latest"
        downloads = "\(page)/download"
    }

    func latest() async throws(UpdateError) -> AppVersion? {
        do {
            let request = try URLRequest(url: Self.url(latestRelease), timeoutInterval: Self.checkTimeout)
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = Self.status(response)
            guard status != 404 else { return nil }
            guard status == 200 else { throw UpdateError(.check, "HTTP \(status)") }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let release = try decoder.decode(Release.self, from: data)
            guard
                let version = AppVersion(release.tagName), release.tagName == Self.tag(version),
                release.assets.contains(where: { $0.name == Self.imageName(version) })
            else { return nil }
            return version
        } catch let error as UpdateError {
            throw error
        } catch {
            throw UpdateError(.check, error.localizedDescription)
        }
    }

    func download(
        _ version: AppVersion,
        to image: URL,
        progress: AsyncStream<Double>.Continuation,
    ) async -> Result<Void, UpdateError> {
        defer { progress.finish() }
        do {
            let address = try Self.url("\(downloads)/\(Self.tag(version))/\(Self.imageName(version))")
            let (file, response) = try await URLSession.shared.download(
                from: address, delegate: DownloadProgress(progress),
            )
            defer { try? FileManager.default.removeItem(at: file) }
            let status = Self.status(response)
            guard status == 200 else { return .failure(UpdateError(.download, "HTTP \(status)")) }
            return try .success(FileManager.default.moveItem(at: file, to: image))
        } catch {
            return .failure(UpdateError(.download, error.localizedDescription))
        }
    }

    private static func tag(_ version: AppVersion) -> String {
        "v\(version)"
    }

    private static func imageName(_ version: AppVersion) -> String {
        "Kalicat-\(version).dmg"
    }

    private static func url(_ address: String) throws(URLError) -> URL {
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        return url
    }

    private static func status(_ response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }
}

private final class DownloadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let fractions: AsyncStream<Double>.Continuation
    private var observation: NSKeyValueObservation?

    init(_ fractions: AsyncStream<Double>.Continuation) {
        self.fractions = fractions
    }

    func urlSession(_: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [fractions] progress, _ in
            fractions.yield(progress.fractionCompleted)
        }
    }
}
