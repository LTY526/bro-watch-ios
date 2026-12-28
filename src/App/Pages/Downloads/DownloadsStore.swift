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

    private struct SessionIdentity: Equatable {
        let userID: Int
        let role: UserRole
        let serverID: UUID
    }

    private struct DownloadIDPayload: Decodable {
        let downloadId: Int?
        let id: Int?
    }

    let apiClient: BroWatchAPIClient
    let historyPageSize: Int
    let sseDebounceSeconds: TimeInterval

    private(set) var activeDownloads: [DownloadDTO] = []
    private(set) var historyDownloads: [DownloadDTO] = []
    private(set) var historyPage: Int = 1
    private(set) var historyTotal: Int = 0
    private(set) var historyTotalPages: Int = 1

    private(set) var providers: [FulfillmentProviderDTO] = []
    private(set) var isLegacyFallbackMode: Bool = false
    private(set) var selectedProviderFilter: String? = nil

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
    @ObservationIgnored private var lastIdentity: SessionIdentity?
    @ObservationIgnored private weak var liveStore: LiveSessionStore?
    @ObservationIgnored private var sliceHandlerID: UUID?
    @ObservationIgnored private var reconnectRefresherID: UUID?
    @ObservationIgnored private var sessionGeneration: Int = 0
    @ObservationIgnored private var activeRequestSeq: Int = 0
    @ObservationIgnored private var historyGeneration: Int = 0
    @ObservationIgnored private var hasLoadedActiveOnce: Bool = false
    @ObservationIgnored private var hasLoadedHistoryOnce: Bool = false
    @ObservationIgnored private var hasLoadedProvidersOnce: Bool = false
    @ObservationIgnored private var activeRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var historyRefreshTask: Task<Void, Never>?
    @ObservationIgnored private let decoder = JSONDecoder()

    var hasMoreHistory: Bool {
        historyPage < historyTotalPages
    }

    var providerMap: [String: FulfillmentProviderDTO] {
        Dictionary(providers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var filteredActiveDownloads: [DownloadDTO] {
        guard let filter = selectedProviderFilter else { return activeDownloads }
        return activeDownloads.filter {
            $0.sourceProvider.rawValue.caseInsensitiveCompare(filter) == .orderedSame
        }
    }

    var activeProviderFilterOptions: [DownloadsProviderFilterOption] {
        ExternalFulfillmentUtils.buildDownloadsProviderFilterOptions(
            providers: providers,
            activeDownloads: activeDownloads,
            selectedProviderID: selectedProviderFilter
        )
    }

    /// In `v0.4.0` fallback mode (`isLegacyFallbackMode == true`), History stays unfiltered so pagination
    /// never traps users behind `emptyStateCard` (`V12`).
    var effectiveHistoryProviderFilter: String? {
        isLegacyFallbackMode ? nil : selectedProviderFilter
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

        let previousContext = self.context
        let nextIdentity = SessionIdentity(userID: user.id, role: user.role, serverID: server.id)
        let previousIdentity = previousContext.map {
            SessionIdentity(userID: $0.user.id, role: $0.user.role, serverID: $0.server.id)
        } ?? lastIdentity

        if let existing = self.liveStore {
            detach(from: existing)
        }

        let switchedIdentity = previousIdentity != nil && previousIdentity != nextIdentity
        if switchedIdentity {
            resetState()
        }

        context = next
        lastIdentity = nextIdentity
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
        activeRequestSeq += 1
        historyGeneration += 1
        self.liveStore = nil
        context = nil
    }

    // MARK: - Loading, Providers & Pagination

    func loadProvidersIfNeeded() async {
        guard !hasLoadedProvidersOnce else { return }
        await refreshProviders()
    }

    func refreshProviders() async {
        guard let context else { return }
        let gen = sessionGeneration
        do {
            let response = try await apiClient.fetchProviders(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id
            )
            guard gen == sessionGeneration else { return }
            providers = ExternalFulfillmentUtils.sortProviders(response.providers)
            isLegacyFallbackMode = false
            hasLoadedProvidersOnce = true
        } catch let apiError as APIError where apiError.httpStatusCode == 404 {
            guard gen == sessionGeneration else { return }
            isLegacyFallbackMode = true
            hasLoadedProvidersOnce = true
            if let defaultsResponse = try? await apiClient.fetchDownloadDefaultsSettings(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id
            ) {
                guard gen == sessionGeneration else { return }
                providers = FulfillmentProviderFallback.synthesize(from: defaultsResponse.settings)
            }
        } catch {
            // Non-fatal: Downloads queue remains functional using fallback badge/retry defaults.
        }
    }

    func setProviderFilter(_ providerID: String?) async {
        let normalized: String? = {
            guard let raw = providerID?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  raw.lowercased() != "all" else {
                return nil
            }
            return raw
        }()
        guard normalized != selectedProviderFilter else { return }

        selectedProviderFilter = normalized
        historyRefreshTask?.cancel()
        historyRefreshTask = nil

        if !isLegacyFallbackMode {
            historyPage = 1
            isLoadingMoreHistory = false
            await refreshHistoryPageOne(silent: false, replace: true)
        }
    }

    func loadInitialActiveIfNeeded() async {
        guard !hasLoadedActiveOnce else { return }
        await refreshActive(silent: false)
    }

    func loadInitialHistoryIfNeeded() async {
        guard !hasLoadedHistoryOnce else { return }
        await refreshHistoryPageOne(silent: false)
    }

    func refreshAll() async {
        async let providersTask: Void = refreshProviders()
        async let activeTask: Void = refreshActive(silent: false)
        async let historyTask: Void = refreshHistoryPageOne(silent: false, replace: true)
        _ = await (providersTask, activeTask, historyTask)
    }

    func refreshActive(silent: Bool = false) async {
        guard let context else { return }
        let gen = sessionGeneration
        activeRequestSeq += 1
        let seq = activeRequestSeq
        if !silent {
            isLoadingActive = true
        }
        defer {
            if gen == sessionGeneration && seq == activeRequestSeq && !silent {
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
            guard gen == sessionGeneration && seq == activeRequestSeq else { return }
            hasLoadedActiveOnce = true
            activeDownloads = response.downloads.filter { $0.status.isActive }
            pruneActiveFromHistory()
            activeError = nil
            syncBadgeCount()
        } catch {
            guard gen == sessionGeneration && seq == activeRequestSeq else { return }
            if !silent {
                activeError = error.localizedDescription
            }
        }
    }

    func refreshHistoryPageOne(silent: Bool = false, replace: Bool = false) async {
        guard let context else { return }
        historyGeneration += 1
        let gen = historyGeneration
        let providerFilter = effectiveHistoryProviderFilter
        if replace {
            isLoadingMoreHistory = false
        }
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
                sourceProvider: providerFilter,
                page: 1,
                pageSize: historyPageSize
            )
            guard gen == historyGeneration else { return }
            hasLoadedHistoryOnce = true

            if replace || historyPage <= 1 {
                historyDownloads = DownloadUtils.mergeHistoryPaginated(existing: [], incoming: response.downloads)
            } else {
                historyDownloads = DownloadUtils.mergeHistoryPaginated(
                    existing: historyDownloads,
                    incoming: response.downloads
                )
            }
            pruneActiveFromHistory()

            if let pagination = response.pagination {
                historyTotal = pagination.total
                historyTotalPages = max(1, pagination.totalPages)
                historyPage = replace ? 1 : min(max(historyPage, pagination.page), historyTotalPages)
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
        let providerFilter = effectiveHistoryProviderFilter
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
                sourceProvider: providerFilter,
                page: targetPage,
                pageSize: historyPageSize
            )
            guard gen == historyGeneration else { return }

            historyDownloads = DownloadUtils.mergeHistoryPaginated(
                existing: historyDownloads,
                incoming: response.downloads
            )
            pruneActiveFromHistory()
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
        let response = try await enqueueDirectSingleResponse(payload)
        return response.download
    }

    @discardableResult
    func enqueueDirectSingleResponse(_ payload: EnqueueDownloadPayload) async throws -> DownloadResponse {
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
        if response.download.requestId != nil || response.request != nil {
            liveStore?.bumpRequestsRevision()
        }
        return response
    }

    /// Enqueues a batch of direct downloads via `POST /api/downloads` (`{ items } -> { downloads }`).
    /// Because the backend has no server-side idempotency for `/api/downloads`, this locks while in flight and never auto-retries.
    @discardableResult
    func enqueueDirectBatch(_ items: [EnqueueDownloadPayload]) async throws -> [DownloadDTO] {
        let response = try await enqueueDirectBatchResponse(items)
        return response.downloads
    }

    @discardableResult
    func enqueueDirectBatchResponse(_ items: [EnqueueDownloadPayload]) async throws -> BatchDownloadResponse {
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
        if response.downloads.contains(where: { $0.requestId != nil }) || (response.requests?.isEmpty == false) {
            liveStore?.bumpRequestsRevision()
        }
        return response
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

    func retryDownload(
        id: Int,
        payload: RetryDownloadPayload = RetryDownloadPayload()
    ) async -> Bool {
        guard let context, busyDownloadID == nil else { return false }
        busyDownloadID = id
        clearBanners()
        defer { busyDownloadID = nil }

        do {
            let response = try await apiClient.retryDownload(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id,
                payload: payload
            )
            applyUpsertedDownload(response.download)
            feedbackMessage = ExternalFulfillmentUtils.retryFeedbackMessage(
                for: response.download,
                providerMap: providerMap
            )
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
            recomputeHistoryPagination()
            syncBadgeCount()
            if historyDownloads.isEmpty && historyTotal > 0 {
                await refreshHistoryPageOne(silent: true, replace: true)
            }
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
            liveStore?.bumpRequestsRevision()
            scheduleActiveRefresh()
            if let queuedID = decodeDownloadID(from: event.data),
               historyDownloads.contains(where: { $0.id == queuedID }) {
                historyDownloads.removeAll { $0.id == queuedID }
                historyTotal = max(historyDownloads.count, historyTotal - 1)
                recomputeHistoryPagination()
            }
            if hasLoadedHistoryOnce {
                scheduleHistoryRefresh()
            }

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

    private func matchesHistoryProviderFilter(_ download: DownloadDTO) -> Bool {
        guard let filter = effectiveHistoryProviderFilter else { return true }
        return download.sourceProvider.rawValue.caseInsensitiveCompare(filter) == .orderedSame
    }

    private func applyUpsertedDownload(_ updated: DownloadDTO) {
        activeRequestSeq += 1
        if updated.status.isActive {
            activeDownloads = DownloadUtils.upsertDownload(updated, into: activeDownloads)
            let before = historyDownloads.count
            historyDownloads.removeAll { $0.id == updated.id }
            if historyDownloads.count < before {
                historyTotal = max(historyDownloads.count, historyTotal - (before - historyDownloads.count))
                recomputeHistoryPagination()
            }
        } else {
            activeDownloads.removeAll { $0.id == updated.id }
            if matchesHistoryProviderFilter(updated) {
                historyDownloads = DownloadUtils.mergeHistoryPaginated(
                    existing: historyDownloads,
                    incoming: [updated]
                )
                historyTotal = max(historyDownloads.count, historyTotal)
                recomputeHistoryPagination()
            }
        }
        syncBadgeCount()
    }

    private func pruneActiveFromHistory() {
        guard !activeDownloads.isEmpty, !historyDownloads.isEmpty else { return }
        let activeIDs = Set(activeDownloads.map(\.id))
        let before = historyDownloads.count
        historyDownloads.removeAll { activeIDs.contains($0.id) }
        let removed = before - historyDownloads.count
        if removed > 0 {
            historyTotal = max(historyDownloads.count, historyTotal - removed)
            recomputeHistoryPagination()
        }
    }

    private func recomputeHistoryPagination() {
        historyTotalPages = max(1, Int(ceil(Double(historyTotal) / Double(historyPageSize))))
        historyPage = min(max(1, historyPage), historyTotalPages)
    }

    private func decodeDownloadID(from rawData: String) -> Int? {
        guard let payload = try? decoder.decode(DownloadIDPayload.self, from: Data(rawData.utf8)) else {
            return nil
        }
        return payload.downloadId ?? payload.id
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
        activeRequestSeq += 1
        historyGeneration += 1
        activeDownloads = []
        historyDownloads = []
        historyPage = 1
        historyTotal = 0
        historyTotalPages = 1
        providers = []
        isLegacyFallbackMode = false
        selectedProviderFilter = nil
        isLoadingActive = false
        isLoadingHistory = false
        isLoadingMoreHistory = false
        activeError = nil
        historyError = nil
        busyDownloadID = nil
        isSubmittingEnqueue = false
        hasLoadedActiveOnce = false
        hasLoadedHistoryOnce = false
        hasLoadedProvidersOnce = false
        clearBanners()
    }
}
