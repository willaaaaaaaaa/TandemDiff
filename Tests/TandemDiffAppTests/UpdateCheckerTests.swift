import AppKit
import Foundation
import os
import XCTest
@testable import TandemDiff

private final class MutableClock: Sendable {
    private let current: OSAllocatedUnfairLock<Date>

    init(start: Date = Date(timeIntervalSince1970: 1_750_000_000)) {
        self.current = OSAllocatedUnfairLock(initialState: start)
    }

    func now() -> Date {
        current.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        current.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private final class RequestRecorder: Sendable {
    private let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())

    var count: Int { requests.withLock(\.count) }
    var last: URLRequest? { requests.withLock(\.last) }

    func record(_ request: URLRequest) {
        requests.withLock { $0.append(request) }
    }
}

final class UpdateCheckerTests: XCTestCase {
    private static func makeResponse(statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: UpdateChecker.latestReleaseAPIURL,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
    }

    private func makeIsolatedDefaults() throws -> (suite: String, store: UserDefaults) {
        let suite = "TandemDiffTests.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (suite, store)
    }

    private func waitUntil(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @MainActor () -> Bool
    ) async throws {
        for _ in 0..<100 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        let satisfied = await condition()
        XCTAssertTrue(satisfied, "Timed out waiting for expected state", file: file, line: line)
    }

    func testSemanticVersionParsingAndComparison() throws {
        let v100 = try XCTUnwrap(SemanticVersion("1.0.0"))
        let v100LowerV = try XCTUnwrap(SemanticVersion("v1.0.0"))
        let v100Build = try XCTUnwrap(SemanticVersion("V1.0.0+build.42"))
        XCTAssertEqual(v100, v100LowerV)
        XCTAssertEqual(v100, v100Build)
        XCTAssertEqual(v100Build.normalizedString, "1.0.0")

        let rcWithBuild = try XCTUnwrap(SemanticVersion("v0.2.0-rc.1+sha.abc"))
        XCTAssertEqual(rcWithBuild.normalizedString, "0.2.0-rc.1")

        let ordered = try [
            "1.0.0-1",
            "1.0.0-alpha",
            "1.0.0-alpha.1",
            "1.0.0-alpha.beta",
            "1.0.0-beta",
            "1.0.0-beta.2",
            "1.0.0-beta.11",
            "1.0.0-rc.1",
            "1.0.0",
            "1.2.0",
            "1.10.0",
        ].map { try XCTUnwrap(SemanticVersion($0)) }

        for index in ordered.indices.dropLast() {
            XCTAssertLessThan(ordered[index], ordered[index + 1])
        }

        for invalid in ["", "   ", "1.2", "1.2.3.4", "v1.2.x", "1.0.0-", "1.0.0-alpha..1", "-1.0.0", "1.-2.3"] {
            XCTAssertNil(SemanticVersion(invalid), "Expected '\(invalid)' to fail parsing")
        }
    }

    @MainActor
    func testDefaultVersionFallbackOutsideAppBundle() {
        let checker = UpdateChecker(userDefaults: nil)
        XCTAssertEqual(checker.currentVersion, AppMetadata.fallbackVersion)
        XCTAssertEqual(checker.currentBuild, AppMetadata.fallbackBuild)
        XCTAssertEqual(checker.currentVersion, "0.2.0")
        XCTAssertEqual(checker.currentBuild, "2")
    }

    @MainActor
    func testCheckNowReportsUpdateAvailableWithRequestHeadersNotesAndTruncation() async throws {
        let clock = MutableClock()
        let recorder = RequestRecorder()
        let (suite, store) = try makeIsolatedDefaults()
        defer { store.removePersistentDomain(forName: suite) }

        let longDetail = String(repeating: "a", count: 280)
        let json = """
        {
          "tag_name": "v0.3.0",
          "html_url": "https://github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.3.0",
          "published_at": "2026-12-20T12:34:56.789Z",
          "body": "### Highlights\\r\\n\\r\\n- Settings window with About tab\\r\\n- \(longDetail)\\r\\n- Line 4\\r\\n- Line 5 omitted"
        }
        """
        let checker = UpdateChecker(
            currentVersion: "0.2.0",
            currentBuild: "2",
            userDefaults: store,
            now: { clock.now() },
            transport: { request in
                recorder.record(request)
                return (Data(json.utf8), Self.makeResponse(statusCode: 200))
            }
        )

        await checker.checkNow()

        let request = try XCTUnwrap(recorder.last)
        XCTAssertEqual(request.url, UpdateChecker.latestReleaseAPIURL)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "TandemDiff/0.2.0")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-GitHub-Api-Version"), "2022-11-28")
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertEqual(request.timeoutInterval, 15)

        guard case let .updateAvailable(info, checkedAt) = checker.state else {
            return XCTFail("Expected .updateAvailable, got \(checker.state)")
        }
        XCTAssertEqual(info.version, "0.3.0")
        XCTAssertEqual(info.tagName, "v0.3.0")
        XCTAssertEqual(info.htmlURL.absoluteString, "https://github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.3.0")
        XCTAssertNotNil(info.publishedAt)
        XCTAssertTrue(info.notesSummary.hasPrefix("Highlights\n- Settings window with About tab"))
        XCTAssertFalse(info.notesSummary.contains("###"))
        XCTAssertFalse(info.notesSummary.contains("Line 5 omitted"))
        XCTAssertLessThanOrEqual(info.notesSummary.count, 260)
        XCTAssertTrue(info.notesSummary.hasSuffix("…"))
        XCTAssertEqual(checkedAt, clock.now())
        XCTAssertEqual(checker.lastCheckedAt, clock.now())

        let shortNotes = UpdateChecker.summarizeNotes("## Release\n\n- First\n- Second\n- Third\n- Fourth\n- Fifth")
        XCTAssertEqual(shortNotes, "Release\n- First\n- Second\n- Third")
    }

    @MainActor
    func testCheckNowRejectsUntrustedReleaseURLsAndFallsBackToReleasesPage() async {
        let untrustedCases = [
            "http://github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.3.0",
            "https://evil.example.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.3.0",
            "https://github.com/other-owner/TandemDiff/releases/tag/v0.3.0",
            "https://github.com/willaaaaaaaaa/OtherRepo/releases/tag/v0.3.0",
            "https://github.com/willaaaaaaaaa/TandemDiff/../../other/repo",
            "https://github.com/willaaaaaaaaa/TandemDiff/%2e%2e/%2e%2e/other/repo",
            "https://user:pass@github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.3.0",
            "https://user@github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.3.0",
            "https://github.com:443/willaaaaaaaaa/TandemDiff/releases/tag/v0.3.0",
            "javascript:alert(1)",
            "",
        ]

        for rawURL in untrustedCases {
            let json = """
            {
              "tag_name": "v0.3.0",
              "html_url": "\(rawURL)",
              "body": "Notes"
            }
            """
            let checker = UpdateChecker(
                currentVersion: "0.2.0",
                currentBuild: "2",
                userDefaults: nil,
                transport: { _ in (Data(json.utf8), Self.makeResponse(statusCode: 200)) }
            )
            await checker.checkNow()
            guard case let .updateAvailable(info, _) = checker.state else {
                return XCTFail("Expected .updateAvailable for '\(rawURL)', got \(checker.state)")
            }
            XCTAssertEqual(
                info.htmlURL,
                UpdateChecker.releasesPageURL,
                "Expected untrusted URL '\(rawURL)' to fall back to releasesPageURL"
            )
        }
    }

    @MainActor
    func testCheckNowTransitionsToUpToDateForEqualOlderAndHTTP404() async {
        let clock = MutableClock()

        let sameJSON = """
        { "tag_name": "v0.2.0", "html_url": "https://github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.2.0" }
        """
        let sameChecker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            now: { clock.now() },
            transport: { _ in (Data(sameJSON.utf8), Self.makeResponse(statusCode: 200)) }
        )
        await sameChecker.checkNow()
        XCTAssertEqual(sameChecker.state, .upToDate(version: "0.2.0", checkedAt: clock.now()))

        let olderJSON = """
        { "tag_name": "v0.1.0", "html_url": "https://github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.1.0" }
        """
        let olderChecker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            now: { clock.now() },
            transport: { _ in (Data(olderJSON.utf8), Self.makeResponse(statusCode: 200)) }
        )
        await olderChecker.checkNow()
        XCTAssertEqual(olderChecker.state, .upToDate(version: "0.2.0", checkedAt: clock.now()))

        let notFoundChecker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            now: { clock.now() },
            transport: { _ in (Data("{\"message\":\"Not Found\"}".utf8), Self.makeResponse(statusCode: 404)) }
        )
        await notFoundChecker.checkNow()
        XCTAssertEqual(notFoundChecker.state, .upToDate(version: "0.2.0", checkedAt: clock.now()))
    }

    @MainActor
    func testCheckNowTransitionsToFailedWithoutOverwritingLastCheckedAt() async {
        let clock = MutableClock()
        let initialCheck = clock.now()

        let networkChecker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            now: { clock.now() },
            transport: { _ in throw URLError(.notConnectedToInternet) }
        )
        await networkChecker.checkNow()
        guard case let .failed(.transport(detail)) = networkChecker.state else {
            return XCTFail("Expected .failed(.transport), got \(networkChecker.state)")
        }
        XCTAssertFalse(detail.isEmpty)
        XCTAssertNil(networkChecker.lastCheckedAt)

        for status in [403, 429] {
            let rateLimitedChecker = UpdateChecker(
                currentVersion: "0.2.0",
                userDefaults: nil,
                transport: { _ in (Data(), Self.makeResponse(statusCode: status)) }
            )
            await rateLimitedChecker.checkNow()
            XCTAssertEqual(rateLimitedChecker.state, .failed(.rateLimited(status)))
        }

        let serverErrorChecker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            transport: { _ in (Data(), Self.makeResponse(statusCode: 502)) }
        )
        await serverErrorChecker.checkNow()
        XCTAssertEqual(serverErrorChecker.state, .failed(.httpStatus(502)))

        let badTagChecker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            transport: { _ in (Data("{\"tag_name\":\"nightly\"}".utf8), Self.makeResponse(statusCode: 200)) }
        )
        await badTagChecker.checkNow()
        XCTAssertEqual(badTagChecker.state, .failed(.invalidReleaseTag("nightly")))

        let phase = OSAllocatedUnfairLock(initialState: 0)
        let mixedChecker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            now: { clock.now() },
            transport: { _ in
                let step = phase.withLock { value -> Int in
                    value += 1
                    return value
                }
                if step == 1 {
                    return (Data("{\"tag_name\":\"v0.2.0\"}".utf8), Self.makeResponse(statusCode: 200))
                }
                return (Data(), Self.makeResponse(statusCode: 503))
            }
        )
        await mixedChecker.checkNow()
        XCTAssertEqual(mixedChecker.lastCheckedAt, initialCheck)
        clock.advance(by: 60)
        await mixedChecker.checkNow()
        XCTAssertEqual(mixedChecker.state, .failed(.httpStatus(503)))
        XCTAssertEqual(mixedChecker.lastCheckedAt, initialCheck)

        let originalLanguage = UserDefaults.standard.object(forKey: "appLanguage")
        defer {
            AppLocalization.shared.language = (originalLanguage as? String).flatMap(AppLanguage.init(rawValue:)) ?? .english
            if originalLanguage == nil { UserDefaults.standard.removeObject(forKey: "appLanguage") }
        }
        AppLocalization.shared.language = .english
        XCTAssertEqual(UpdateCheckFailure.rateLimited(403).localizedDescription, "GitHub API rate limit exceeded (HTTP 403). Try again later.")
        XCTAssertEqual(UpdateCheckFailure.httpStatus(502).localizedDescription, "GitHub Releases returned HTTP 502.")
        XCTAssertEqual(UpdateCheckFailure.invalidReleaseTag("nightly").localizedDescription, "Unexpected release tag format: nightly")
        XCTAssertEqual(UpdateCheckFailure.transport("offline").localizedDescription, "Update check failed: offline")

        AppLocalization.shared.language = .simplifiedChinese
        XCTAssertEqual(UpdateCheckFailure.rateLimited(429).localizedDescription, "GitHub API 请求频率受限（HTTP 429），请稍后再试。")
        XCTAssertEqual(UpdateCheckFailure.httpStatus(502).localizedDescription, "GitHub Releases 返回 HTTP 502。")
        XCTAssertEqual(UpdateCheckFailure.invalidReleaseTag("nightly").localizedDescription, "无法识别的发布版本标签：nightly")
        XCTAssertEqual(UpdateCheckFailure.transport("offline").localizedDescription, "检查更新失败：offline")
    }

    @MainActor
    func testCheckNowCancellationReturnsIdlePreservingLastCheckedAt() async throws {
        let clock = MutableClock()
        let (suite, store) = try makeIsolatedDefaults()
        defer { store.removePersistentDomain(forName: suite) }

        let priorDate = clock.now().addingTimeInterval(-3600)
        store.set(priorDate.timeIntervalSince1970, forKey: UpdateChecker.lastCheckedAtKey)

        let checker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: store,
            now: { clock.now() },
            transport: { _ in
                try await Task.sleep(for: .seconds(10))
                return (Data("{\"tag_name\":\"v0.3.0\"}".utf8), Self.makeResponse(statusCode: 200))
            }
        )

        XCTAssertEqual(checker.state, .idle(lastCheckedAt: priorDate))
        let task = Task { @MainActor in await checker.checkNow() }
        try await waitUntil { checker.state == .checking }
        task.cancel()
        await task.value
        XCTAssertEqual(checker.state, .idle(lastCheckedAt: priorDate))
        XCTAssertEqual(checker.lastCheckedAt, priorDate)
    }

    @MainActor
    func testAutoCheckThrottlingAndPersistenceAcrossInstances() async throws {
        let clock = MutableClock()
        let recorder = RequestRecorder()
        let (suite, store) = try makeIsolatedDefaults()
        defer { store.removePersistentDomain(forName: suite) }

        let json = """
        { "tag_name": "v0.2.0", "html_url": "https://github.com/willaaaaaaaaa/TandemDiff/releases/tag/v0.2.0" }
        """
        let makeChecker: () -> UpdateChecker = {
            UpdateChecker(
                currentVersion: "0.2.0",
                userDefaults: store,
                now: { clock.now() },
                transport: { request in
                    recorder.record(request)
                    return (Data(json.utf8), Self.makeResponse(statusCode: 200))
                }
            )
        }

        let first = makeChecker()
        XCTAssertNil(first.checkAutomaticallyIfEnabled(isEnabled: false))
        XCTAssertEqual(recorder.count, 0)

        let firstTask = first.checkAutomaticallyIfEnabled(isEnabled: true)
        XCTAssertNotNil(firstTask)
        await firstTask?.value
        XCTAssertEqual(recorder.count, 1)
        let firstCheckedAt = clock.now()

        clock.advance(by: 60 * 60)
        XCTAssertNil(first.checkAutomaticallyIfEnabled(isEnabled: true))
        XCTAssertEqual(recorder.count, 1)

        let reloaded = makeChecker()
        XCTAssertEqual(reloaded.lastCheckedAt, firstCheckedAt)
        XCTAssertEqual(reloaded.state, .idle(lastCheckedAt: firstCheckedAt))
        XCTAssertNil(reloaded.checkAutomaticallyIfEnabled(isEnabled: true))
        XCTAssertEqual(recorder.count, 1)

        clock.advance(by: 24 * 60 * 60)
        let secondTask = reloaded.checkAutomaticallyIfEnabled(isEnabled: true)
        XCTAssertNotNil(secondTask)
        await secondTask?.value
        XCTAssertEqual(recorder.count, 2)
    }

    @MainActor
    func testAutoCheckReusesInFlightTaskWhileChecking() async throws {
        let recorder = RequestRecorder()
        let checker = UpdateChecker(
            currentVersion: "0.2.0",
            userDefaults: nil,
            transport: { request in
                recorder.record(request)
                try await Task.sleep(for: .milliseconds(80))
                return (Data("{\"tag_name\":\"v0.2.0\"}".utf8), Self.makeResponse(statusCode: 200))
            }
        )

        let firstTask = try XCTUnwrap(checker.checkAutomaticallyIfEnabled(isEnabled: true))
        let immediateSecondTask = checker.checkAutomaticallyIfEnabled(isEnabled: true)
        XCTAssertEqual(immediateSecondTask, firstTask)
        try await waitUntil { checker.state == .checking }
        let inFlightSecondTask = checker.checkAutomaticallyIfEnabled(isEnabled: true)
        XCTAssertEqual(inFlightSecondTask, firstTask)
        await firstTask.value
        XCTAssertEqual(recorder.count, 1)
    }

    @MainActor
    func testUpdatePreferencesDefaultFalseAndPersistence() throws {
        let (suite, store) = try makeIsolatedDefaults()
        defer { store.removePersistentDomain(forName: suite) }

        let preferences = UpdatePreferences(store: store)
        XCTAssertFalse(preferences.autoCheckForUpdates)

        preferences.autoCheckForUpdates = true
        XCTAssertTrue(UpdatePreferences(store: store).autoCheckForUpdates)

        preferences.autoCheckForUpdates = false
        XCTAssertFalse(UpdatePreferences(store: store).autoCheckForUpdates)
    }

    @MainActor
    func testSettingsWindowControllerTabsLiveLocalizationAndTerminationIndependence() async throws {
        _ = NSApplication.shared
        let originalLanguage = UserDefaults.standard.object(forKey: "appLanguage")
        defer {
            AppLocalization.shared.language = (originalLanguage as? String).flatMap(AppLanguage.init(rawValue:)) ?? .english
            if originalLanguage == nil { UserDefaults.standard.removeObject(forKey: "appLanguage") }
        }
        AppLocalization.shared.language = .english

        let (suite, store) = try makeIsolatedDefaults()
        defer { store.removePersistentDomain(forName: suite) }

        let preferences = UpdatePreferences(store: store)
        let checker = UpdateChecker(
            currentVersion: "0.2.0",
            currentBuild: "2",
            userDefaults: store,
            transport: { _ in (Data("{\"tag_name\":\"v0.2.0\"}".utf8), Self.makeResponse(statusCode: 200)) }
        )
        let controller = SettingsWindowController(updateChecker: checker, updatePreferences: preferences)
        defer { controller.window?.close() }

        controller.show(tab: .general)
        let window = try XCTUnwrap(controller.window)
        let toolbar = try XCTUnwrap(window.toolbar)

        XCTAssertEqual(controller.selectedTab, .general)
        XCTAssertEqual(window.toolbarStyle, .preference)
        XCTAssertEqual(toolbar.selectedItemIdentifier, SettingsTab.general.toolbarIdentifier)
        XCTAssertEqual(window.title, "TandemDiff Settings")
        XCTAssertEqual(toolbar.items.map(\.label), ["General", "About"])

        let aboutItem = try XCTUnwrap(toolbar.items.first { $0.itemIdentifier == SettingsTab.about.toolbarIdentifier })
        let action = try XCTUnwrap(aboutItem.action)
        _ = (aboutItem.target as? NSObject)?.perform(action, with: aboutItem)
        XCTAssertEqual(controller.selectedTab, .about)
        XCTAssertEqual(toolbar.selectedItemIdentifier, SettingsTab.about.toolbarIdentifier)

        controller.show(tab: .general)
        XCTAssertEqual(controller.selectedTab, .general)
        XCTAssertEqual(toolbar.selectedItemIdentifier, SettingsTab.general.toolbarIdentifier)

        AppLocalization.shared.language = .simplifiedChinese
        try await waitUntil { window.title == "TandemDiff 设置" }
        XCTAssertEqual(toolbar.items.map(\.label), ["通用", "关于"])
        XCTAssertEqual(toolbar.items.compactMap { $0.image?.accessibilityDescription }, ["通用", "关于"])

        AppLocalization.shared.language = .english
        try await waitUntil { window.title == "TandemDiff Settings" }
        XCTAssertEqual(toolbar.items.map(\.label), ["General", "About"])
        XCTAssertEqual(toolbar.items.compactMap { $0.image?.accessibilityDescription }, ["General", "About"])

        XCTAssertFalse(window.delegate is WindowGuard)
        let appDelegate = TandemDiffDelegate()
        let terminationReply = appDelegate.requestTermination(for: NSApplication.shared) { _ in }
        XCTAssertEqual(terminationReply, .terminateNow)

        controller.showAboutAndCheckForUpdates()
        XCTAssertEqual(controller.selectedTab, .about)
        try await waitUntil {
            if case .upToDate("0.2.0", _) = checker.state { return true }
            return false
        }

        XCTAssertNil(AppAppearance.system.nsAppearance)
        XCTAssertEqual(AppAppearance.light.nsAppearance?.name, .aqua)
        XCTAssertEqual(AppAppearance.dark.nsAppearance?.name, .darkAqua)
    }
}
