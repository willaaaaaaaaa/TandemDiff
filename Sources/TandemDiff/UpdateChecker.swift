import Foundation
import Observation

enum AppMetadata {
    static let bundleIdentifier = "org.margindiff.app"
    static let fallbackVersion = "0.2.0"
    static let fallbackBuild = "2"
}

struct SemanticVersion: Comparable, Equatable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int
    let prereleaseIdentifiers: [String]

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        if let plus = text.firstIndex(of: "+") { text = String(text[..<plus]) }
        guard !text.isEmpty else { return nil }

        let parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreParts = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard coreParts.count == 3,
              let major = Self.parseNonNegativeInt(coreParts[0]),
              let minor = Self.parseNonNegativeInt(coreParts[1]),
              let patch = Self.parseNonNegativeInt(coreParts[2])
        else { return nil }

        var identifiers: [String] = []
        if parts.count == 2 {
            let preParts = parts[1].split(separator: ".", omittingEmptySubsequences: false)
            guard !parts[1].isEmpty, preParts.allSatisfy({ !$0.isEmpty }) else { return nil }
            identifiers = preParts.map(String.init)
        }

        self.major = major
        self.minor = minor
        self.patch = patch
        self.prereleaseIdentifiers = identifiers
    }

    var normalizedString: String {
        let core = "\(major).\(minor).\(patch)"
        return prereleaseIdentifiers.isEmpty ? core : "\(core)-\(prereleaseIdentifiers.joined(separator: "."))"
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if (lhs.major, lhs.minor, lhs.patch) != (rhs.major, rhs.minor, rhs.patch) {
            return (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
        }
        if lhs.prereleaseIdentifiers.isEmpty != rhs.prereleaseIdentifiers.isEmpty {
            return !lhs.prereleaseIdentifiers.isEmpty
        }
        for (left, right) in zip(lhs.prereleaseIdentifiers, rhs.prereleaseIdentifiers) where left != right {
            switch (parseNonNegativeInt(Substring(left)), parseNonNegativeInt(Substring(right))) {
            case let (l?, r?): return l < r
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return left < right
            }
        }
        return lhs.prereleaseIdentifiers.count < rhs.prereleaseIdentifiers.count
    }

    private static func parseNonNegativeInt(_ segment: Substring) -> Int? {
        guard !segment.isEmpty, segment.unicodeScalars.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }) else {
            return nil
        }
        return Int(segment)
    }
}

struct ReleaseInfo: Equatable, Sendable {
    let version: String
    let tagName: String
    let htmlURL: URL
    let publishedAt: Date?
    let notesSummary: String
}

enum UpdateCheckFailure: Equatable, Sendable {
    case rateLimited(Int)
    case httpStatus(Int)
    case invalidReleaseTag(String)
    case transport(String)

    var localizedDescription: String {
        switch self {
        case let .rateLimited(code):
            L("GitHub API rate limit exceeded (HTTP \(code)). Try again later.",
              "GitHub API 请求频率受限（HTTP \(code)），请稍后再试。")
        case let .httpStatus(code):
            L("GitHub Releases returned HTTP \(code).",
              "GitHub Releases 返回 HTTP \(code)。")
        case let .invalidReleaseTag(tag):
            L("Unexpected release tag format: \(tag)",
              "无法识别的发布版本标签：\(tag)")
        case let .transport(detail):
            L("Update check failed: \(detail)",
              "检查更新失败：\(detail)")
        }
    }
}

enum UpdateCheckState: Equatable, Sendable {
    case idle(lastCheckedAt: Date?)
    case checking
    case upToDate(version: String, checkedAt: Date)
    case updateAvailable(ReleaseInfo, checkedAt: Date)
    case failed(UpdateCheckFailure)
}

@MainActor
@Observable
final class UpdatePreferences {
    nonisolated static let autoCheckKey = "autoCheckForUpdates"

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
    }

    var autoCheckForUpdates: Bool {
        get {
            access(keyPath: \.autoCheckForUpdates)
            return store.bool(forKey: Self.autoCheckKey)
        }
        set {
            guard autoCheckForUpdates != newValue else { return }
            withMutation(keyPath: \.autoCheckForUpdates) {
                store.set(newValue, forKey: Self.autoCheckKey)
            }
        }
    }
}

private struct GitHubLatestReleasePayload: Decodable, Sendable {
    let tagName: String
    let htmlURL: String?
    let body: String?
    let publishedAt: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
        case publishedAt = "published_at"
    }
}

@MainActor
@Observable
final class UpdateChecker {
    nonisolated static let repositoryURL = URL(string: "https://github.com/willaaaaaaaaa/TandemDiff")!
    nonisolated static let releasesPageURL = URL(string: "https://github.com/willaaaaaaaaa/TandemDiff/releases")!
    nonisolated static let issuesPageURL = URL(string: "https://github.com/willaaaaaaaaa/TandemDiff/issues")!
    nonisolated static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/willaaaaaaaaa/TandemDiff/releases/latest")!
    nonisolated static let homebrewUpgradeCommand = "brew upgrade --cask willaaaaaaaaa/tap/tandemdiff"
    nonisolated static let autoCheckInterval: TimeInterval = 24 * 60 * 60
    nonisolated static let lastCheckedAtKey = "lastUpdateCheckAt"

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    let currentVersion: String
    let currentBuild: String

    private(set) var state: UpdateCheckState
    private(set) var lastCheckedAt: Date?

    @ObservationIgnored private let userDefaults: UserDefaults?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let transport: Transport
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    init(
        currentVersion: String? = nil,
        currentBuild: String? = nil,
        userDefaults: UserDefaults? = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        transport: Transport? = nil
    ) {
        let resolvedBundleInfo = Self.resolveAppBundleVersionInfo()
        self.currentVersion = Self.nonEmpty(currentVersion) ?? resolvedBundleInfo.version
        self.currentBuild = Self.nonEmpty(currentBuild) ?? resolvedBundleInfo.build
        self.userDefaults = userDefaults
        self.now = now
        self.transport = transport ?? { request in
            try await Self.defaultTransport(request)
        }

        let persisted: Date?
        if let stored = userDefaults?.object(forKey: Self.lastCheckedAtKey) as? TimeInterval, stored.isFinite {
            persisted = Date(timeIntervalSince1970: stored)
        } else {
            persisted = nil
        }
        self.lastCheckedAt = persisted
        self.state = .idle(lastCheckedAt: persisted)
    }

    func checkNow() async {
        guard state != .checking else { return }
        state = .checking

        var request = URLRequest(
            url: Self.latestReleaseAPIURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TandemDiff/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        do {
            let (data, response) = try await transport(request)
            try Task.checkCancellation()
            let checkedAt = now()

            if response.statusCode == 404 {
                recordCheckedAt(checkedAt)
                state = .upToDate(version: currentVersion, checkedAt: checkedAt)
                return
            }
            guard (200...299).contains(response.statusCode) else {
                state = .failed(
                    (response.statusCode == 403 || response.statusCode == 429)
                        ? .rateLimited(response.statusCode)
                        : .httpStatus(response.statusCode)
                )
                return
            }

            let payload = try JSONDecoder().decode(GitHubLatestReleasePayload.self, from: data)
            guard let remoteSemver = SemanticVersion(payload.tagName) else {
                state = .failed(.invalidReleaseTag(payload.tagName))
                return
            }

            recordCheckedAt(checkedAt)
            if let localSemver = SemanticVersion(currentVersion), remoteSemver <= localSemver {
                state = .upToDate(version: currentVersion, checkedAt: checkedAt)
                return
            }
            let release = ReleaseInfo(
                version: remoteSemver.normalizedString,
                tagName: payload.tagName,
                htmlURL: Self.validatedReleaseURL(payload.htmlURL),
                publishedAt: Self.parseISO8601Date(payload.publishedAt),
                notesSummary: Self.summarizeNotes(payload.body)
            )
            state = .updateAvailable(release, checkedAt: checkedAt)
        } catch is CancellationError {
            state = .idle(lastCheckedAt: lastCheckedAt)
        } catch let error as URLError where error.code == .cancelled {
            state = .idle(lastCheckedAt: lastCheckedAt)
        } catch {
            state = .failed(.transport(error.localizedDescription))
        }
    }

    @discardableResult
    func checkAutomaticallyIfEnabled(isEnabled: Bool) -> Task<Void, Never>? {
        guard isEnabled else { return nil }
        if let activeTask { return activeTask }
        if let lastCheckedAt, now().timeIntervalSince(lastCheckedAt) < Self.autoCheckInterval {
            return nil
        }
        guard state != .checking else { return nil }
        let task = Task<Void, Never> { @MainActor [weak self] in
            defer { self?.activeTask = nil }
            await self?.checkNow()
        }
        activeTask = task
        return task
    }

    nonisolated static func validatedReleaseURL(_ raw: String?) -> URL {
        guard let raw = nonEmpty(raw),
              let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "github.com",
              url.port == nil,
              url.user == nil,
              url.password == nil,
              !url.pathComponents.contains(".."),
              url.standardized.path.hasPrefix("/willaaaaaaaaa/TandemDiff/")
        else { return releasesPageURL }
        return url
    }

    nonisolated static func summarizeNotes(_ rawBody: String?) -> String {
        guard let rawBody else { return "" }
        let lines = rawBody
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "" }
        let joined = lines.prefix(4).joined(separator: "\n")
        if joined.count <= 260 { return joined }
        return String(joined.prefix(259)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private func recordCheckedAt(_ date: Date) {
        lastCheckedAt = date
        userDefaults?.set(date.timeIntervalSince1970, forKey: Self.lastCheckedAtKey)
    }

    // Only read Info.plist when launched from the app bundle; xctest hosts report their own bundle version.
    private nonisolated static func resolveAppBundleVersionInfo() -> (version: String, build: String) {
        guard Bundle.main.bundleIdentifier == AppMetadata.bundleIdentifier else {
            return (AppMetadata.fallbackVersion, AppMetadata.fallbackBuild)
        }
        let version = nonEmpty(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? AppMetadata.fallbackVersion
        let build = nonEmpty(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? AppMetadata.fallbackBuild
        return (version, build)
    }

    private nonisolated static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private nonisolated static func parseISO8601Date(_ raw: String?) -> Date? {
        guard let raw = nonEmpty(raw) else { return nil }
        return (try? Date(raw, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(raw, strategy: .iso8601))
    }

    private nonisolated static func defaultTransport(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, httpResponse)
    }
}
