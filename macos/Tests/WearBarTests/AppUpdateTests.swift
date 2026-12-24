import XCTest
@testable import WearBar

final class AppUpdateTests: XCTestCase {
    private final class CallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var _count = 0

        func increment() {
            lock.lock()
            _count += 1
            lock.unlock()
        }

        var value: Int {
            lock.lock()
            defer { lock.unlock() }
            return _count
        }
    }

    private func makeHTTPResponse(url: URL, statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
    }

    private func makeReleaseJSON(
        tagName: String,
        name: String? = nil,
        body: String = "Bug fixes",
        assets: [[String: String]] = []
    ) throws -> Data {
        var dict: [String: Any] = [
            "tag_name": tagName,
            "body": body,
            "html_url": "https://github.com/Junpgle/WearBar/releases/tag/\(tagName)",
            "published_at": "2026-12-24T06:00:00Z",
            "draft": false,
            "prerelease": false,
            "assets": assets.map { ["name": $0["name"] ?? "", "browser_download_url": $0["url"] ?? ""] }
        ]
        if let name {
            dict["name"] = name
        }
        return try JSONSerialization.data(withJSONObject: dict)
    }

    func testAppVersionParsingAndComparison() {
        XCTAssertEqual(AppVersion("v0.2.1")?.normalizedString, "0.2.1")
        XCTAssertEqual(AppVersion("V1.0.0+build.42")?.normalizedString, "1.0.0")
        XCTAssertEqual(AppVersion("0.3.0-beta.1")?.normalizedString, "0.3.0-beta.1")

        XCTAssertNil(AppVersion(""))
        XCTAssertNil(AppVersion("invalid"))
        XCTAssertNil(AppVersion("1.2"))
        XCTAssertNil(AppVersion("1.2.3.4"))
        XCTAssertNil(AppVersion("1.2.3-"))
        XCTAssertNil(AppVersion("1.2.3-alpha..1"))

        XCTAssertLessThan(AppVersion("0.2.9")!, AppVersion("0.10.0")!)
        XCTAssertLessThan(AppVersion("0.3.0-alpha.1")!, AppVersion("0.3.0-beta.1")!)
        XCTAssertLessThan(AppVersion("0.3.0-beta.1")!, AppVersion("0.3.0-beta.2")!)
        XCTAssertLessThan(AppVersion("0.3.0-beta.2")!, AppVersion("0.3.0-beta.10")!)
        XCTAssertLessThan(AppVersion("0.3.0-beta.2")!, AppVersion("0.3.0")!)
        XCTAssertEqual(AppVersion("0.2.1+exp.1"), AppVersion("v0.2.1+exp.2"))
    }

    func testParseGitHubReleasePrefersDMGOverZIPAndHTML() throws {
        let withBoth = try makeReleaseJSON(
            tagName: "v0.3.0",
            name: "WearBar v0.3.0",
            body: "  新增自动检查更新  ",
            assets: [
                ["name": "SHA256SUMS.txt", "url": "https://example.com/SHA256SUMS.txt"],
                ["name": "WearBar-0.3.0-arm64.zip", "url": "https://example.com/WearBar-0.3.0-arm64.zip"],
                ["name": "WearBar-0.3.0-universal.dmg", "url": "https://example.com/WearBar-0.3.0-universal.dmg"],
                ["name": "WearBar-0.3.0-arm64.dmg", "url": "https://example.com/WearBar-0.3.0-arm64.dmg"]
            ]
        )
        let parsedBoth = try AppUpdateClient.parseRelease(data: withBoth)
        XCTAssertEqual(parsedBoth.version, "0.3.0")
        XCTAssertEqual(parsedBoth.tagName, "v0.3.0")
        XCTAssertEqual(parsedBoth.title, "WearBar v0.3.0")
        XCTAssertEqual(parsedBoth.notes, "新增自动检查更新")
        XCTAssertEqual(parsedBoth.preferredDownloadURL.absoluteString, "https://example.com/WearBar-0.3.0-arm64.dmg")
        XCTAssertEqual(parsedBoth.zipDownloadURL?.absoluteString, "https://example.com/WearBar-0.3.0-arm64.zip")
        XCTAssertNotNil(parsedBoth.publishedAt)

        let withZipOnly = try makeReleaseJSON(
            tagName: "v0.3.1",
            assets: [
                ["name": "SHA256SUMS.txt", "url": "https://example.com/SHA256SUMS.txt"],
                ["name": "WearBar-0.3.1-arm64.zip", "url": "https://example.com/WearBar-0.3.1-arm64.zip"]
            ]
        )
        let parsedZip = try AppUpdateClient.parseRelease(data: withZipOnly)
        XCTAssertEqual(parsedZip.preferredDownloadURL.absoluteString, "https://example.com/WearBar-0.3.1-arm64.zip")

        let withNoAssets = try makeReleaseJSON(tagName: "v0.3.2")
        let parsedHTML = try AppUpdateClient.parseRelease(data: withNoAssets)
        XCTAssertEqual(parsedHTML.preferredDownloadURL, parsedHTML.htmlURL)
        XCTAssertEqual(parsedHTML.title, "v0.3.2")
    }

    func testFetchLatestReleaseHandles404AndRateLimit() async throws {
        let notFound = try await AppUpdateClient.fetchLatestRelease(currentVersion: "0.2.1") { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
            XCTAssertEqual(req.value(forHTTPHeaderField: "User-Agent"), "WearBar/0.2.1")
            return (Data(), self.makeHTTPResponse(url: req.url!, statusCode: 404))
        }
        XCTAssertNil(notFound)

        for status in [403, 429] {
            do {
                _ = try await AppUpdateClient.fetchLatestRelease(currentVersion: "0.2.1") { req in
                    return (Data(), self.makeHTTPResponse(url: req.url!, statusCode: status))
                }
                XCTFail("Expected rateLimited error for status \(status)")
            } catch let error as AppUpdateError {
                XCTAssertEqual(error, .rateLimited)
            }
        }

        do {
            _ = try await AppUpdateClient.fetchLatestRelease(currentVersion: "0.2.1") { req in
                return (Data(), self.makeHTTPResponse(url: req.url!, statusCode: 500))
            }
            XCTFail("Expected httpStatus(500)")
        } catch let error as AppUpdateError {
            XCTAssertEqual(error, .httpStatus(500))
        }
    }

    @MainActor
    func testUpdateStoreLifecycleSkipAndCooldown() async throws {
        let suiteName = "com.wearbar.tests.update.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let config = AppConfig(defaults: defaults)
        var currentTime = Date(timeIntervalSince1970: 1_766_550_000)
        let callCounter = CallCounter()
        let newerData = try makeReleaseJSON(
            tagName: "v0.3.0",
            name: "WearBar v0.3.0",
            assets: [["name": "WearBar-0.3.0-arm64.dmg", "url": "https://example.com/WearBar-0.3.0-arm64.dmg"]]
        )
        let sameData = try makeReleaseJSON(tagName: "v0.2.1")

        let storeNewer = UpdateStore(
            config: config,
            currentVersion: "0.2.1",
            currentBuild: "42",
            checkInterval: 3600,
            fetcher: { req in
                callCounter.increment()
                return (newerData, self.makeHTTPResponse(url: req.url!, statusCode: 200))
            },
            nowProvider: { currentTime }
        )

        // Newer remote release -> updateAvailable & visibleUpdate non-nil
        await storeNewer.checkForUpdates(manual: false)
        XCTAssertEqual(callCounter.value, 1)
        XCTAssertEqual(storeNewer.availableRelease?.version, "0.3.0")
        XCTAssertEqual(storeNewer.visibleUpdate?.version, "0.3.0")
        XCTAssertEqual(config.lastUpdateCheckAt, currentTime)

        // Cooldown prevents repeated automatic checks
        currentTime = currentTime.addingTimeInterval(600)
        await storeNewer.checkForUpdatesIfDue()
        XCTAssertEqual(callCounter.value, 1)

        // Disabling auto-check prevents automatic checks even after cooldown
        currentTime = currentTime.addingTimeInterval(7200)
        storeNewer.setAutoCheckEnabled(false)
        await storeNewer.checkForUpdatesIfDue()
        XCTAssertEqual(callCounter.value, 1)

        // Re-enable auto-check and verify skip/manual restore behavior
        storeNewer.setAutoCheckEnabled(true)
        storeNewer.skipCurrentUpdate()
        XCTAssertEqual(config.skippedUpdateVersion, "0.3.0")
        XCTAssertNil(storeNewer.visibleUpdate)

        await storeNewer.checkForUpdates(manual: true)
        XCTAssertEqual(callCounter.value, 2)
        XCTAssertEqual(config.skippedUpdateVersion, "")
        XCTAssertEqual(storeNewer.visibleUpdate?.version, "0.3.0")

        // Equal version -> upToDate
        let storeSame = UpdateStore(
            config: config,
            currentVersion: "0.2.1",
            fetcher: { req in
                return (sameData, self.makeHTTPResponse(url: req.url!, statusCode: 200))
            },
            nowProvider: { currentTime }
        )
        await storeSame.checkForUpdates(manual: true)
        XCTAssertEqual(storeSame.state, .upToDate(checkedAt: currentTime))
        XCTAssertNil(storeSame.availableRelease)
    }
}
