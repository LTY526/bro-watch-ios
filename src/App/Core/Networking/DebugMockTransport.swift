#if DEBUG
import Foundation
import UIKit

final class DebugMockURLProtocol: URLProtocol, @unchecked Sendable {
    private struct MockState {
        var scenario: String = ""
        var unreadNotificationIDs: Set<Int> = [101]
        var targets: [NotificationTargetDTO] = []
        var nextTargetID: Int = 500
        var requests: [RequestDTO] = []
        var hiddenRequestIDs: Set<Int> = []
        var hiddenOrder: [Int] = []
        var sourcePickerPreferences = SourcePickerPreferencesDTO(
            resolution: "all",
            sortOrder: .addon,
            cachedOnly: true,
            isDefault: true,
            updatedAt: nil
        )
        var downloads: [DownloadDTO] = []
        var nextDownloadID: Int = 700
        var customSubdirs: [String: [MediaDirEntry]] = [:]
        var shelves: [UserCatalogShelf] = MockState.defaultShelves
        var creditBalance: Int = 4
        var users: [UserDTO] = []
        var nextUserID: Int = 10
        var settings: PublicSettings = MockState.defaultSettings
        var aiostreamsEnabled: Bool = true
        var directUrlEnabled: Bool = true
        var providerLimits: [String: ProviderDownloadLimitsDTO] = [:]
        var outboxJobs: [OutboxJobDTO] = []
        var subtitleRemainingQuota: Int = 20
        var extraSavedSubtitlesByTarget: [String: [ExistingSidecarSubtitleDTO]] = [:]
        var extraStagedSubtitlesByDownload: [Int: [StagedSubtitleDTO]] = [:]
        var nextStagedSubtitleID: Int = 900

        static let defaultSettings = PublicSettings(
            hasAIOStreamsUrl: true,
            aiostreamsHostHint: "addon.example.com",
            jellyfinEnabled: true,
            jellyfinUrl: "http://192.168.1.10:8096",
            hasJellyfinApiKey: true,
            jellyfinNamingEnabled: true,
            jellyfinExcludedLibraryIds: [],
            jellyfinExcludedTags: ["private"],
            libraryRoots: [
                LibraryRootSetting(id: "movies", label: "Movies", containerPath: "/media/movies", jellyfinPath: "/data/movies"),
            ],
            maxConcurrentDownloads: 3,
            downloadSplit: 16,
            downloadSpeedLimit: "0",
            downloadPerFileSpeedLimit: "0",
            cachedOnlyDefault: true,
            creditsEnabled: true,
            defaultDailyCredits: 5,
            serverTimezone: "UTC",
            emailEnabled: true,
            emailProvider: .resend,
            emailFromAddress: "noreply@example.com",
            emailFromName: "bro-watch",
            hasResendApiKey: true,
            smtpHost: nil,
            smtpPort: 587,
            smtpSecure: false,
            smtpUser: nil,
            hasSmtpPassword: false,
            adminEmailRecipients: ["ops@example.com"],
            adminDigest: SettingsPayloadBuilder.defaultAdminDigest,
            userDigest: SettingsPayloadBuilder.defaultUserDigest,
            suppressEmailIfReadInApp: true,
            notifyAdminOnDownloadFailed: false,
            hasOpensubtitlesApiKey: true,
            opensubtitlesUsername: "subs-admin",
            hasOpensubtitlesPassword: true,
            subtitlePreferredLanguages: ["en", "zh-cn", "zh-tw"],
            openlistEnabled: true,
            openlistUrl: "http://openlist.local:5244",
            hasOpenlistToken: true,
            openlistDownloadMode: .proxy
        )

        static let defaultShelves: [UserCatalogShelf] = [
            UserCatalogShelf(id: "default-movie-top", mediaType: .movie, catalogId: .top, genre: nil, label: nil, enabled: true),
            UserCatalogShelf(id: "default-series-top", mediaType: .series, catalogId: .top, genre: nil, label: nil, enabled: true),
        ]
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var state = MockState()
    private nonisolated(unsafe) static var artworkCache: [String: Data] = [:]

    static func configure(scenario: String) {
        let isAdmin = scenario == "admin" || scenario.hasPrefix("admin-")
        let emailDisabled = scenario.contains("email-disabled")
        var settings = MockState.defaultSettings
        if emailDisabled {
            settings = PublicSettings(
                hasAIOStreamsUrl: settings.hasAIOStreamsUrl,
                aiostreamsHostHint: settings.aiostreamsHostHint,
                jellyfinEnabled: settings.jellyfinEnabled,
                jellyfinUrl: settings.jellyfinUrl,
                hasJellyfinApiKey: settings.hasJellyfinApiKey,
                jellyfinNamingEnabled: settings.jellyfinNamingEnabled,
                jellyfinExcludedLibraryIds: settings.jellyfinExcludedLibraryIds,
                jellyfinExcludedTags: settings.jellyfinExcludedTags,
                libraryRoots: settings.libraryRoots,
                maxConcurrentDownloads: settings.maxConcurrentDownloads,
                downloadSplit: settings.downloadSplit,
                downloadSpeedLimit: settings.downloadSpeedLimit,
                downloadPerFileSpeedLimit: settings.downloadPerFileSpeedLimit,
                cachedOnlyDefault: settings.cachedOnlyDefault,
                creditsEnabled: settings.creditsEnabled,
                defaultDailyCredits: settings.defaultDailyCredits,
                serverTimezone: settings.serverTimezone,
                emailEnabled: false,
                emailProvider: settings.emailProvider,
                emailFromAddress: settings.emailFromAddress,
                emailFromName: settings.emailFromName,
                hasResendApiKey: settings.hasResendApiKey,
                smtpHost: settings.smtpHost,
                smtpPort: settings.smtpPort,
                smtpSecure: settings.smtpSecure,
                smtpUser: settings.smtpUser,
                hasSmtpPassword: settings.hasSmtpPassword,
                adminEmailRecipients: settings.adminEmailRecipients,
                adminDigest: settings.adminDigest,
                userDigest: settings.userDigest,
                suppressEmailIfReadInApp: settings.suppressEmailIfReadInApp,
                notifyAdminOnDownloadFailed: settings.notifyAdminOnDownloadFailed,
                hasOpensubtitlesApiKey: settings.hasOpensubtitlesApiKey,
                opensubtitlesUsername: settings.opensubtitlesUsername,
                hasOpensubtitlesPassword: settings.hasOpensubtitlesPassword,
                subtitlePreferredLanguages: settings.subtitlePreferredLanguages,
                openlistEnabled: settings.openlistEnabled,
                openlistUrl: settings.openlistUrl,
                hasOpenlistToken: settings.hasOpenlistToken,
                openlistDownloadMode: settings.openlistDownloadMode
            )
        }
        lock.lock()
        state = MockState(
            scenario: scenario,
            unreadNotificationIDs: [101],
            targets: [
                NotificationTargetDTO(
                    id: 1,
                    userId: isAdmin ? 1 : 2,
                    channel: "email",
                    target: isAdmin ? "admin@example.com" : "alex@example.com",
                    label: "Primary",
                    isDefault: true,
                    receiveAdminAlerts: isAdmin,
                    createdAt: 1_700_000_000_000,
                    updatedAt: 1_700_000_000_000
                )
            ],
            nextTargetID: 500,
            requests: Self.initialRequests(isAdmin: isAdmin),
            hiddenRequestIDs: [],
            hiddenOrder: [],
            sourcePickerPreferences: SourcePickerPreferencesDTO(
                resolution: "all",
                sortOrder: .addon,
                cachedOnly: settings.cachedOnlyDefault,
                isDefault: true,
                updatedAt: nil
            ),
            downloads: Self.initialDownloads(),
            nextDownloadID: 700,
            customSubdirs: [:],
            shelves: MockState.defaultShelves,
            creditBalance: 4,
            users: Self.initialUsers(),
            nextUserID: 10,
            settings: settings,
            aiostreamsEnabled: true,
            directUrlEnabled: true,
            providerLimits: [:],
            outboxJobs: Self.initialOutboxJobs(),
            subtitleRemainingQuota: 20,
            extraSavedSubtitlesByTarget: [:],
            extraStagedSubtitlesByDownload: [:],
            nextStagedSubtitleID: 900
        )
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        if url.path == "/api/downloads/events" || url.path == "/api/requests/events" {
            let response = Self.makeHTTPResponse(
                url: url,
                statusCode: 200,
                headerFields: ["Content-Type": "text/event-stream; charset=utf-8"]
            )
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(": connected\n\n".utf8))
            // Keep SSE stream open until stopLoading() so UI tests stay cleanly connected.
            return
        }

        if url.path.hasPrefix("/mock-artwork/") {
            let slug = url.lastPathComponent.replacingOccurrences(of: ".png", with: "")
            let data = Self.mockArtworkPNG(for: slug)
            let response = Self.makeHTTPResponse(
                url: url,
                statusCode: 200,
                headerFields: ["Content-Type": "image/png"]
            )
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
            return
        }

        let (response, data) = Self.respond(for: request, url: url)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func respond(for request: URLRequest, url: URL) -> (HTTPURLResponse, Data) {
        lock.lock()
        defer { lock.unlock() }

        let scenario = state.scenario
        let method = request.httpMethod ?? "GET"

        switch (method, url.path) {
        case ("GET", "/api/info"):
            if url.host == "legacy.example.com" {
                return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            return json(
                url: url,
                status: 200,
                body: #"{"app":"bro-watch","version":"0.2.0","apiVersion":1}"#
            )

        case ("GET", "/api/health"):
            return json(url: url, status: 200, body: #"{"ok":true}"#)

        case ("GET", "/api/auth/status"):
            let needsSetup = scenario == "setup"
            return json(url: url, status: 200, body: #"{"needsSetup":\#(needsSetup)}"#)

        case ("POST", "/api/auth/login"):
            let body = readBody(from: request)
            let emailEnabled = state.settings.emailEnabled
            if body.contains(#""password":"wrong""#) {
                return json(url: url, status: 401, body: #"{"error":"Invalid username or password"}"#)
            }
            if scenario == "admin" || scenario.hasPrefix("admin-") || body.contains(#""username":"admin""#) {
                return json(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":1,"username":"admin","role":"admin"},"emailEnabled":\#(emailEnabled),"token":"mock-admin-token","expiresAt":1800000000000}"#
                )
            }
            return json(
                url: url,
                status: 200,
                body: #"{"user":{"id":2,"username":"alex","role":"user"},"emailEnabled":\#(emailEnabled),"token":"mock-user-token","expiresAt":1800000000000}"#
            )

        case ("POST", "/api/auth/setup"):
            return json(
                url: url,
                status: 201,
                body: #"{"user":{"id":1,"username":"admin","role":"admin"},"emailEnabled":\#(state.settings.emailEnabled),"token":"mock-setup-token","expiresAt":1800000000000}"#
            )

        case ("POST", "/api/auth/logout"):
            return json(url: url, status: 200, body: #"{"ok":true}"#)

        case ("GET", "/api/auth/me"):
            if scenario == "admin" || scenario.hasPrefix("admin-") || scenario == "setup" {
                return json(
                    url: url,
                    status: 200,
                    body: #"{"user":{"id":1,"username":"admin","role":"admin"},"emailEnabled":\#(state.settings.emailEnabled)}"#
                )
            }
            return json(
                url: url,
                status: 200,
                body: #"{"user":{"id":2,"username":"alex","role":"user"},"emailEnabled":\#(state.settings.emailEnabled)}"#
            )

        case ("GET", "/api/credits/me"):
            let isAdmin = scenario == "admin"
            let nextRefill = Int64(Date().addingTimeInterval(3 * 3600).timeIntervalSince1970 * 1000)
            let response = MyCreditsResponse(
                enabled: true,
                unlimited: isAdmin,
                balance: isAdmin ? nil : 4,
                dailyAllowance: isAdmin ? nil : 5,
                dailyAllowanceOverride: nil,
                defaultDailyCredits: 5,
                serverTimezone: "UTC",
                lastRefillDay: isAdmin ? nil : "2026-12-25",
                nextRefillAt: isAdmin ? nil : nextRefill,
                entries: [
                    CreditLedgerEntryDTO(
                        id: 2, userId: isAdmin ? 1 : 2, delta: -1, balanceAfter: 4,
                        reason: .requestSpend, requestId: 42, actorUserId: nil,
                        actorUsername: nil, note: "Dune: Part Two", createdAt: 1_700_000_200_000
                    ),
                    CreditLedgerEntryDTO(
                        id: 1, userId: isAdmin ? 1 : 2, delta: 5, balanceAfter: 5,
                        reason: .dailyRefill, requestId: nil, actorUserId: nil,
                        actorUsername: nil, note: nil, createdAt: 1_700_000_000_000
                    ),
                ],
                pagination: PaginationMeta(page: 1, pageSize: 20, total: 2, totalPages: 1)
            )
            return encodeJSON(url: url, status: 200, value: response)

        case ("GET", "/api/notifications"):
            let userId = scenario == "admin" ? 1 : 2
            let firstReadAt: Int64? = state.unreadNotificationIDs.contains(101) ? nil : 1_700_000_500_000
            let list = NotificationsListResponse(
                notifications: [
                    NotificationDTO(
                        id: 101,
                        userId: userId,
                        category: .requestResolved,
                        requestId: 42,
                        title: "Dune: Part Two is available",
                        body: "Your movie request has been fulfilled.",
                        metadata: [:],
                        readAt: firstReadAt,
                        createdAt: 1_700_000_400_000
                    ),
                    NotificationDTO(
                        id: 100,
                        userId: userId,
                        category: .requestCreated,
                        requestId: 41,
                        title: "Request submitted",
                        body: "Severance Season 2 queued for review.",
                        metadata: [:],
                        readAt: 1_700_000_100_000,
                        createdAt: 1_700_000_050_000
                    ),
                ],
                unreadCount: state.unreadNotificationIDs.count,
                pagination: PaginationMeta(page: 1, pageSize: 20, total: 2, totalPages: 1)
            )
            return encodeJSON(url: url, status: 200, value: list)

        case ("POST", "/api/notifications/read-all"):
            let marked = state.unreadNotificationIDs.count
            state.unreadNotificationIDs.removeAll()
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            return encodeJSON(
                url: url,
                status: 200,
                value: MarkAllNotificationsReadResponse(markedCount: marked, unreadCount: 0, readAt: nowMs)
            )

        case ("POST", let path) where path.hasPrefix("/api/notifications/") && path.hasSuffix("/read"):
            let idPart = path
                .replacingOccurrences(of: "/api/notifications/", with: "")
                .replacingOccurrences(of: "/read", with: "")
            let id = Int(idPart) ?? 101
            state.unreadNotificationIDs.remove(id)
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let updated = NotificationDTO(
                id: id,
                userId: scenario == "admin" ? 1 : 2,
                category: .requestResolved,
                requestId: 42,
                title: "Dune: Part Two is available",
                body: "Your movie request has been fulfilled.",
                metadata: [:],
                readAt: nowMs,
                createdAt: 1_700_000_400_000
            )
            return encodeJSON(
                url: url,
                status: 200,
                value: MarkNotificationReadResponse(notification: updated, unreadCount: state.unreadNotificationIDs.count)
            )

        case ("GET", "/api/me/notification-targets"):
            return encodeJSON(
                url: url,
                status: 200,
                value: NotificationTargetsListResponse(
                    targets: state.targets,
                    maxPerChannel: 5,
                    emailEnabled: state.settings.emailEnabled
                )
            )

        case ("GET", "/api/me/source-picker-preferences"):
            guard scenario == "admin" || scenario.hasPrefix("admin-") else {
                return json(url: url, status: 403, body: #"{"error":"Admin access required"}"#)
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: SourcePickerPreferencesResponse(preferences: state.sourcePickerPreferences)
            )

        case ("PUT", "/api/me/source-picker-preferences"):
            guard scenario == "admin" || scenario.hasPrefix("admin-") else {
                return json(url: url, status: 403, body: #"{"error":"Admin access required"}"#)
            }
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let resolution = (obj["resolution"] as? String) ?? "all"
            let sortRaw = (obj["sortOrder"] as? String) ?? "addon"
            let cachedOnly = (obj["cachedOnly"] as? Bool) ?? true
            let updated = SourcePickerPreferencesDTO(
                resolution: resolution,
                sortOrder: StreamSortOrder(rawValue: sortRaw) ?? .addon,
                cachedOnly: cachedOnly,
                isDefault: false,
                updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
            )
            state.sourcePickerPreferences = updated
            return encodeJSON(
                url: url,
                status: 200,
                value: SourcePickerPreferencesResponse(preferences: updated)
            )

        case ("POST", "/api/me/notification-targets"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let email = (obj["target"] as? String) ?? "new@example.com"
            let label = obj["label"] as? String
            let isDefault = (obj["isDefault"] as? Bool) ?? false
            let adminAlerts = (obj["receiveAdminAlerts"] as? Bool) ?? false
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let created = NotificationTargetDTO(
                id: state.nextTargetID,
                userId: scenario == "admin" ? 1 : 2,
                channel: "email",
                target: email,
                label: label,
                isDefault: isDefault,
                receiveAdminAlerts: adminAlerts,
                createdAt: nowMs,
                updatedAt: nowMs
            )
            state.nextTargetID += 1
            state.targets.append(created)
            return encodeJSON(url: url, status: 201, value: NotificationTargetResponse(target: created))

        case ("PATCH", let path) where path.hasPrefix("/api/me/notification-targets/"):
            let id = Int(path.replacingOccurrences(of: "/api/me/notification-targets/", with: "")) ?? -1
            guard let idx = state.targets.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Notification target not found"}"#)
            }
            let existing = state.targets[idx]
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let nextLabel: String? = obj.keys.contains("label") ? (obj["label"] as? String) : existing.label
            let nextDefault = (obj["isDefault"] as? Bool) ?? existing.isDefault
            let nextAdmin = (obj["receiveAdminAlerts"] as? Bool) ?? existing.receiveAdminAlerts
            let updated = NotificationTargetDTO(
                id: existing.id,
                userId: existing.userId,
                channel: existing.channel,
                target: existing.target,
                label: nextLabel,
                isDefault: nextDefault,
                receiveAdminAlerts: nextAdmin,
                createdAt: existing.createdAt,
                updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
            )
            state.targets[idx] = updated
            return encodeJSON(url: url, status: 200, value: NotificationTargetResponse(target: updated))

        case ("DELETE", let path) where path.hasPrefix("/api/me/notification-targets/"):
            let id = Int(path.replacingOccurrences(of: "/api/me/notification-targets/", with: "")) ?? -1
            state.targets.removeAll { $0.id == id }
            return encodeJSON(url: url, status: 200, value: DeleteNotificationTargetResponse(deleted: true, id: id))

        case ("GET", "/api/requests"):
            let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let visibilityParam = queryItems?.first(where: { $0.name == "visibility" })?.value ?? "active"
            let statusParam = queryItems?.first(where: { $0.name == "status" })?.value
            let sortByParam = queryItems?.first(where: { $0.name == "sortBy" })?.value ?? "createdAt"
            let sortDirParam = (queryItems?.first(where: { $0.name == "sortDir" })?.value ?? "desc").lowercased()
            let allowedStatuses: Set<String>? = statusParam.map { Set($0.split(separator: ",").map(String.init)) }

            let visibleRequests = state.requests
                .filter { !state.hiddenRequestIDs.contains($0.id) }
                .map { $0.withHidden(false) }
            let counts = Self.computeStatusCounts(visibleRequests)
            let hiddenCount = state.hiddenRequestIDs.count

            let unsorted: [RequestDTO]
            if visibilityParam == "hidden" {
                let byID = Dictionary(uniqueKeysWithValues: state.requests.map { ($0.id, $0.withHidden(true)) })
                unsorted = state.hiddenOrder.compactMap { byID[$0] }
            } else {
                unsorted = visibleRequests.filter { req in
                    guard let allowedStatuses else { return true }
                    return allowedStatuses.contains(req.status.rawValue)
                }
            }
            let filtered = Self.sortMockRequests(
                unsorted,
                sortBy: sortByParam,
                sortDir: sortDirParam,
                hiddenOrder: state.hiddenOrder
            )
            return encodeJSON(
                url: url,
                status: 200,
                value: RequestsListResponse(
                    requests: filtered,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: filtered.count, totalPages: 1),
                    statusCounts: counts,
                    hiddenCount: hiddenCount
                )
            )

        case ("POST", "/api/requests/bulk-hide"):
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let rawIDs = (obj["requestIds"] as? [Int]) ?? []
            var seen = Set<Int>()
            var hiddenIds: [Int] = []
            var skippedIds: [Int] = []
            for id in rawIDs where id > 0 && seen.insert(id).inserted {
                guard let req = state.requests.first(where: { $0.id == id }),
                      RequestUtils.canHide(req) else {
                    skippedIds.append(id)
                    continue
                }
                if state.hiddenRequestIDs.insert(id).inserted {
                    state.hiddenOrder.insert(id, at: 0)
                }
                hiddenIds.append(id)
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: BulkHideResponse(
                    hiddenIds: hiddenIds,
                    skippedIds: skippedIds,
                    hiddenCount: state.hiddenRequestIDs.count
                )
            )

        case ("POST", "/api/requests/bulk-unhide"):
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let rawIDs = (obj["requestIds"] as? [Int]) ?? []
            var seen = Set<Int>()
            var unhiddenIds: [Int] = []
            for id in rawIDs where id > 0 && seen.insert(id).inserted {
                if state.hiddenRequestIDs.remove(id) != nil {
                    state.hiddenOrder.removeAll { $0 == id }
                    unhiddenIds.append(id)
                }
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: BulkUnhideResponse(
                    unhiddenIds: unhiddenIds,
                    hiddenCount: state.hiddenRequestIDs.count
                )
            )

        case ("GET", let path) where path.hasPrefix("/api/requests/"):
            let id = Int(path.replacingOccurrences(of: "/api/requests/", with: "")) ?? -1
            guard let req = state.requests.first(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: RequestResponse(request: req.withHidden(state.hiddenRequestIDs.contains(req.id)))
            )

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/hide"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/hide", with: "")
            ) ?? -1
            guard let req = state.requests.first(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            guard RequestUtils.canHide(req) else {
                return json(
                    url: url,
                    status: 409,
                    body: #"{"error":"Only finished requests with no pending or downloading items can be hidden","code":"REQUEST_NOT_HIDEABLE"}"#
                )
            }
            if state.hiddenRequestIDs.insert(id).inserted {
                state.hiddenOrder.insert(id, at: 0)
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: RequestVisibilityResponse(requestId: id, hidden: true, hiddenCount: state.hiddenRequestIDs.count)
            )

        case ("DELETE", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/hide"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/hide", with: "")
            ) ?? -1
            guard state.requests.contains(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            state.hiddenRequestIDs.remove(id)
            state.hiddenOrder.removeAll { $0 == id }
            return encodeJSON(
                url: url,
                status: 200,
                value: RequestVisibilityResponse(requestId: id, hidden: false, hiddenCount: state.hiddenRequestIDs.count)
            )

        case ("DELETE", let path) where path.hasPrefix("/api/requests/"):
            let id = Int(path.replacingOccurrences(of: "/api/requests/", with: "")) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let updated = Self.mutateMockRequest(state.requests[idx], action: "cancel", itemIds: nil, text: nil)
            state.requests[idx] = updated
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/fulfill-external"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/fulfill-external", with: "")
            ) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let itemIds = obj["requestItemIds"] as? [Int]
            let note = obj["note"] as? String
            let updated = Self.mutateMockRequest(state.requests[idx], action: "external", itemIds: itemIds, text: note)
            state.requests[idx] = updated
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/decline"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/decline", with: "")
            ) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let itemIds = obj["requestItemIds"] as? [Int]
            let reason = obj["reason"] as? String
            let updated = Self.mutateMockRequest(state.requests[idx], action: "decline", itemIds: itemIds, text: reason)
            state.requests[idx] = updated
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/reopen"):
            let id = Int(
                path.replacingOccurrences(of: "/api/requests/", with: "")
                    .replacingOccurrences(of: "/reopen", with: "")
            ) ?? -1
            guard let idx = state.requests.firstIndex(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found","code":"NOT_FOUND"}"#)
            }
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let itemIds = obj["requestItemIds"] as? [Int]
            let updated = Self.mutateMockRequest(state.requests[idx], action: "reopen", itemIds: itemIds, text: nil)
            state.requests[idx] = updated
            if !RequestUtils.canHide(updated) {
                state.hiddenRequestIDs.remove(id)
                state.hiddenOrder.removeAll { $0 == id }
            }
            return encodeJSON(url: url, status: 200, value: RequestResponse(request: updated))

        // MARK: - Catalog, Discover, Title Meta, Availability & Request Create (T05)

        case ("GET", "/api/catalog/preferences"):
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogPreferencesResponse(
                    preferences: UserCatalogPreferences(shelves: state.shelves, isDefault: true, updatedAt: nil)
                )
            )

        case ("PUT", "/api/catalog/preferences"):
            let bodyData = Data(readBody(from: request).utf8)
            if let decoded = try? JSONDecoder().decode(UpdateCatalogPreferencesPayload.self, from: bodyData) {
                state.shelves = decoded.shelves
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogPreferencesResponse(
                    preferences: UserCatalogPreferences(
                        shelves: state.shelves,
                        isDefault: false,
                        updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                    )
                )
            )

        case ("DELETE", "/api/catalog/preferences"):
            state.shelves = MockState.defaultShelves
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogPreferencesResponse(
                    preferences: UserCatalogPreferences(shelves: state.shelves, isDefault: true, updatedAt: nil)
                )
            )

        case ("GET", "/api/catalog/discover/manifest"):
            return encodeJSON(
                url: url,
                status: 200,
                value: DiscoverManifestResponse(catalogs: [
                    DiscoverCatalogDefinition(
                        mediaType: .movie,
                        catalogId: .top,
                        name: "Popular",
                        requiresGenre: false,
                        genres: ["Action", "Drama", "Sci-Fi"],
                        supportsSkip: true
                    ),
                    DiscoverCatalogDefinition(
                        mediaType: .series,
                        catalogId: .top,
                        name: "Popular",
                        requiresGenre: false,
                        genres: ["Drama", "Sci-Fi", "Thriller"],
                        supportsSkip: true
                    ),
                    DiscoverCatalogDefinition(
                        mediaType: .movie,
                        catalogId: .year,
                        name: "New",
                        requiresGenre: true,
                        genres: ["2026", "2025", "2024"],
                        supportsSkip: true
                    ),
                ])
            )

        case ("GET", "/api/catalog/discover/browse"):
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let mediaTypeRaw = components?.queryItems?.first(where: { $0.name == "type" })?.value ?? "movie"
            let catalogIdRaw = components?.queryItems?.first(where: { $0.name == "catalogId" })?.value ?? "top"
            let mediaType = CatalogMediaType(rawValue: mediaTypeRaw) ?? .movie
            let catalogId = DiscoverCatalogId(rawValue: catalogIdRaw) ?? .top
            let items: [CatalogSearchCard] = mediaType == .movie
                ? [
                    CatalogSearchCard(imdbId: "tt15239678", mediaType: .movie, title: "Dune: Part Two", year: "2024", posterUrl: "https://watch.example.com/mock-artwork/dune-poster.png", overview: "Paul Atreides unites with the Fremen."),
                    CatalogSearchCard(imdbId: "tt0133093", mediaType: .movie, title: "The Matrix", year: "1999", posterUrl: "https://watch.example.com/mock-artwork/matrix-poster.png", overview: "A hacker discovers reality."),
                    CatalogSearchCard(imdbId: "tt2543164", mediaType: .movie, title: "Arrival", year: "2016", posterUrl: "https://watch.example.com/mock-artwork/arrival-poster.png", overview: "A linguist decodes an alien language."),
                    CatalogSearchCard(imdbId: "tt1856101", mediaType: .movie, title: "Blade Runner 2049", year: "2017", posterUrl: "https://watch.example.com/mock-artwork/bladerunner-poster.png", overview: "A young blade runner uncovers a buried secret."),
                ]
                : [
                    CatalogSearchCard(imdbId: "tt11280740", mediaType: .series, title: "Severance", year: "2022", posterUrl: "https://watch.example.com/mock-artwork/severance-poster.png", overview: "Work-life balance taken literally."),
                    CatalogSearchCard(imdbId: "tt9253284", mediaType: .series, title: "Andor", year: "2022", posterUrl: "https://watch.example.com/mock-artwork/andor-poster.png", overview: "In an era filled with danger, Cassian Andor embarks on a path to rebellion."),
                    CatalogSearchCard(imdbId: "tt14688458", mediaType: .series, title: "Silo", year: "2023", posterUrl: "https://watch.example.com/mock-artwork/silo-poster.png", overview: "Survivors live in a giant underground silo bound by strict regulations."),
                ]
            return encodeJSON(
                url: url,
                status: 200,
                value: DiscoverBrowseResponse(
                    type: mediaType,
                    catalogId: catalogId,
                    genre: components?.queryItems?.first(where: { $0.name == "genre" })?.value,
                    skip: 0,
                    items: items,
                    hasMore: false
                )
            )

        case ("GET", "/api/catalog/search"):
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let q = components?.queryItems?.first(where: { $0.name == "q" })?.value ?? ""
            let typeRaw = components?.queryItems?.first(where: { $0.name == "type" })?.value ?? "all"
            let searchType = CatalogSearchType(rawValue: typeRaw) ?? .all
            let allResults: [CatalogSearchCard] = [
                CatalogSearchCard(imdbId: "tt15239678", mediaType: .movie, title: "Dune: Part Two", year: "2024", posterUrl: "https://watch.example.com/mock-artwork/dune-poster.png", overview: "Paul Atreides unites with the Fremen."),
                CatalogSearchCard(imdbId: "tt11280740", mediaType: .series, title: "Severance", year: "2022", posterUrl: "https://watch.example.com/mock-artwork/severance-poster.png", overview: "Work-life balance taken literally."),
            ]
            let filtered = allResults.filter { card in
                let matchesType = searchType == .all || card.mediaType.rawValue == searchType.rawValue
                let matchesText = q.isEmpty
                    || card.title.localizedCaseInsensitiveContains(q)
                    || q.localizedCaseInsensitiveContains("Denis")
                return matchesType && matchesText
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: CatalogSearchResponse(query: q, type: searchType, results: filtered)
            )

        case ("GET", let path) where path.hasPrefix("/api/catalog/meta/"):
            let parts = path.replacingOccurrences(of: "/api/catalog/meta/", with: "").split(separator: "/")
            let typeRaw = parts.first.map(String.init) ?? "movie"
            let imdbId = parts.dropFirst().first.map(String.init) ?? "tt15239678"
            if typeRaw == "series" || imdbId == "tt11280740" {
                let seriesMeta = CatalogMetaDTO(
                    imdbId: "tt11280740",
                    mediaType: .series,
                    title: "Severance",
                    year: "2022",
                    posterUrl: "https://watch.example.com/mock-artwork/severance-poster.png",
                    backgroundUrl: "https://watch.example.com/mock-artwork/severance-backdrop.png",
                    overview: "Mark leads a team of office workers whose memories have been surgically divided.",
                    genres: ["Drama", "Sci-Fi", "Thriller"],
                    imdbRating: "8.7",
                    runtime: "55 min",
                    status: "Continuing",
                    country: "United States",
                    awards: "Won 2 Primetime Emmys",
                    cast: ["Adam Scott", "Britt Lower"],
                    directors: ["Ben Stiller"],
                    writers: ["Dan Erickson"],
                    seasons: [
                        CatalogSeasonDTO(
                            season: 1,
                            label: "Season 1",
                            isSpecials: false,
                            episodeCount: 2,
                            episodes: [
                                CatalogEpisodeDTO(stremioId: "tt11280740:1:1", season: 1, episode: 1, title: "Good News About Hell", overview: nil, thumbnailUrl: nil, released: "2022-02-18T00:00:00.000Z", isUnreleased: false),
                                CatalogEpisodeDTO(stremioId: "tt11280740:1:2", season: 1, episode: 2, title: "Half Loop", overview: nil, thumbnailUrl: nil, released: "2022-02-18T00:00:00.000Z", isUnreleased: false),
                            ]
                        ),
                        CatalogSeasonDTO(
                            season: 0,
                            label: "Specials",
                            isSpecials: true,
                            episodeCount: 1,
                            episodes: [
                                CatalogEpisodeDTO(stremioId: "tt11280740:0:1", season: 0, episode: 1, title: "Inside Lumon", overview: nil, thumbnailUrl: nil, released: nil, isUnreleased: true),
                            ]
                        ),
                    ]
                )
                return encodeJSON(url: url, status: 200, value: CatalogMetaResponse(meta: seriesMeta))
            }
            let movieMeta = CatalogMetaDTO(
                imdbId: imdbId,
                mediaType: .movie,
                title: imdbId == "tt0133093" ? "The Matrix" : "Dune: Part Two",
                year: imdbId == "tt0133093" ? "1999" : "2024",
                posterUrl: imdbId == "tt0133093"
                    ? "https://watch.example.com/mock-artwork/matrix-poster.png"
                    : "https://watch.example.com/mock-artwork/dune-poster.png",
                backgroundUrl: imdbId == "tt0133093"
                    ? "https://watch.example.com/mock-artwork/matrix-backdrop.png"
                    : "https://watch.example.com/mock-artwork/dune-backdrop.png",
                overview: "Paul Atreides unites with Chani and the Fremen while seeking revenge.",
                genres: ["Sci-Fi", "Adventure"],
                imdbRating: "8.5",
                runtime: "166 min",
                status: "Released",
                country: "United States",
                awards: "Won 2 Oscars",
                cast: ["Timothee Chalamet", "Zendaya"],
                directors: ["Denis Villeneuve"],
                writers: ["Jon Spaihts"],
                seasons: nil
            )
            return encodeJSON(url: url, status: 200, value: CatalogMetaResponse(meta: movieMeta))

        case ("GET", let path) where path.hasPrefix("/api/library/availability/"):
            let imdbId = path.replacingOccurrences(of: "/api/library/availability/", with: "")
            if imdbId == "tt0133093" {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: LibraryAvailabilityResult(
                        imdbId: imdbId,
                        inLibrary: true,
                        movieAvailable: true,
                        episodes: [],
                        source: .jellyfin
                    )
                )
            }
            if imdbId == "tt11280740" {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: LibraryAvailabilityResult(
                        imdbId: imdbId,
                        inLibrary: true,
                        movieAvailable: false,
                        episodes: [AvailableEpisode(season: 1, episode: 1)],
                        source: .jellyfin
                    )
                )
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: LibraryAvailabilityResult(
                    imdbId: imdbId,
                    inLibrary: false,
                    movieAvailable: false,
                    episodes: [],
                    source: .jellyfin
                )
            )

        case ("POST", "/api/requests"):
            let isAdmin = scenario == "admin"
            if !isAdmin && state.creditBalance > 0 {
                state.creditBalance -= 1
            }
            let nextRefill = Int64(Date().addingTimeInterval(3 * 3600).timeIntervalSince1970 * 1000)
            let summary = CreditSummaryDTO(
                enabled: true,
                unlimited: isAdmin,
                balance: isAdmin ? nil : state.creditBalance,
                dailyAllowance: isAdmin ? nil : 5,
                dailyAllowanceOverride: nil,
                defaultDailyCredits: 5,
                serverTimezone: "UTC",
                lastRefillDay: isAdmin ? nil : "2026-12-25",
                nextRefillAt: isAdmin ? nil : nextRefill
            )
            let created = CreatedRequestSummaryDTO(
                id: 900,
                mediaType: .movie,
                imdbId: "tt15239678",
                title: "Dune: Part Two",
                status: "pending",
                version: 1
            )
            return encodeJSON(
                url: url,
                status: 201,
                value: CreateRequestResponse(
                    request: created,
                    addedCount: 1,
                    skippedDuplicateCount: 0,
                    skippedLibraryCount: 0,
                    creditSummary: summary
                )
            )

        case ("GET", "/api/users"):
            return encodeJSON(url: url, status: 200, value: UsersListResponse(users: state.users))

        case ("POST", "/api/users"):
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let username = (obj["username"] as? String) ?? "newuser"
            let roleRaw = (obj["role"] as? String) ?? "user"
            let role = UserRole(rawValue: roleRaw) ?? .user
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let created = UserDTO(
                id: state.nextUserID,
                username: username,
                role: role,
                createdAt: nowMs,
                updatedAt: nowMs,
                credits: CreditSummaryDTO(
                    enabled: true,
                    unlimited: role == .admin,
                    balance: role == .admin ? nil : 5,
                    dailyAllowance: role == .admin ? nil : 5,
                    dailyAllowanceOverride: nil,
                    defaultDailyCredits: 5,
                    serverTimezone: "UTC",
                    lastRefillDay: role == .admin ? nil : "2026-12-25",
                    nextRefillAt: nil
                )
            )
            state.nextUserID += 1
            state.users.append(created)
            return encodeJSON(url: url, status: 201, value: UserResponse(user: created))

        case ("GET", let path) where path.hasPrefix("/api/users/") && path.hasSuffix("/credits"):
            let idStr = path.replacingOccurrences(of: "/api/users/", with: "").replacingOccurrences(of: "/credits", with: "")
            let id = Int(idStr) ?? 2
            guard let target = state.users.first(where: { $0.id == id }) ?? state.users.last else {
                return json(url: url, status: 404, body: #"{"error":"User not found"}"#)
            }
            let summary = target.credits ?? CreditSummaryDTO(
                enabled: true, unlimited: target.role == .admin, balance: target.role == .admin ? nil : 4,
                dailyAllowance: target.role == .admin ? nil : 5, dailyAllowanceOverride: nil,
                defaultDailyCredits: 5, serverTimezone: "UTC", lastRefillDay: "2026-12-25", nextRefillAt: nil
            )
            let response = UserCreditsResponse(
                enabled: summary.enabled,
                unlimited: summary.unlimited,
                balance: summary.balance,
                dailyAllowance: summary.dailyAllowance,
                dailyAllowanceOverride: summary.dailyAllowanceOverride,
                defaultDailyCredits: summary.defaultDailyCredits,
                serverTimezone: summary.serverTimezone,
                lastRefillDay: summary.lastRefillDay,
                nextRefillAt: summary.nextRefillAt,
                user: AuthUser(id: target.id, username: target.username, role: target.role),
                entries: [
                    CreditLedgerEntryDTO(
                        id: 1, userId: target.id, delta: 5, balanceAfter: summary.balance ?? 5,
                        reason: .initialGrant, requestId: nil, actorUserId: nil, actorUsername: nil,
                        note: nil, createdAt: 1_700_000_000_000
                    )
                ],
                pagination: PaginationMeta(page: 1, pageSize: 20, total: 1, totalPages: 1)
            )
            return encodeJSON(url: url, status: 200, value: response)

        case ("POST", let path) where path.hasPrefix("/api/users/") && path.hasSuffix("/credits/adjust"):
            let idStr = path.replacingOccurrences(of: "/api/users/", with: "").replacingOccurrences(of: "/credits/adjust", with: "")
            let id = Int(idStr) ?? 2
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let delta = (obj["delta"] as? Int) ?? 1
            let note = obj["note"] as? String
            if let idx = state.users.firstIndex(where: { $0.id == id }) {
                let current = state.users[idx].credits?.balance ?? 4
                let nextBal = max(0, current + delta)
                let updatedSummary = CreditSummaryDTO(
                    enabled: true, unlimited: false, balance: nextBal,
                    dailyAllowance: state.users[idx].credits?.dailyAllowance ?? 5,
                    dailyAllowanceOverride: state.users[idx].credits?.dailyAllowanceOverride,
                    defaultDailyCredits: 5, serverTimezone: "UTC", lastRefillDay: "2026-12-25", nextRefillAt: nil
                )
                state.users[idx] = state.users[idx].withCredits(updatedSummary)
                let entry = CreditLedgerEntryDTO(
                    id: 99, userId: id, delta: delta, balanceAfter: nextBal,
                    reason: .adminAdjust, requestId: nil, actorUserId: 1, actorUsername: "admin",
                    note: note, createdAt: Int64(Date().timeIntervalSince1970 * 1000)
                )
                return encodeJSON(url: url, status: 200, value: AdjustUserCreditsResponse(creditSummary: updatedSummary, entry: entry))
            }
            return json(url: url, status: 404, body: #"{"error":"User not found"}"#)

        case ("PATCH", let path) where path.hasPrefix("/api/users/") && path.hasSuffix("/credits"):
            let idStr = path.replacingOccurrences(of: "/api/users/", with: "").replacingOccurrences(of: "/credits", with: "")
            let id = Int(idStr) ?? 2
            let obj = (try? JSONSerialization.jsonObject(with: Data(readBody(from: request).utf8)) as? [String: Any]) ?? [:]
            let overrideVal = obj["dailyAllowanceOverride"] as? Int
            if let idx = state.users.firstIndex(where: { $0.id == id }) {
                let updatedSummary = CreditSummaryDTO(
                    enabled: true, unlimited: false, balance: state.users[idx].credits?.balance ?? 4,
                    dailyAllowance: overrideVal ?? 5, dailyAllowanceOverride: overrideVal,
                    defaultDailyCredits: 5, serverTimezone: "UTC", lastRefillDay: "2026-12-25", nextRefillAt: nil
                )
                state.users[idx] = state.users[idx].withCredits(updatedSummary)
                return encodeJSON(url: url, status: 200, value: UpdateUserCreditsResponse(creditSummary: updatedSummary))
            }
            return json(url: url, status: 404, body: #"{"error":"User not found"}"#)

        case ("DELETE", let path) where path.hasPrefix("/api/users/"):
            let id = Int(path.replacingOccurrences(of: "/api/users/", with: "")) ?? -1
            state.users.removeAll { $0.id == id }
            return json(url: url, status: 200, body: #"{"ok":true}"#)

        case ("GET", "/api/providers"):
            if scenario.contains("legacy-v040") {
                return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: ProvidersListResponse(
                    providers: Self.buildMockProviders(),
                    globalLimits: ProviderGlobalLimitsDTO(from: state.settings)
                )
            )

        case ("PUT", let path) where path.hasPrefix("/api/providers/") && !path.hasSuffix("/test") && !path.hasSuffix("/list"):
            if scenario.contains("legacy-v040") {
                return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            let providerId = path.replacingOccurrences(of: "/api/providers/", with: "")
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            return Self.handleMockProviderUpdate(url: url, providerId: providerId, body: obj)

        case ("POST", let path) where path.hasPrefix("/api/providers/") && path.hasSuffix("/test"):
            if scenario.contains("legacy-v040") {
                return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            let providerId = path
                .replacingOccurrences(of: "/api/providers/", with: "")
                .replacingOccurrences(of: "/test", with: "")
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            return Self.handleMockProviderTest(url: url, providerId: providerId, body: obj)

        case ("POST", let path) where path.hasPrefix("/api/providers/") && path.hasSuffix("/list"):
            if scenario.contains("legacy-v040") {
                return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
            }
            let providerId = path
                .replacingOccurrences(of: "/api/providers/", with: "")
                .replacingOccurrences(of: "/list", with: "")
            return Self.handleMockProviderList(url: url, providerId: providerId, request: request)

        case ("GET", "/api/settings"):
            return encodeJSON(url: url, status: 200, value: SettingsResponse(settings: state.settings))

        case ("PUT", "/api/settings"):
            let bodyData = Data(readBody(from: request).utf8)
            if let obj = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any] {
                let s = state.settings
                let nextHasAIOStreams: Bool = if (obj["clearAIOStreamsUrl"] as? Bool) == true {
                    false
                } else if let manifest = obj["aiostreamsManifestUrl"] as? String,
                          !manifest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    true
                } else {
                    s.hasAIOStreamsUrl
                }
                let nextAIOStreamsHint: String? = if (obj["clearAIOStreamsUrl"] as? Bool) == true {
                    nil
                } else if let manifest = obj["aiostreamsManifestUrl"] as? String,
                          !manifest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          let parsedHost = URLComponents(string: manifest.trimmingCharacters(in: .whitespacesAndNewlines))?.host {
                    parsedHost
                } else {
                    s.aiostreamsHostHint
                }
                let nextCachedOnlyDefault = (obj["cachedOnlyDefault"] as? Bool) ?? s.cachedOnlyDefault
                let nextMaxConcurrent = (obj["maxConcurrentDownloads"] as? Int) ?? s.maxConcurrentDownloads
                let nextDownloadSplit = (obj["downloadSplit"] as? Int) ?? s.downloadSplit
                let nextDownloadSpeedLimit = (obj["downloadSpeedLimit"] as? String) ?? s.downloadSpeedLimit
                let nextPerFileSpeedLimit = (obj["downloadPerFileSpeedLimit"] as? String) ?? s.downloadPerFileSpeedLimit
                let nextJellyfinNaming = (obj["jellyfinNamingEnabled"] as? Bool) ?? s.jellyfinNamingEnabled
                let nextHasOSKey: Bool = if (obj["clearOpensubtitlesApiKey"] as? Bool) == true {
                    false
                } else if let key = obj["opensubtitlesApiKey"] as? String, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    true
                } else {
                    s.hasOpensubtitlesApiKey
                }
                let nextOSUser: String? = if obj.keys.contains("opensubtitlesUsername") {
                    obj["opensubtitlesUsername"] as? String
                } else {
                    s.opensubtitlesUsername
                }
                let nextHasOSPass: Bool = if (obj["clearOpensubtitlesPassword"] as? Bool) == true {
                    false
                } else if let pass = obj["opensubtitlesPassword"] as? String, !pass.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    true
                } else {
                    s.hasOpensubtitlesPassword
                }
                let nextLangs = (obj["subtitlePreferredLanguages"] as? [String]) ?? s.subtitlePreferredLanguages
                if (obj["clearOpenlistToken"] as? Bool) == true,
                   let token = obj["openlistToken"] as? String,
                   !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return json(
                        url: url,
                        status: 400,
                        body: #"{"error":"Cannot set openlistToken and clearOpenlistToken at the same time"}"#
                    )
                }
                let nextOpenlistEnabled = (obj["openlistEnabled"] as? Bool) ?? s.openlistEnabled
                let nextOpenlistUrl: String? = {
                    if obj.keys.contains("openlistUrl") {
                        if let raw = obj["openlistUrl"] as? String {
                            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                                .replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
                            return trimmed.isEmpty ? nil : trimmed
                        }
                        return nil
                    }
                    return s.openlistUrl
                }()
                let nextHasOpenlistToken: Bool = if (obj["clearOpenlistToken"] as? Bool) == true {
                    false
                } else if let token = obj["openlistToken"] as? String,
                          !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    true
                } else {
                    s.hasOpenlistToken
                }
                let nextOpenlistMode: OpenListDownloadMode = if let rawMode = obj["openlistDownloadMode"] as? String,
                                                                let parsed = OpenListDownloadMode(rawValue: rawMode) {
                    parsed
                } else {
                    s.openlistDownloadMode
                }
                state.settings = PublicSettings(
                    hasAIOStreamsUrl: nextHasAIOStreams,
                    aiostreamsHostHint: nextAIOStreamsHint,
                    jellyfinEnabled: s.jellyfinEnabled,
                    jellyfinUrl: s.jellyfinUrl,
                    hasJellyfinApiKey: s.hasJellyfinApiKey,
                    jellyfinNamingEnabled: nextJellyfinNaming,
                    jellyfinExcludedLibraryIds: s.jellyfinExcludedLibraryIds,
                    jellyfinExcludedTags: s.jellyfinExcludedTags,
                    libraryRoots: s.libraryRoots,
                    maxConcurrentDownloads: nextMaxConcurrent,
                    downloadSplit: nextDownloadSplit,
                    downloadSpeedLimit: nextDownloadSpeedLimit,
                    downloadPerFileSpeedLimit: nextPerFileSpeedLimit,
                    cachedOnlyDefault: nextCachedOnlyDefault,
                    creditsEnabled: s.creditsEnabled,
                    defaultDailyCredits: s.defaultDailyCredits,
                    serverTimezone: s.serverTimezone,
                    emailEnabled: s.emailEnabled,
                    emailProvider: s.emailProvider,
                    emailFromAddress: s.emailFromAddress,
                    emailFromName: s.emailFromName,
                    hasResendApiKey: s.hasResendApiKey,
                    smtpHost: s.smtpHost,
                    smtpPort: s.smtpPort,
                    smtpSecure: s.smtpSecure,
                    smtpUser: s.smtpUser,
                    hasSmtpPassword: s.hasSmtpPassword,
                    adminEmailRecipients: s.adminEmailRecipients,
                    adminDigest: s.adminDigest,
                    userDigest: s.userDigest,
                    suppressEmailIfReadInApp: s.suppressEmailIfReadInApp,
                    notifyAdminOnDownloadFailed: s.notifyAdminOnDownloadFailed,
                    hasOpensubtitlesApiKey: nextHasOSKey,
                    opensubtitlesUsername: nextOSUser,
                    hasOpensubtitlesPassword: nextHasOSPass,
                    subtitlePreferredLanguages: nextLangs,
                    openlistEnabled: nextOpenlistEnabled,
                    openlistUrl: nextOpenlistUrl,
                    hasOpenlistToken: nextHasOpenlistToken,
                    openlistDownloadMode: nextOpenlistMode
                )
            }
            return encodeJSON(url: url, status: 200, value: SettingsResponse(settings: state.settings))

        case ("POST", "/api/settings/test-openlist"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            if (obj["clearOpenlistToken"] as? Bool) == true,
               let token = obj["openlistToken"] as? String,
               !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return json(
                    url: url,
                    status: 400,
                    body: #"{"error":"Cannot set openlistToken and clearOpenlistToken at the same time"}"#
                )
            }
            let effectiveUrl: String? = {
                if obj.keys.contains("openlistUrl") {
                    if let raw = obj["openlistUrl"] as? String {
                        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        return trimmed.isEmpty ? nil : trimmed
                    }
                    return nil
                }
                return state.settings.openlistUrl
            }()
            guard let effectiveUrl, SettingsPayloadBuilder.isValidHTTPURL(effectiveUrl) else {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: OpenListTestResult(
                        ok: false,
                        drives: nil,
                        error: effectiveUrl == nil
                            ? "OpenList URL is not configured"
                            : "OpenList URL must be a valid http:// or https:// address"
                    )
                )
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: OpenListTestResult(
                    ok: true,
                    drives: [
                        OpenListTestDrive(name: "baidu", path: "/baidu"),
                        OpenListTestDrive(name: "quark", path: "/quark"),
                    ],
                    error: nil
                )
            )

        case ("POST", "/api/settings/test-opensubtitles"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            if (obj["clearOpensubtitlesApiKey"] as? Bool) == true {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: OpenSubtitlesTestResult(
                        ok: false,
                        authenticated: false,
                        remaining: nil,
                        allowedDownloads: nil,
                        userLevel: nil,
                        error: "OpenSubtitles API key is required."
                    )
                )
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: OpenSubtitlesTestResult(
                    ok: true,
                    authenticated: true,
                    remaining: state.subtitleRemainingQuota,
                    allowedDownloads: 20,
                    userLevel: "Sub leecher",
                    error: nil
                )
            )

        case ("GET", "/api/subtitles/targets"):
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let mediaTypeRaw = components?.queryItems?.first(where: { $0.name == "mediaType" })?.value ?? "movie"
            let mediaType: CatalogMediaType = mediaTypeRaw == "series" ? .series : .movie
            let imdbId = components?.queryItems?.first(where: { $0.name == "imdbId" })?.value ?? "tt0133093"
            let targets = Self.mockSubtitleTargets(mediaType: mediaType, imdbId: imdbId)
            return encodeJSON(
                url: url,
                status: 200,
                value: SubtitleTargetsResponse(
                    mediaType: mediaType,
                    imdbId: imdbId,
                    hasConfiguredProvider: state.settings.hasOpensubtitlesApiKey,
                    preferredLanguages: state.settings.subtitlePreferredLanguages,
                    targets: targets,
                    jellyfinWarning: nil
                )
            )

        case ("POST", "/api/subtitles/search"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let langs = (obj["languages"] as? [String]) ?? state.settings.subtitlePreferredLanguages
            let matchImdb = (obj["matchImdb"] as? Bool) ?? true
            let queryUsed = obj["query"] as? String
            let candidates = Self.mockSubtitleCandidates(languages: langs)
            return encodeJSON(
                url: url,
                status: 200,
                value: SubtitleSearchResponse(
                    provider: "opensubtitles",
                    languages: langs,
                    matchImdb: matchImdb,
                    queryUsed: queryUsed,
                    results: candidates
                )
            )

        case ("POST", "/api/subtitles/batch-match"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let imdbId = (obj["imdbId"] as? String) ?? "tt11280740"
            let season = (obj["season"] as? Int) ?? 1
            let langs = (obj["languages"] as? [String]) ?? state.settings.subtitlePreferredLanguages
            let epObjs = (obj["episodes"] as? [[String: Any]]) ?? []
            var results: [BatchSubtitleEpisodeResult] = []
            for epObj in epObjs {
                let epNum = (epObj["episode"] as? Int) ?? 1
                let targetKey = epObj["targetKey"] as? String
                let alts = Self.mockSubtitleCandidates(languages: langs, episodeSuffix: "S\(String(format: "%02d", season))E\(String(format: "%02d", epNum))")
                var matchedByLang: [String: SubtitleCandidateDTO?] = [:]
                for lang in langs {
                    matchedByLang[lang] = alts.first(where: { $0.language == lang })
                }
                results.append(
                    BatchSubtitleEpisodeResult(
                        episode: epNum,
                        targetKey: targetKey,
                        matchedSubtitle: alts.first,
                        matchedByLanguage: matchedByLang,
                        alternatives: alts,
                        error: nil
                    )
                )
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: BatchSubtitleMatchResponse(
                    provider: "opensubtitles",
                    imdbId: imdbId,
                    season: season,
                    languages: langs,
                    results: results,
                    totalMatched: results.count,
                    quota: SubtitleQuotaInfo(
                        remaining: state.subtitleRemainingQuota,
                        resetTimeUtc: "2026-12-26T00:00:00Z",
                        allowedDownloads: 20,
                        userLevel: "Sub leecher"
                    )
                )
            )

        case ("POST", "/api/subtitles/download"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            if let items = obj["items"] as? [[String: Any]] {
                var results: [DownloadSubtitleItemResult] = []
                for item in items {
                    results.append(Self.applyMockSubtitleDownload(item: item))
                }
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: DownloadSubtitleBatchResponse(
                        results: results,
                        warnings: [],
                        quota: SubtitleQuotaInfo(
                            remaining: state.subtitleRemainingQuota,
                            resetTimeUtc: "2026-12-26T00:00:00Z"
                        )
                    )
                )
            } else {
                let result = Self.applyMockSubtitleDownload(item: obj)
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: DownloadSubtitleSingleResponse(
                        result: result,
                        quota: SubtitleQuotaInfo(
                            remaining: state.subtitleRemainingQuota,
                            resetTimeUtc: "2026-12-26T00:00:00Z"
                        )
                    )
                )
            }

        case ("POST", "/api/settings/test-aiostreams"):
            return encodeJSON(
                url: url,
                status: 200,
                value: ManifestTestResult(
                    ok: true,
                    addonName: "AIOStreams Mock",
                    version: "2.4.0",
                    hostHint: "addon.example.com",
                    resources: ["stream"],
                    error: nil
                )
            )

        case ("POST", "/api/settings/test-jellyfin"):
            return encodeJSON(
                url: url,
                status: 200,
                value: JellyfinTestResult(ok: true, serverName: "Home Jellyfin", version: "10.10.3", error: nil)
            )

        case ("POST", "/api/settings/test-email"):
            return encodeJSON(
                url: url,
                status: 200,
                value: EmailTestResult(ok: true, provider: state.settings.emailProvider, error: nil)
            )

        case ("GET", "/api/jellyfin/libraries"), ("POST", "/api/jellyfin/libraries"):
            return encodeJSON(
                url: url,
                status: 200,
                value: JellyfinLibrariesResponse(libraries: [
                    JellyfinLibraryDTO(id: "lib-movies", name: "Movies", collectionType: "movies", locations: ["/data/movies"]),
                    JellyfinLibraryDTO(id: "lib-private", name: "Archive", collectionType: "movies", locations: ["/data/archive"]),
                ])
            )

        case ("POST", "/api/jellyfin/refresh"):
            return encodeJSON(
                url: url,
                status: 200,
                value: JellyfinRefreshResponse(ok: true)
            )

        case ("GET", "/api/outbox"):
            let statusParam = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "status" })?.value
            let allowed: Set<String> = statusParam.map { Set($0.split(separator: ",").map(String.init)) }
                ?? Set(["pending", "failed", "dead"])
            let filtered = state.outboxJobs.filter { allowed.contains($0.status.rawValue) }
            return encodeJSON(url: url, status: 200, value: OutboxListResponse(jobs: filtered))

        case ("POST", let path) where path.hasPrefix("/api/outbox/") && path.hasSuffix("/retry"):
            let idStr = path.replacingOccurrences(of: "/api/outbox/", with: "").replacingOccurrences(of: "/retry", with: "")
            let id = Int(idStr) ?? -1
            if let idx = state.outboxJobs.firstIndex(where: { $0.id == id }) {
                let old = state.outboxJobs[idx]
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                let updated = OutboxJobDTO(
                    id: old.id, eventType: old.eventType, dedupeKey: old.dedupeKey, payload: old.payload,
                    status: .pending, attempts: 0, maxAttempts: old.maxAttempts, nextRunAt: nowMs,
                    lockedAt: nil, lastError: nil, createdAt: old.createdAt, updatedAt: nowMs
                )
                state.outboxJobs[idx] = updated
                return encodeJSON(url: url, status: 200, value: OutboxRetryResponse(job: updated))
            }
            return json(url: url, status: 404, body: #"{"error":"Outbox job not found"}"#)

        case ("GET", let path) where path.hasPrefix("/api/streams/"):
            let parts = path.replacingOccurrences(of: "/api/streams/", with: "").split(separator: "/", maxSplits: 1)
            let mediaType: CatalogMediaType = (parts.first == "series") ? .series : .movie
            let stremioId = parts.count > 1 ? String(parts[1]) : "tt15239678"
            let s1 = ParsedStreamDTO(
                id: "stream-4k-cached",
                playable: true,
                unsupportedReason: nil,
                url: "https://cdn.example.com/dune-4k.mkv",
                proxyHeaders: nil,
                rejectedHeaders: [],
                filename: "Dune.Part.Two.2024.2160p.DV.HEVC-FLUX.mkv",
                sizeBytes: 18_500_000_000,
                resolution: "2160p",
                codec: "HEVC",
                hdr: ["DV", "HDR10"],
                audio: ["TrueHD", "Atmos"],
                audioChannels: ["7.1"],
                languages: ["English"],
                subtitles: ["English"],
                releaseGroup: "FLUX",
                bingeGroup: "flux-4k",
                cacheStatus: .cached,
                addonName: "Torrentio",
                rawName: "4K DV FLUX",
                rawDescription: "Cached direct HTTP stream",
                sourceFingerprint: SourceFingerprint(
                    releaseGroup: "FLUX",
                    resolution: "2160p",
                    codec: "HEVC",
                    hdr: ["DV", "HDR10"],
                    audio: ["TrueHD", "Atmos"],
                    sizeBytes: 18_500_000_000,
                    bingeGroup: "flux-4k",
                    filename: "Dune.Part.Two.2024.2160p.DV.HEVC-FLUX.mkv",
                    cacheStatus: .cached
                )
            )
            let s2 = ParsedStreamDTO(
                id: "stream-1080p-uncached",
                playable: true,
                unsupportedReason: nil,
                url: "https://cdn.example.com/dune-1080p.mkv",
                proxyHeaders: nil,
                rejectedHeaders: [],
                filename: "Dune.Part.Two.2024.1080p.HEVC-NTb.mkv",
                sizeBytes: 4_200_000_000,
                resolution: "1080p",
                codec: "HEVC",
                hdr: [],
                audio: ["DDP"],
                audioChannels: ["5.1"],
                languages: ["English"],
                subtitles: [],
                releaseGroup: "NTb",
                bingeGroup: "ntb-1080p",
                cacheStatus: .uncached,
                addonName: "Torrentio",
                rawName: "1080p NTb",
                rawDescription: "Uncached stream",
                sourceFingerprint: SourceFingerprint(
                    releaseGroup: "NTb",
                    resolution: "1080p",
                    codec: "HEVC",
                    hdr: [],
                    audio: ["DDP"],
                    sizeBytes: 4_200_000_000,
                    bingeGroup: "ntb-1080p",
                    filename: "Dune.Part.Two.2024.1080p.HEVC-NTb.mkv",
                    cacheStatus: .uncached
                )
            )
            return encodeJSON(
                url: url,
                status: 200,
                value: StreamsResponse(type: mediaType, id: stremioId, streams: [s1, s2])
            )

        case ("POST", "/api/streams/batch-match"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let targetEpisodes = (obj["targetEpisodes"] as? [Int]) ?? []
            let results = targetEpisodes.map { ep in
                let matched = ParsedStreamDTO(
                    id: "batch-ep-\(ep)",
                    playable: true,
                    url: "https://cdn.example.com/ep-\(ep).mkv",
                    filename: "Series.S01E0\(ep).2160p-FLUX.mkv",
                    sizeBytes: 3_500_000_000,
                    resolution: "2160p",
                    codec: "HEVC",
                    releaseGroup: "FLUX",
                    cacheStatus: .cached
                )
                return BatchMatchEpisodeResult(
                    episode: ep,
                    confidence: .high,
                    matchedStream: matched,
                    alternatives: [matched],
                    error: nil
                )
            }
            return encodeJSON(url: url, status: 200, value: BatchMatchResponse(results: results))

        case ("GET", "/api/files/roots"):
            var roots: [MediaRootInfo] = [
                MediaRootInfo(path: "/media/movies", exists: true, writable: true),
                MediaRootInfo(path: "/media/tv", exists: true, writable: true),
            ]
            var seenPaths = Set(roots.map(\.path))
            for configured in state.settings.libraryRoots where seenPaths.insert(configured.containerPath).inserted {
                roots.append(MediaRootInfo(path: configured.containerPath, exists: true, writable: true))
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: MediaRootsResponse(
                    roots: roots,
                    mode: "dynamic",
                    browseFilesystemAllowed: true
                )
            )

        case ("GET", "/api/files/browse"):
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let scope = components?.queryItems?.first(where: { $0.name == "scope" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawRequested = components?.queryItems?.first(where: { $0.name == "path" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)

            if scope == "filesystem" {
                let requested = rawRequested.flatMap { $0.isEmpty ? nil : $0 } ?? "/"
                let parentPath: String?
                if requested == "/" {
                    parentPath = nil
                } else {
                    let parts = requested.split(separator: "/").map(String.init)
                    parentPath = parts.count <= 1 ? "/" : "/" + parts.dropLast().joined(separator: "/")
                }

                var dirs: [MediaDirEntry] = []
                switch requested {
                case "/":
                    dirs = [
                        MediaDirEntry(name: "media", path: "/media", type: "directory", sizeBytes: nil),
                    ]
                case "/media":
                    dirs = [
                        MediaDirEntry(name: "movies", path: "/media/movies", type: "directory", sizeBytes: nil),
                        MediaDirEntry(name: "tv", path: "/media/tv", type: "directory", sizeBytes: nil),
                    ]
                case "/media/movies":
                    dirs = [
                        MediaDirEntry(name: "4K", path: "/media/movies/4K", type: "directory", sizeBytes: nil),
                    ]
                case "/media/tv":
                    dirs = [
                        MediaDirEntry(name: "Severance (2022)", path: "/media/tv/Severance (2022)", type: "directory", sizeBytes: nil),
                    ]
                default:
                    dirs = []
                }
                if let extra = state.customSubdirs[requested] {
                    dirs.append(contentsOf: extra)
                }
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: BrowseMediaResult(
                        path: requested,
                        mountRoot: "/",
                        parentPath: parentPath,
                        directories: dirs,
                        files: []
                    )
                )
            }

            let requested = rawRequested.flatMap { $0.isEmpty ? nil : $0 } ?? "/media/movies"
            let mountRoot = requested.hasPrefix("/media/tv") ? "/media/tv" : "/media/movies"
            let parentPath: String? = (requested == mountRoot) ? nil : mountRoot
            var dirs: [MediaDirEntry] = []
            if requested == "/media/movies" {
                dirs = [
                    MediaDirEntry(name: ".incomplete", path: "/media/movies/.incomplete", type: "directory", sizeBytes: nil),
                    MediaDirEntry(name: "4K", path: "/media/movies/4K", type: "directory", sizeBytes: nil),
                ]
            } else if requested == "/media/tv" {
                dirs = [
                    MediaDirEntry(name: "Severance (2022)", path: "/media/tv/Severance (2022)", type: "directory", sizeBytes: nil),
                ]
            }
            if let extra = state.customSubdirs[requested] {
                dirs.append(contentsOf: extra)
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: BrowseMediaResult(
                    path: requested,
                    mountRoot: mountRoot,
                    parentPath: parentPath,
                    directories: dirs,
                    files: []
                )
            )

        case ("POST", "/api/files/mkdir"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let parentPath = (obj["parentPath"] as? String) ?? "/media/movies"
            let name = (obj["name"] as? String) ?? "NewFolder"
            let fullPath = "\(parentPath)/\(name)"
            let mountRoot = parentPath.hasPrefix("/media/tv") ? "/media/tv" : "/media/movies"
            var existing = state.customSubdirs[parentPath] ?? []
            existing.append(MediaDirEntry(name: name, path: fullPath, type: "directory", sizeBytes: nil))
            state.customSubdirs[parentPath] = existing
            return encodeJSON(
                url: url,
                status: 201,
                value: CreatedMediaDirResult(path: fullPath, mountRoot: mountRoot, name: name)
            )

        case ("POST", "/api/files/preview-path"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let baseDir = (obj["baseDir"] as? String) ?? "/media/movies"
            let title = (obj["title"] as? String) ?? "Title"
            let fileRole = (obj["fileRole"] as? String)?.lowercased()
            let originalFilename = (obj["originalFilename"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let mountRoot = baseDir.hasPrefix("/media/tv") ? "/media/tv" : "/media/movies"
            if fileRole == "uncategorized" {
                let rawName = originalFilename.flatMap { $0.isEmpty ? nil : $0 } ?? "extra_file"
                let dirPath = "\(baseDir)/\(title)"
                let fullPath = "\(dirPath)/\(rawName)"
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: PreviewPathResponse(
                        mountRoot: mountRoot,
                        baseDir: baseDir,
                        directoryPath: dirPath,
                        filename: rawName,
                        fullPath: fullPath,
                        relativePath: "\(title)/\(rawName)",
                        exists: false,
                        collision: false,
                        resolvedPath: fullPath,
                        detectedNaming: nil
                    )
                )
            }
            let fullPath = "\(baseDir)/\(title)/\(title).mkv"
            return encodeJSON(
                url: url,
                status: 200,
                value: PreviewPathResponse(
                    mountRoot: mountRoot,
                    baseDir: baseDir,
                    directoryPath: "\(baseDir)/\(title)",
                    filename: "\(title).mkv",
                    fullPath: fullPath,
                    relativePath: "\(title)/\(title).mkv",
                    exists: false,
                    collision: false,
                    resolvedPath: fullPath,
                    detectedNaming: nil
                )
            )

        case ("GET", "/api/downloads/last-destination"):
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            return encodeJSON(
                url: url,
                status: 200,
                value: LastDestinationResponse(
                    lastDestination: LastDestinationInfo(
                        destinationBaseDir: "/media/movies",
                        useJellyfinNaming: true,
                        smartNaming: true,
                        updatedAt: nowMs
                    )
                )
            )

        case ("GET", "/api/downloads"):
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let statusParam = components?.queryItems?.first(where: { $0.name == "status" })?.value ?? ""
            let providerParam = components?.queryItems?.first(where: { $0.name == "sourceProvider" })?.value ?? ""
            var filtered: [DownloadDTO] = state.downloads
            if !statusParam.isEmpty {
                let allowed = Set(statusParam.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
                filtered = filtered.filter { allowed.contains($0.status.rawValue.lowercased()) }
            }
            if !providerParam.isEmpty {
                let allowedProviders = Set(providerParam.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
                filtered = filtered.filter { allowedProviders.contains($0.sourceProvider.rawValue.lowercased()) }
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: DownloadsListResponse(
                    downloads: filtered,
                    pagination: PaginationMeta(page: 1, pageSize: 20, total: filtered.count, totalPages: 1)
                )
            )

        case ("POST", "/api/downloads"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if let items = obj["items"] as? [[String: Any]] {
                var created: [DownloadDTO] = []
                for item in items {
                    let dl = Self.makeMockQueuedDownload(id: state.nextDownloadID, dict: item, nowMs: nowMs)
                    state.nextDownloadID += 1
                    state.downloads.insert(dl, at: 0)
                    created.append(dl)
                }
                return encodeJSON(url: url, status: 201, value: BatchDownloadResponse(downloads: created))
            } else {
                let dl = Self.makeMockQueuedDownload(id: state.nextDownloadID, dict: obj, nowMs: nowMs)
                state.nextDownloadID += 1
                state.downloads.insert(dl, at: 0)
                return encodeJSON(url: url, status: 201, value: DownloadResponse(download: dl))
            }

        case ("POST", let path) where path.hasPrefix("/api/downloads/") && path.hasSuffix("/pause"):
            let id = Self.extractDownloadID(from: path, suffix: "/pause")
            guard let updated = Self.mutateMockDownload(id: id, nextStatus: .paused) else {
                return json(url: url, status: 404, body: #"{"error":"Download not found"}"#)
            }
            return encodeJSON(url: url, status: 200, value: DownloadResponse(download: updated))

        case ("POST", let path) where path.hasPrefix("/api/downloads/") && path.hasSuffix("/resume"):
            let id = Self.extractDownloadID(from: path, suffix: "/resume")
            guard let updated = Self.mutateMockDownload(id: id, nextStatus: .downloading) else {
                return json(url: url, status: 404, body: #"{"error":"Download not found"}"#)
            }
            return encodeJSON(url: url, status: 200, value: DownloadResponse(download: updated))

        case ("POST", let path) where path.hasPrefix("/api/downloads/") && path.hasSuffix("/cancel"):
            let id = Self.extractDownloadID(from: path, suffix: "/cancel")
            guard let updated = Self.mutateMockDownload(id: id, nextStatus: .cancelled) else {
                return json(url: url, status: 404, body: #"{"error":"Download not found"}"#)
            }
            return encodeJSON(url: url, status: 200, value: DownloadResponse(download: updated))

        case ("POST", let path) where path.hasPrefix("/api/downloads/") && path.hasSuffix("/retry"):
            let id = Self.extractDownloadID(from: path, suffix: "/retry")
            guard let existing = state.downloads.first(where: { $0.id == id }) else {
                return json(url: url, status: 404, body: #"{"error":"Download not found"}"#)
            }
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let replacementUrl = (obj["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if existing.sourceProvider == .directUrl && (replacementUrl ?? "").isEmpty {
                return json(
                    url: url,
                    status: 400,
                    body: #"{"error":"Direct URL downloads require a fresh replacement URL","code":"FRESH_URL_REQUIRED"}"#
                )
            }
            guard let updated = Self.mutateMockDownload(id: id, nextStatus: .queued, clearError: true) else {
                return json(url: url, status: 404, body: #"{"error":"Download not found"}"#)
            }
            return encodeJSON(url: url, status: 200, value: DownloadResponse(download: updated))

        case ("POST", "/api/openlist/list"):
            guard state.settings.openlistEnabled,
                  let openlistUrl = state.settings.openlistUrl,
                  !openlistUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return json(
                    url: url,
                    status: 400,
                    body: #"{"error":"OpenList is not configured","code":"OPENLIST_NOT_CONFIGURED"}"#
                )
            }
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let reqPath = ((obj["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "/"
            let page = max(1, (obj["page"] as? Int) ?? 1)
            let perPage = max(1, min(500, (obj["perPage"] as? Int) ?? 200))
            let (parentPath, allEntries) = Self.mockOpenListEntries(for: reqPath)
            let startIdx = min((page - 1) * perPage, allEntries.count)
            let endIdx = min(startIdx + perPage, allEntries.count)
            let slice = Array(allEntries[startIdx..<endIdx])
            return encodeJSON(
                url: url,
                status: 200,
                value: OpenListListResponse(
                    path: reqPath,
                    parentPath: parentPath,
                    total: allEntries.count,
                    entries: slice
                )
            )

        case ("POST", "/api/external/map-episodes"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let response = Self.mockMapExternalEpisodes(body: obj)
            return encodeJSON(url: url, status: 200, value: response)

        case ("POST", "/api/external/probe-urls"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let items = (obj["items"] as? [[String: Any]]) ?? []
            let results: [ProbeURLItemResultDTO] = items.map { item in
                let id = (item["id"] as? String) ?? UUID().uuidString
                let rawUrl = (item["url"] as? String) ?? ""
                if rawUrl.lowercased().contains("fail-probe") {
                    return ProbeURLItemResultDTO(
                        id: id,
                        ok: false,
                        filename: nil,
                        extension: nil,
                        sizeBytes: nil,
                        contentType: nil,
                        error: "Upstream returned HTTP 403"
                    )
                }
                let lastComponent = URL(string: rawUrl)?.lastPathComponent ?? ""
                let hasExt = lastComponent.contains(".") && !lastComponent.hasSuffix(".")
                let filename = hasExt ? lastComponent : "Probed_Episode_01.mp4"
                let ext = hasExt ? ".\((lastComponent as NSString).pathExtension.lowercased())" : ".mp4"
                return ProbeURLItemResultDTO(
                    id: id,
                    ok: true,
                    filename: filename,
                    extension: ext,
                    sizeBytes: 1_234_567_890,
                    contentType: "video/mp4",
                    error: nil
                )
            }
            return encodeJSON(url: url, status: 200, value: ProbeURLsResponse(results: results))

        case ("POST", "/api/external/subtitles"):
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let baseDir = (obj["destinationBaseDir"] as? String) ?? "/media/movies"
            let title = (obj["title"] as? String) ?? "Title"
            let items = (obj["items"] as? [[String: Any]]) ?? []
            let results: [StandaloneExternalSubtitleItemResultDTO] = items.map { item in
                let season = item["season"] as? Int
                let episode = item["episode"] as? Int
                let lang = (item["language"] as? String) ?? "zh-cn"
                let ext = (item["extension"] as? String) ?? ".srt"
                let cleanExt = ext.hasPrefix(".") ? ext : ".\(ext)"
                let epSuffix: String = if let season, let episode {
                    String(format: " S%02dE%02d", season, episode)
                } else {
                    ""
                }
                let filename = "\(title)\(epSuffix).\(lang)\(cleanExt)"
                return StandaloneExternalSubtitleItemResultDTO(
                    status: .saved,
                    season: season,
                    episode: episode,
                    language: lang,
                    extension: cleanExt,
                    matchedExistingVideo: true,
                    finalPath: "\(baseDir)/\(title)/\(filename)",
                    filename: filename,
                    code: nil,
                    error: nil
                )
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: InstallExternalSubtitlesResponse(results: results, warnings: [])
            )

        case ("DELETE", let path) where path.hasPrefix("/api/downloads/"):
            let idStr = path.replacingOccurrences(of: "/api/downloads/", with: "")
            guard let id = Int(idStr) else {
                return json(url: url, status: 400, body: #"{"error":"Invalid download ID"}"#)
            }
            state.downloads.removeAll { $0.id == id }
            return json(url: url, status: 200, body: #"{"ok":true}"#)

        case ("POST", let path) where path.hasPrefix("/api/requests/") && path.hasSuffix("/fulfill"):
            let idStr = path
                .replacingOccurrences(of: "/api/requests/", with: "")
                .replacingOccurrences(of: "/fulfill", with: "")
            guard let reqID = Int(idStr),
                  let idx = state.requests.firstIndex(where: { $0.id == reqID }) else {
                return json(url: url, status: 404, body: #"{"error":"Request not found"}"#)
            }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let req = state.requests[idx]
            let updatedItems = req.items.map { item -> RequestItemDTO in
                guard item.status == .pending || item.status == .failed else { return item }
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .queued, fulfillmentMethod: .download,
                    fulfillmentNote: nil, declineReason: nil, resolvedBy: 1, resolvedAt: nil,
                    progress: 0, createdAt: item.createdAt, updatedAt: nowMs, downloadId: state.nextDownloadID
                )
            }
            let counts = RequestCounts(
                total: updatedItems.count,
                available: updatedItems.filter { $0.status == .available }.count,
                downloading: updatedItems.filter { $0.status == .downloading || $0.status == .queued }.count,
                pending: updatedItems.filter { $0.status == .pending }.count,
                failed: updatedItems.filter { $0.status == .failed }.count,
                declined: updatedItems.filter { $0.status == .declined }.count,
                cancelled: updatedItems.filter { $0.status == .cancelled }.count
            )
            let updatedReq = RequestDTO(
                id: req.id, userId: req.userId, username: req.username, mediaType: req.mediaType,
                imdbId: req.imdbId, title: req.title, year: req.year, posterUrl: req.posterUrl,
                note: req.note, status: .downloading, fulfillmentMode: .download,
                fulfillmentNote: req.fulfillmentNote, declineReason: req.declineReason,
                version: req.version + 1, counts: counts, progress: 0, items: updatedItems,
                notifyTargets: req.notifyTargets, createdAt: req.createdAt, updatedAt: nowMs,
                hasOverlap: req.hasOverlap, overlappingRequests: req.overlappingRequests
            )
            state.requests[idx] = updatedReq
            let queued = DownloadDTO(
                id: state.nextDownloadID,
                requestId: req.id,
                requestItemId: updatedItems.first?.id,
                mediaType: req.mediaType == .series ? .series : .movie,
                imdbId: req.imdbId,
                title: req.title,
                seasonKey: -1,
                episodeKey: -1,
                status: .queued,
                aria2Gid: "gid-\(state.nextDownloadID)",
                sourceUrlRedacted: "https://cdn.example.com/***",
                sourceFingerprint: nil,
                destinationRoot: "/media/movies",
                destinationBaseDir: "/media/movies",
                destinationPath: "/media/movies/\(req.title).mkv",
                stagingDir: "/media/movies/.incomplete",
                collisionPolicy: .error,
                jellyfinNaming: true,
                expectedBytes: 18_500_000_000,
                downloadedBytes: 0,
                totalBytes: 18_500_000_000,
                speedBytes: 0,
                etaSeconds: nil,
                errorMessage: nil,
                createdBy: 1,
                createdAt: nowMs,
                updatedAt: nowMs,
                completedAt: nil
            )
            state.nextDownloadID += 1
            state.downloads.insert(queued, at: 0)
            return encodeJSON(
                url: url,
                status: 200,
                value: FulfillRequestResponse(request: updatedReq, queuedDownloads: [queued])
            )

        default:
            return json(url: url, status: 404, body: #"{"error":"Not found"}"#)
        }
    }

    private static func readBody(from request: URLRequest) -> String {
        if let body = request.httpBody, let text = String(data: body, encoding: .utf8) {
            return text
        }
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            return String(data: data, encoding: .utf8) ?? ""
        }
        return ""
    }

    private static func makeHTTPResponse(
        url: URL,
        statusCode: Int,
        headerFields: [String: String]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headerFields
        ) ?? HTTPURLResponse()
    }

    private static func encodeJSON<T: Encodable>(url: URL, status: Int, value: T) -> (HTTPURLResponse, Data) {
        let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
        let response = makeHTTPResponse(
            url: url,
            statusCode: status,
            headerFields: ["Content-Type": "application/json"]
        )
        return (response, data)
    }

    private static func initialRequests(isAdmin: Bool) -> [RequestDTO] {
        let nowMs: Int64 = 1_700_000_400_000
        let movie = RequestDTO(
            id: 42,
            userId: 2,
            username: isAdmin ? "alex" : nil,
            mediaType: .movie,
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            year: "2024",
            posterUrl: "https://watch.example.com/mock-artwork/dune-poster.png",
            note: "4K HDR please",
            status: .pending,
            fulfillmentMode: nil,
            fulfillmentNote: nil,
            declineReason: nil,
            version: 1,
            counts: RequestCounts(total: 1, available: 0, downloading: 0, pending: 1, failed: 0, declined: 0, cancelled: 0),
            progress: 0,
            items: [
                RequestItemDTO(
                    id: 421,
                    requestId: 42,
                    season: -1,
                    episode: -1,
                    episodeTitle: nil,
                    status: .pending,
                    fulfillmentMethod: nil,
                    fulfillmentNote: nil,
                    declineReason: nil,
                    resolvedBy: nil,
                    resolvedAt: nil,
                    progress: 0,
                    createdAt: nowMs,
                    updatedAt: nowMs,
                    downloadId: nil
                ),
            ],
            notifyTargets: nil,
            createdAt: nowMs,
            updatedAt: nowMs,
            hasOverlap: isAdmin ? true : nil,
            overlappingRequests: isAdmin ? [
                RequestOverlapInfo(
                    requestId: 39,
                    userId: 3,
                    username: "sam",
                    status: .pending,
                    overlappingItems: [RequestOverlapEpisode(season: -1, episode: -1)]
                )
            ] : nil
        )

        let series = RequestDTO(
            id: 41,
            userId: 2,
            username: isAdmin ? "alex" : nil,
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            year: "2022",
            posterUrl: "https://watch.example.com/mock-artwork/severance-poster.png",
            note: nil,
            status: .partial,
            fulfillmentMode: .external,
            fulfillmentNote: nil,
            declineReason: nil,
            version: 2,
            counts: RequestCounts(total: 2, available: 1, downloading: 0, pending: 0, failed: 0, declined: 1, cancelled: 0),
            progress: 50,
            items: [
                RequestItemDTO(
                    id: 411,
                    requestId: 41,
                    season: 2,
                    episode: 1,
                    episodeTitle: "Hello, Ms. Cobel",
                    status: .available,
                    fulfillmentMethod: .external,
                    fulfillmentNote: "Added manually",
                    declineReason: nil,
                    resolvedBy: 1,
                    resolvedAt: nowMs - 10_000,
                    progress: 100,
                    createdAt: nowMs - 50_000,
                    updatedAt: nowMs - 10_000,
                    downloadId: nil
                ),
                RequestItemDTO(
                    id: 412,
                    requestId: 41,
                    season: 2,
                    episode: 2,
                    episodeTitle: "Goodbye, Mrs. Selvig",
                    status: .declined,
                    fulfillmentMethod: nil,
                    fulfillmentNote: nil,
                    declineReason: "Episode not released yet",
                    resolvedBy: 1,
                    resolvedAt: nowMs - 5_000,
                    progress: 0,
                    createdAt: nowMs - 50_000,
                    updatedAt: nowMs - 5_000,
                    downloadId: nil
                ),
            ],
            notifyTargets: nil,
            createdAt: nowMs - 50_000,
            updatedAt: nowMs - 5_000,
            hasOverlap: isAdmin ? false : nil,
            overlappingRequests: nil
        )

        return [movie, series]
    }

    private static func computeStatusCounts(_ requests: [RequestDTO]) -> RequestStatusCounts {
        var pending = 0
        var active = 0
        var partialFailed = 0
        var completed = 0
        var declined = 0
        for req in requests {
            switch req.status {
            case .pending: pending += 1
            case .downloading: active += 1
            case .partial, .failed: partialFailed += 1
            case .available: completed += 1
            case .declined, .cancelled: declined += 1
            case .unknown: break
            }
        }
        return RequestStatusCounts(
            all: requests.count,
            pending: pending,
            active: active,
            partialFailed: partialFailed,
            completed: completed,
            declined: declined
        )
    }

    private static func statusSortRank(_ status: RequestStatus) -> Int {
        switch status {
        case .pending: 0
        case .downloading: 1
        case .partial: 2
        case .failed: 3
        case .available: 4
        case .declined: 5
        case .cancelled: 6
        case .unknown: 7
        }
    }

    private static func sortMockRequests(
        _ requests: [RequestDTO],
        sortBy: String,
        sortDir: String,
        hiddenOrder: [Int]
    ) -> [RequestDTO] {
        let ascending = sortDir == "asc"
        let hiddenRankByID: [Int: Int] = Dictionary(
            uniqueKeysWithValues: hiddenOrder.enumerated().map { ($0.element, hiddenOrder.count - $0.offset) }
        )

        return requests.sorted { lhs, rhs in
            switch sortBy {
            case "fulfilledAt":
                let lf = lhs.fulfilledAt
                let rf = rhs.fulfilledAt
                switch (lf, rf) {
                case (nil, nil):
                    return lhs.id > rhs.id
                case (nil, _):
                    return false
                case (_, nil):
                    return true
                case let (l?, r?) where l != r:
                    return ascending ? (l < r) : (l > r)
                default:
                    return lhs.id > rhs.id
                }
            case "updatedAt":
                if lhs.updatedAt != rhs.updatedAt {
                    return ascending ? (lhs.updatedAt < rhs.updatedAt) : (lhs.updatedAt > rhs.updatedAt)
                }
                return lhs.id > rhs.id
            case "title":
                let cmp = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                if cmp != .orderedSame {
                    return ascending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
                }
                return lhs.id > rhs.id
            case "status":
                let lr = statusSortRank(lhs.status)
                let rr = statusSortRank(rhs.status)
                if lr != rr {
                    return ascending ? (lr < rr) : (lr > rr)
                }
                return lhs.id > rhs.id
            case "username":
                let lu = lhs.username ?? ""
                let ru = rhs.username ?? ""
                let cmp = lu.localizedCaseInsensitiveCompare(ru)
                if cmp != .orderedSame {
                    return ascending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
                }
                return lhs.id > rhs.id
            case "hiddenAt":
                let lr = hiddenRankByID[lhs.id] ?? 0
                let rr = hiddenRankByID[rhs.id] ?? 0
                if lr != rr {
                    return ascending ? (lr < rr) : (lr > rr)
                }
                return lhs.id > rhs.id
            default:
                if lhs.createdAt != rhs.createdAt {
                    return ascending ? (lhs.createdAt < rhs.createdAt) : (lhs.createdAt > rhs.createdAt)
                }
                return lhs.id > rhs.id
            }
        }
    }

    private static func mutateMockRequest(
        _ req: RequestDTO,
        action: String,
        itemIds: [Int]?,
        text: String?
    ) -> RequestDTO {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let targetSet = itemIds.map(Set.init)
        let updatedItems: [RequestItemDTO] = req.items.map { item in
            let targeted = targetSet?.contains(item.id) ?? true
            guard targeted else { return item }
            switch action {
            case "cancel":
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .cancelled, fulfillmentMethod: item.fulfillmentMethod,
                    fulfillmentNote: item.fulfillmentNote, declineReason: item.declineReason,
                    resolvedBy: item.resolvedBy, resolvedAt: item.resolvedAt, progress: item.progress,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            case "external":
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .available, fulfillmentMethod: .external,
                    fulfillmentNote: text, declineReason: nil,
                    resolvedBy: 1, resolvedAt: nowMs, progress: 100,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            case "decline":
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .declined, fulfillmentMethod: nil,
                    fulfillmentNote: nil, declineReason: text,
                    resolvedBy: 1, resolvedAt: nowMs, progress: 0,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            case "reopen":
                guard item.status == .declined else { return item }
                return RequestItemDTO(
                    id: item.id, requestId: item.requestId, season: item.season, episode: item.episode,
                    episodeTitle: item.episodeTitle, status: .pending, fulfillmentMethod: nil,
                    fulfillmentNote: nil, declineReason: nil,
                    resolvedBy: nil, resolvedAt: nil, progress: 0,
                    createdAt: item.createdAt, updatedAt: nowMs, downloadId: item.downloadId
                )
            default:
                return item
            }
        }

        let counts = RequestCounts(
            total: updatedItems.count,
            available: updatedItems.filter { $0.status == .available }.count,
            downloading: updatedItems.filter { $0.status == .downloading || $0.status == .queued }.count,
            pending: updatedItems.filter { $0.status == .pending }.count,
            failed: updatedItems.filter { $0.status == .failed }.count,
            declined: updatedItems.filter { $0.status == .declined }.count,
            cancelled: updatedItems.filter { $0.status == .cancelled }.count
        )

        let nextStatus: RequestStatus
        if action == "cancel" || counts.cancelled == counts.total {
            nextStatus = .cancelled
        } else if counts.available == counts.total {
            nextStatus = .available
        } else if counts.declined == counts.total {
            nextStatus = .declined
        } else if counts.pending == counts.total {
            nextStatus = .pending
        } else if counts.downloading > 0 {
            nextStatus = .downloading
        } else {
            nextStatus = .partial
        }

        return RequestDTO(
            id: req.id,
            userId: req.userId,
            username: req.username,
            mediaType: req.mediaType,
            imdbId: req.imdbId,
            title: req.title,
            year: req.year,
            posterUrl: req.posterUrl,
            note: req.note,
            status: nextStatus,
            fulfillmentMode: action == "external" ? .external : req.fulfillmentMode,
            fulfillmentNote: action == "external" ? text : req.fulfillmentNote,
            declineReason: action == "decline" ? text : (action == "reopen" ? nil : req.declineReason),
            version: req.version + 1,
            counts: counts,
            progress: counts.total > 0 ? Double(counts.available) / Double(counts.total) * 100 : 0,
            items: updatedItems,
            notifyTargets: req.notifyTargets,
            createdAt: req.createdAt,
            updatedAt: nowMs,
            hasOverlap: req.hasOverlap,
            overlappingRequests: req.overlappingRequests
        )
    }

    private static func initialUsers() -> [UserDTO] {
        [
            UserDTO(
                id: 1,
                username: "admin",
                role: .admin,
                createdAt: 1_700_000_000_000,
                updatedAt: 1_700_000_000_000,
                credits: CreditSummaryDTO(
                    enabled: true, unlimited: true, balance: nil, dailyAllowance: nil,
                    dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
                    lastRefillDay: nil, nextRefillAt: nil
                ),
                emails: [
                    UserEmailDTO(
                        id: 1,
                        email: "ops@example.com",
                        label: "Ops",
                        isDefault: true,
                        receiveAdminAlerts: true,
                        createdAt: 1_700_000_000_000
                    ),
                ]
            ),
            UserDTO(
                id: 2,
                username: "alex",
                role: .user,
                createdAt: 1_700_000_100_000,
                updatedAt: 1_700_000_100_000,
                credits: CreditSummaryDTO(
                    enabled: true, unlimited: false, balance: 4, dailyAllowance: 5,
                    dailyAllowanceOverride: nil, defaultDailyCredits: 5, serverTimezone: "UTC",
                    lastRefillDay: "2026-12-25", nextRefillAt: nil
                ),
                emails: [
                    UserEmailDTO(
                        id: 2,
                        email: "alex@example.com",
                        label: "Personal",
                        isDefault: true,
                        receiveAdminAlerts: false,
                        createdAt: 1_700_000_100_000
                    ),
                    UserEmailDTO(
                        id: 3,
                        email: "alex.work@example.com",
                        label: "Work",
                        isDefault: false,
                        receiveAdminAlerts: false,
                        createdAt: 1_700_000_200_000
                    ),
                ]
            ),
        ]
    }

    private static func initialOutboxJobs() -> [OutboxJobDTO] {
        [
            OutboxJobDTO(
                id: 201,
                eventType: "notification.email",
                dedupeKey: "digest:admin:1",
                payload: .object(["recipient": .string("ops@example.com")]),
                status: .dead,
                attempts: 5,
                maxAttempts: 5,
                nextRunAt: 1_700_000_500_000,
                lockedAt: nil,
                lastError: "SMTP connection timed out",
                createdAt: 1_700_000_000_000,
                updatedAt: 1_700_000_400_000
            ),
            OutboxJobDTO(
                id: 202,
                eventType: "jellyfin.refresh",
                dedupeKey: nil,
                payload: nil,
                status: .completed,
                attempts: 1,
                maxAttempts: 5,
                nextRunAt: 1_700_000_300_000,
                lockedAt: nil,
                lastError: nil,
                createdAt: 1_700_000_200_000,
                updatedAt: 1_700_000_300_000
            ),
        ]
    }

    private static func initialDownloads() -> [DownloadDTO] {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let active = DownloadDTO(
            id: 601,
            requestId: nil,
            requestItemId: nil,
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            seasonKey: 2,
            episodeKey: 1,
            status: .downloading,
            aria2Gid: "gid-601",
            sourceUrlRedacted: "https://cdn.example.com/***",
            sourceFingerprint: nil,
            destinationRoot: "/media/tv",
            destinationBaseDir: "/media/tv",
            destinationPath: "/media/tv/Severance (2022)/Season 02/Severance S02E01.mkv",
            stagingDir: "/media/tv/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: 4_000_000_000,
            downloadedBytes: 2_000_000_000,
            totalBytes: 4_000_000_000,
            speedBytes: 15_728_640,
            etaSeconds: 127,
            errorMessage: nil,
            createdBy: 1,
            createdAt: nowMs - 20_000,
            updatedAt: nowMs,
            completedAt: nil
        )
        let failed = DownloadDTO(
            id: 602,
            requestId: nil,
            requestItemId: nil,
            mediaType: .movie,
            imdbId: "tt0133093",
            title: "The Matrix",
            seasonKey: -1,
            episodeKey: -1,
            status: .failed,
            aria2Gid: "gid-602",
            sourceUrlRedacted: "https://cdn.example.com/***",
            sourceFingerprint: nil,
            destinationRoot: "/media/movies",
            destinationBaseDir: "/media/movies",
            destinationPath: "/media/movies/The Matrix (1999)/The Matrix (1999).mkv",
            stagingDir: "/media/movies/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: 8_000_000_000,
            downloadedBytes: 500_000_000,
            totalBytes: 8_000_000_000,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: "Upstream stream URL expired (HTTP 403).",
            createdBy: 1,
            createdAt: nowMs - 100_000,
            updatedAt: nowMs - 80_000,
            completedAt: nil
        )
        let completed = DownloadDTO(
            id: 603,
            requestId: nil,
            requestItemId: nil,
            mediaType: .movie,
            imdbId: "tt15239678",
            title: "Dune",
            seasonKey: -1,
            episodeKey: -1,
            status: .completed,
            aria2Gid: "gid-603",
            sourceUrlRedacted: "https://cdn.example.com/***",
            sourceFingerprint: nil,
            destinationRoot: "/media/movies",
            destinationBaseDir: "/media/movies",
            destinationPath: "/media/movies/Dune (2021)/Dune (2021).mkv",
            stagingDir: "/media/movies/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: 10_000_000_000,
            downloadedBytes: 10_000_000_000,
            totalBytes: 10_000_000_000,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: nil,
            createdBy: 1,
            createdAt: nowMs - 200_000,
            updatedAt: nowMs - 180_000,
            completedAt: nowMs - 180_000
        )
        let failedDirectUrl = DownloadDTO(
            id: 604,
            requestId: nil,
            requestItemId: nil,
            mediaType: .movie,
            imdbId: "tt15239678",
            title: "Dune: Part Two",
            seasonKey: -1,
            episodeKey: -1,
            status: .failed,
            aria2Gid: "gid-604",
            sourceUrlRedacted: "https://dl.example.com/signed/***",
            sourceFingerprint: nil,
            destinationRoot: "/media/movies",
            destinationBaseDir: "/media/movies",
            destinationPath: "/media/movies/Dune Part Two (2024)/Dune Part Two (2024).mp4",
            stagingDir: "/media/movies/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: 6_400_000_000,
            downloadedBytes: 120_000_000,
            totalBytes: 6_400_000_000,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: "Signed Direct URL expired (HTTP 403).",
            createdBy: 1,
            createdAt: nowMs - 300_000,
            updatedAt: nowMs - 290_000,
            completedAt: nil,
            sourceProvider: .directUrl,
            fileRole: .video
        )
        let completedOpenListExtra = DownloadDTO(
            id: 605,
            requestId: nil,
            requestItemId: nil,
            mediaType: .series,
            imdbId: "tt11280740",
            title: "Severance",
            seasonKey: -1,
            episodeKey: -1,
            status: .completed,
            aria2Gid: "gid-605",
            sourceUrlRedacted: "openlist:/quark/JDrama/Extras_Notes.txt",
            sourceFingerprint: nil,
            destinationRoot: "/media/tv",
            destinationBaseDir: "/media/tv",
            destinationPath: "/media/tv/Severance (2022)/Extras_Notes.txt",
            stagingDir: "/media/tv/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: 1_024,
            downloadedBytes: 1_024,
            totalBytes: 1_024,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: nil,
            createdBy: 1,
            createdAt: nowMs - 400_000,
            updatedAt: nowMs - 390_000,
            completedAt: nowMs - 390_000,
            sourceProvider: .openlist,
            fileRole: .uncategorized
        )
        return [active, failed, completed, failedDirectUrl, completedOpenListExtra]
    }

    private static func extractDownloadID(from path: String, suffix: String) -> Int {
        let raw = path
            .replacingOccurrences(of: "/api/downloads/", with: "")
            .replacingOccurrences(of: suffix, with: "")
        return Int(raw) ?? -1
    }

    private static func mutateMockDownload(
        id: Int,
        nextStatus: DownloadStatus,
        clearError: Bool = false
    ) -> DownloadDTO? {
        guard let idx = state.downloads.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        let prev = state.downloads[idx]
        let updated = DownloadDTO(
            id: prev.id,
            requestId: prev.requestId,
            requestItemId: prev.requestItemId,
            mediaType: prev.mediaType,
            imdbId: prev.imdbId,
            title: prev.title,
            seasonKey: prev.seasonKey,
            episodeKey: prev.episodeKey,
            status: nextStatus,
            aria2Gid: prev.aria2Gid,
            sourceUrlRedacted: prev.sourceUrlRedacted,
            sourceFingerprint: prev.sourceFingerprint,
            destinationRoot: prev.destinationRoot,
            destinationBaseDir: prev.destinationBaseDir,
            destinationPath: prev.destinationPath,
            stagingDir: prev.stagingDir,
            collisionPolicy: prev.collisionPolicy,
            jellyfinNaming: prev.jellyfinNaming,
            expectedBytes: prev.expectedBytes,
            downloadedBytes: nextStatus == .queued ? 0 : prev.downloadedBytes,
            totalBytes: prev.totalBytes,
            speedBytes: nextStatus == .downloading ? 12_582_912 : 0,
            etaSeconds: nextStatus == .downloading ? prev.etaSeconds : nil,
            errorMessage: clearError ? nil : prev.errorMessage,
            createdBy: prev.createdBy,
            createdAt: prev.createdAt,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000),
            completedAt: prev.completedAt,
            sourceProvider: prev.sourceProvider,
            fileRole: prev.fileRole
        )
        state.downloads[idx] = updated
        return updated
    }

    private static func mockOpenListEntries(for path: String) -> (parentPath: String?, entries: [OpenListEntryDTO]) {
        switch path {
        case "/":
            return (
                nil,
                [
                    OpenListEntryDTO(name: "baidu", path: "/baidu", isDir: true, sizeBytes: 0, detectedRole: .directory),
                    OpenListEntryDTO(name: "quark", path: "/quark", isDir: true, sizeBytes: 0, detectedRole: .directory),
                ]
            )
        case "/baidu":
            return (
                "/",
                [
                    OpenListEntryDTO(name: "Movies", path: "/baidu/Movies", isDir: true, sizeBytes: 0, detectedRole: .directory),
                ]
            )
        case "/baidu/Movies":
            return (
                "/baidu",
                [
                    OpenListEntryDTO(
                        name: "Dune.Part.Two.2024.2160p.mp4",
                        path: "/baidu/Movies/Dune.Part.Two.2024.2160p.mp4",
                        isDir: false,
                        sizeBytes: 14_200_000_000,
                        extension: ".mp4",
                        detectedRole: .video
                    ),
                    OpenListEntryDTO(
                        name: "Dune.Part.Two.2024.chs.ass",
                        path: "/baidu/Movies/Dune.Part.Two.2024.chs.ass",
                        isDir: false,
                        sizeBytes: 96_400,
                        extension: ".ass",
                        detectedRole: .subtitle
                    ),
                    OpenListEntryDTO(
                        name: "README.txt",
                        path: "/baidu/Movies/README.txt",
                        isDir: false,
                        sizeBytes: 2_048,
                        extension: ".txt",
                        detectedRole: .uncategorized
                    ),
                ]
            )
        case "/quark":
            return (
                "/",
                [
                    OpenListEntryDTO(name: "JDrama", path: "/quark/JDrama", isDir: true, sizeBytes: 0, detectedRole: .directory),
                ]
            )
        case "/quark/JDrama":
            return (
                "/quark",
                [
                    OpenListEntryDTO(
                        name: "[SubGroup][Show] 第01集 1920x1080.mp4",
                        path: "/quark/JDrama/[SubGroup][Show] 第01集 1920x1080.mp4",
                        isDir: false,
                        sizeBytes: 1_450_000_000,
                        extension: ".mp4",
                        detectedRole: .video
                    ),
                    OpenListEntryDTO(
                        name: "[SubGroup][Show] 第02集 1920x1080.mp4",
                        path: "/quark/JDrama/[SubGroup][Show] 第02集 1920x1080.mp4",
                        isDir: false,
                        sizeBytes: 1_510_000_000,
                        extension: ".mp4",
                        detectedRole: .video
                    ),
                    OpenListEntryDTO(
                        name: "[SubGroup][Show] 第01集.chs.ass",
                        path: "/quark/JDrama/[SubGroup][Show] 第01集.chs.ass",
                        isDir: false,
                        sizeBytes: 94_210,
                        extension: ".ass",
                        detectedRole: .subtitle
                    ),
                    OpenListEntryDTO(
                        name: "[SubGroup][Show] 第02集.zh-tw.srt",
                        path: "/quark/JDrama/[SubGroup][Show] 第02集.zh-tw.srt",
                        isDir: false,
                        sizeBytes: 82_400,
                        extension: ".srt",
                        detectedRole: .subtitle
                    ),
                    OpenListEntryDTO(
                        name: "Extras_Notes.txt",
                        path: "/quark/JDrama/Extras_Notes.txt",
                        isDir: false,
                        sizeBytes: 1_024,
                        extension: ".txt",
                        detectedRole: .uncategorized
                    ),
                ]
            )
        default:
            let parent = (path as NSString).deletingLastPathComponent
            return (parent.isEmpty ? "/" : parent, [])
        }
    }

    private static func mockMapExternalEpisodes(body: [String: Any]) -> MapEpisodesResponse {
        let mediaTypeRaw = (body["mediaType"] as? String) ?? "movie"
        let mediaType: CatalogMediaType = mediaTypeRaw == "series" ? .series : .movie
        let imdbId = (body["imdbId"] as? String) ?? "tt15239678"
        let seasonHint = body["seasonHint"] as? Int
        let episodeOffset = (body["episodeOffset"] as? Int) ?? 0
        let files = (body["files"] as? [[String: Any]]) ?? []
        let targets = (body["targetEpisodes"] as? [[String: Any]]) ?? []

        let videoExts: Set<String> = [".mkv", ".mp4", ".m4v", ".avi", ".mov", ".webm", ".ts", ".m2ts", ".mpg", ".mpeg", ".flv", ".wmv", ".ogv", ".3gp"]
        let subExts: Set<String> = [".srt", ".ass", ".ssa", ".vtt", ".sub"]

        let items: [MappedEpisodeItemDTO] = files.map { file in
            let id = (file["id"] as? String) ?? UUID().uuidString
            let filename = (file["filename"] as? String) ?? "file"
            let sizeBytes: Int64? = if let n = file["sizeBytes"] as? NSNumber { n.int64Value } else { nil }
            let rawExt = (file["extension"] as? String)
                ?? {
                    let ext = (filename as NSString).pathExtension
                    return ext.isEmpty ? nil : ".\(ext.lowercased())"
                }()
            let ext = rawExt.map { $0.hasPrefix(".") ? $0.lowercased() : ".\($0.lowercased())" }

            let role: EpisodeMapperRole = if let ext, videoExts.contains(ext) {
                .video
            } else if let ext, subExts.contains(ext) {
                .subtitle
            } else {
                .uncategorized
            }

            if role == .uncategorized {
                return MappedEpisodeItemDTO(
                    id: id,
                    filename: filename,
                    sizeBytes: sizeBytes,
                    extension: ext,
                    role: .uncategorized,
                    season: nil,
                    episode: nil,
                    rawParsedEpisode: nil,
                    subtitleLanguage: nil,
                    requestItemId: nil,
                    confidence: .none,
                    inLibrary: false,
                    alreadyDownloaded: false,
                    skipReason: .uncategorized,
                    action: .remove
                )
            }

            var subtitleLanguage: String? = nil
            if role == .subtitle {
                let lower = filename.lowercased()
                if lower.contains("zh-tw") || lower.contains(".cht.") || lower.contains(".tc.") {
                    subtitleLanguage = "zh-tw"
                } else if lower.contains("chs") || lower.contains("zh-cn") || lower.contains(".sc.") {
                    subtitleLanguage = "zh-cn"
                } else if lower.contains(".en.") || lower.contains(".eng.") {
                    subtitleLanguage = "en"
                } else if lower.contains(".ja.") || lower.contains(".jp.") {
                    subtitleLanguage = "ja"
                } else {
                    subtitleLanguage = "zh-cn"
                }
            }

            if mediaType == .movie {
                let movieReqItemId = targets.first?["requestItemId"] as? Int
                return MappedEpisodeItemDTO(
                    id: id,
                    filename: filename,
                    sizeBytes: sizeBytes,
                    extension: ext,
                    role: role,
                    season: nil,
                    episode: nil,
                    rawParsedEpisode: nil,
                    subtitleLanguage: subtitleLanguage,
                    requestItemId: role == .video ? movieReqItemId : nil,
                    confidence: .high,
                    inLibrary: false,
                    alreadyDownloaded: false,
                    skipReason: nil,
                    action: .download
                )
            }

            var parsedSeason: Int? = nil
            var parsedEp: Int? = nil
            let ns = filename as NSString
            if let regex = try? NSRegularExpression(pattern: #"[Ss](\d{1,3})[._\-\s]*[Ee](\d{1,4})"#),
               let m = regex.firstMatch(in: filename, range: NSRange(location: 0, length: ns.length)) {
                parsedSeason = Int(ns.substring(with: m.range(at: 1)))
                parsedEp = Int(ns.substring(with: m.range(at: 2)))
            } else if let regex = try? NSRegularExpression(pattern: #"第\s*(\d{1,4})\s*[集话話回]"#),
                      let m = regex.firstMatch(in: filename, range: NSRange(location: 0, length: ns.length)) {
                parsedEp = Int(ns.substring(with: m.range(at: 1)))
            } else if let regex = try? NSRegularExpression(pattern: #"(?i)\b(?:EP|E)[._\-\s]*(\d{1,4})\b"#),
                      let m = regex.firstMatch(in: filename, range: NSRange(location: 0, length: ns.length)) {
                parsedEp = Int(ns.substring(with: m.range(at: 1)))
            }

            let resolvedSeason = parsedSeason ?? seasonHint ?? 1
            let effectiveEp: Int? = if let parsedEp {
                max(1, parsedEp - episodeOffset)
            } else {
                nil
            }

            let matchedTarget = targets.first { t in
                (t["season"] as? Int) == resolvedSeason && (t["episode"] as? Int) == effectiveEp
            }
            let reqItemId = matchedTarget?["requestItemId"] as? Int
            let inLib = (matchedTarget?["inLibrary"] as? Bool) ?? false

            let skipReason: EpisodeMapperSkipReason? = (role == .video && inLib) ? .inLibrary : nil
            let action: EpisodeMapperAction = skipReason != nil ? .remove : .download

            return MappedEpisodeItemDTO(
                id: id,
                filename: filename,
                sizeBytes: sizeBytes,
                extension: ext,
                role: role,
                season: resolvedSeason,
                episode: effectiveEp,
                rawParsedEpisode: parsedEp,
                subtitleLanguage: subtitleLanguage,
                requestItemId: role == .video ? reqItemId : nil,
                confidence: effectiveEp != nil ? .high : .none,
                inLibrary: inLib,
                alreadyDownloaded: false,
                skipReason: skipReason,
                action: action
            )
        }

        return MapEpisodesResponse(
            mediaType: mediaType,
            imdbId: imdbId,
            seasonHint: seasonHint,
            episodeOffset: episodeOffset,
            items: items
        )
    }

    private static func mockSubtitleTargets(mediaType: CatalogMediaType, imdbId: String) -> [SubtitleTargetDTO] {
        var targets: [SubtitleTargetDTO] = []

        for dl in state.downloads where dl.imdbId.lowercased() == imdbId.lowercased() && dl.mediaType == mediaType && dl.status.isActive && dl.fileRole != .uncategorized {
            let key = mediaType == .series
                ? "series:\(max(0, dl.seasonKey)):\(max(0, dl.episodeKey)):download:\(dl.id)"
                : "movie:download:\(dl.id)"
            let staged = state.extraStagedSubtitlesByDownload[dl.id] ?? (
                dl.id == 601
                    ? [
                        StagedSubtitleDTO(
                            id: 801,
                            provider: "opensubtitles",
                            providerFileId: "55002",
                            language: "zh-cn",
                            extension: ".srt",
                            releaseName: "Severance.S02E02.WEB-DL.zh-cn",
                            status: .staged
                        )
                    ]
                    : []
            )
            targets.append(
                SubtitleTargetDTO(
                    targetKey: key,
                    mediaType: mediaType,
                    imdbId: imdbId,
                    season: mediaType == .series ? max(1, dl.seasonKey) : nil,
                    episode: mediaType == .series ? max(1, dl.episodeKey) : nil,
                    source: .downloading,
                    downloadId: dl.id,
                    downloadStatus: dl.status,
                    videoPath: dl.destinationPath,
                    videoFilename: (dl.destinationPath as NSString).lastPathComponent,
                    pathResolved: true,
                    existingSubtitles: [],
                    stagedSubtitles: staged
                )
            )
        }

        if mediaType == .movie && imdbId == "tt0133093" {
            let path = "/media/movies/The Matrix (1999)/The Matrix (1999).mkv"
            let extra = state.extraSavedSubtitlesByTarget[path] ?? []
            targets.append(
                SubtitleTargetDTO(
                    targetKey: "movie:path:\(path)",
                    mediaType: .movie,
                    imdbId: imdbId,
                    source: .jellyfin,
                    videoPath: path,
                    videoFilename: "The Matrix (1999).mkv",
                    pathResolved: true,
                    existingSubtitles: [
                        ExistingSidecarSubtitleDTO(filename: "The Matrix (1999).en.srt", language: "en", extension: ".srt")
                    ] + extra,
                    stagedSubtitles: []
                )
            )
        } else if mediaType == .series && imdbId == "tt11280740" {
            let s1e1Path = "/media/tv/Severance (2022)/Season 01/Severance S01E01.mkv"
            let s1e1Extra = state.extraSavedSubtitlesByTarget[s1e1Path] ?? []
            targets.append(
                SubtitleTargetDTO(
                    targetKey: "series:1:1:path:\(s1e1Path)",
                    mediaType: .series,
                    imdbId: imdbId,
                    season: 1,
                    episode: 1,
                    source: .jellyfin,
                    videoPath: s1e1Path,
                    videoFilename: "Severance S01E01.mkv",
                    pathResolved: true,
                    existingSubtitles: [
                        ExistingSidecarSubtitleDTO(filename: "Severance S01E01.en.srt", language: "en", extension: ".srt")
                    ] + s1e1Extra,
                    stagedSubtitles: []
                )
            )
        }

        return targets
    }

    private static func mockSubtitleCandidates(
        languages: [String],
        episodeSuffix: String? = nil
    ) -> [SubtitleCandidateDTO] {
        let tag = episodeSuffix.map { ".\($0)" } ?? ""
        var list: [SubtitleCandidateDTO] = []
        let activeLangs = languages.isEmpty ? ["en", "zh-cn"] : languages
        for (idx, lang) in activeLangs.enumerated() {
            list.append(
                SubtitleCandidateDTO(
                    provider: "opensubtitles",
                    providerFileId: "55\(idx + 1)01",
                    fileName: "Release\(tag).2160p.WEB-DL.\(lang).srt",
                    release: "Release\(tag).2160p.WEB-DL.DDP5.1.H265-FLUX",
                    language: lang,
                    extension: ".srt",
                    downloadCount: 1420 - idx * 200,
                    rating: 9.4,
                    fromTrusted: idx == 0,
                    hearingImpaired: false,
                    foreignPartsOnly: false,
                    aiTranslated: false,
                    machineTranslated: false,
                    fps: 23.976,
                    uploader: "SubTeam",
                    matchScore: Double(96 - idx * 5),
                    bestMatch: idx == 0
                )
            )
            list.append(
                SubtitleCandidateDTO(
                    provider: "opensubtitles",
                    providerFileId: "55\(idx + 1)02",
                    fileName: "Release\(tag).1080p.BluRay.\(lang).srt",
                    release: "Release\(tag).1080p.BluRay.x264-SPARKS",
                    language: lang,
                    extension: ".srt",
                    downloadCount: 640,
                    rating: 8.5,
                    fromTrusted: false,
                    hearingImpaired: true,
                    foreignPartsOnly: false,
                    aiTranslated: false,
                    machineTranslated: false,
                    fps: 23.976,
                    uploader: "CommunitySub",
                    matchScore: 72,
                    bestMatch: false
                )
            )
        }
        return list
    }

    private static func applyMockSubtitleDownload(item: [String: Any]) -> DownloadSubtitleItemResult {
        let providerFileId = (item["providerFileId"] as? String) ?? "55101"
        let lang = (item["language"] as? String) ?? "en"
        let releaseName = item["releaseName"] as? String
        state.subtitleRemainingQuota = max(0, state.subtitleRemainingQuota - 1)

        if let downloadId = item["downloadId"] as? Int, downloadId > 0 {
            let staged = StagedSubtitleDTO(
                id: state.nextStagedSubtitleID,
                provider: "opensubtitles",
                providerFileId: providerFileId,
                language: lang,
                extension: ".srt",
                releaseName: releaseName,
                status: .staged
            )
            state.nextStagedSubtitleID += 1
            state.extraStagedSubtitlesByDownload[downloadId, default: []].append(staged)
            return DownloadSubtitleItemResult(
                status: .staged,
                provider: "opensubtitles",
                providerFileId: providerFileId,
                language: lang,
                extension: ".srt",
                downloadId: downloadId,
                stagedPath: "/media/movies/.incomplete/subtitles/\(downloadId)/\(providerFileId).\(lang).srt"
            )
        }

        let videoPath = (item["videoPath"] as? String) ?? "/media/movies/The Matrix (1999)/The Matrix (1999).mkv"
        let stem = ((videoPath as NSString).lastPathComponent as NSString).deletingPathExtension
        let filename = "\(stem).\(lang).srt"
        state.extraSavedSubtitlesByTarget[videoPath, default: []].append(
            ExistingSidecarSubtitleDTO(filename: filename, language: lang, extension: ".srt")
        )
        return DownloadSubtitleItemResult(
            status: .saved,
            provider: "opensubtitles",
            providerFileId: providerFileId,
            language: lang,
            extension: ".srt",
            finalPath: ((videoPath as NSString).deletingLastPathComponent as NSString).appendingPathComponent(filename),
            filename: filename
        )
    }

    private static func makeMockQueuedDownload(id: Int, dict: [String: Any], nowMs: Int64) -> DownloadDTO {
        let title = (dict["title"] as? String) ?? "Queued Title"
        let imdbId = (dict["imdbId"] as? String) ?? "tt15239678"
        let mediaTypeRaw = (dict["mediaType"] as? String) ?? "movie"
        let baseDir = (dict["destinationBaseDir"] as? String) ?? "/media/movies"
        let sourceRefDict = dict["sourceRef"] as? [String: Any]
        let sourceRefPath = sourceRefDict?["path"] as? String
        let providerRaw = dict["sourceProvider"] as? String
        let sourceProvider: DownloadSourceProvider = if let providerRaw {
            DownloadSourceProvider(rawValue: providerRaw)
        } else if sourceRefPath != nil {
            .openlist
        } else {
            .aiostreams
        }
        let fileRole: DownloadFileRole = if let roleRaw = dict["fileRole"] as? String {
            DownloadFileRole(rawValue: roleRaw)
        } else {
            .video
        }
        let redactedSource = sourceRefPath.map { "openlist:\($0)" } ?? "https://cdn.example.com/***"
        return DownloadDTO(
            id: id,
            requestId: nil,
            requestItemId: nil,
            mediaType: mediaTypeRaw == "series" ? .series : .movie,
            imdbId: imdbId,
            title: title,
            seasonKey: fileRole == .uncategorized ? -1 : ((dict["season"] as? Int) ?? -1),
            episodeKey: fileRole == .uncategorized ? -1 : ((dict["episode"] as? Int) ?? -1),
            status: .queued,
            aria2Gid: "gid-\(id)",
            sourceUrlRedacted: redactedSource,
            sourceFingerprint: nil,
            destinationRoot: baseDir,
            destinationBaseDir: baseDir,
            destinationPath: "\(baseDir)/\(title).mkv",
            stagingDir: "\(baseDir)/.incomplete",
            collisionPolicy: .error,
            jellyfinNaming: true,
            expectedBytes: (dict["expectedBytes"] as? Int64) ?? 4_000_000_000,
            downloadedBytes: 0,
            totalBytes: 4_000_000_000,
            speedBytes: 0,
            etaSeconds: nil,
            errorMessage: nil,
            createdBy: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
            completedAt: nil,
            sourceProvider: sourceProvider,
            fileRole: fileRole
        )
    }

    private static func json(url: URL, status: Int, body: String) -> (HTTPURLResponse, Data) {
        let response = makeHTTPResponse(
            url: url,
            statusCode: status,
            headerFields: ["Content-Type": "application/json"]
        )
        return (response, Data(body.utf8))
    }

    // MARK: - Fulfillment Provider Registry Mock Helpers

    private static func buildMockProviders() -> [FulfillmentProviderDTO] {
        let s = state.settings
        let trimmedOpenlistUrl = s.openlistUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasOpenlistUrl = !(trimmedOpenlistUrl?.isEmpty ?? true)

        let aiostreams = FulfillmentProviderDTO(
            id: "aiostreams",
            displayName: "AIOStreams",
            shortLabel: "AIOStreams",
            description: "Search cached debrid streams through a configured AIOStreams Stremio addon manifest.",
            icon: "sparkles",
            accentToken: "cyan",
            showBadge: true,
            order: 10,
            enabled: state.aiostreamsEnabled,
            configured: state.aiostreamsEnabled && s.hasAIOStreamsUrl,
            uiKind: .streamSearch,
            retryStrategy: .autoRefetchStream,
            supportsTest: true,
            endpoints: ProviderEndpointsDTO(browse: nil, probe: nil, test: "/api/providers/aiostreams/test"),
            configSchema: FulfillmentProviderFallback.aiostreamsConfigSchema,
            config: ["cachedOnlyDefault": .bool(s.cachedOnlyDefault)],
            secretFields: [
                "manifestUrl": ProviderSecretFieldStateDTO(
                    hasValue: s.hasAIOStreamsUrl,
                    hint: s.aiostreamsHostHint
                ),
            ],
            downloadLimits: state.providerLimits["aiostreams"] ?? .empty
        )

        let openlist = FulfillmentProviderDTO(
            id: "openlist",
            displayName: "OpenList",
            shortLabel: "OpenList",
            description: "Browse mounted cloud drives (Baidu, QuarkTV, and more) through a local or remote OpenList server.",
            icon: "cloud",
            accentToken: "teal",
            showBadge: true,
            order: 20,
            enabled: s.openlistEnabled,
            configured: s.openlistEnabled && hasOpenlistUrl,
            uiKind: .remoteBrowser,
            retryStrategy: .autoResolveRef,
            supportsTest: true,
            endpoints: ProviderEndpointsDTO(
                browse: "/api/providers/openlist/list",
                probe: nil,
                test: "/api/providers/openlist/test"
            ),
            configSchema: FulfillmentProviderFallback.openlistConfigSchema,
            config: [
                "url": trimmedOpenlistUrl.flatMap { $0.isEmpty ? nil : .string($0) } ?? .null,
                "downloadMode": .string(s.openlistDownloadMode.rawValue),
            ],
            secretFields: [
                "token": ProviderSecretFieldStateDTO(hasValue: s.hasOpenlistToken, hint: nil),
            ],
            downloadLimits: state.providerLimits["openlist"] ?? .empty
        )

        let directUrl = FulfillmentProviderDTO(
            id: "direct_url",
            displayName: "Direct URLs",
            shortLabel: "Direct URL",
            description: "Paste direct HTTP(S) media or subtitle links with optional custom headers and URL probing.",
            icon: "link",
            accentToken: "amber",
            showBadge: true,
            order: 30,
            enabled: state.directUrlEnabled,
            configured: state.directUrlEnabled,
            uiKind: .urlPaste,
            retryStrategy: .freshUrlRequired,
            supportsTest: false,
            endpoints: ProviderEndpointsDTO(browse: nil, probe: "/api/external/probe-urls", test: nil),
            configSchema: [],
            config: [:],
            secretFields: [:],
            downloadLimits: state.providerLimits["direct_url"] ?? .empty
        )

        return [aiostreams, openlist, directUrl]
    }

    private static func handleMockProviderUpdate(
        url: URL,
        providerId: String,
        body: [String: Any]
    ) -> (HTTPURLResponse, Data) {
        guard ["aiostreams", "openlist", "direct_url"].contains(providerId) else {
            return json(url: url, status: 404, body: #"{"error":"Provider not found","code":"PROVIDER_NOT_FOUND"}"#)
        }

        let config = (body["config"] as? [String: Any]) ?? [:]
        let clearSecrets = Set((body["clearSecrets"] as? [String]) ?? [])

        for key in clearSecrets {
            if let val = config[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return json(
                    url: url,
                    status: 400,
                    body: #"{"error":"Cannot set \#(key) and clear it in clearSecrets at the same time","code":"INVALID_PROVIDER_CONFIG"}"#
                )
            }
        }

        // Apply download limits patch if present
        if let limitsObj = body["downloadLimits"] as? [String: Any] {
            let current = state.providerLimits[providerId] ?? .empty
            var nextConcurrent = current.maxConcurrentDownloads
            var nextMaxSpeed = current.maxSpeedLimit
            var nextPerFileSpeed = current.perFileSpeedLimit
            var nextSplit = current.split

            if limitsObj.keys.contains("maxConcurrentDownloads") {
                if limitsObj["maxConcurrentDownloads"] is NSNull {
                    nextConcurrent = nil
                } else if let n = limitsObj["maxConcurrentDownloads"] as? Int, (1...16).contains(n) {
                    nextConcurrent = n
                } else {
                    return json(url: url, status: 400, body: #"{"error":"maxConcurrentDownloads must be 1..16 or null","code":"INVALID_DOWNLOAD_LIMITS"}"#)
                }
            }
            if limitsObj.keys.contains("split") {
                if limitsObj["split"] is NSNull {
                    nextSplit = nil
                } else if let n = limitsObj["split"] as? Int, (1...16).contains(n) {
                    nextSplit = n
                } else {
                    return json(url: url, status: 400, body: #"{"error":"split must be 1..16 or null","code":"INVALID_DOWNLOAD_LIMITS"}"#)
                }
            }
            if limitsObj.keys.contains("maxSpeedLimit") {
                if limitsObj["maxSpeedLimit"] is NSNull {
                    nextMaxSpeed = nil
                } else if let s = limitsObj["maxSpeedLimit"] as? String {
                    let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        nextMaxSpeed = nil
                    } else if SettingsPayloadBuilder.isValidSpeedLimit(trimmed) {
                        nextMaxSpeed = trimmed.uppercased()
                    } else {
                        return json(url: url, status: 400, body: #"{"error":"Invalid maxSpeedLimit","code":"INVALID_DOWNLOAD_LIMITS"}"#)
                    }
                }
            }
            if limitsObj.keys.contains("perFileSpeedLimit") {
                if limitsObj["perFileSpeedLimit"] is NSNull {
                    nextPerFileSpeed = nil
                } else if let s = limitsObj["perFileSpeedLimit"] as? String {
                    let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        nextPerFileSpeed = nil
                    } else if SettingsPayloadBuilder.isValidSpeedLimit(trimmed) {
                        nextPerFileSpeed = trimmed.uppercased()
                    } else {
                        return json(url: url, status: 400, body: #"{"error":"Invalid perFileSpeedLimit","code":"INVALID_DOWNLOAD_LIMITS"}"#)
                    }
                }
            }

            state.providerLimits[providerId] = ProviderDownloadLimitsDTO(
                maxConcurrentDownloads: nextConcurrent,
                maxSpeedLimit: nextMaxSpeed,
                perFileSpeedLimit: nextPerFileSpeed,
                split: nextSplit
            )
        }

        let s = state.settings
        switch providerId {
        case "aiostreams":
            if let enabled = body["enabled"] as? Bool {
                state.aiostreamsEnabled = enabled
            }
            let nextCachedOnly = (config["cachedOnlyDefault"] as? Bool) ?? s.cachedOnlyDefault
            var nextHasUrl = s.hasAIOStreamsUrl
            var nextHint = s.aiostreamsHostHint
            if clearSecrets.contains("manifestUrl") {
                nextHasUrl = false
                nextHint = nil
            } else if let rawUrl = config["manifestUrl"] as? String,
                      !rawUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                guard SettingsPayloadBuilder.isValidHTTPURL(trimmed) else {
                    return json(url: url, status: 400, body: #"{"error":"Manifest URL must be a valid http:// or https:// address","code":"INVALID_PROVIDER_CONFIG"}"#)
                }
                nextHasUrl = true
                nextHint = URLComponents(string: trimmed)?.host ?? "addon.example.com"
            }
            state.settings = PublicSettings(
                hasAIOStreamsUrl: nextHasUrl,
                aiostreamsHostHint: nextHint,
                jellyfinEnabled: s.jellyfinEnabled,
                jellyfinUrl: s.jellyfinUrl,
                hasJellyfinApiKey: s.hasJellyfinApiKey,
                jellyfinNamingEnabled: s.jellyfinNamingEnabled,
                jellyfinExcludedLibraryIds: s.jellyfinExcludedLibraryIds,
                jellyfinExcludedTags: s.jellyfinExcludedTags,
                libraryRoots: s.libraryRoots,
                maxConcurrentDownloads: s.maxConcurrentDownloads,
                downloadSplit: s.downloadSplit,
                downloadSpeedLimit: s.downloadSpeedLimit,
                downloadPerFileSpeedLimit: s.downloadPerFileSpeedLimit,
                cachedOnlyDefault: nextCachedOnly,
                creditsEnabled: s.creditsEnabled,
                defaultDailyCredits: s.defaultDailyCredits,
                serverTimezone: s.serverTimezone,
                emailEnabled: s.emailEnabled,
                emailProvider: s.emailProvider,
                emailFromAddress: s.emailFromAddress,
                emailFromName: s.emailFromName,
                hasResendApiKey: s.hasResendApiKey,
                smtpHost: s.smtpHost,
                smtpPort: s.smtpPort,
                smtpSecure: s.smtpSecure,
                smtpUser: s.smtpUser,
                hasSmtpPassword: s.hasSmtpPassword,
                adminEmailRecipients: s.adminEmailRecipients,
                adminDigest: s.adminDigest,
                userDigest: s.userDigest,
                suppressEmailIfReadInApp: s.suppressEmailIfReadInApp,
                notifyAdminOnDownloadFailed: s.notifyAdminOnDownloadFailed,
                hasOpensubtitlesApiKey: s.hasOpensubtitlesApiKey,
                opensubtitlesUsername: s.opensubtitlesUsername,
                hasOpensubtitlesPassword: s.hasOpensubtitlesPassword,
                subtitlePreferredLanguages: s.subtitlePreferredLanguages,
                openlistEnabled: s.openlistEnabled,
                openlistUrl: s.openlistUrl,
                hasOpenlistToken: s.hasOpenlistToken,
                openlistDownloadMode: s.openlistDownloadMode
            )

        case "openlist":
            let nextEnabled = (body["enabled"] as? Bool) ?? s.openlistEnabled
            var nextUrl = s.openlistUrl
            if config.keys.contains("url") {
                if config["url"] is NSNull {
                    nextUrl = nil
                } else if let raw = config["url"] as? String {
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
                    if trimmed.isEmpty {
                        nextUrl = nil
                    } else if SettingsPayloadBuilder.isValidHTTPURL(trimmed) {
                        nextUrl = trimmed
                    } else {
                        return json(url: url, status: 400, body: #"{"error":"Server URL must be a valid http:// or https:// address","code":"INVALID_PROVIDER_CONFIG"}"#)
                    }
                }
            }
            var nextHasToken = s.hasOpenlistToken
            if clearSecrets.contains("token") {
                nextHasToken = false
            } else if let rawToken = config["token"] as? String,
                      !rawToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                nextHasToken = true
            }
            var nextMode = s.openlistDownloadMode
            if let modeRaw = config["downloadMode"] as? String,
               let parsedMode = OpenListDownloadMode(rawValue: modeRaw) {
                nextMode = parsedMode
            }
            state.settings = PublicSettings(
                hasAIOStreamsUrl: s.hasAIOStreamsUrl,
                aiostreamsHostHint: s.aiostreamsHostHint,
                jellyfinEnabled: s.jellyfinEnabled,
                jellyfinUrl: s.jellyfinUrl,
                hasJellyfinApiKey: s.hasJellyfinApiKey,
                jellyfinNamingEnabled: s.jellyfinNamingEnabled,
                jellyfinExcludedLibraryIds: s.jellyfinExcludedLibraryIds,
                jellyfinExcludedTags: s.jellyfinExcludedTags,
                libraryRoots: s.libraryRoots,
                maxConcurrentDownloads: s.maxConcurrentDownloads,
                downloadSplit: s.downloadSplit,
                downloadSpeedLimit: s.downloadSpeedLimit,
                downloadPerFileSpeedLimit: s.downloadPerFileSpeedLimit,
                cachedOnlyDefault: s.cachedOnlyDefault,
                creditsEnabled: s.creditsEnabled,
                defaultDailyCredits: s.defaultDailyCredits,
                serverTimezone: s.serverTimezone,
                emailEnabled: s.emailEnabled,
                emailProvider: s.emailProvider,
                emailFromAddress: s.emailFromAddress,
                emailFromName: s.emailFromName,
                hasResendApiKey: s.hasResendApiKey,
                smtpHost: s.smtpHost,
                smtpPort: s.smtpPort,
                smtpSecure: s.smtpSecure,
                smtpUser: s.smtpUser,
                hasSmtpPassword: s.hasSmtpPassword,
                adminEmailRecipients: s.adminEmailRecipients,
                adminDigest: s.adminDigest,
                userDigest: s.userDigest,
                suppressEmailIfReadInApp: s.suppressEmailIfReadInApp,
                notifyAdminOnDownloadFailed: s.notifyAdminOnDownloadFailed,
                hasOpensubtitlesApiKey: s.hasOpensubtitlesApiKey,
                opensubtitlesUsername: s.opensubtitlesUsername,
                hasOpensubtitlesPassword: s.hasOpensubtitlesPassword,
                subtitlePreferredLanguages: s.subtitlePreferredLanguages,
                openlistEnabled: nextEnabled,
                openlistUrl: nextUrl,
                hasOpenlistToken: nextHasToken,
                openlistDownloadMode: nextMode
            )

        case "direct_url":
            if let enabled = body["enabled"] as? Bool {
                state.directUrlEnabled = enabled
            }

        default:
            break
        }

        guard let updated = Self.buildMockProviders().first(where: { $0.id == providerId }) else {
            return json(url: url, status: 404, body: #"{"error":"Provider not found"}"#)
        }
        return encodeJSON(url: url, status: 200, value: ProviderResponse(provider: updated))
    }

    private static func handleMockProviderTest(
        url: URL,
        providerId: String,
        body: [String: Any]
    ) -> (HTTPURLResponse, Data) {
        let config = (body["config"] as? [String: Any]) ?? [:]
        let clearSecrets = Set((body["clearSecrets"] as? [String]) ?? [])

        switch providerId {
        case "aiostreams":
            let draftUrl = (config["manifestUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasUrl = !(draftUrl?.isEmpty ?? true) || (state.settings.hasAIOStreamsUrl && !clearSecrets.contains("manifestUrl"))
            if !hasUrl {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: ProviderTestResultDTO(ok: false, error: "No AIOStreams manifest URL configured")
                )
            }
            let host = draftUrl.flatMap { URLComponents(string: $0)?.host }
                ?? state.settings.aiostreamsHostHint
                ?? "addon.example.com"
            return encodeJSON(
                url: url,
                status: 200,
                value: ProviderTestResultDTO(
                    ok: true,
                    message: "Connected to AIOStreams Mock",
                    details: [
                        ProviderTestDetailDTO(label: "Addon Name", value: "AIOStreams Mock"),
                        ProviderTestDetailDTO(label: "Version", value: "2.4.0"),
                        ProviderTestDetailDTO(label: "Host", value: host),
                        ProviderTestDetailDTO(label: "Resources", value: "stream"),
                    ],
                    items: nil,
                    error: nil
                )
            )

        case "openlist":
            let effectiveUrl: String? = {
                if config.keys.contains("url") {
                    if let raw = config["url"] as? String {
                        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        return trimmed.isEmpty ? nil : trimmed
                    }
                    return nil
                }
                return state.settings.openlistUrl
            }()
            guard let effectiveUrl, SettingsPayloadBuilder.isValidHTTPURL(effectiveUrl) else {
                return encodeJSON(
                    url: url,
                    status: 200,
                    value: ProviderTestResultDTO(
                        ok: false,
                        error: effectiveUrl == nil
                            ? "OpenList URL is not configured"
                            : "Server URL must be a valid http:// or https:// address"
                    )
                )
            }
            return encodeJSON(
                url: url,
                status: 200,
                value: ProviderTestResultDTO(
                    ok: true,
                    message: "Connected to OpenList (2 mounted drives)",
                    details: nil,
                    items: [
                        ProviderTestItemDTO(name: "baidu", path: "/baidu"),
                        ProviderTestItemDTO(name: "quark", path: "/quark"),
                    ],
                    error: nil
                )
            )

        case "direct_url":
            return encodeJSON(
                url: url,
                status: 200,
                value: ProviderTestResultDTO(
                    ok: false,
                    error: #"Provider "Direct URLs" does not support connection testing"#
                )
            )

        default:
            return json(url: url, status: 404, body: #"{"error":"Provider not found","code":"PROVIDER_NOT_FOUND"}"#)
        }
    }

    private static func handleMockProviderList(
        url: URL,
        providerId: String,
        request: URLRequest
    ) -> (HTTPURLResponse, Data) {
        switch providerId {
        case "openlist":
            guard state.settings.openlistEnabled else {
                return json(url: url, status: 400, body: #"{"error":"Provider \"OpenList\" is disabled","code":"PROVIDER_DISABLED"}"#)
            }
            guard let openlistUrl = state.settings.openlistUrl,
                  !openlistUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return json(url: url, status: 400, body: #"{"error":"OpenList is not configured","code":"OPENLIST_NOT_CONFIGURED"}"#)
            }
            let bodyData = Data(readBody(from: request).utf8)
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            let reqPath = ((obj["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines))
                .flatMap { $0.isEmpty ? nil : $0 } ?? "/"
            let page = max(1, (obj["page"] as? Int) ?? 1)
            let perPage = max(1, min(500, (obj["perPage"] as? Int) ?? 200))
            let (parentPath, allEntries) = Self.mockOpenListEntries(for: reqPath)
            let startIdx = min((page - 1) * perPage, allEntries.count)
            let endIdx = min(startIdx + perPage, allEntries.count)
            let slice = Array(allEntries[startIdx..<endIdx])
            return encodeJSON(
                url: url,
                status: 200,
                value: OpenListListResponse(
                    path: reqPath,
                    parentPath: parentPath,
                    total: allEntries.count,
                    entries: slice
                )
            )

        case "aiostreams", "direct_url":
            return json(
                url: url,
                status: 400,
                body: #"{"error":"Provider does not support directory browsing","code":"PROVIDER_BROWSE_UNSUPPORTED"}"#
            )

        default:
            return json(url: url, status: 404, body: #"{"error":"Provider not found","code":"PROVIDER_NOT_FOUND"}"#)
        }
    }

    private static func mockArtworkPNG(for slug: String) -> Data {
        lock.lock()
        if let cached = artworkCache[slug] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let isBackdrop = slug.contains("backdrop")
        let size = isBackdrop ? CGSize(width: 960, height: 540) : CGSize(width: 400, height: 600)
        let style = artworkStyle(for: slug)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let data = renderer.pngData { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: size)
            let colors = [style.top.cgColor, style.mid.cgColor, style.bottom.cgColor] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0.0, 0.55, 1.0]
            ) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }

            // Subtle luminous cinema orb
            let orbCenter = CGPoint(
                x: isBackdrop ? size.width * 0.78 : size.width * 0.5,
                y: isBackdrop ? size.height * 0.36 : size.height * 0.36
            )
            let orbRadius = min(size.width, size.height) * (isBackdrop ? 0.36 : 0.30)
            if let glow = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [style.accent.withAlphaComponent(0.55).cgColor, style.accent.withAlphaComponent(0.0).cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) {
                cg.drawRadialGradient(
                    glow,
                    startCenter: orbCenter,
                    startRadius: 6,
                    endCenter: orbCenter,
                    endRadius: orbRadius,
                    options: []
                )
            }

            // Minimal geometric ring motif
            cg.setStrokeColor(style.accent.withAlphaComponent(0.38).cgColor)
            cg.setLineWidth(isBackdrop ? 4 : 3)
            let ringRect = CGRect(
                x: orbCenter.x - orbRadius * 0.56,
                y: orbCenter.y - orbRadius * 0.56,
                width: orbRadius * 1.12,
                height: orbRadius * 1.12
            )
            cg.strokeEllipse(in: ringRect)

            // Bottom subtle vignette for editorial typography legibility
            let vignetteColors = [
                UIColor.black.withAlphaComponent(0.0).cgColor,
                UIColor.black.withAlphaComponent(0.62).cgColor,
            ] as CFArray
            if let vignette = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: vignetteColors,
                locations: [0.0, 1.0]
            ) {
                cg.drawLinearGradient(
                    vignette,
                    start: CGPoint(x: 0, y: size.height * 0.48),
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }

            if !isBackdrop {
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 20, weight: .bold),
                    .foregroundColor: style.accent,
                ]
                (style.eyebrow as NSString).draw(
                    in: CGRect(x: 28, y: size.height - 148, width: size.width - 56, height: 28),
                    withAttributes: badgeAttrs
                )

                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 38, weight: .heavy),
                    .foregroundColor: UIColor.white,
                ]
                (style.title as NSString).draw(
                    in: CGRect(x: 28, y: size.height - 116, width: size.width - 56, height: 92),
                    withAttributes: titleAttrs
                )
            }
            _ = rect
        }

        lock.lock()
        artworkCache[slug] = data
        lock.unlock()
        return data
    }

    private struct ArtworkStyle {
        let title: String
        let eyebrow: String
        let top: UIColor
        let mid: UIColor
        let bottom: UIColor
        let accent: UIColor
    }

    private static func artworkStyle(for slug: String) -> ArtworkStyle {
        if slug.contains("dune") {
            return ArtworkStyle(
                title: "DUNE\nPART TWO",
                eyebrow: "2024 · SCI-FI",
                top: UIColor(red: 0.56, green: 0.30, blue: 0.13, alpha: 1),
                mid: UIColor(red: 0.25, green: 0.16, blue: 0.12, alpha: 1),
                bottom: UIColor(red: 0.06, green: 0.08, blue: 0.13, alpha: 1),
                accent: UIColor(red: 0.98, green: 0.75, blue: 0.36, alpha: 1)
            )
        }
        if slug.contains("matrix") {
            return ArtworkStyle(
                title: "THE\nMATRIX",
                eyebrow: "1999 · SCI-FI",
                top: UIColor(red: 0.05, green: 0.27, blue: 0.22, alpha: 1),
                mid: UIColor(red: 0.04, green: 0.15, blue: 0.16, alpha: 1),
                bottom: UIColor(red: 0.04, green: 0.07, blue: 0.11, alpha: 1),
                accent: UIColor(red: 0.29, green: 0.87, blue: 0.50, alpha: 1)
            )
        }
        if slug.contains("arrival") {
            return ArtworkStyle(
                title: "ARRIVAL",
                eyebrow: "2016 · MYSTERY",
                top: UIColor(red: 0.14, green: 0.27, blue: 0.35, alpha: 1),
                mid: UIColor(red: 0.10, green: 0.17, blue: 0.24, alpha: 1),
                bottom: UIColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 1),
                accent: UIColor(red: 0.40, green: 0.91, blue: 0.98, alpha: 1)
            )
        }
        if slug.contains("bladerunner") {
            return ArtworkStyle(
                title: "BLADE\nRUNNER 2049",
                eyebrow: "2017 · NEO-NOIR",
                top: UIColor(red: 0.58, green: 0.22, blue: 0.18, alpha: 1),
                mid: UIColor(red: 0.18, green: 0.14, blue: 0.24, alpha: 1),
                bottom: UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1),
                accent: UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 1)
            )
        }
        if slug.contains("severance") {
            return ArtworkStyle(
                title: "SEVERANCE",
                eyebrow: "2022 · SERIES",
                top: UIColor(red: 0.06, green: 0.34, blue: 0.44, alpha: 1),
                mid: UIColor(red: 0.05, green: 0.19, blue: 0.29, alpha: 1),
                bottom: UIColor(red: 0.04, green: 0.07, blue: 0.13, alpha: 1),
                accent: UIColor(red: 0.40, green: 0.91, blue: 0.98, alpha: 1)
            )
        }
        if slug.contains("andor") {
            return ArtworkStyle(
                title: "ANDOR",
                eyebrow: "2022 · SERIES",
                top: UIColor(red: 0.31, green: 0.18, blue: 0.20, alpha: 1),
                mid: UIColor(red: 0.13, green: 0.14, blue: 0.22, alpha: 1),
                bottom: UIColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 1),
                accent: UIColor(red: 0.96, green: 0.62, blue: 0.28, alpha: 1)
            )
        }
        return ArtworkStyle(
            title: "SILO",
            eyebrow: "2023 · SERIES",
            top: UIColor(red: 0.12, green: 0.26, blue: 0.33, alpha: 1),
            mid: UIColor(red: 0.09, green: 0.16, blue: 0.22, alpha: 1),
            bottom: UIColor(red: 0.04, green: 0.07, blue: 0.12, alpha: 1),
            accent: UIColor(red: 0.56, green: 0.86, blue: 0.94, alpha: 1)
        )
    }
}
#endif
