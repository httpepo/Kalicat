public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    private let major: Int
    private let minor: Int
    private let patch: Int

    public init?(_ text: String) {
        guard
            let parts = text.wholeMatch(of: /v?([0-9]+)\.([0-9]+)\.([0-9]+)/)?.output,
            let major = Int(parts.1), let minor = Int(parts.2), let patch = Int(parts.3)
        else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public var description: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (one: AppVersion, other: AppVersion) -> Bool {
        (one.major, one.minor, one.patch) < (other.major, other.minor, other.patch)
    }
}
