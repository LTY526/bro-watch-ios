import Foundation
import XCTest
@testable import BroWatch

final class SettingsPayloadTests: XCTestCase {
    private func encodeToDictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        let obj = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(obj as? [String: Any])
    }

    // MARK: - Stream Addon (Write-Only Manifest URL)

    func testStreamAddonOmitsManifestURLWhenBlank() throws {
        let payload = SettingsPayloadBuilder.buildStreamAddonUpdatePayload(
            StreamAddonDraft(
                manifestUrlInput: "   ",
                clearManifestUrl: false,
                cachedOnlyDefault: true
            )
        )
        let json = try encodeToDictionary(payload)
        XCTAssertEqual(json["cachedOnlyDefault"] as? Bool, true)
        XCTAssertNil(json["aiostreamsManifestUrl"])
        XCTAssertNil(json["clearAIOStreamsUrl"])
        XCTAssertEqual(json.count, 1)
    }

    func testStreamAddonSendsTrimmedManifestURLWithoutClearFlag() throws {
        let payload = SettingsPayloadBuilder.buildStreamAddonUpdatePayload(
            StreamAddonDraft(
                manifestUrlInput: "  https://addon.example.com/secret/manifest.json  ",
                clearManifestUrl: false,
                cachedOnlyDefault: false
            )
        )
        let json = try encodeToDictionary(payload)
        XCTAssertEqual(json["cachedOnlyDefault"] as? Bool, false)
        XCTAssertEqual(json["aiostreamsManifestUrl"] as? String, "https://addon.example.com/secret/manifest.json")
        XCTAssertNil(json["clearAIOStreamsUrl"])
    }

    func testStreamAddonSendsClearFlagExclusivelyEvenIfInputNonEmpty() throws {
        let payload = SettingsPayloadBuilder.buildStreamAddonUpdatePayload(
            StreamAddonDraft(
                manifestUrlInput: "https://ignored.example.com/manifest.json",
                clearManifestUrl: true,
                cachedOnlyDefault: true
            )
        )
        let json = try encodeToDictionary(payload)
        XCTAssertEqual(json["cachedOnlyDefault"] as? Bool, true)
        XCTAssertEqual(json["clearAIOStreamsUrl"] as? Bool, true)
        XCTAssertNil(json["aiostreamsManifestUrl"])
    }

    // MARK: - Jellyfin, Library Roots & Availability Visibility

    func testJellyfinOmitsAPIKeyWhenBlankAndPreservesSecret() throws {
        let payload = SettingsPayloadBuilder.buildJellyfinUpdatePayload(
            JellyfinDraft(
                jellyfinEnabled: true,
                jellyfinUrl: "  http://192.168.1.10:8096  ",
                apiKeyInput: "   ",
                clearApiKey: false,
                jellyfinExcludedLibraryIds: [" lib-private ", "", "lib-archive", "lib-private"],
                jellyfinExcludedTags: [" Private ", "HIDDEN", "private", "  "],
                libraryRoots: [
                    LibraryRootDraft(id: " movies ", label: " Movies ", containerPath: " /media/movies ", jellyfinPath: " /data/movies "),
                    LibraryRootDraft(id: "tv", label: "TV Shows", containerPath: "/media/tv", jellyfinPath: "   "),
                ]
            )
        )
        let json = try encodeToDictionary(payload)
        XCTAssertEqual(json["jellyfinEnabled"] as? Bool, true)
        XCTAssertEqual(json["jellyfinUrl"] as? String, "http://192.168.1.10:8096")
        XCTAssertNil(json["jellyfinApiKey"])
        XCTAssertNil(json["clearJellyfinApiKey"])
        XCTAssertEqual(json["jellyfinExcludedLibraryIds"] as? [String], ["lib-private", "lib-archive"])
        XCTAssertEqual(json["jellyfinExcludedTags"] as? [String], ["private", "hidden"])

        let roots = try XCTUnwrap(json["libraryRoots"] as? [[String: Any]])
        XCTAssertEqual(roots.count, 2)
        XCTAssertEqual(roots[0]["id"] as? String, "movies")
        XCTAssertEqual(roots[0]["label"] as? String, "Movies")
        XCTAssertEqual(roots[0]["containerPath"] as? String, "/media/movies")
        XCTAssertEqual(roots[0]["jellyfinPath"] as? String, "/data/movies")
        XCTAssertEqual(roots[1]["id"] as? String, "tv")
        XCTAssertNil(roots[1]["jellyfinPath"])
    }

    func testJellyfinClearFlagIsExclusiveAndBlankURLEncodesNull() throws {
        let payload = SettingsPayloadBuilder.buildJellyfinUpdatePayload(
            JellyfinDraft(
                jellyfinEnabled: false,
                jellyfinUrl: "   ",
                apiKeyInput: "should-never-be-sent",
                clearApiKey: true
            )
        )
        let json = try encodeToDictionary(payload)
        XCTAssertEqual(json["jellyfinEnabled"] as? Bool, false)
        XCTAssertTrue(json.keys.contains("jellyfinUrl"))
        XCTAssertTrue(json["jellyfinUrl"] is NSNull)
        XCTAssertEqual(json["clearJellyfinApiKey"] as? Bool, true)
        XCTAssertNil(json["jellyfinApiKey"])
    }

    func testSlugifyRootIDAndTagParsing() {
        XCTAssertEqual(SettingsPayloadBuilder.slugifyRootId("Movies", existingIds: []), "movies")
        XCTAssertEqual(SettingsPayloadBuilder.slugifyRootId("Movies", existingIds: ["movies"]), "movies-2")
        XCTAssertEqual(SettingsPayloadBuilder.slugifyRootId("4K Movies!", existingIds: ["4k-movies", "4k-movies-2"]), "4k-movies-3")
        XCTAssertEqual(SettingsPayloadBuilder.slugifyRootId("!!!", existingIds: []), "library")

        XCTAssertEqual(
            SettingsPayloadBuilder.parseExcludedTagInput(" Private, HIDDEN , , private , archive "),
            ["private", "hidden", "archive"]
        )

        let moviesMount = MediaRootInfo(path: "/media/movies", exists: true, writable: true)
        let firstDraft = SettingsPayloadBuilder.makeDetectedRootDraft(from: moviesMount, existingIds: [])
        XCTAssertEqual(firstDraft.id, "movies")
        XCTAssertEqual(firstDraft.label, "Movies")
        XCTAssertEqual(firstDraft.containerPath, "/media/movies")

        let secondDraft = SettingsPayloadBuilder.makeDetectedRootDraft(from: moviesMount, existingIds: ["movies"])
        XCTAssertEqual(secondDraft.id, "movies-2")

        let rootSlashMount = MediaRootInfo(path: "/", exists: true, writable: false)
        let fallbackDraft = SettingsPayloadBuilder.makeDetectedRootDraft(from: rootSlashMount, existingIds: [])
        XCTAssertEqual(fallbackDraft.label, "Media")
        XCTAssertEqual(fallbackDraft.id, "media")
    }

    func testContainerFolderPickerPathGuardsAndDraftAutoFill() {
        XCTAssertFalse(SettingsPayloadBuilder.canSelectLibraryRootPath(nil))
        XCTAssertFalse(SettingsPayloadBuilder.canSelectLibraryRootPath(""))
        XCTAssertFalse(SettingsPayloadBuilder.canSelectLibraryRootPath("   "))
        XCTAssertFalse(SettingsPayloadBuilder.canSelectLibraryRootPath("/"))
        XCTAssertFalse(SettingsPayloadBuilder.canSelectLibraryRootPath("///"))
        XCTAssertFalse(SettingsPayloadBuilder.canSelectLibraryRootPath("media/movies"))
        XCTAssertTrue(SettingsPayloadBuilder.canSelectLibraryRootPath("/media"))
        XCTAssertTrue(SettingsPayloadBuilder.canSelectLibraryRootPath("/media/rclone/gdrive/plex/tv"))

        let slashRootError = SettingsPayloadBuilder.validateLibraryRoots([
            LibraryRootDraft(id: "root", label: "Root", containerPath: "/")
        ])
        XCTAssertNotNil(slashRootError)

        let newDraft = SettingsPayloadBuilder.makeLibraryRootDraft(
            containerPath: "/media/rclone/gdrive/plex/tv",
            existingIds: ["tv"]
        )
        XCTAssertEqual(newDraft.containerPath, "/media/rclone/gdrive/plex/tv")
        XCTAssertEqual(newDraft.label, "Tv")
        XCTAssertEqual(newDraft.id, "tv-2")

        var blankRow = LibraryRootDraft(id: "", label: "", containerPath: "")
        SettingsPayloadBuilder.applyPickedContainerPath(
            "/media/anime",
            to: &blankRow,
            existingIds: ["movies"],
            allowAutoSlug: true
        )
        XCTAssertEqual(blankRow.containerPath, "/media/anime")
        XCTAssertEqual(blankRow.label, "Anime")
        XCTAssertEqual(blankRow.id, "anime")

        var existingRow = LibraryRootDraft(id: "my-custom-id", label: "4K Films", containerPath: "/media/old")
        SettingsPayloadBuilder.applyPickedContainerPath(
            "/media/movies/4k",
            to: &existingRow,
            existingIds: ["movies"],
            allowAutoSlug: false
        )
        XCTAssertEqual(existingRow.containerPath, "/media/movies/4k")
        XCTAssertEqual(existingRow.label, "4K Films")
        XCTAssertEqual(existingRow.id, "my-custom-id")
    }

    func testDownloaderConcurrencyBoundsMatchOneToSixteen() throws {
        XCTAssertEqual(SettingsPayloadBuilder.minConcurrentDownloads, 1)
        XCTAssertEqual(SettingsPayloadBuilder.maxConcurrentDownloads, 16)
        XCTAssertEqual(SettingsPayloadBuilder.minDownloadSplit, 1)
        XCTAssertEqual(SettingsPayloadBuilder.maxDownloadSplit, 16)

        let minPayload = try encodeToDictionary(
            SettingsPayloadBuilder.buildDownloaderUpdatePayload(
                DownloaderDraft(
                    maxConcurrentDownloads: SettingsPayloadBuilder.minConcurrentDownloads,
                    downloadSplit: SettingsPayloadBuilder.minDownloadSplit,
                    downloadSpeedLimit: "0",
                    downloadPerFileSpeedLimit: "0",
                    jellyfinNamingEnabled: true
                )
            )
        )
        XCTAssertEqual(minPayload["maxConcurrentDownloads"] as? Int, 1)
        XCTAssertEqual(minPayload["downloadSplit"] as? Int, 1)

        let maxPayload = try encodeToDictionary(
            SettingsPayloadBuilder.buildDownloaderUpdatePayload(
                DownloaderDraft(
                    maxConcurrentDownloads: SettingsPayloadBuilder.maxConcurrentDownloads,
                    downloadSplit: SettingsPayloadBuilder.maxDownloadSplit,
                    downloadSpeedLimit: "0",
                    downloadPerFileSpeedLimit: "0",
                    jellyfinNamingEnabled: false
                )
            )
        )
        XCTAssertEqual(maxPayload["maxConcurrentDownloads"] as? Int, 16)
        XCTAssertEqual(maxPayload["downloadSplit"] as? Int, 16)
    }

    // MARK: - Downloader & Speed Limits

    func testDownloaderPayloadAndSpeedLimitHelpers() throws {
        let payload = SettingsPayloadBuilder.buildDownloaderUpdatePayload(
            DownloaderDraft(
                maxConcurrentDownloads: 4,
                downloadSplit: 12,
                downloadSpeedLimit: "",
                downloadPerFileSpeedLimit: "15M",
                jellyfinNamingEnabled: true
            )
        )
        let json = try encodeToDictionary(payload)
        XCTAssertEqual(json["maxConcurrentDownloads"] as? Int, 4)
        XCTAssertEqual(json["downloadSplit"] as? Int, 12)
        XCTAssertEqual(json["downloadSpeedLimit"] as? String, "0")
        XCTAssertEqual(json["downloadPerFileSpeedLimit"] as? String, "15M")
        XCTAssertEqual(json["jellyfinNamingEnabled"] as? Bool, true)

        XCTAssertEqual(SettingsPayloadBuilder.parseSpeedLimit("0"), ParsedSpeedLimit(value: 0, unit: .megabytesPerSecond))
        XCTAssertEqual(SettingsPayloadBuilder.parseSpeedLimit("25M"), ParsedSpeedLimit(value: 25, unit: .megabytesPerSecond))
        XCTAssertEqual(SettingsPayloadBuilder.parseSpeedLimit("500K"), ParsedSpeedLimit(value: 500, unit: .kilobytesPerSecond))
        XCTAssertEqual(SettingsPayloadBuilder.parseSpeedLimit("2G"), ParsedSpeedLimit(value: 2048, unit: .megabytesPerSecond))
        XCTAssertEqual(SettingsPayloadBuilder.formatSpeedLimitSetting(value: 0, unit: .megabytesPerSecond), "0")
        XCTAssertEqual(SettingsPayloadBuilder.formatSpeedLimitSetting(value: 15, unit: .megabytesPerSecond), "15M")
        XCTAssertEqual(SettingsPayloadBuilder.formatSpeedLimitSetting(value: 512, unit: .kilobytesPerSecond), "512K")
        XCTAssertEqual(SettingsPayloadBuilder.speedLimitToKbps(value: 10, unit: .megabytesPerSecond), 10240)
        XCTAssertEqual(SettingsPayloadBuilder.speedLimitToKbps(value: 500, unit: .kilobytesPerSecond), 500)
        XCTAssertTrue(SettingsPayloadBuilder.isValidSpeedLimit("0"))
        XCTAssertTrue(SettingsPayloadBuilder.isValidSpeedLimit("10M"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidSpeedLimit("0M"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidSpeedLimit("-5M"))

        // M29: Per-file speed exceeds total speed detection
        XCTAssertTrue(SettingsPayloadBuilder.perFileSpeedExceedsTotal(
            perFileValue: 20, perFileUnit: .megabytesPerSecond,
            totalValue: 10, totalUnit: .megabytesPerSecond
        ))
        XCTAssertTrue(SettingsPayloadBuilder.perFileSpeedExceedsTotal(
            perFileValue: 2, perFileUnit: .megabytesPerSecond,
            totalValue: 1024, totalUnit: .kilobytesPerSecond
        ))
        XCTAssertFalse(SettingsPayloadBuilder.perFileSpeedExceedsTotal(
            perFileValue: 10, perFileUnit: .megabytesPerSecond,
            totalValue: 10, totalUnit: .megabytesPerSecond
        ))
        XCTAssertFalse(SettingsPayloadBuilder.perFileSpeedExceedsTotal(
            perFileValue: 20, perFileUnit: .megabytesPerSecond,
            totalValue: 0, totalUnit: .megabytesPerSecond
        ))
        XCTAssertFalse(SettingsPayloadBuilder.perFileSpeedExceedsTotal(
            perFileValue: 0, perFileUnit: .megabytesPerSecond,
            totalValue: 10, totalUnit: .megabytesPerSecond
        ))
    }

    // MARK: - Request Credits & IANA Timezone Validation

    func testCreditsPayloadClampingAndTimezoneValidation() throws {
        let clamped = SettingsPayloadBuilder.buildCreditsSettingsUpdatePayload(
            CreditsSettingsDraft(
                creditsEnabled: true,
                defaultDailyCredits: 2500,
                serverTimezone: "  Asia/Singapore  "
            )
        )
        let json = try encodeToDictionary(clamped)
        XCTAssertEqual(json["creditsEnabled"] as? Bool, true)
        XCTAssertEqual(json["defaultDailyCredits"] as? Int, 1000)
        XCTAssertEqual(json["serverTimezone"] as? String, "Asia/Singapore")

        let fallback = SettingsPayloadBuilder.buildCreditsSettingsUpdatePayload(
            CreditsSettingsDraft(
                creditsEnabled: false,
                defaultDailyCredits: -5,
                serverTimezone: "   "
            )
        )
        let fallbackJson = try encodeToDictionary(fallback)
        XCTAssertEqual(fallbackJson["defaultDailyCredits"] as? Int, 0)
        XCTAssertEqual(fallbackJson["serverTimezone"] as? String, "UTC")

        // Strict IANA timezone validation rejecting offset aliases
        for tz in CommonIANATimezones.all {
            XCTAssertTrue(SettingsPayloadBuilder.isValidIANATimeZone(tz), "Expected \(tz) to be valid")
        }
        XCTAssertTrue(SettingsPayloadBuilder.isValidIANATimeZone("GMT"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidIANATimeZone(""))
        XCTAssertFalse(SettingsPayloadBuilder.isValidIANATimeZone("+08:00"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidIANATimeZone("-0500"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidIANATimeZone("GMT+8"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidIANATimeZone("UTC+8"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidIANATimeZone("GMT+0800"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidIANATimeZone("Mars/Olympus_Mons"))
    }

    // MARK: - Notifications, Digest Validation & Write-Only Email Secrets

    private func makeValidNotificationsDraft() -> NotificationsSettingsDraft {
        NotificationsSettingsDraft(
            emailEnabled: true,
            emailProvider: .resend,
            emailFromAddress: "noreply@example.com",
            emailFromName: "bro-watch",
            resendApiKeyInput: "",
            clearResendApiKey: false,
            smtpHost: "",
            smtpPort: 587,
            smtpSecure: false,
            smtpUser: "",
            smtpPassInput: "",
            clearSmtpPassword: false,
            adminEmailRecipients: [],
            adminDigest: SettingsPayloadBuilder.defaultAdminDigest,
            userDigest: SettingsPayloadBuilder.defaultUserDigest,
            suppressEmailIfReadInApp: true,
            notifyAdminOnDownloadFailed: false
        )
    }

    func testNotificationsAndDigestValidation() {
        XCTAssertNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(makeValidNotificationsDraft()))

        var missingFrom = makeValidNotificationsDraft()
        missingFrom.emailFromAddress = "   "
        XCTAssertNotNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(missingFrom))

        var disabledEmptyFrom = makeValidNotificationsDraft()
        disabledEmptyFrom.emailEnabled = false
        disabledEmptyFrom.emailFromAddress = ""
        XCTAssertNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(disabledEmptyFrom))

        var badDigest = makeValidNotificationsDraft()
        badDigest.adminDigest.debounceMinutes = 30
        badDigest.adminDigest.maxWaitMinutes = 15
        XCTAssertTrue(
            SettingsPayloadBuilder.validateNotificationsSettingsDraft(badDigest)?.contains("max wait") == true
        )

        var badDailyTime = makeValidNotificationsDraft()
        badDailyTime.userDigest.mode = .daily
        badDailyTime.userDigest.dailyTime = "25:10"
        XCTAssertTrue(
            SettingsPayloadBuilder.validateNotificationsSettingsDraft(badDailyTime)?.contains("HH:MM") == true
        )

        var badInterval = makeValidNotificationsDraft()
        badInterval.adminDigest.mode = .interval
        badInterval.adminDigest.intervalHours = 0
        XCTAssertNotNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(badInterval))

        var longResendKey = makeValidNotificationsDraft()
        longResendKey.resendApiKeyInput = String(repeating: "a", count: 513)
        XCTAssertNotNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(longResendKey))

        var longSmtpPass = makeValidNotificationsDraft()
        longSmtpPass.smtpPassInput = String(repeating: "p", count: 513)
        XCTAssertNotNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(longSmtpPass))

        var badSmtpHost = makeValidNotificationsDraft()
        badSmtpHost.smtpHost = "smtp bad host"
        XCTAssertNotNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(badSmtpHost))

        var badSmtpPort = makeValidNotificationsDraft()
        badSmtpPort.smtpPort = 70000
        XCTAssertNotNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(badSmtpPort))

        var tooManyRecipients = makeValidNotificationsDraft()
        tooManyRecipients.adminEmailRecipients = (0...50).map { "admin\($0)@example.com" }
        XCTAssertNotNil(SettingsPayloadBuilder.validateNotificationsSettingsDraft(tooManyRecipients))

        let parsed = SettingsPayloadBuilder.parseAdminEmailRecipientsInput(
            " Alice@Example.com, bad-addr; bob@example.com\nalice@example.com "
        )
        XCTAssertEqual(parsed.valid, ["alice@example.com", "bob@example.com"])
        XCTAssertEqual(parsed.invalid, ["bad-addr"])
    }

    func testNotificationsPayloadPreservesSecretsAndEnforcesClearExclusivity() throws {
        var preservedDraft = makeValidNotificationsDraft()
        preservedDraft.emailFromAddress = "  noreply@example.com  "
        preservedDraft.emailFromName = "   "
        preservedDraft.resendApiKeyInput = "   "
        preservedDraft.smtpPassInput = ""
        preservedDraft.adminEmailRecipients = [" Ops@Example.com ", "ops@example.com", "Admin2@Example.com"]

        let preservedJson = try encodeToDictionary(
            SettingsPayloadBuilder.buildNotificationsSettingsUpdatePayload(preservedDraft)
        )
        XCTAssertEqual(preservedJson["emailFromAddress"] as? String, "noreply@example.com")
        XCTAssertEqual(preservedJson["emailFromName"] as? String, "bro-watch")
        XCTAssertTrue(preservedJson["smtpHost"] is NSNull)
        XCTAssertTrue(preservedJson["smtpUser"] is NSNull)
        XCTAssertEqual(preservedJson["adminEmailRecipients"] as? [String], ["ops@example.com", "admin2@example.com"])
        XCTAssertNil(preservedJson["resendApiKey"])
        XCTAssertNil(preservedJson["clearResendApiKey"])
        XCTAssertNil(preservedJson["smtpPass"])
        XCTAssertNil(preservedJson["clearSmtpPassword"])

        var clearDraft = makeValidNotificationsDraft()
        clearDraft.resendApiKeyInput = "ignored-when-clearing"
        clearDraft.clearResendApiKey = true
        clearDraft.smtpPassInput = "ignored-when-clearing"
        clearDraft.clearSmtpPassword = true

        let clearJson = try encodeToDictionary(
            SettingsPayloadBuilder.buildNotificationsSettingsUpdatePayload(clearDraft)
        )
        XCTAssertEqual(clearJson["clearResendApiKey"] as? Bool, true)
        XCTAssertNil(clearJson["resendApiKey"])
        XCTAssertEqual(clearJson["clearSmtpPassword"] as? Bool, true)
        XCTAssertNil(clearJson["smtpPass"])
    }

    func testTestPayloadsOmitBlankSecretsAndValidateDrafts() throws {
        let emptyManifest = try encodeToDictionary(SettingsPayloadBuilder.buildTestManifestPayload("   "))
        XCTAssertTrue(emptyManifest.isEmpty)

        let populatedManifest = try encodeToDictionary(
            SettingsPayloadBuilder.buildTestManifestPayload(" https://addon.example.com/manifest.json ")
        )
        XCTAssertEqual(populatedManifest["manifestUrl"] as? String, "https://addon.example.com/manifest.json")

        let emptyJellyfin = try encodeToDictionary(
            SettingsPayloadBuilder.buildTestJellyfinPayload(jellyfinUrl: "", candidateApiKey: "")
        )
        XCTAssertTrue(emptyJellyfin.isEmpty)

        let urlOnlyJellyfin = try encodeToDictionary(
            SettingsPayloadBuilder.buildTestJellyfinPayload(jellyfinUrl: " http://jf:8096 ", candidateApiKey: "   ")
        )
        XCTAssertEqual(urlOnlyJellyfin["jellyfinUrl"] as? String, "http://jf:8096")
        XCTAssertNil(urlOnlyJellyfin["jellyfinApiKey"])

        let resendTestDraft = TestEmailDraft(
            to: "  test@example.com  ",
            emailProvider: .resend,
            emailFromAddress: "  noreply@example.com  ",
            emailFromName: "  Bro Watch  ",
            resendApiKeyInput: "  re_test_key  ",
            clearResendApiKey: false,
            smtpHost: "ignored.smtp.test",
            smtpPort: 587,
            smtpSecure: false,
            smtpUser: "ignored",
            smtpPassInput: "ignored",
            clearSmtpPassword: false
        )
        XCTAssertNil(SettingsPayloadBuilder.validateTestEmailDraft(resendTestDraft))
        let resendJson = try encodeToDictionary(SettingsPayloadBuilder.buildTestEmailPayload(resendTestDraft))
        XCTAssertEqual(resendJson["to"] as? String, "test@example.com")
        XCTAssertEqual(resendJson["emailProvider"] as? String, "resend")
        XCTAssertEqual(resendJson["resendApiKey"] as? String, "re_test_key")
        XCTAssertNil(resendJson["smtpHost"])
        XCTAssertNil(resendJson["smtpPass"])

        let smtpClearDraft = TestEmailDraft(
            to: "test@example.com",
            emailProvider: .smtp,
            emailFromAddress: "noreply@example.com",
            emailFromName: "",
            resendApiKeyInput: "ignored",
            clearResendApiKey: true,
            smtpHost: "  relay.example.com  ",
            smtpPort: 465,
            smtpSecure: true,
            smtpUser: "  mailer  ",
            smtpPassInput: "ignored",
            clearSmtpPassword: true
        )
        XCTAssertNil(SettingsPayloadBuilder.validateTestEmailDraft(smtpClearDraft))
        let smtpJson = try encodeToDictionary(SettingsPayloadBuilder.buildTestEmailPayload(smtpClearDraft))
        XCTAssertEqual(smtpJson["emailFromName"] as? String, "bro-watch")
        XCTAssertEqual(smtpJson["smtpHost"] as? String, "relay.example.com")
        XCTAssertEqual(smtpJson["smtpPort"] as? Int, 465)
        XCTAssertEqual(smtpJson["smtpSecure"] as? Bool, true)
        XCTAssertEqual(smtpJson["clearSmtpPassword"] as? Bool, true)
        XCTAssertNil(smtpJson["smtpPass"])
        XCTAssertNil(smtpJson["resendApiKey"])
        XCTAssertNil(smtpJson["clearResendApiKey"])
    }

    // MARK: - OpenSubtitles Settings & Test Payloads

    func testOpenSubtitlesLanguageValidationAndParsing() {
        XCTAssertTrue(SettingsPayloadBuilder.isValidSubtitleLanguageCode("en"))
        XCTAssertTrue(SettingsPayloadBuilder.isValidSubtitleLanguageCode("zh-cn"))
        XCTAssertTrue(SettingsPayloadBuilder.isValidSubtitleLanguageCode("ZH-TW"))
        XCTAssertTrue(SettingsPayloadBuilder.isValidSubtitleLanguageCode("pt-br"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidSubtitleLanguageCode("e"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidSubtitleLanguageCode("en/us"))
        XCTAssertFalse(SettingsPayloadBuilder.isValidSubtitleLanguageCode("english_long_code"))

        let parsed = SettingsPayloadBuilder.parseSubtitleLanguagesInput(" EN, zh-cn ; zh-tw , bad/code , en ")
        XCTAssertEqual(parsed.valid, ["en", "zh-cn", "zh-tw"])
        XCTAssertEqual(parsed.invalid, ["bad/code"])
    }

    func testOpenSubtitlesPayloadWriteOnlySecretsAndClearFlags() throws {
        // Blank secrets are omitted so existing server secrets are preserved
        let keepDraft = OpenSubtitlesDraft(
            apiKeyInput: "   ",
            clearApiKey: false,
            username: "  subuser  ",
            passwordInput: "   ",
            clearPassword: false,
            preferredLanguages: ["EN", "zh-cn", "en", "zh-tw"]
        )
        XCTAssertNil(SettingsPayloadBuilder.validateOpenSubtitlesDraft(keepDraft))
        let keepJson = try encodeToDictionary(SettingsPayloadBuilder.buildOpenSubtitlesUpdatePayload(keepDraft))
        XCTAssertEqual(keepJson["opensubtitlesUsername"] as? String, "subuser")
        XCTAssertEqual(keepJson["subtitlePreferredLanguages"] as? [String], ["en", "zh-cn", "zh-tw"])
        XCTAssertNil(keepJson["opensubtitlesApiKey"])
        XCTAssertNil(keepJson["clearOpensubtitlesApiKey"])
        XCTAssertNil(keepJson["opensubtitlesPassword"])
        XCTAssertNil(keepJson["clearOpensubtitlesPassword"])

        // Clear flags are mutually exclusive with raw secret values
        let clearDraft = OpenSubtitlesDraft(
            apiKeyInput: "ignored-key",
            clearApiKey: true,
            username: "   ",
            passwordInput: "ignored-pass",
            clearPassword: true,
            preferredLanguages: ["en"]
        )
        XCTAssertNil(SettingsPayloadBuilder.validateOpenSubtitlesDraft(clearDraft))
        let clearJson = try encodeToDictionary(SettingsPayloadBuilder.buildOpenSubtitlesUpdatePayload(clearDraft))
        XCTAssertTrue(clearJson["opensubtitlesUsername"] is NSNull)
        XCTAssertEqual(clearJson["clearOpensubtitlesApiKey"] as? Bool, true)
        XCTAssertNil(clearJson["opensubtitlesApiKey"])
        XCTAssertEqual(clearJson["clearOpensubtitlesPassword"] as? Bool, true)
        XCTAssertNil(clearJson["opensubtitlesPassword"])

        // Test payload strictly encodes candidate credentials
        let testDraft = TestOpenSubtitlesDraft(
            apiKeyInput: "  os_key_123  ",
            clearApiKey: false,
            username: "  admin  ",
            passwordInput: "  secret  ",
            clearPassword: false
        )
        let testJson = try encodeToDictionary(SettingsPayloadBuilder.buildTestOpenSubtitlesPayload(testDraft))
        XCTAssertEqual(testJson["opensubtitlesApiKey"] as? String, "os_key_123")
        XCTAssertEqual(testJson["opensubtitlesUsername"] as? String, "admin")
        XCTAssertEqual(testJson["opensubtitlesPassword"] as? String, "secret")
        XCTAssertNil(testJson["clearOpensubtitlesApiKey"])
        XCTAssertNil(testJson["clearOpensubtitlesPassword"])
    }

    // MARK: - OpenList Settings Validation & Payloads (T04)

    func testOpenListDraftValidation() {
        let validKeep = OpenListDraft(
            openlistEnabled: true,
            openlistUrl: "  http://192.168.1.50:5244/  ",
            tokenInput: "   ",
            clearToken: false,
            openlistDownloadMode: .proxy
        )
        XCTAssertNil(SettingsPayloadBuilder.validateOpenListDraft(validKeep))

        let validBlankUrl = OpenListDraft(
            openlistEnabled: false,
            openlistUrl: "   ",
            tokenInput: "",
            clearToken: true,
            openlistDownloadMode: .direct
        )
        XCTAssertNil(SettingsPayloadBuilder.validateOpenListDraft(validBlankUrl))

        let invalidScheme = OpenListDraft(
            openlistEnabled: true,
            openlistUrl: "ftp://openlist.local:5244",
            tokenInput: "",
            clearToken: false,
            openlistDownloadMode: .proxy
        )
        XCTAssertNotNil(SettingsPayloadBuilder.validateOpenListDraft(invalidScheme))

        let invalidUrl = OpenListDraft(
            openlistEnabled: true,
            openlistUrl: "not-a-url",
            tokenInput: "",
            clearToken: false,
            openlistDownloadMode: .proxy
        )
        XCTAssertNotNil(SettingsPayloadBuilder.validateOpenListDraft(invalidUrl))

        let conflictingToken = OpenListDraft(
            openlistEnabled: true,
            openlistUrl: "https://openlist.example.com",
            tokenInput: "new-secret-token",
            clearToken: true,
            openlistDownloadMode: .proxy
        )
        XCTAssertNotNil(SettingsPayloadBuilder.validateOpenListDraft(conflictingToken))

        let conflictingTest = TestOpenListDraft(
            openlistUrl: "https://openlist.example.com",
            tokenInput: "new-secret-token",
            clearToken: true
        )
        XCTAssertNotNil(SettingsPayloadBuilder.validateTestOpenListDraft(conflictingTest))

        let oversizedToken = OpenListDraft(
            openlistEnabled: true,
            openlistUrl: "https://openlist.example.com",
            tokenInput: String(repeating: "x", count: SettingsPayloadBuilder.maxSecretLength + 1),
            clearToken: false,
            openlistDownloadMode: .proxy
        )
        XCTAssertNotNil(SettingsPayloadBuilder.validateOpenListDraft(oversizedToken))
    }

    func testOpenListUpdateAndTestPayloadStrictWireEncoding() throws {
        // Blank token is omitted so server preserves stored secret; trailing slashes stripped
        let keepDraft = OpenListDraft(
            openlistEnabled: true,
            openlistUrl: "  http://192.168.1.50:5244///  ",
            tokenInput: "   ",
            clearToken: false,
            openlistDownloadMode: .proxy
        )
        let keepJson = try encodeToDictionary(SettingsPayloadBuilder.buildOpenListUpdatePayload(keepDraft))
        XCTAssertEqual(keepJson["openlistEnabled"] as? Bool, true)
        XCTAssertEqual(keepJson["openlistUrl"] as? String, "http://192.168.1.50:5244")
        XCTAssertEqual(keepJson["openlistDownloadMode"] as? String, "proxy")
        XCTAssertNil(keepJson["openlistToken"])
        XCTAssertNil(keepJson["clearOpenlistToken"])
        XCTAssertEqual(keepJson.count, 3)

        // New token sent without clear flag
        let tokenDraft = OpenListDraft(
            openlistEnabled: true,
            openlistUrl: "https://openlist.example.com",
            tokenInput: "  admin-token-xyz  ",
            clearToken: false,
            openlistDownloadMode: .direct
        )
        let tokenJson = try encodeToDictionary(SettingsPayloadBuilder.buildOpenListUpdatePayload(tokenDraft))
        XCTAssertEqual(tokenJson["openlistToken"] as? String, "admin-token-xyz")
        XCTAssertNil(tokenJson["clearOpenlistToken"])
        XCTAssertEqual(tokenJson["openlistDownloadMode"] as? String, "direct")

        // Clear flag encodes exclusively; blank URL encodes null
        let clearDraft = OpenListDraft(
            openlistEnabled: false,
            openlistUrl: "   ",
            tokenInput: "ignored",
            clearToken: true,
            openlistDownloadMode: .proxy
        )
        let clearJson = try encodeToDictionary(SettingsPayloadBuilder.buildOpenListUpdatePayload(clearDraft))
        XCTAssertEqual(clearJson["openlistEnabled"] as? Bool, false)
        XCTAssertTrue(clearJson["openlistUrl"] is NSNull)
        XCTAssertEqual(clearJson["clearOpenlistToken"] as? Bool, true)
        XCTAssertNil(clearJson["openlistToken"])

        // Default TestOpenListPayload omits all fields (tests saved server config)
        let emptyTestJson = try encodeToDictionary(TestOpenListPayload())
        XCTAssertTrue(emptyTestJson.isEmpty)

        // Draft test payload sends candidate overrides
        let testDraft = TestOpenListDraft(
            openlistUrl: "  http://192.168.1.50:5244/  ",
            tokenInput: "  candidate-tok  ",
            clearToken: false
        )
        let testJson = try encodeToDictionary(SettingsPayloadBuilder.buildTestOpenListPayload(testDraft))
        XCTAssertEqual(testJson["openlistUrl"] as? String, "http://192.168.1.50:5244")
        XCTAssertEqual(testJson["openlistToken"] as? String, "candidate-tok")
        XCTAssertNil(testJson["clearOpenlistToken"])
    }

    // MARK: - Backward-Compatible Decoding & Multi-Source Wire Contracts (T04)

    func testPublicSettingsAndDownloadDefaultsDecodePreAndPostT01Payloads() throws {
        let legacyPublicSettingsJSON = """
        {
          "hasAIOStreamsUrl": true,
          "aiostreamsHostHint": "addon.example.com",
          "jellyfinEnabled": false,
          "jellyfinUrl": null,
          "hasJellyfinApiKey": false,
          "jellyfinNamingEnabled": true,
          "jellyfinExcludedLibraryIds": [],
          "jellyfinExcludedTags": [],
          "libraryRoots": [],
          "maxConcurrentDownloads": 3,
          "downloadSplit": 16,
          "downloadSpeedLimit": "0",
          "downloadPerFileSpeedLimit": "0",
          "cachedOnlyDefault": true,
          "creditsEnabled": true,
          "defaultDailyCredits": 5,
          "serverTimezone": "UTC",
          "emailEnabled": false,
          "emailProvider": "resend",
          "emailFromAddress": null,
          "emailFromName": "bro-watch",
          "hasResendApiKey": false,
          "smtpHost": null,
          "smtpPort": 587,
          "smtpSecure": false,
          "smtpUser": null,
          "hasSmtpPassword": false,
          "adminEmailRecipients": [],
          "adminDigest": {"mode": "debounce", "debounceMinutes": 10, "maxWaitMinutes": 60, "intervalHours": 4, "dailyTime": "09:00"},
          "userDigest": {"mode": "debounce", "debounceMinutes": 5, "maxWaitMinutes": 30, "intervalHours": 4, "dailyTime": "09:00"},
          "suppressEmailIfReadInApp": true,
          "notifyAdminOnDownloadFailed": false
        }
        """
        let legacySettings = try JSONDecoder().decode(PublicSettings.self, from: Data(legacyPublicSettingsJSON.utf8))
        XCTAssertFalse(legacySettings.openlistEnabled)
        XCTAssertNil(legacySettings.openlistUrl)
        XCTAssertFalse(legacySettings.hasOpenlistToken)
        XCTAssertEqual(legacySettings.openlistDownloadMode, .proxy)

        let postT01PublicSettingsJSON = legacyPublicSettingsJSON.replacingOccurrences(
            of: "\"notifyAdminOnDownloadFailed\": false",
            with: """
            "notifyAdminOnDownloadFailed": false,
            "openlistEnabled": true,
            "openlistUrl": "http://openlist.local:5244",
            "hasOpenlistToken": true,
            "openlistDownloadMode": "direct"
            """
        )
        let postSettings = try JSONDecoder().decode(PublicSettings.self, from: Data(postT01PublicSettingsJSON.utf8))
        XCTAssertTrue(postSettings.openlistEnabled)
        XCTAssertEqual(postSettings.openlistUrl, "http://openlist.local:5244")
        XCTAssertTrue(postSettings.hasOpenlistToken)
        XCTAssertEqual(postSettings.openlistDownloadMode, .direct)

        let unknownModeJSON = legacyPublicSettingsJSON.replacingOccurrences(
            of: "\"notifyAdminOnDownloadFailed\": false",
            with: "\"notifyAdminOnDownloadFailed\": false, \"openlistDownloadMode\": \"future_mode\""
        )
        let unknownModeSettings = try JSONDecoder().decode(PublicSettings.self, from: Data(unknownModeJSON.utf8))
        XCTAssertEqual(unknownModeSettings.openlistDownloadMode, .proxy)

        let legacyDefaults = try JSONDecoder().decode(
            DownloadDefaultsSettings.self,
            from: Data(#"{"cachedOnlyDefault":true,"jellyfinNamingEnabled":true}"#.utf8)
        )
        XCTAssertFalse(legacyDefaults.hasAIOStreamsUrl)
        XCTAssertFalse(legacyDefaults.openlistEnabled)
        XCTAssertEqual(legacyDefaults.openlistDownloadMode, .proxy)

        let postDefaults = try JSONDecoder().decode(
            DownloadDefaultsSettings.self,
            from: Data(#"{"hasAIOStreamsUrl":true,"openlistEnabled":true,"openlistDownloadMode":"direct"}"#.utf8)
        )
        XCTAssertTrue(postDefaults.hasAIOStreamsUrl)
        XCTAssertTrue(postDefaults.openlistEnabled)
        XCTAssertEqual(postDefaults.openlistDownloadMode, .direct)
    }

    func testDownloadDTODefensiveDecodingAndUnknownFallbacks() throws {
        let legacyDownloadJSON = """
        {
          "id": 10,
          "mediaType": "movie",
          "imdbId": "tt0133093",
          "title": "The Matrix",
          "status": "downloading"
        }
        """
        let legacy = try JSONDecoder().decode(DownloadDTO.self, from: Data(legacyDownloadJSON.utf8))
        XCTAssertEqual(legacy.sourceProvider, .aiostreams)
        XCTAssertEqual(legacy.fileRole, .video)

        let openlistDownloadJSON = """
        {
          "id": 11,
          "mediaType": "series",
          "imdbId": "tt11280740",
          "title": "Severance",
          "status": "queued",
          "sourceProvider": "openlist",
          "fileRole": "uncategorized"
        }
        """
        let openlist = try JSONDecoder().decode(DownloadDTO.self, from: Data(openlistDownloadJSON.utf8))
        XCTAssertEqual(openlist.sourceProvider, .openlist)
        XCTAssertEqual(openlist.fileRole, .uncategorized)

        let futureDownloadJSON = """
        {
          "id": 12,
          "mediaType": "movie",
          "imdbId": "tt0133093",
          "title": "The Matrix",
          "status": "completed",
          "sourceProvider": "webdav_v2",
          "fileRole": "artwork"
        }
        """
        let future = try JSONDecoder().decode(DownloadDTO.self, from: Data(futureDownloadJSON.utf8))
        XCTAssertEqual(future.sourceProvider, .unknown("webdav_v2"))
        XCTAssertEqual(future.fileRole, .unknown("artwork"))
    }

    func testMultiSourceEnqueueFulfillPreviewAndRetryStrictEncoding() throws {
        let extSub = ExternalSubtitleInputPayload(
            language: "zh-cn",
            extension: ".ass",
            originalFilename: "Show.S01E01.chs.ass",
            sourceRef: .openlist(path: "/quark/Show/Show.S01E01.chs.ass")
        )

        // EnqueueDownloadPayload omits sourceUrl when nil/blank and encodes sourceRef + externalSubtitles
        let openlistEnqueue = EnqueueDownloadPayload(
            requestId: nil,
            requestItemId: nil,
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            season: 1,
            episode: 1,
            episodeTitle: "Good News About Hell",
            sourceUrl: "   ",
            sourceHeaders: nil,
            sourceFingerprint: nil,
            destinationBaseDir: "/media/tv",
            originalFilename: "Show.S01E01.mkv",
            extension: ".mkv",
            useJellyfinNaming: true,
            smartNaming: true,
            collisionPolicy: .error,
            expectedBytes: 1_200_000_000,
            sourceRef: .openlist(path: "/quark/Show/Show.S01E01.mkv"),
            sourceProvider: .openlist,
            fileRole: .video,
            skipRedirectResolve: true,
            splitOverride: 4,
            externalSubtitles: [extSub]
        )
        let enqueueJson = try encodeToDictionary(openlistEnqueue)
        XCTAssertNil(enqueueJson["sourceUrl"])
        let refObj = try XCTUnwrap(enqueueJson["sourceRef"] as? [String: Any])
        XCTAssertEqual(refObj["kind"] as? String, "openlist")
        XCTAssertEqual(refObj["path"] as? String, "/quark/Show/Show.S01E01.mkv")
        XCTAssertEqual(enqueueJson["sourceProvider"] as? String, "openlist")
        XCTAssertEqual(enqueueJson["fileRole"] as? String, "video")
        XCTAssertEqual(enqueueJson["skipRedirectResolve"] as? Bool, true)
        XCTAssertEqual(enqueueJson["splitOverride"] as? Int, 4)
        let extSubs = try XCTUnwrap(enqueueJson["externalSubtitles"] as? [[String: Any]])
        XCTAssertEqual(extSubs.count, 1)
        XCTAssertEqual(extSubs[0]["language"] as? String, "zh-cn")
        XCTAssertNil(extSubs[0]["sourceUrl"])

        // Uncategorized enqueue omits subtitles and externalSubtitles even if supplied
        let uncatEnqueue = EnqueueDownloadPayload(
            requestId: nil,
            requestItemId: nil,
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            season: nil,
            episode: nil,
            episodeTitle: nil,
            sourceUrl: nil,
            sourceHeaders: nil,
            sourceFingerprint: nil,
            destinationBaseDir: "/media/tv",
            originalFilename: "README.txt",
            extension: ".txt",
            useJellyfinNaming: true,
            smartNaming: true,
            collisionPolicy: .error,
            expectedBytes: 256,
            sourceRef: .openlist(path: "/quark/Show/README.txt"),
            sourceProvider: .openlist,
            fileRole: .uncategorized,
            externalSubtitles: [extSub]
        )
        let uncatJson = try encodeToDictionary(uncatEnqueue)
        XCTAssertEqual(uncatJson["fileRole"] as? String, "uncategorized")
        XCTAssertNil(uncatJson["externalSubtitles"])
        XCTAssertNil(uncatJson["subtitles"])

        // FulfillStreamPayload omits url when nil and never carries fileRole or externalSubtitles
        let fulfillStream = FulfillStreamPayload(
            url: nil,
            originalFilename: "Show.S01E01.mkv",
            extension: ".mkv",
            sourceRef: .openlist(path: "/quark/Show/Show.S01E01.mkv"),
            sourceProvider: .openlist,
            skipRedirectResolve: true,
            splitOverride: 8
        )
        let streamJson = try encodeToDictionary(fulfillStream)
        XCTAssertNil(streamJson["url"])
        XCTAssertNil(streamJson["fileRole"])
        XCTAssertNil(streamJson["externalSubtitles"])
        XCTAssertEqual((streamJson["sourceRef"] as? [String: Any])?["path"] as? String, "/quark/Show/Show.S01E01.mkv")
        XCTAssertEqual(streamJson["sourceProvider"] as? String, "openlist")
        XCTAssertEqual(streamJson["skipRedirectResolve"] as? Bool, true)
        XCTAssertEqual(streamJson["splitOverride"] as? Int, 8)

        // FulfillDispositionPayload encodes externalSubtitles only for .download
        let downloadDisposition = FulfillDispositionPayload(
            requestItemId: 42,
            action: .download,
            stream: fulfillStream,
            destination: FulfillDestinationPayload(dir: "/media/tv", useJellyfinNaming: true, smartNaming: true, collisionPolicy: .error),
            subtitles: nil,
            externalSubtitles: [extSub],
            note: nil,
            reason: nil
        )
        let dispJson = try encodeToDictionary(downloadDisposition)
        let dispExtSubs = try XCTUnwrap(dispJson["externalSubtitles"] as? [[String: Any]])
        XCTAssertEqual(dispExtSubs.count, 1)

        let pendingDisposition = FulfillDispositionPayload(
            requestItemId: 43,
            action: .pending,
            stream: nil,
            destination: nil,
            subtitles: nil,
            externalSubtitles: [extSub],
            note: nil,
            reason: nil
        )
        let pendingJson = try encodeToDictionary(pendingDisposition)
        XCTAssertNil(pendingJson["externalSubtitles"])

        // PreviewPathPayload encodes fileRole when set and omits when nil
        let previewUncat = PreviewPathPayload(
            baseDir: "/media/tv",
            mediaType: .series,
            title: "Severance",
            year: "2022",
            season: nil,
            episode: nil,
            episodeTitle: nil,
            originalFilename: "README.txt",
            extension: ".txt",
            useJellyfinNaming: true,
            smartNaming: true,
            collisionPolicy: .error,
            fileRole: .uncategorized
        )
        let previewJson = try encodeToDictionary(previewUncat)
        XCTAssertEqual(previewJson["fileRole"] as? String, "uncategorized")

        // RetryDownloadPayload encodes skipRedirectResolve & splitOverride and omits blank url
        let retryPayload = RetryDownloadPayload(
            url: "   ",
            skipRedirectResolve: true,
            splitOverride: 4
        )
        let retryJson = try encodeToDictionary(retryPayload)
        XCTAssertNil(retryJson["url"])
        XCTAssertEqual(retryJson["skipRedirectResolve"] as? Bool, true)
        XCTAssertEqual(retryJson["splitOverride"] as? Int, 4)
    }

    func testExternalSourceModelsEncodeAndDecodeWithUnknownFallbacks() throws {
        let listReq = try encodeToDictionary(OpenListListPayload(path: "/quark/JDrama", refresh: true, page: 1, perPage: 200))
        XCTAssertEqual(listReq["path"] as? String, "/quark/JDrama")
        XCTAssertEqual(listReq["refresh"] as? Bool, true)
        XCTAssertEqual(listReq["perPage"] as? Int, 200)

        let listResp = try JSONDecoder().decode(
            OpenListListResponse.self,
            from: Data(#"{"path":"/quark","parentPath":"/","total":2,"entries":[{"name":"ep01.mp4","path":"/quark/ep01.mp4","isDir":false,"sizeBytes":1200000000,"modifiedAt":"2026-12-28T00:00:00Z","extension":".mp4","detectedRole":"video"},{"name":"mystery.bin","path":"/quark/mystery.bin","isDir":false,"sizeBytes":42,"modifiedAt":null,"extension":".bin","detectedRole":"future_role"}]}"#.utf8)
        )
        XCTAssertEqual(listResp.entries.count, 2)
        XCTAssertEqual(listResp.entries[0].detectedRole, .video)
        XCTAssertEqual(listResp.entries[1].detectedRole, .unknown("future_role"))

        let mapResp = try JSONDecoder().decode(
            MapEpisodesResponse.self,
            from: Data(#"{"mediaType":"series","imdbId":"tt1234567","seasonHint":1,"episodeOffset":0,"items":[{"id":"f1","filename":"Show 第01集.mp4","sizeBytes":1200,"extension":".mp4","role":"video","season":1,"episode":1,"rawParsedEpisode":1,"subtitleLanguage":null,"requestItemId":42,"confidence":"high","inLibrary":false,"alreadyDownloaded":false,"skipReason":"future_skip","action":"download"}]}"#.utf8)
        )
        XCTAssertEqual(mapResp.items.count, 1)
        XCTAssertEqual(mapResp.items[0].role, .video)
        XCTAssertEqual(mapResp.items[0].confidence, .high)
        XCTAssertEqual(mapResp.items[0].skipReason, .unknown("future_skip"))
        XCTAssertEqual(mapResp.items[0].action, .download)

        let probeResp = try JSONDecoder().decode(
            ProbeURLsResponse.self,
            from: Data(#"{"results":[{"id":"u1","ok":true,"filename":"ep01.mkv","extension":".mkv","sizeBytes":5000,"contentType":"video/x-matroska"}]}"#.utf8)
        )
        XCTAssertEqual(probeResp.results.first?.ok, true)
        XCTAssertEqual(probeResp.results.first?.extension, ".mkv")

        let installReq = try encodeToDictionary(
            InstallExternalSubtitlesPayload(
                mediaType: .series,
                imdbId: "tt1234567",
                title: "Show",
                year: "2025",
                destinationBaseDir: "/media/tv",
                useJellyfinNaming: true,
                smartNaming: true,
                items: [
                    StandaloneExternalSubtitleItemPayload(
                        season: 1,
                        episode: 1,
                        language: "zh-cn",
                        extension: ".ass",
                        sourceRef: .openlist(path: "/quark/Show/01.chs.ass")
                    )
                ]
            )
        )
        XCTAssertEqual(installReq["mediaType"] as? String, "series")
        let installResp = try JSONDecoder().decode(
            InstallExternalSubtitlesResponse.self,
            from: Data(#"{"results":[{"status":"saved","season":1,"episode":1,"language":"zh-cn","extension":".ass","matchedExistingVideo":true,"finalPath":"/media/tv/Show/S01E01.zh-cn.ass","filename":"S01E01.zh-cn.ass"}],"warnings":[]}"#.utf8)
        )
        XCTAssertEqual(installResp.results.first?.status, .saved)
        XCTAssertEqual(installResp.results.first?.matchedExistingVideo, true)
    }

    // MARK: - Dynamic Fulfillment Provider Registry (T04)

    func testFulfillmentProviderDTODecodesUnknownEnumsAndSyntheticFourthProvider() throws {
        let json = #"""
        {
          "providers": [
            {
              "id": "aiostreams",
              "displayName": "AIOStreams",
              "shortLabel": "AIOStreams",
              "description": "Search cached debrid streams.",
              "icon": "sparkles",
              "accentToken": "cyan",
              "showBadge": true,
              "order": 10,
              "enabled": true,
              "configured": true,
              "uiKind": "stream_search",
              "retryStrategy": "auto_refetch_stream",
              "supportsTest": true,
              "endpoints": { "browse": null, "probe": null, "test": "/api/providers/aiostreams/test" },
              "configSchema": [
                {
                  "key": "manifestUrl",
                  "label": "Manifest URL",
                  "type": "url",
                  "sensitive": true,
                  "requiredWhenEnabled": true,
                  "requiredForTest": true,
                  "maxLength": 2048
                }
              ],
              "config": { "cachedOnlyDefault": true },
              "secretFields": { "manifestUrl": { "hasValue": true, "hint": "addon.example.com" } },
              "downloadLimits": { "maxConcurrentDownloads": null, "maxSpeedLimit": null, "perFileSpeedLimit": null, "split": null }
            },
            {
              "id": "pikpak",
              "displayName": "PikPak Cloud",
              "shortLabel": "PikPak",
              "description": "Synthetic 4th provider for extensibility testing.",
              "icon": "unrecognized_future_icon",
              "accentToken": "indigo",
              "showBadge": true,
              "order": 40,
              "enabled": true,
              "configured": true,
              "uiKind": "future_cloud_ui",
              "retryStrategy": "future_retry_mode",
              "supportsTest": true,
              "endpoints": { "browse": "/api/providers/pikpak/list", "probe": null, "test": "/api/providers/pikpak/test" },
              "configSchema": [
                { "key": "endpoint", "label": "Endpoint", "type": "url", "sensitive": true, "requiredWhenEnabled": true, "requiredForTest": true, "maxLength": 512 },
                { "key": "region", "label": "Region", "type": "select", "defaultValue": "us", "options": [{"value": "us", "label": "US"}, {"value": "ap", "label": "AP"}] },
                { "key": "retries", "label": "Retries", "type": "number", "defaultValue": 3 },
                { "key": "notes", "label": "Notes", "type": "multiline_future", "defaultValue": "hello" }
              ],
              "config": { "region": "ap", "retries": 5, "notes": "custom" },
              "secretFields": { "endpoint": { "hasValue": true, "hint": "pikpak.example.com" } },
              "downloadLimits": { "maxConcurrentDownloads": 2, "maxSpeedLimit": "20M", "perFileSpeedLimit": "0", "split": 8 }
            }
          ],
          "globalLimits": {
            "maxConcurrentDownloads": 4,
            "downloadSpeedLimit": "50M",
            "downloadPerFileSpeedLimit": "15M",
            "downloadSplit": 16
          }
        }
        """#

        let decoded = try JSONDecoder().decode(ProvidersListResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.providers.count, 2)
        XCTAssertEqual(decoded.globalLimits?.maxConcurrentDownloads, 4)
        XCTAssertEqual(decoded.globalLimits?.downloadSpeedLimit, "50M")

        let aio = decoded.providers[0]
        XCTAssertEqual(aio.uiKind, .streamSearch)
        XCTAssertEqual(aio.retryStrategy, .autoRefetchStream)
        XCTAssertTrue(aio.showBadge)
        XCTAssertEqual(aio.configSchema.first?.type, .url)
        XCTAssertEqual(aio.configSchema.first?.sensitive, true)
        XCTAssertEqual(aio.configSchema.first?.isSensitive, true)
        XCTAssertEqual(aio.configSchema.first?.requiredWhenEnabled, true)
        XCTAssertEqual(aio.configSchema.first?.requiredForTest, true)
        XCTAssertEqual(aio.configSchema.first?.maxLength, 2048)

        let pikpak = decoded.providers[1]
        XCTAssertEqual(pikpak.id, "pikpak")
        XCTAssertEqual(pikpak.uiKind, .unknown("future_cloud_ui"))
        XCTAssertEqual(pikpak.retryStrategy, .unknown("future_retry_mode"))
        XCTAssertEqual(pikpak.sfSymbolName, "shippingbox.fill")
        XCTAssertEqual(pikpak.configSchema.last?.type, .unknown("multiline_future"))
        XCTAssertTrue(pikpak.downloadLimits.hasCustomOverrides)
        XCTAssertEqual(
            pikpak.downloadLimits.summaryTokens,
            ["Max 2 concurrent", "Total 20M", "Per-file unlimited", "8 connections"]
        )

        let hydrated = ProviderDraft.hydrate(from: pikpak)
        XCTAssertTrue(hydrated.enabled)
        XCTAssertEqual(hydrated.stringValues["endpoint"], "")
        XCTAssertEqual(hydrated.stringValues["region"], "ap")
        XCTAssertEqual(hydrated.stringValues["retries"], "5")
        XCTAssertEqual(hydrated.stringValues["notes"], "custom")
        XCTAssertTrue(hydrated.limits.useCustomConcurrency)
        XCTAssertEqual(hydrated.limits.maxConcurrentDownloads, 2)
        XCTAssertTrue(hydrated.limits.useCustomMaxSpeed)
        XCTAssertEqual(hydrated.limits.maxSpeedValue, "20")
        XCTAssertEqual(hydrated.limits.perFileSpeedMode, .unlimited)
        XCTAssertTrue(hydrated.limits.useCustomSplit)
        XCTAssertEqual(hydrated.limits.split, 8)
    }

    func testDownloadSourceRefKindOpenEnumAndPublicSettingsDefensiveDecoding() throws {
        let openlistRef = try JSONDecoder().decode(
            DownloadSourceRef.self,
            from: Data(#"{"kind":"openlist","path":"/baidu/movie.mkv"}"#.utf8)
        )
        XCTAssertEqual(openlistRef.kind, .openlist)

        let futureRef = try JSONDecoder().decode(
            DownloadSourceRef.self,
            from: Data(#"{"kind":"pikpak","path":"/pp/movie.mkv"}"#.utf8)
        )
        XCTAssertEqual(futureRef.kind, .unknown("pikpak"))
        let encodedFuture = try encodeToDictionary(futureRef)
        XCTAssertEqual(encodedFuture["kind"] as? String, "pikpak")

        let minimalSettings = try JSONDecoder().decode(PublicSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(minimalSettings.hasAIOStreamsUrl)
        XCTAssertEqual(minimalSettings.maxConcurrentDownloads, 3)
        XCTAssertEqual(minimalSettings.downloadSplit, 16)
        XCTAssertEqual(minimalSettings.downloadSpeedLimit, "0")
        XCTAssertEqual(minimalSettings.downloadPerFileSpeedLimit, "0")
        XCTAssertTrue(minimalSettings.cachedOnlyDefault)
        XCTAssertEqual(minimalSettings.emailProvider, .resend)
        XCTAssertEqual(minimalSettings.openlistDownloadMode, .proxy)
    }

    func testFulfillmentProviderFallbackSynthesisForV040Servers() throws {
        let settings = PublicSettings(
            hasAIOStreamsUrl: true,
            aiostreamsHostHint: "addon.legacy.test",
            jellyfinEnabled: false,
            jellyfinUrl: nil,
            hasJellyfinApiKey: false,
            jellyfinNamingEnabled: true,
            jellyfinExcludedLibraryIds: [],
            jellyfinExcludedTags: [],
            libraryRoots: [],
            maxConcurrentDownloads: 3,
            downloadSplit: 16,
            downloadSpeedLimit: "0",
            downloadPerFileSpeedLimit: "0",
            cachedOnlyDefault: false,
            creditsEnabled: false,
            defaultDailyCredits: 5,
            serverTimezone: "UTC",
            emailEnabled: false,
            emailProvider: .resend,
            emailFromAddress: nil,
            emailFromName: "bro-watch",
            hasResendApiKey: false,
            smtpHost: nil,
            smtpPort: 587,
            smtpSecure: false,
            smtpUser: nil,
            hasSmtpPassword: false,
            adminEmailRecipients: [],
            adminDigest: SettingsPayloadBuilder.defaultAdminDigest,
            userDigest: SettingsPayloadBuilder.defaultUserDigest,
            suppressEmailIfReadInApp: true,
            notifyAdminOnDownloadFailed: false,
            openlistEnabled: true,
            openlistUrl: "http://openlist.local:5244",
            hasOpenlistToken: true,
            openlistDownloadMode: .direct
        )

        let providers = FulfillmentProviderFallback.synthesize(from: settings)
        XCTAssertEqual(providers.map(\.id), ["aiostreams", "openlist", "direct_url"])
        XCTAssertTrue(providers[0].enabled)
        XCTAssertTrue(providers[0].configured)
        XCTAssertEqual(providers[0].secretFields["manifestUrl"]?.hint, "addon.legacy.test")
        XCTAssertEqual(providers[0].config["cachedOnlyDefault"], .bool(false))
        XCTAssertEqual(providers[0].endpoints.test, "/api/settings/test-aiostreams")

        XCTAssertTrue(providers[1].enabled)
        XCTAssertTrue(providers[1].configured)
        XCTAssertEqual(providers[1].endpoints.browse, "/api/openlist/list")
        XCTAssertEqual(providers[1].endpoints.test, "/api/settings/test-openlist")
        XCTAssertEqual(providers[1].config["downloadMode"], .string("direct"))
        XCTAssertEqual(providers[1].secretFields["token"]?.hasValue, true)

        XCTAssertTrue(providers[2].enabled)
        XCTAssertTrue(providers[2].configured)
        XCTAssertFalse(providers[2].supportsTest)
        XCTAssertTrue(providers[2].configSchema.isEmpty)

        let defaultsFallback = FulfillmentProviderFallback.synthesize(
            from: DownloadDefaultsSettings(
                cachedOnlyDefault: true,
                hasAIOStreamsUrl: false,
                openlistEnabled: true,
                openlistUrl: nil,
                openlistDownloadMode: .proxy
            )
        )
        XCTAssertFalse(defaultsFallback[0].configured)
        XCTAssertFalse(defaultsFallback[1].configured)
        XCTAssertEqual(defaultsFallback[1].endpoints.browse, "/api/openlist/list")
        XCTAssertTrue(defaultsFallback[2].configured)

        let legacyManifestNormalized = ProviderTestResultDTO.fromLegacyManifestTest(
            ManifestTestResult(ok: true, addonName: "Demo", version: "1.0", hostHint: "addon.test", resources: ["stream"], error: nil)
        )
        XCTAssertTrue(legacyManifestNormalized.ok)
        XCTAssertEqual(legacyManifestNormalized.details?.count, 4)

        let legacyOpenListNormalized = ProviderTestResultDTO.fromLegacyOpenListTest(
            OpenListTestResult(ok: true, drives: [OpenListTestDrive(name: "baidu", path: "/baidu")], error: nil)
        )
        XCTAssertTrue(legacyOpenListNormalized.ok)
        XCTAssertEqual(legacyOpenListNormalized.items?.first?.path, "/baidu")
    }

    func testProviderSettingsPayloadBuilderValidationLimitsAndLegacyRouting() throws {
        let providers = FulfillmentProviderFallback.synthesize(
            from: PublicSettings(
                hasAIOStreamsUrl: true,
                aiostreamsHostHint: "addon.example.com",
                jellyfinEnabled: false,
                jellyfinUrl: nil,
                hasJellyfinApiKey: false,
                jellyfinNamingEnabled: true,
                jellyfinExcludedLibraryIds: [],
                jellyfinExcludedTags: [],
                libraryRoots: [],
                maxConcurrentDownloads: 3,
                downloadSplit: 16,
                downloadSpeedLimit: "50M",
                downloadPerFileSpeedLimit: "15M",
                cachedOnlyDefault: true,
                creditsEnabled: false,
                defaultDailyCredits: 5,
                serverTimezone: "UTC",
                emailEnabled: false,
                emailProvider: .resend,
                emailFromAddress: nil,
                emailFromName: "bro-watch",
                hasResendApiKey: false,
                smtpHost: nil,
                smtpPort: 587,
                smtpSecure: false,
                smtpUser: nil,
                hasSmtpPassword: false,
                adminEmailRecipients: [],
                adminDigest: SettingsPayloadBuilder.defaultAdminDigest,
                userDigest: SettingsPayloadBuilder.defaultUserDigest,
                suppressEmailIfReadInApp: true,
                notifyAdminOnDownloadFailed: false,
                openlistEnabled: true,
                openlistUrl: "http://openlist.local:5244",
                hasOpenlistToken: true,
                openlistDownloadMode: .proxy
            )
        )
        let aio = providers[0]
        let openlist = providers[1]
        let directUrl = providers[2]

        // V16: requiredForTest allows stored non-cleared sensitive field, blocks when clearing
        var aioDraft = ProviderDraft.hydrate(from: aio)
        XCTAssertTrue(ProviderSettingsPayloadBuilder.canTest(provider: aio, draft: aioDraft))
        aioDraft.clearSecrets.insert("manifestUrl")
        XCTAssertFalse(ProviderSettingsPayloadBuilder.canTest(provider: aio, draft: aioDraft))

        // Sensitive URL validation rejects non-HTTP schemes and secret+clear conflict
        aioDraft.stringValues["manifestUrl"] = "ftp://bad.example.com/manifest.json"
        XCTAssertNotNil(ProviderSettingsPayloadBuilder.validate(provider: aio, draft: aioDraft))
        aioDraft.clearSecrets.remove("manifestUrl")
        XCTAssertNotNil(ProviderSettingsPayloadBuilder.validate(provider: aio, draft: aioDraft))
        aioDraft.stringValues["manifestUrl"] = "https://addon.example.com/manifest.json"
        XCTAssertNil(ProviderSettingsPayloadBuilder.validate(provider: aio, draft: aioDraft))

        // Limits patch explicitly encodes null for cleared fields and "0" for explicit unlimited per-file
        var openlistDraft = ProviderDraft.hydrate(from: openlist)
        openlistDraft.clearSecrets.insert("token")
        openlistDraft.limits.useCustomConcurrency = true
        openlistDraft.limits.maxConcurrentDownloads = 2
        openlistDraft.limits.useCustomMaxSpeed = false
        openlistDraft.limits.perFileSpeedMode = .unlimited
        openlistDraft.limits.useCustomSplit = true
        openlistDraft.limits.split = 6

        let updatePayload = ProviderSettingsPayloadBuilder.buildUpdatePayload(
            provider: openlist,
            draft: openlistDraft,
            includeLimits: true
        )
        let updateJSON = try encodeToDictionary(updatePayload)
        XCTAssertEqual(updateJSON["enabled"] as? Bool, true)
        XCTAssertEqual(updateJSON["clearSecrets"] as? [String], ["token"])
        let configObj = try XCTUnwrap(updateJSON["config"] as? [String: Any])
        XCTAssertNil(configObj["token"])
        XCTAssertEqual(configObj["url"] as? String, "http://openlist.local:5244")

        let limitsObj = try XCTUnwrap(updateJSON["downloadLimits"] as? [String: Any])
        XCTAssertEqual(limitsObj["maxConcurrentDownloads"] as? Int, 2)
        XCTAssertTrue(limitsObj["maxSpeedLimit"] is NSNull)
        XCTAssertEqual(limitsObj["perFileSpeedLimit"] as? String, "0")
        XCTAssertEqual(limitsObj["split"] as? Int, 6)

        // Inherit global encodes explicit null for perFileSpeedLimit
        openlistDraft.limits.perFileSpeedMode = .inheritGlobal
        let inheritPatch = ProviderSettingsPayloadBuilder.buildLimitsPatch(from: openlistDraft.limits)
        let inheritJSON = try encodeToDictionary(inheritPatch)
        XCTAssertTrue(inheritJSON["perFileSpeedLimit"] is NSNull)

        // V11: Legacy fallback payload mapping
        let legacyAio = try XCTUnwrap(
            ProviderSettingsPayloadBuilder.buildLegacySettingsPayload(provider: aio, draft: aioDraft)
        )
        let legacyAioJSON = try encodeToDictionary(legacyAio)
        XCTAssertEqual(legacyAioJSON["aiostreamsManifestUrl"] as? String, "https://addon.example.com/manifest.json")

        let legacyOpenlist = try XCTUnwrap(
            ProviderSettingsPayloadBuilder.buildLegacySettingsPayload(provider: openlist, draft: openlistDraft)
        )
        let legacyOpenlistJSON = try encodeToDictionary(legacyOpenlist)
        XCTAssertEqual(legacyOpenlistJSON["clearOpenlistToken"] as? Bool, true)
        XCTAssertEqual(legacyOpenlistJSON["openlistEnabled"] as? Bool, true)

        XCTAssertNil(
            ProviderSettingsPayloadBuilder.buildLegacySettingsPayload(
                provider: directUrl,
                draft: ProviderDraft.hydrate(from: directUrl)
            )
        )
    }
}
