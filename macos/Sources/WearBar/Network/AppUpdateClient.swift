import Foundation

public struct AppVersion: Comparable, Hashable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public init?(_ raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }

        // Strip build metadata (+...)
        if let plusIndex = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIndex])
        }

        let coreString: String
        let prereleaseParts: [String]
        if let dashIndex = trimmed.firstIndex(of: "-") {
            coreString = String(trimmed[..<dashIndex])
            let preRaw = String(trimmed[trimmed.index(after: dashIndex)...])
            let split = preRaw.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !split.isEmpty, split.allSatisfy({ !$0.isEmpty }) else { return nil }
            prereleaseParts = split
        } else {
            coreString = trimmed
            prereleaseParts = []
        }

        let coreParts = coreString.split(separator: ".", omittingEmptySubsequences: false)
        guard coreParts.count == 3,
              let major = Int(coreParts[0]), major >= 0,
              let minor = Int(coreParts[1]), minor >= 0,
              let patch = Int(coreParts[2]), patch >= 0,
              coreParts.allSatisfy({ part in part.allSatisfy(\.isNumber) }) else {
            return nil
        }

        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prereleaseParts
    }

    public var normalizedString: String {
        let base = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty {
            return base
        }
        return "\(base)-\(prerelease.joined(separator: "."))"
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        // Stable release has higher precedence than prerelease.
        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }

        let count = min(lhs.prerelease.count, rhs.prerelease.count)
        for index in 0..<count {
            let lPart = lhs.prerelease[index]
            let rPart = rhs.prerelease[index]
            if lPart == rPart { continue }

            let lNum = lPart.allSatisfy(\.isNumber) ? Int(lPart) : nil
            let rNum = rPart.allSatisfy(\.isNumber) ? Int(rPart) : nil

            switch (lNum, rNum) {
            case let (ln?, rn?):
                return ln < rn
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return lPart < rPart
            }
        }

        return lhs.prerelease.count < rhs.prerelease.count
    }
}

public struct AppReleaseInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let title: String
    public let notes: String
    public let htmlURL: URL
    public let dmgDownloadURL: URL?
    public let zipDownloadURL: URL?
    public let publishedAt: Date?

    public init(
        version: String,
        tagName: String,
        title: String,
        notes: String,
        htmlURL: URL,
        dmgDownloadURL: URL? = nil,
        zipDownloadURL: URL? = nil,
        publishedAt: Date? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.notes = notes
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.zipDownloadURL = zipDownloadURL
        self.publishedAt = publishedAt
    }

    public var preferredDownloadURL: URL {
        dmgDownloadURL ?? zipDownloadURL ?? htmlURL
    }
}

public enum AppUpdateError: LocalizedError, Equatable {
    case rateLimited
    case httpStatus(Int)
    case invalidResponse
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .rateLimited:
            return "GitHub API 请求频率受限，请稍后再试"
        case .httpStatus(let code):
            return "检查更新失败 (HTTP \(code))"
        case .invalidResponse:
            return "无法解析 GitHub Release 响应数据"
        case .network(let message):
            return "检查更新网络错误：\(message)"
        }
    }
}

public enum AppUpdateClient {
    public static let repositoryOwner = "Junpgle"
    public static let repositoryName = "WearBar"
    public static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/Junpgle/WearBar/releases/latest")!
    public static let releasesPageURL = URL(string: "https://github.com/Junpgle/WearBar/releases")!

    public typealias DataFetcher = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        let tagName: String
        let name: String?
        let body: String?
        let htmlURL: String
        let publishedAt: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case publishedAt = "published_at"
            case draft
            case prerelease
            case assets
        }
    }

    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        if let raw = bundle.infoDictionary?["CFBundleShortVersionString"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "0.0.0"
    }

    public static func currentAppBuild(bundle: Bundle = .main) -> String? {
        guard let raw = bundle.infoDictionary?["CFBundleVersion"] as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func parseRelease(data: Data) throws -> AppReleaseInfo {
        let payload: GitHubReleasePayload
        do {
            payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        } catch {
            throw AppUpdateError.invalidResponse
        }

        let tagName = payload.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tagName.isEmpty,
              let htmlURL = URL(string: payload.htmlURL) else {
            throw AppUpdateError.invalidResponse
        }

        let strippedVersion: String
        if let parsed = AppVersion(tagName) {
            strippedVersion = parsed.normalizedString
        } else if tagName.hasPrefix("v") || tagName.hasPrefix("V") {
            strippedVersion = String(tagName.dropFirst())
        } else {
            strippedVersion = tagName
        }

        let trimmedTitle = payload.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = trimmedTitle.isEmpty ? tagName : trimmedTitle
        let notes = payload.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let assets = payload.assets ?? []
        let dmgURL = selectAssetURL(from: assets, suffix: ".dmg")
        let zipURL = selectAssetURL(from: assets, suffix: ".zip")

        let publishedDate = payload.publishedAt.flatMap(parseISO8601Date)

        return AppReleaseInfo(
            version: strippedVersion,
            tagName: tagName,
            title: title,
            notes: notes,
            htmlURL: htmlURL,
            dmgDownloadURL: dmgURL,
            zipDownloadURL: zipURL,
            publishedAt: publishedDate
        )
    }

    public static func fetchLatestRelease(
        currentVersion: String = currentAppVersion(),
        fetcher: DataFetcher? = nil
    ) async throws -> AppReleaseInfo? {
        var request = URLRequest(url: latestReleaseAPIURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("WearBar/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            if let fetcher {
                (data, response) = try await fetcher(request)
            } else {
                (data, response) = try await URLSession.shared.data(for: request)
            }
        } catch {
            throw AppUpdateError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse
        }

        switch http.statusCode {
        case 200..<300:
            return try parseRelease(data: data)
        case 404:
            return nil
        case 403, 429:
            throw AppUpdateError.rateLimited
        default:
            throw AppUpdateError.httpStatus(http.statusCode)
        }
    }

    private static func selectAssetURL(
        from assets: [GitHubReleasePayload.Asset],
        suffix: String
    ) -> URL? {
        let lowerSuffix = suffix.lowercased()
        let matches = assets.filter { $0.name.lowercased().hasSuffix(lowerSuffix) }
        guard !matches.isEmpty else { return nil }
        let preferred = matches.first { $0.name.lowercased().contains("arm64") } ?? matches[0]
        return URL(string: preferred.browserDownloadURL)
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractionalFormatter.date(from: raw) {
            return date
        }
        let standardFormatter = ISO8601DateFormatter()
        standardFormatter.formatOptions = [.withInternetDateTime]
        return standardFormatter.date(from: raw)
    }
}
