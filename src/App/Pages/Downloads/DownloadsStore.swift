import Foundation
import Observation

@MainActor
@Observable
final class DownloadsStore {
    private struct SessionContext: Equatable {
        let user: AuthUser
        let server: ServerProfile
        let token: String
    }

    let apiClient: BroWatchAPIClient
    let historyPageSize: Int
    let sseDebounceSeconds: TimeInterval

    private(set) var activeDownloads: [DownloadDTO] = []
    private(set) var historyDownloads: [DownloadDTO] = []
    private(set) var historyPage: Int = 1
    private(set) var historyTotal: Int = 0
    private(set) var historyTotalPages: Int = 1

    private(set) var isLoadingActive: Bool = false
    private(set) var isLoadingHistory: Bool = false
    private(set) var isLoadingMoreHistory: Bool = false
    private(set) var activeError: String?
    private(set) var historyError: String?

    private(set) var busyDownloadID: Int?
    private(set) var isSubmittingEnqueue: Bool = false
    private(set) var feedbackMessage: String?
    private(set) var actionError: String?

    @ObservationIgnored private var context: SessionContext?
    @ObservationIgnored private weak var liveStore: LiveSessionStore?
    @ObservationIgnored private var sliceHandlerID: UUID?
    @ObservationIgnored private var reconnectRefresherID: UUID?
    @ObservationIgnored private var sessionGeneration: Int = 0
    @ObservationIgnored private var historyGeneration: Int = 0
    @ObservationIgnored private var hasLoadedActiveOnce: Bool = false
    @ObservationIgnored private var hasLoadedHistoryOnce: Bool = false
    @ObservationIgnored private var activeRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var historyRefreshTask: Task<Void, Never>?
    @ObservationIgnored private let decoder = JSONDecoder()

    var hasMoreHistory: Bool {
        historyPage < historyTotalPages
    }

    init(
        apiClient: BroWatchAPIClient,
        historyPageSize: Int = DownloadUtils.defaultHistoryPageSize,
        sseDebounceSeconds: TimeInterval = 0.12
    ) {
        self.apiClient = apiClient
        self.historyPageSize = max(1, historyPageSize)
        self.sseDebounceSeconds = max(0, sseDebounceSeconds)
    }

    // MARK: - LiveSessionStore Attachment

    func attach(user: AuthUser, server: ServerProfile, token: String, liveStore: LiveSessionStore) {
        guard user.role == .admin else {
            if let existing = self.liveStore {
                detach(from: existing)
            }
            resetState()
            liveStore.setActiveDownloadCount(0)
            return
        }

        let next = SessionContext(user: user, server: server, token: token)
        if context == next,
           self.liveStore === liveStore,
           let sliceID = sliceHandlerID,
           let refresherID = reconnectRefresherID,
           liveStore.isSliceHandlerRegistered(sliceID),
           liveStore.isReconnectRefresherRegistered(refresherID) {
            return
        }

        if let existing = self.liveStore {
            detach(from: existing)
        }

        let switchedIdentity = context?.user.id != user.id
            || context?.user.role != user.role
            || context?.server.id != server.id

        if switchedIdentity {
            resetState()
        }

        context = next
        self.liveStore = liveStore

        sliceHandlerID = liveStore.registerSliceHandler { [weak self] event in
            self?.handleSSEEvent(event)
        }
        reconnectRefresherID = liveStore.registerReconnectRefresher { [weak self] in
            await self?.handleReconnectRefresh()
        }
    }

    func detach(from liveStore: LiveSessionStore) {
        if let sliceHandlerID {
            liveStore.unregisterSliceHandler(sliceHandlerID)
            self.sliceHandlerID = nil
        }
        if let reconnectRefresherID {
            liveStore.unregisterReconnectRefresher(reconnectRefresherID)
            self.reconnectRefresherID = nil
        }
        activeRefreshTask?.cancel()
        activeRefreshTask = nil
        historyRefreshTask?.cancel()
        historyRefreshTask = nil
        sessionGeneration += 1
        historyGeneration += 1
        self.liveStore = nil
        context = nil
    }

    // MARK: - Loading & Pagination

    func loadInitialActiveIfNeeded() async {
        guard !hasLoadedActiveOnce else { return }
        await refreshActive(silent: false)
    }

    func loadInitialHistoryIfNeeded() async {
        guard !hasLoadedHistoryOnce else { return }
        await refreshHistoryPageOne(silent: false)
    }

    func refreshAll() async {
        async let activeTask: Void = refreshActive(silent: false)
        async let historyTask: Void = refreshHistoryPageOne(silent: false)
        _ = await (activeTask, historyTask)
    }

    func refreshActive(silent: Bool = false) async {
        guard let context else { return }
        let gen = sessionGeneration
        if !silent {
            isLoadingActive = true
        }
        defer {
            if gen == sessionGeneration && !silent {
                isLoadingActive = false
            }
        }

        do {
            let response = try await apiClient.fetchDownloads(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                status: DownloadUtils.activeStatusQuery,
                limit: DownloadUtils.activeListLimit
            )
            guard gen == sessionGeneration else { return }
            hasLoadedActiveOnce = true
            activeDownloads = response.downloads.filter { $0.status.isActive }
            activeError = nil
            syncBadgeCount()
        } catch {
            guard gen == sessionGeneration else { return }
            if !silent {
                activeError = error.localizedDescription
            }
        }
    }

    func refreshHistoryPageOne(silent: Bool = false) async {
        guard let context else { return }
        historyGeneration += 1
        let gen = historyGeneration
        if !silent {
            isLoadingHistory = true
        }
        defer {
            if gen == historyGeneration && !silent {
                isLoadingHistory = false
            }
        }

        do {
            let response = try await apiClient.fetchDownloads(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                status: DownloadUtils.historyStatusQuery,
                page: 1,
                pageSize: historyPageSize
            )
            guard gen == historyGeneration else { return }
            hasLoadedHistoryOnce = true

            if historyPage <= 1 {
                historyDownloads = DownloadUtils.mergeHistoryPaginated(existing: [], incoming: response.downloads)
            } else {
                historyDownloads = DownloadUtils.mergeHistoryPaginated(
                    existing: historyDownloads,
                    incoming: response.downloads
                )
            }

            if let pagination = response.pagination {
                historyTotal = pagination.total
                historyTotalPages = max(1, pagination.totalPages)
                historyPage = min(max(historyPage, pagination.page), historyTotalPages)
            } else {
                historyTotal = historyDownloads.count
                historyTotalPages = 1
                historyPage = 1
            }
            historyError = nil
        } catch {
            guard gen == historyGeneration else { return }
            if !silent {
                historyError = error.localizedDescription
            }
        }
    }

    func loadNextHistoryPage() async {
        guard let context, hasMoreHistory, !isLoadingHistory, !isLoadingMoreHistory else { return }
        let targetPage = historyPage + 1
        let gen = historyGeneration
        isLoadingMoreHistory = true
        defer {
            if gen == historyGeneration {
                isLoadingMoreHistory = false
            }
        }

        do {
            let response = try await apiClient.fetchDownloads(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                status: DownloadUtils.historyStatusQuery,
                page: targetPage,
                pageSize: historyPageSize
            )
            guard gen == historyGeneration else { return }

            historyDownloads = DownloadUtils.mergeHistoryPaginated(
                existing: historyDownloads,
                incoming: response.downloads
            )
            if let pagination = response.pagination {
                historyPage = pagination.page
                historyTotal = pagination.total
                historyTotalPages = max(1, pagination.totalPages)
            } else {
                historyPage = targetPage
                historyTotal = historyDownloads.count
            }
            historyError = nil
        } catch {
            guard gen == historyGeneration else { return }
            historyError = error.localizedDescription
        }
    }

    // MARK: - Direct Enqueue (Strict In-Flight Lock, Zero Auto-Retry)

    /// Enqueues a single direct download via `POST /api/downloads`.
    /// Because the backend has no server-side idempotency for `/api/downloads`, this locks while in flight and never auto-retries.
    @discardableResult
    func enqueueDirectSingle(_ payload: EnqueueDownloadPayload) async throws -> DownloadDTO {
        guard !isSubmittingEnqueue else {
            throw DownloadsSubmissionError.alreadySubmitting
        }
        guard let context else {
            throw DownloadsSubmissionError.sessionUnavailable
        }

        isSubmittingEnqueue = true
        defer { isSubmittingEnqueue = false }

        let response = try await apiClient.enqueueDownload(
            baseURL: context.server.baseURL,
            token: context.token,
            serverID: context.server.id,
            payload: payload
        )
        applyUpsertedDownload(response.download)
        if response.download.requestId != nil {
            liveStore?.bumpRequestsRevision()
        }
        return response.download
    }

    /// Enqueues a batch of direct downloads via `POST /api/downloads` (`{ items } -> { downloads }`).
    /// Because the backend has no server-side idempotency for `/api/downloads`, this locks while in flight and never auto-retries.
    @discardableResult
    func enqueueDirectBatch(_ items: [EnqueueDownloadPayload]) async throws -> [DownloadDTO] {
        guard !isSubmittingEnqueue else {
            throw DownloadsSubmissionError.alreadySubmitting
        }
        guard let context else {
            throw DownloadsSubmissionError.sessionUnavailable
        }

        isSubmittingEnqueue = true
        defer { isSubmittingEnqueue = false }

        let response = try await apiClient.enqueueDownloadsBatch(
            baseURL: context.server.baseURL,
            token: context.token,
            serverID: context.server.id,
            items: items
        )
        for download in response.downloads {
            applyUpsertedDownload(download)
        }
        if response.downloads.contains(where: { $0.requestId != nil }) {
            liveStore?.bumpRequestsRevision()
        }
        return response.downloads
    }

    func recordQueuedDownloads(_ downloads: [DownloadDTO]) {
        for download in downloads {
            applyUpsertedDownload(download)
        }
    }

    // MARK: - Queue Controls (Pause, Resume, Cancel, Retry, Delete)

    func pauseDownload(id: Int) async -> Bool {
        guard let context, busyDownloadID == nil else { return false }
        busyDownloadID = id
        clearBanners()
        defer { busyDownloadID = nil }

        do {
            let response = try await apiClient.pauseDownload(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            applyUpsertedDownload(response.download)
            feedbackMessage = "Paused \(response.download.title)."
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    func resumeDownload(id: Int) async -> Bool {
        guard let context, busyDownloadID == nil else { return false }
        busyDownloadID = id
        clearBanners()
        defer { busyDownloadID = nil }

        do {
            let response = try await apiClient.resumeDownload(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            applyUpsertedDownload(response.download)
            feedbackMessage = "Resumed \(response.download.title)."
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    func cancelDownload(id: Int) async -> Bool {
        guard let context, busyDownloadID == nil else { return false }
        busyDownloadID = id
        clearBanners()
        defer { busyDownloadID = nil }

        do {
            let response = try await apiClient.cancelDownload(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            applyUpsertedDownload(response.download)
            feedbackMessage = "Cancelled \(response.download.title)."
            liveStore?.bumpRequestsRevision()
            await refreshHistoryPageOne(silent: true)
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    func retryDownload(id: Int) async -> Bool {
        guard let context, busyDownloadID == nil else { return false }
        busyDownloadID = id
        clearBanners()
        defer { busyDownloadID = nil }

        do {
            let response = try await apiClient.retryDownload(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            applyUpsertedDownload(response.download)
            historyDownloads.removeAll { $0.id == id }
            historyTotal = max(0, historyTotal - 1)
            feedbackMessage = "Re-queued \(response.download.title) with fresh stream URL."
            liveStore?.bumpRequestsRevision()
            await refreshHistoryPageOne(silent: true)
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    func deleteHistory(id: Int) async -> Bool {
        guard let context, busyDownloadID == nil else { return false }
        busyDownloadID = id
        clearBanners()
        defer { busyDownloadID = nil }

        do {
            _ = try await apiClient.deleteDownloadHistory(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            let removedTitle = historyDownloads.first(where: { $0.id == id })?.title
            historyDownloads.removeAll { $0.id == id }
            activeDownloads.removeAll { $0.id == id }
            historyTotal = max(0, historyTotal - 1)
            syncBadgeCount()
            if let removedTitle {
                feedbackMessage = "Removed \"\(removedTitle)\" from history. Downloaded files remain untouched."
            } else {
                feedbackMessage = "Removed history entry. Downloaded files remain untouched."
            }
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    func clearBanners() {
        feedbackMessage = nil
        actionError = nil
    }

    // MARK: - SSE Event Handling

    private func handleSSEEvent(_ event: SSEEvent) {
        switch event.event {
        case "download.progress":
            guard let payload = try? decoder.decode(
                DownloadProgressSSEPayload.self,
                from: Data(event.data.utf8)
            ) else {
                return
            }
            let patched = DownloadUtils.patchProgress(payload, in: activeDownloads)
            if patched.matched {
                activeDownloads = patched.downloads
                syncBadgeCount()
            } else {
                scheduleActiveRefresh()
            }

        case "download.queued":
            scheduleActiveRefresh()

        case "download.completed", "download.failed", "download.cancelled":
            scheduleActiveRefresh()
            if hasLoadedHistoryOnce {
                scheduleHistoryRefresh()
            }

        default:
            break
        }
    }

    private func scheduleActiveRefresh() {
        guard context != nil, activeRefreshTask == nil else { return }
        let gen = sessionGeneration
        let delay = sseDebounceSeconds
        activeRefreshTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard let self, !Task.isCancelled, gen == self.sessionGeneration else { return }
            self.activeRefreshTask = nil
            await self.refreshActive(silent: true)
        }
    }

    private func scheduleHistoryRefresh() {
        guard context != nil, historyRefreshTask == nil else { return }
        let gen = sessionGeneration
        let delay = sseDebounceSeconds
        historyRefreshTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard let self, !Task.isCancelled, gen == self.sessionGeneration else { return }
            self.historyRefreshTask = nil
            await self.refreshHistoryPageOne(silent: true)
        }
    }

    private func handleReconnectRefresh() async {
        await refreshActive(silent: true)
        if hasLoadedHistoryOnce {
            await refreshHistoryPageOne(silent: true)
        }
    }

    private func applyUpsertedDownload(_ updated: DownloadDTO) {
        if updated.status.isActive {
            activeDownloads = DownloadUtils.upsertDownload(updated, into: activeDownloads)
            historyDownloads.removeAll { $0.id == updated.id }
        } else {
            activeDownloads.removeAll { $0.id == updated.id }
            historyDownloads = DownloadUtils.mergeHistoryPaginated(
                existing: historyDownloads,
                incoming: [updated]
            )
        }
        syncBadgeCount()
    }

    private func syncBadgeCount() {
        liveStore?.setActiveDownloadCount(activeDownloads.count)
    }

    private func resetState() {
        activeRefreshTask?.cancel()
        activeRefreshTask = nil
        historyRefreshTask?.cancel()
        historyRefreshTask = nil
        sessionGeneration += 1
        historyGeneration += 1
        activeDownloads = []
        historyDownloads = []
        historyPage = 1
        historyTotal = 0
        historyTotalPages = 1
        isLoadingActive = false
        isLoadingHistory = false
        isLoadingMoreHistory = false
        activeError = nil
        historyError = nil
        busyDownloadID = nil
        isSubmittingEnqueue = false
        hasLoadedActiveOnce = false
        hasLoadedHistoryOnce = false
        clearBanners()
    }
}
