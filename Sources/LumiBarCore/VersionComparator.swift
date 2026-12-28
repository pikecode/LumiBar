import Foundation

/// Semantic version comparison and GitHub Release URL allowlist validation.
public enum VersionComparator {
    private static let allowedHosts: Set<String> = [
        "api.github.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    ]

    public static func parse(_ raw: String) -> (major: Int, minor: Int, patch: Int)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutPrefix = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let corePart = withoutPrefix.split(separator: "-", maxSplits: 1).first.map(String.init) ?? withoutPrefix
        let components = corePart.split(separator: ".").compactMap { Int($0) }
        guard components.count >= 2 && components.count <= 3 else { return nil }
        let major = components[0]
        let minor = components[1]
        let patch = components.count == 3 ? components[2] : 0
        guard major >= 0, minor >= 0, patch >= 0 else { return nil }
        return (major, minor, patch)
    }

    public static func isNewerVersion(remote: String, current: String) -> Bool {
        guard let r = parse(remote), let c = parse(current) else { return false }
        if r.major != c.major { return r.major > c.major }
        if r.minor != c.minor { return r.minor > c.minor }
        return r.patch > c.patch
    }

    /// Ensures update URLs strictly use HTTPS and belong to trusted GitHub hosts.
    public static func isAllowedReleaseURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              allowedHosts.contains(host) else {
            return false
        }
        return true
    }
}
