import Foundation
import Observation
import SwiftUI

enum SSEConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case paused

    var statusLabel: String {
        switch self {
        case .disconnected: "Offline"
        case .connecting: "Connecting"
        case .connected: "Live"
        case .reconnecting: "Reconnecting"
        case .paused: "Paused"
        }
    }
}

private struct NotificationCreatedSSEPayload: Decodable, Sendable {
    let userId: Int?
    let notification: NotificationDTO?
    let unreadCount: Int?
}

private struct NotificationReadSSEPayload: Decodable, Sendable {
    let userId: Int?
    let notificationId: Int?
    let all: Bool?
    let readAt: Int64?
    let unreadCount: Int?
}

private struct CreditsUpdatedSSEPayload: Decodable, Sendable {
    let userId: Int?
    let creditSummary: CreditSummaryDTO?
}

private struct CreditsConfigUpdatedSSEPayload: Decodable, Sendable {
    let enabled: Bool?
}

private struct EmailConfigUpdatedSSEPayload: Decodable, Sendable {
    let enabled: Bool?
}

private struct RequestVisibilityUpdatedSSEPayload: Decodable, Sendable {
    let userId: Int?
    let requestId: Int?
    let hidden: Bool?
    let hiddenCount: Int?
}

private struct DownloadProgressRequestRefPayload: Decodable, Sendable {
    let requestId: Int?
}

@MainActor
@Observable
final class LiveSessionStore {
    typealias SliceEventHandler = @MainActor (SSEEvent) -> Void
    typealias ReconnectRefresher = @MainActor @Sendable () async -> Void
    typealias SleepFunction = @Sendable (TimeInterval) async throws -> Void
    typealias SessionExpiredCallback = @MainActor (UUID) -> Void

    private struct ActiveSessionContext: Equatable {
        let user: AuthUser
        let server: ServerProfile
        let token: String

        var ssePath: String {
            user.role == .admin ? "/api/downloads/events" : "/api/requests/events"
        }
    }

    let apiClient: BroWatchAPIClient
    @ObservationIgnored private let sseClient: any SSEStreaming
    @ObservationIgnored private let sleep: SleepFunction
    @ObservationIgnored private let onSessionExpired: SessionExpiredCallback
    @ObservationIgnored private let decoder = JSONDecoder()

    private(set) var connectionState: SSEConnectionState = .disconnected
    private(set) var emailEnabled: Bool = true
    private(set) var emailConfigRevision: Int = 0
    private(set) var creditSummary: CreditSummaryDTO?
    private(set) var isLoadingCredits: Bool = false
    private(set) var creditsRevision: Int = 0

    private(set) var notifications: [NotificationDTO] = []
    private(set) var unreadNotificationCount: Int = 0
    private(set) var isLoadingNotifications: Bool = false
    private(set) var notificationsError: String?
    private(set) var notificationsRevision: Int = 0
    private(set) var recentReadEvents: [NotificationReadEventRecord] = []

    private(set) var pendingRequestCount: Int = 0
    private(set) var trackedRequests: [RequestDTO] = []
    private(set) var requestedImdbIDs: Set<String> = []
    private(set) var activeMovieRequestImdbIDs: Set<String> = []
    private(set) var activeDownloadCount: Int = 0
    private(set) var requestsRevision: Int = 0
    private(set) var downloadsRevision: Int = 0
    private(set) var downloadsHistoryRevision: Int = 0

    @ObservationIgnored private var activeContext: ActiveSessionContext?
    @ObservationIgnored private var generation: Int = 0
    @ObservationIgnored private var readEventSequence: Int = 0
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var pendingRequestsRefreshTask: Task<Void, Never>?
    @ObservationIgnored private let pendingRequestsDebounceSeconds: TimeInterval
    @ObservationIgnored private var isPausedForBackground: Bool = false
    @ObservationIgnored private var needsReconnectRefresh: Bool = false

    @ObservationIgnored private var sliceHandlers: [(id: UUID, handler: SliceEventHandler)] = []
    @ObservationIgnored private var reconnectRefreshers: [(id: UUID, refresher: ReconnectRefresher)] = []

    var creditsEnabled: Bool {
        creditSummary?.enabled ?? false
    }

    init(
        apiClient: BroWatchAPIClient,
        sseClient: any SSEStreaming,
        pendingRequestsDebounceSeconds: TimeInterval = 0.12,
        sleep: @escaping SleepFunction = { seconds in
            try await Task.sleep(for: .seconds(seconds))
        },
        onSessionExpired: @escaping SessionExpiredCallback = { _ in }
    ) {
        self.apiClient = apiClient
        self.sseClient = sseClient
        self.pendingRequestsDebounceSeconds = max(0, pendingRequestsDebounceSeconds)
        self.sleep = sleep
        self.onSessionExpired = onSessionExpired
    }

    // MARK: - Lifecycle

    func sync(user: AuthUser, server: ServerProfile, token: String, emailEnabled: Bool? = nil) {
        let nextContext = ActiveSessionContext(user: user, server: server, token: token)
        if activeContext == nextContext && (streamTask != nil || isPausedForBackground) {
            if let emailEnabled {
                applyEmailEnabled(emailEnabled)
            }
            return
        }

        let hadPreviousContext = activeContext != nil
        let switchedIdentity = hadPreviousContext && (
            activeContext?.user.id != user.id
            || activeContext?.user.role != user.role
            || activeContext?.server.id != server.id
        )

        disconnect(clearData: switchedIdentity)
        if let emailEnabled {
            self.emailEnabled = emailEnabled
        } else if switchedIdentity {
            self.emailEnabled = true
        }
        activeContext = nextContext
        isPausedForBackground = false
        needsReconnectRefresh = false
        generation += 1
        let currentGen = generation

        startStreamLoop(context: nextContext, generation: currentGen)
        Task { [weak self] in
            await self?.refreshAll(triggerRevisions: false)
        }
    }

    func disconnect(clearData: Bool = true) {
        generation += 1
        streamTask?.cancel()
        streamTask = nil
        pendingRequestsRefreshTask?.cancel()
        pendingRequestsRefreshTask = nil
        activeContext = nil
        isPausedForBackground = false
        needsReconnectRefresh = false
        connectionState = .disconnected

        if clearData {
            emailEnabled = true
            creditSummary = nil
            isLoadingCredits = false
            notifications = []
            unreadNotificationCount = 0
            isLoadingNotifications = false
            notificationsError = nil
            recentReadEvents = []
            pendingRequestCount = 0
            trackedRequests = []
            requestedImdbIDs = []
            activeMovieRequestImdbIDs = []
            activeDownloadCount = 0
            sliceHandlers.removeAll()
            reconnectRefreshers.removeAll()
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            pauseForBackground()
        case .active:
            resumeFromBackgroundIfNeeded()
        case .inactive:
            // Intentionally keep SSE active across Control Center, Face ID, and app switcher.
            break
        @unknown default:
            break
        }
    }

    func pauseForBackground() {
        guard activeContext != nil, !isPausedForBackground else { return }
        isPausedForBackground = true
        needsReconnectRefresh = true
        generation += 1
        streamTask?.cancel()
        streamTask = nil
        connectionState = .paused
    }

    func resumeFromBackgroundIfNeeded() {
        guard let context = activeContext, isPausedForBackground else { return }
        isPausedForBackground = false
        needsReconnectRefresh = false
        generation += 1
        let currentGen = generation
        startStreamLoop(context: context, generation: currentGen)
        Task { [weak self] in
            await self?.refreshAll(triggerRevisions: true)
        }
    }

    // MARK: - Pluggable Slice Hooks & Mutators

    @discardableResult
    func registerSliceHandler(_ handler: @escaping SliceEventHandler) -> UUID {
        let id = UUID()
        sliceHandlers.append((id: id, handler: handler))
        return id
    }

    func unregisterSliceHandler(_ id: UUID) {
        sliceHandlers.removeAll { $0.id == id }
    }

    func isSliceHandlerRegistered(_ id: UUID) -> Bool {
        sliceHandlers.contains { $0.id == id }
    }

    @discardableResult
    func registerReconnectRefresher(_ refresher: @escaping ReconnectRefresher) -> UUID {
        let id = UUID()
        reconnectRefreshers.append((id: id, refresher: refresher))
        return id
    }

    func unregisterReconnectRefresher(_ id: UUID) {
        reconnectRefreshers.removeAll { $0.id == id }
    }

    func isReconnectRefresherRegistered(_ id: UUID) -> Bool {
        reconnectRefreshers.contains { $0.id == id }
    }

    func setPendingRequestCount(_ count: Int) {
        pendingRequestCount = max(0, count)
    }

    func isImdbRequested(_ imdbId: String) -> Bool {
        let key = imdbId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        return requestedImdbIDs.contains(key)
    }

    func hasActiveMovieRequest(imdbId: String) -> Bool {
        let key = imdbId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        return activeMovieRequestImdbIDs.contains(key)
    }

    func upsertTrackedRequest(_ request: RequestDTO) {
        if let idx = trackedRequests.firstIndex(where: { $0.id == request.id }) {
            trackedRequests[idx] = request
        } else {
            trackedRequests.insert(request, at: 0)
        }
        recomputeTrackedRequestImdbSets()
    }

    func recordCreatedRequest(_ created: CreatedRequestSummaryDTO) {
        let status = RequestStatus(rawValue: created.status)
        let key = created.imdbId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return }
        if status != .cancelled && status != .declined {
            requestedImdbIDs.insert(key)
        }
        if created.mediaType == .movie && (status == .pending || status == .downloading || status == .partial) {
            activeMovieRequestImdbIDs.insert(key)
        }
        schedulePendingRequestsRefresh()
    }

    private func recomputeTrackedRequestImdbSets() {
        var requested = Set<String>()
        var activeMovies = Set<String>()
        for req in trackedRequests {
            let key = req.imdbId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            if req.status != .cancelled && req.status != .declined {
                requested.insert(key)
            }
            if req.mediaType == .movie && (req.status == .pending || req.status == .downloading || req.status == .partial) {
                activeMovies.insert(key)
            }
        }
        requestedImdbIDs = requested
        activeMovieRequestImdbIDs = activeMovies
    }

    func setActiveDownloadCount(_ count: Int) {
        activeDownloadCount = max(0, count)
    }

    func applyEmailEnabled(_ enabled: Bool) {
        guard emailEnabled != enabled else { return }
        emailEnabled = enabled
        emailConfigRevision += 1
    }

    func applyCreditSummary(_ summary: CreditSummaryDTO, bumpRevision: Bool = true) {
        creditSummary = summary
        if bumpRevision {
            creditsRevision += 1
        }
    }

    func bumpRequestsRevision() {
        requestsRevision += 1
    }

    // MARK: - Snapshot & Mutations

    func refreshAll(triggerRevisions: Bool = false) async {
        guard let context = activeContext else { return }
        let gen = generation
        let refreshers = reconnectRefreshers.map(\.refresher)

        async let emailConfigTask: Void = refreshEmailConfig()
        async let creditsTask: Void = refreshCredits()
        async let notificationsTask: Void = refreshNotifications()
        async let pendingRequestsTask: Void = refreshPendingRequestCount()
        let sliceTasks = refreshers.map { refresher in
            Task { @MainActor in
                await refresher()
            }
        }
        _ = await (emailConfigTask, creditsTask, notificationsTask, pendingRequestsTask)
        for task in sliceTasks {
            await task.value
        }

        guard triggerRevisions, gen == generation else { return }
        requestsRevision += 1
        creditsRevision += 1
        notificationsRevision += 1
        if context.user.role == .admin {
            downloadsRevision += 1
            downloadsHistoryRevision += 1
        }
    }

    func refreshEmailConfig() async {
        guard let context = activeContext else { return }
        let gen = generation
        let startRevision = emailConfigRevision
        do {
            let response = try await apiClient.fetchMeSession(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id
            )
            guard gen == generation, emailConfigRevision == startRevision else { return }
            applyEmailEnabled(response.emailEnabled)
        } catch {
            // Retain last known emailEnabled value on transient refresh failure.
        }
    }

    func refreshPendingRequestCount() async {
        guard let context = activeContext else { return }
        let gen = generation
        do {
            let response = try await apiClient.fetchRequests(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                limit: 200
            )
            guard gen == generation else { return }
            trackedRequests = response.requests
            recomputeTrackedRequestImdbSets()
            if let pending = response.statusCounts?.pending {
                pendingRequestCount = max(0, pending)
            } else {
                pendingRequestCount = response.requests.filter { $0.status == .pending }.count
            }
        } catch {
            // Retain last known count on transient failure.
        }
    }

    func refreshCredits() async {
        guard let context = activeContext else { return }
        let gen = generation
        isLoadingCredits = true
        defer {
            if gen == generation {
                isLoadingCredits = false
            }
        }

        do {
            let response = try await apiClient.fetchMyCredits(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                page: 1,
                pageSize: 1
            )
            guard gen == generation else { return }
            creditSummary = response.summary
        } catch {
            // Retain last known summary on transient refresh failure.
        }
    }

    @discardableResult
    func fetchNotificationsPageOne(
        pageSize: Int = NotificationUtils.defaultInboxPageSize
    ) async throws -> NotificationsListResponse {
        guard let context = activeContext else {
            throw APIError.http(
                statusCode: 401,
                message: APIError.sessionExpiredServerMessage,
                code: nil,
                retryAfterSeconds: nil
            )
        }
        let gen = generation
        isLoadingNotifications = true
        defer {
            if gen == generation {
                isLoadingNotifications = false
            }
        }

        let response = try await apiClient.fetchNotifications(
            baseURL: context.server.baseURL,
            token: context.token,
            serverID: context.server.id,
            page: 1,
            pageSize: pageSize
        )
        guard gen == generation else { return response }
        notifications = NotificationUtils.mergePaginated(existing: [], incoming: response.notifications)
        unreadNotificationCount = max(0, response.unreadCount)
        notificationsError = nil
        return response
    }

    func refreshNotifications(pageSize: Int = NotificationUtils.defaultInboxPageSize) async {
        let gen = generation
        do {
            _ = try await fetchNotificationsPageOne(pageSize: pageSize)
        } catch {
            guard gen == generation else { return }
            notificationsError = error.localizedDescription
        }
    }

    @discardableResult
    func markNotificationRead(id: Int) async throws -> MarkNotificationReadResponse {
        guard let context = activeContext else {
            throw APIError.http(
                statusCode: 401,
                message: APIError.sessionExpiredServerMessage,
                code: nil,
                retryAfterSeconds: nil
            )
        }
        let gen = generation
        let response = try await apiClient.markNotificationRead(
            baseURL: context.server.baseURL,
            token: context.token,
            serverID: context.server.id,
            id: id
        )
        guard gen == generation else { return response }
        notifications = notifications.map { item in
            item.id == response.notification.id ? response.notification : item
        }
        unreadNotificationCount = max(0, response.unreadCount)
        recordReadEvent(
            notificationId: response.notification.id,
            all: false,
            readAt: response.notification.readAt ?? Int64(Date().timeIntervalSince1970 * 1000)
        )
        notificationsRevision += 1
        return response
    }

    @discardableResult
    func markAllNotificationsRead() async throws -> MarkAllNotificationsReadResponse {
        guard let context = activeContext else {
            throw APIError.http(
                statusCode: 401,
                message: APIError.sessionExpiredServerMessage,
                code: nil,
                retryAfterSeconds: nil
            )
        }
        let gen = generation
        let response = try await apiClient.markAllNotificationsRead(
            baseURL: context.server.baseURL,
            token: context.token,
            serverID: context.server.id
        )
        guard gen == generation else { return response }
        notifications = NotificationUtils.applyRead(
            to: notifications,
            notificationId: nil,
            all: true,
            readAt: response.readAt
        )
        unreadNotificationCount = max(0, response.unreadCount)
        recordReadEvent(notificationId: nil, all: true, readAt: response.readAt)
        notificationsRevision += 1
        return response
    }

    // MARK: - Private SSE Loop & Reducers

    private func startStreamLoop(context: ActiveSessionContext, generation gen: Int) {
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            await self?.runStreamLoop(context: context, generation: gen)
        }
    }

    private func runStreamLoop(context: ActiveSessionContext, generation gen: Int) async {
        var attempt = 0

        while !Task.isCancelled && gen == generation && !isPausedForBackground {
            connectionState = attempt == 0 ? .connecting : .reconnecting

            do {
                let stream = sseClient.stream(
                    baseURL: context.server.baseURL,
                    path: context.ssePath,
                    token: context.token
                )

                for try await message in stream {
                    guard !Task.isCancelled, gen == generation, !isPausedForBackground else {
                        return
                    }

                    switch message {
                    case .connected:
                        attempt = 0
                        connectionState = .connected
                        if needsReconnectRefresh {
                            needsReconnectRefresh = false
                            Task { [weak self] in
                                await self?.refreshAll(triggerRevisions: true)
                            }
                        }
                    case .event(let event):
                        handleSSEEvent(event, for: context.user)
                    }
                }

                // Stream reached EOF unexpectedly -> mark for reconnect snapshot & retry with backoff.
                guard !Task.isCancelled, gen == generation, !isPausedForBackground else {
                    return
                }
                needsReconnectRefresh = true
                connectionState = .reconnecting
            } catch SSEError.sessionExpired {
                guard !Task.isCancelled, gen == generation else { return }
                streamTask = nil
                activeContext = nil
                isPausedForBackground = false
                needsReconnectRefresh = false
                connectionState = .disconnected
                onSessionExpired(context.server.id)
                return
            } catch is CancellationError {
                return
            } catch {
                // Retryable non-auth failures (SSEError.httpStatus, SSEError.transport, etc.)
                guard !Task.isCancelled, gen == generation, !isPausedForBackground else {
                    return
                }
                needsReconnectRefresh = true
                connectionState = .reconnecting
            }

            let delay = SSEBackoffPolicy.delay(forAttempt: attempt)
            attempt += 1
            do {
                try await sleep(delay)
            } catch {
                return
            }
        }
    }

    private func handleSSEEvent(_ event: SSEEvent, for user: AuthUser) {
        if event.event.hasPrefix("download."), user.role != .admin {
            return
        }

        switch event.event {
        case "notification.created":
            handleNotificationCreated(event.data, for: user)
        case "notification.read":
            handleNotificationRead(event.data, for: user)
        case "credits.updated":
            handleCreditsUpdated(event.data, for: user)
        case "credits.config_updated":
            handleCreditsConfigUpdated(event.data)
        case "email.config_updated":
            handleEmailConfigUpdated(event.data)
        case "request.visibility_updated":
            handleRequestVisibilityUpdated(event.data, for: user)
        case "request.created", "request.updated", "request.fulfilled", "request.declined":
            requestsRevision += 1
            schedulePendingRequestsRefresh()
        case "download.queued":
            downloadsRevision += 1
            requestsRevision += 1
            schedulePendingRequestsRefresh()
        case "download.progress":
            downloadsRevision += 1
            if let payload = try? decoder.decode(
                DownloadProgressRequestRefPayload.self,
                from: Data(event.data.utf8)
            ), payload.requestId != nil {
                requestsRevision += 1
            }
        case "download.completed", "download.failed", "download.cancelled":
            downloadsRevision += 1
            downloadsHistoryRevision += 1
            requestsRevision += 1
            schedulePendingRequestsRefresh()
        default:
            break
        }

        let handlersSnapshot = sliceHandlers.map(\.handler)
        for handler in handlersSnapshot {
            handler(event)
        }
    }

    private func schedulePendingRequestsRefresh() {
        guard activeContext != nil, pendingRequestsRefreshTask == nil else { return }
        let gen = generation
        let delay = pendingRequestsDebounceSeconds
        pendingRequestsRefreshTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard let self, !Task.isCancelled, gen == self.generation else { return }
            self.pendingRequestsRefreshTask = nil
            await self.refreshPendingRequestCount()
        }
    }

    private func recordReadEvent(notificationId: Int?, all: Bool, readAt: Int64) {
        readEventSequence += 1
        recentReadEvents.append(
            NotificationReadEventRecord(
                sequence: readEventSequence,
                notificationId: notificationId,
                all: all,
                readAt: readAt
            )
        )
        if recentReadEvents.count > 50 {
            recentReadEvents.removeFirst(recentReadEvents.count - 50)
        }
    }

    private func handleNotificationCreated(_ rawJSON: String, for user: AuthUser) {
        guard let payload = try? decoder.decode(NotificationCreatedSSEPayload.self, from: Data(rawJSON.utf8)),
              let notification = payload.notification else {
            return
        }
        if let targetUserId = payload.userId, targetUserId != user.id {
            return
        }
        notifications = NotificationUtils.upsert(
            notification,
            into: notifications,
            maxItems: NotificationUtils.defaultInboxPageSize
        )
        if let unreadCount = payload.unreadCount {
            unreadNotificationCount = max(0, unreadCount)
        }
        notificationsRevision += 1
    }

    private func handleNotificationRead(_ rawJSON: String, for user: AuthUser) {
        guard let payload = try? decoder.decode(NotificationReadSSEPayload.self, from: Data(rawJSON.utf8)) else {
            return
        }
        if let targetUserId = payload.userId, targetUserId != user.id {
            return
        }
        let all = payload.all == true
        let readAt = payload.readAt ?? Int64(Date().timeIntervalSince1970 * 1000)
        if all || payload.notificationId != nil {
            notifications = NotificationUtils.applyRead(
                to: notifications,
                notificationId: payload.notificationId,
                all: all,
                readAt: readAt
            )
            recordReadEvent(notificationId: payload.notificationId, all: all, readAt: readAt)
        }
        if let unreadCount = payload.unreadCount {
            unreadNotificationCount = max(0, unreadCount)
        }
        notificationsRevision += 1
    }

    private func handleCreditsUpdated(_ rawJSON: String, for user: AuthUser) {
        guard let payload = try? decoder.decode(CreditsUpdatedSSEPayload.self, from: Data(rawJSON.utf8)),
              let summary = payload.creditSummary else {
            return
        }
        if let targetUserId = payload.userId, targetUserId != user.id {
            return
        }
        applyCreditSummary(summary)
    }

    private func handleCreditsConfigUpdated(_ rawJSON: String) {
        guard let payload = try? decoder.decode(CreditsConfigUpdatedSSEPayload.self, from: Data(rawJSON.utf8)),
              let enabled = payload.enabled else {
            return
        }
        if let existing = creditSummary {
            creditSummary = existing.withEnabled(enabled)
        }
        creditsRevision += 1
        Task { [weak self] in
            await self?.refreshCredits()
        }
    }

    private func handleEmailConfigUpdated(_ rawJSON: String) {
        guard let payload = try? decoder.decode(EmailConfigUpdatedSSEPayload.self, from: Data(rawJSON.utf8)),
              let enabled = payload.enabled else {
            return
        }
        applyEmailEnabled(enabled)
    }

    private func handleRequestVisibilityUpdated(_ rawJSON: String, for user: AuthUser) {
        guard let payload = try? decoder.decode(RequestVisibilityUpdatedSSEPayload.self, from: Data(rawJSON.utf8)) else {
            return
        }
        if let targetUserId = payload.userId, targetUserId != user.id {
            return
        }
        requestsRevision += 1
        schedulePendingRequestsRefresh()
    }
}
