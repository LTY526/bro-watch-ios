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
}
