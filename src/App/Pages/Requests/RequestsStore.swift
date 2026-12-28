import Foundation
import Observation

struct RequestMutationFailure: Error, Equatable, LocalizedError, Sendable {
    let message: String
    let conflictKind: RequestConflictKind?

    var errorDescription: String? { message }
}

struct RequestUndoAction: Equatable, Sendable {
    let requestId: Int
    let requestIds: [Int]
    let title: String
    let wasHidden: Bool

    init(requestId: Int, title: String, wasHidden: Bool) {
        self.requestId = requestId
        self.requestIds = [requestId]
        self.title = title
        self.wasHidden = wasHidden
    }

    init(requestIds: [Int], title: String, wasHidden: Bool) {
        self.requestId = requestIds.first ?? 0
        self.requestIds = requestIds
        self.title = title
        self.wasHidden = wasHidden
    }
}

private struct RequestSSEEventPayload: Decodable, Sendable {
    let requestId: Int?
}

private struct RequestVisibilitySSEPayload: Decodable, Sendable {
    let userId: Int?
    let requestId: Int?
    let requestIds: [Int]?
    let hidden: Bool?
    let hiddenCount: Int?

    var affectedRequestIDs: [Int] {
        var seen = Set<Int>()
        var ids: [Int] = []
        if let requestIds {
            for id in requestIds where seen.insert(id).inserted {
                ids.append(id)
            }
        }
        if let requestId, seen.insert(requestId).inserted {
            ids.append(requestId)
        }
        return ids
    }
}

@MainActor
@Observable
final class RequestsStore {
    private struct SessionContext: Equatable {
        let user: AuthUser
        let server: ServerProfile
        let token: String
    }

    let apiClient: BroWatchAPIClient
    let pageSize: Int
    let lifecycleDebounceSeconds: TimeInterval
    let progressThrottleSeconds: TimeInterval

    private(set) var activeFilter: RequestFilterTab = .all
    private(set) var visibility: RequestVisibility = .active
    private(set) var sortBy: RequestSortBy = .createdAt
    private(set) var sortDir: RequestSortDir = .desc
    private(set) var isSelecting: Bool = false
    private(set) var selectedRequestIDs: Set<Int> = []
    private(set) var hiddenCount: Int = 0
    private(set) var requests: [RequestDTO] = []
    private(set) var statusCounts: RequestStatusCounts = .zero
    private(set) var currentPage: Int = 1
    private(set) var totalPages: Int = 1
    private(set) var total: Int = 0

    private(set) var isLoading: Bool = false
    private(set) var isLoadingMore: Bool = false
    private(set) var loadError: String?

    private(set) var missingDeepLinkRequestID: Int?
    private(set) var activeDetail: RequestDTO?
    private(set) var isLoadingDetail: Bool = false
    private(set) var detailError: String?

    private(set) var conflictBanner: String?
    private(set) var lastConflictKind: RequestConflictKind?
    private(set) var feedbackBanner: String?
    private(set) var warningBanner: String?
    private(set) var undoAction: RequestUndoAction?
    private(set) var isMutating: Bool = false

    private struct SessionIdentity: Equatable {
        let userID: Int
        let role: UserRole
        let serverID: UUID
    }

    @ObservationIgnored private var context: SessionContext?
    @ObservationIgnored private var lastAttachedIdentity: SessionIdentity?
    @ObservationIgnored private weak var liveStore: LiveSessionStore?
    @ObservationIgnored private var sliceHandlerID: UUID?
    @ObservationIgnored private var reconnectRefresherID: UUID?
    @ObservationIgnored private var listGeneration: Int = 0
    @ObservationIgnored private var detailGeneration: Int = 0
    @ObservationIgnored private var recentlyResolvedDeepLinkID: Int?
    @ObservationIgnored private var hasLoadedOnce: Bool = false
    @ObservationIgnored private var idempotencyTracker = RequestMutationIdempotencyTracker()
    @ObservationIgnored private var lifecycleRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var progressRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var pendingLifecycleDetailRefreshAll: Bool = false
    @ObservationIgnored private var pendingLifecycleDetailIDs: Set<Int> = []
    @ObservationIgnored private var pendingProgressDetailIDs: Set<Int> = []
    @ObservationIgnored private var lastHandledRequestsRevision: Int = 0
    @ObservationIgnored private let decoder = JSONDecoder()

    private static let maxSilentRefetchPages = 5
    private static let maxBulkSelectionLimit = 200

    var hasMorePages: Bool {
        currentPage < totalPages
    }

    var availableSortOptions: [RequestSortBy] {
        RequestSortBy.availableOptions(
            isAdmin: context?.user.role == .admin,
            visibility: visibility
        )
    }

    func isSelectable(_ request: RequestDTO) -> Bool {
        switch visibility {
        case .hidden:
            true
        case .active:
            RequestUtils.canHide(request)
        }
    }

    var selectableLoadedRequestIDs: [Int] {
        requests.filter { isSelectable($0) }.map(\.id)
    }

    var allSelectableLoadedAreSelected: Bool {
        let eligible = selectableLoadedRequestIDs
        return !eligible.isEmpty && eligible.allSatisfy { selectedRequestIDs.contains($0) }
    }

    init(
        apiClient: BroWatchAPIClient,
        pageSize: Int = RequestUtils.defaultPageSize,
        lifecycleDebounceSeconds: TimeInterval = 0.12,
        progressThrottleSeconds: TimeInterval = 0.8
    ) {
        self.apiClient = apiClient
        self.pageSize = max(1, pageSize)
        self.lifecycleDebounceSeconds = max(0, lifecycleDebounceSeconds)
        self.progressThrottleSeconds = max(0, progressThrottleSeconds)
    }

    // MARK: - LiveSessionStore Attachment

    func attach(user: AuthUser, server: ServerProfile, token: String, liveStore: LiveSessionStore) {
        let next = SessionContext(user: user, server: server, token: token)
        if context == next,
           self.liveStore === liveStore,
           let sliceID = sliceHandlerID,
           let refresherID = reconnectRefresherID,
           liveStore.isSliceHandlerRegistered(sliceID),
           liveStore.isReconnectRefresherRegistered(refresherID) {
            return
        }

        let previousContext = context
        let nextIdentity = SessionIdentity(userID: user.id, role: user.role, serverID: server.id)
        let previousIdentity = previousContext.map {
            SessionIdentity(userID: $0.user.id, role: $0.user.role, serverID: $0.server.id)
        } ?? lastAttachedIdentity

        if let existingLive = self.liveStore {
            detach(from: existingLive)
        }

        let switchedIdentity = previousIdentity != nil && previousIdentity != nextIdentity
        if switchedIdentity {
            resetState()
        }

        lastAttachedIdentity = nextIdentity
        context = next
        self.liveStore = liveStore
        lastHandledRequestsRevision = liveStore.requestsRevision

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
        cancelPendingRefreshTasks()
        listGeneration += 1
        detailGeneration += 1
        self.liveStore = nil
        context = nil
    }

    func handleObservedRequestsRevision(_ revision: Int) {
        guard context != nil, revision != lastHandledRequestsRevision else { return }
        lastHandledRequestsRevision = revision
        scheduleLifecycleRefresh(targetRequestID: nil)
    }

    // MARK: - List Loading & Pagination

    func loadInitialIfNeeded() async {
        guard !hasLoadedOnce else { return }
        await refreshPageOne(silent: false)
    }

    func selectFilter(_ filter: RequestFilterTab) async {
        guard activeFilter != filter || visibility != .active || !hasLoadedOnce else { return }
        activeFilter = filter
        visibility = .active
        if sortBy == .hiddenAt {
            sortBy = .createdAt
        }
        clearSelection()
        listGeneration += 1
        currentPage = 1
        totalPages = 1
        total = 0
        requests = []
        loadError = nil
        isLoadingMore = false
        await fetchPage(1, replace: true, silent: false, expectedGeneration: listGeneration)
    }

    func setVisibility(_ nextVisibility: RequestVisibility) async {
        guard visibility != nextVisibility || !hasLoadedOnce else { return }
        visibility = nextVisibility
        if nextVisibility == .active && sortBy == .hiddenAt {
            sortBy = .createdAt
        }
        clearSelection()
        listGeneration += 1
        currentPage = 1
        totalPages = 1
        total = 0
        requests = []
        loadError = nil
        isLoadingMore = false
        await fetchPage(1, replace: true, silent: false, expectedGeneration: listGeneration)
    }

    func toggleVisibility() async {
        await setVisibility(visibility == .hidden ? .active : .hidden)
    }

    func setSort(by nextSortBy: RequestSortBy, dir nextSortDir: RequestSortDir? = nil) async {
        var normalizedSortBy = nextSortBy
        if normalizedSortBy == .username && context?.user.role != .admin {
            normalizedSortBy = .createdAt
        }
        if normalizedSortBy == .hiddenAt && visibility != .hidden {
            normalizedSortBy = .createdAt
        }
        let resolvedDir = nextSortDir ?? sortDir
        guard sortBy != normalizedSortBy || sortDir != resolvedDir || !hasLoadedOnce else { return }
        sortBy = normalizedSortBy
        sortDir = resolvedDir
        clearSelection()
        listGeneration += 1
        currentPage = 1
        totalPages = 1
        total = 0
        requests = []
        loadError = nil
        isLoadingMore = false
        await fetchPage(1, replace: true, silent: false, expectedGeneration: listGeneration)
    }

    func toggleSortDirection() async {
        await setSort(by: sortBy, dir: sortDir.toggled)
    }

    // MARK: - Multi-Select State

    func setSelecting(_ selecting: Bool) {
        isSelecting = selecting
        if !selecting {
            selectedRequestIDs.removeAll()
        } else {
            pruneSelectionToSelectableLoaded()
        }
    }

    func toggleSelection(for request: RequestDTO) {
        guard isSelectable(request) else { return }
        if selectedRequestIDs.contains(request.id) {
            selectedRequestIDs.remove(request.id)
        } else {
            selectedRequestIDs.insert(request.id)
        }
    }

    func selectAllLoaded() {
        selectedRequestIDs = Set(selectableLoadedRequestIDs)
    }

    func clearSelection(exitSelectionMode: Bool = true) {
        selectedRequestIDs.removeAll()
        if exitSelectionMode {
            isSelecting = false
        }
    }

    func refreshPageOne(replace: Bool = false, silent: Bool = false) async {
        listGeneration += 1
        await fetchPage(1, replace: replace, silent: silent, expectedGeneration: listGeneration)
    }

    func loadNextPage() async {
        guard hasMorePages, !isLoading, !isLoadingMore else { return }
        let targetPage = currentPage + 1
        let gen = listGeneration
        isLoadingMore = true
        defer {
            if gen == listGeneration {
                isLoadingMore = false
            }
        }

        guard let context else { return }
        do {
            let requestedVisibility = visibility
            let response = try await apiClient.fetchRequests(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                status: requestedVisibility == .hidden ? nil : activeFilter.statusQuery,
                visibility: requestedVisibility,
                sortBy: sortBy,
                sortDir: sortDir,
                page: targetPage,
                pageSize: pageSize
            )
            guard gen == listGeneration else { return }

            applyStatusCounts(response.statusCounts)
            hiddenCount = max(0, response.hiddenCount)
            requests = RequestUtils.mergePaginatedPreservingOrder(existing: requests, incoming: response.requests)
            pruneSelectionToSelectableLoaded()
            if let pagination = response.pagination {
                currentPage = pagination.page
                totalPages = max(1, pagination.totalPages)
                total = pagination.total
            } else {
                currentPage = targetPage
                totalPages = max(currentPage, totalPages)
                total = requests.count
            }
            loadError = nil
        } catch {
            guard gen == listGeneration else { return }
            loadError = error.localizedDescription
        }
    }

    // MARK: - Detail & Deep-Link

    func openDetail(id: Int, initial: RequestDTO? = nil, forceRefresh: Bool = false) async {
        if !forceRefresh, activeDetail?.id == id, recentlyResolvedDeepLinkID == id {
            recentlyResolvedDeepLinkID = nil
            return
        }
        let isSameActiveDetail = activeDetail?.id == id
        recentlyResolvedDeepLinkID = nil
        detailGeneration += 1
        let gen = detailGeneration
        if !isSameActiveDetail || forceRefresh {
            clearBanners()
        }
        detailError = nil
        if let initial, !isSameActiveDetail {
            activeDetail = initial
        } else if !isSameActiveDetail, let existing = requests.first(where: { $0.id == id }) {
            activeDetail = existing
        }
        await refreshDetail(id: id, silent: activeDetail != nil, expectedGeneration: gen)
    }

    func closeDetail() {
        detailGeneration += 1
        recentlyResolvedDeepLinkID = nil
        activeDetail = nil
        detailError = nil
        clearBanners()
        idempotencyTracker.reset()
    }

    func resolveDeepLink(requestID: Int) async -> RequestDTO? {
        guard let context else { return nil }
        detailGeneration += 1
        let gen = detailGeneration
        isLoadingDetail = true
        detailError = nil
        clearBanners()
        defer {
            if gen == detailGeneration {
                isLoadingDetail = false
            }
        }

        do {
            let response = try await apiClient.fetchRequest(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: requestID
            )
            guard gen == detailGeneration else { return nil }
            missingDeepLinkRequestID = nil
            loadError = nil
            activeDetail = response.request
            recentlyResolvedDeepLinkID = response.request.id
            upsertInListIfMatching(response.request)
            return response.request
        } catch {
            guard gen == detailGeneration else { return nil }
            recentlyResolvedDeepLinkID = nil
            if RequestUtils.isMissingRequestError(error) {
                missingDeepLinkRequestID = requestID
                loadError = nil
            } else {
                loadError = error.localizedDescription
            }
            return nil
        }
    }

    func dismissMissingDeepLinkBanner() {
        missingDeepLinkRequestID = nil
    }

    func clearBanners() {
        conflictBanner = nil
        lastConflictKind = nil
        feedbackBanner = nil
        warningBanner = nil
        undoAction = nil
    }

    func clearIdempotencyConflictBanner() {
        if case .idempotencyConflict = lastConflictKind {
            conflictBanner = nil
            lastConflictKind = nil
        }
    }

    func resetIdempotency() {
        idempotencyTracker.reset()
    }

    // MARK: - Mutations

    func hideRequest(_ request: RequestDTO) async -> Bool {
        guard let context, !isMutating else { return false }
        guard RequestUtils.canHide(request) else { return false }
        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.hideRequest(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: request.id
            )
            hiddenCount = max(0, response.hiddenCount)
            let updated = request.withHidden(true)
            if activeDetail?.id == request.id {
                activeDetail = updated
            }
            if visibility == .active {
                requests.removeAll { $0.id == request.id }
            } else {
                upsertInListIfMatching(updated)
            }
            feedbackBanner = "Hidden \"\(request.title)\"."
            undoAction = RequestUndoAction(
                requestId: request.id,
                title: request.title,
                wasHidden: true
            )
            await refreshPageOne(silent: true)
            return true
        } catch {
            if let conflict = RequestConflictKind.classify(error) {
                await handleConflict(conflict, requestID: request.id)
            } else if activeDetail != nil {
                detailError = error.localizedDescription
            } else {
                loadError = error.localizedDescription
            }
            return false
        }
    }

    func unhideRequest(_ request: RequestDTO) async -> Bool {
        await unhideRequest(id: request.id, title: request.title)
    }

    func unhideRequest(id: Int, title: String) async -> Bool {
        guard let context, !isMutating else { return false }
        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.unhideRequest(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            hiddenCount = max(0, response.hiddenCount)
            if activeDetail?.id == id {
                activeDetail = activeDetail?.withHidden(false)
            }
            if visibility == .hidden {
                requests.removeAll { $0.id == id }
            }
            feedbackBanner = "Restored \"\(title)\"."
            undoAction = nil
            if visibility == .hidden && hiddenCount == 0 {
                await setVisibility(.active)
            } else {
                await refreshPageOne(silent: true)
            }
            return true
        } catch {
            if activeDetail != nil {
                detailError = error.localizedDescription
            } else {
                loadError = error.localizedDescription
            }
            return false
        }
    }

    func bulkHideSelected() async -> Bool {
        guard let context, !isMutating, visibility == .active else { return false }
        let targetIDs = Array(
            requests
                .filter { selectedRequestIDs.contains($0.id) && RequestUtils.canHide($0) }
                .map(\.id)
                .prefix(Self.maxBulkSelectionLimit)
        )
        guard !targetIDs.isEmpty else { return false }

        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.bulkHideRequests(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                requestIds: targetIDs
            )
            hiddenCount = max(0, response.hiddenCount)
            let hiddenSet = Set(response.hiddenIds)
            if let detail = activeDetail, hiddenSet.contains(detail.id) {
                activeDetail = detail.withHidden(true)
            }
            requests.removeAll { hiddenSet.contains($0.id) }
            clearSelection(exitSelectionMode: true)

            let hidCount = response.hiddenIds.count
            let skippedCount = response.skippedIds.count
            if hidCount > 0 {
                if skippedCount > 0 {
                    feedbackBanner = "Hid \(hidCount) \(hidCount == 1 ? "request" : "requests") (\(skippedCount) skipped because \(skippedCount == 1 ? "it is" : "they are") active)."
                } else {
                    feedbackBanner = "Hid \(hidCount) \(hidCount == 1 ? "request" : "requests")."
                }
                undoAction = RequestUndoAction(
                    requestIds: response.hiddenIds,
                    title: "\(hidCount) \(hidCount == 1 ? "request" : "requests")",
                    wasHidden: true
                )
            } else if skippedCount > 0 {
                warningBanner = "Skipped \(skippedCount) \(skippedCount == 1 ? "request" : "requests") because \(skippedCount == 1 ? "it is" : "they are") active or unavailable."
            }

            await refreshPageOne(silent: true)
            return hidCount > 0
        } catch {
            if let apiError = error as? APIError,
               case .http(let statusCode, _, _, _, _) = apiError,
               statusCode == 404 {
                loadError = "Bulk hide requires a newer Bro Watch server version."
            } else {
                loadError = error.localizedDescription
            }
            return false
        }
    }

    func bulkUnhideSelected() async -> Bool {
        guard visibility == .hidden else { return false }
        let targetIDs = Array(
            requests
                .filter { selectedRequestIDs.contains($0.id) }
                .map(\.id)
                .prefix(Self.maxBulkSelectionLimit)
        )
        guard !targetIDs.isEmpty else { return false }
        return await bulkUnhide(requestIds: targetIDs)
    }

    func bulkUnhide(requestIds: [Int]) async -> Bool {
        guard let context, !isMutating else { return false }
        var seen = Set<Int>()
        let normalizedIDs = Array(
            requestIds
                .filter { $0 > 0 && seen.insert($0).inserted }
                .prefix(Self.maxBulkSelectionLimit)
        )
        guard !normalizedIDs.isEmpty else { return false }

        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.bulkUnhideRequests(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                requestIds: normalizedIDs
            )
            hiddenCount = max(0, response.hiddenCount)
            let unhiddenSet = Set(response.unhiddenIds)
            if let detail = activeDetail, unhiddenSet.contains(detail.id) {
                activeDetail = detail.withHidden(false)
            }
            if visibility == .hidden {
                requests.removeAll { unhiddenSet.contains($0.id) }
            }
            clearSelection(exitSelectionMode: true)

            let restoredCount = response.unhiddenIds.count
            if restoredCount > 0 {
                feedbackBanner = "Restored \(restoredCount) \(restoredCount == 1 ? "request" : "requests")."
            } else {
                warningBanner = "No hidden requests were restored."
            }
            undoAction = nil

            if visibility == .hidden && hiddenCount == 0 {
                await setVisibility(.active)
            } else {
                await refreshPageOne(silent: true)
            }
            return restoredCount > 0
        } catch {
            if let apiError = error as? APIError,
               case .http(let statusCode, _, _, _, _) = apiError,
               statusCode == 404 {
                loadError = "Bulk restore requires a newer Bro Watch server version."
            } else {
                loadError = error.localizedDescription
            }
            return false
        }
    }

    func performUndo() async -> Bool {
        guard let action = undoAction else { return false }
        if action.wasHidden {
            if action.requestIds.count > 1 {
                return await bulkUnhide(requestIds: action.requestIds)
            }
            return await unhideRequest(id: action.requestId, title: action.title)
        }
        return false
    }

    func cancelRequest(id: Int) async -> Bool {
        guard let context, !isMutating else { return false }
        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.cancelRequest(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            applyUpdatedRequest(response.request)
            feedbackBanner = context.user.role == .admin
                ? "Request cancelled."
                : "Request cancelled and eligible credits refunded."
            await liveStore?.refreshCredits()
            await refreshPageOne(silent: true)
            return true
        } catch {
            if let conflict = RequestConflictKind.classify(error) {
                await handleConflict(conflict, requestID: id)
            } else {
                detailError = error.localizedDescription
            }
            return false
        }
    }

    func fulfillExternal(
        request: RequestDTO,
        itemIds: [Int],
        note: String?,
        triggerJellyfinRefresh: Bool
    ) async -> Result<RequestDTO, RequestMutationFailure> {
        guard let context else {
            return .failure(RequestMutationFailure(message: "Session unavailable.", conflictKind: nil))
        }
        guard !isMutating else {
            return .failure(RequestMutationFailure(message: "Another request action is already in progress.", conflictKind: nil))
        }
        guard !itemIds.isEmpty else {
            return .failure(RequestMutationFailure(message: "Select at least one item.", conflictKind: nil))
        }

        let sortedIDs = Array(Set(itemIds)).sorted()
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNote = (trimmedNote?.isEmpty == false) ? trimmedNote : nil

        let signature = RequestMutationSignature(
            action: .fulfillExternal,
            requestId: request.id,
            expectedVersion: request.version,
            sortedItemIds: sortedIDs,
            text: normalizedNote,
            triggerJellyfinRefresh: triggerJellyfinRefresh
        )
        let idempotencyKey = idempotencyTracker.key(for: signature)
        let payload = FulfillExternalPayload(
            expectedVersion: request.version,
            requestItemIds: sortedIDs,
            note: normalizedNote,
            triggerJellyfinRefresh: triggerJellyfinRefresh
        )

        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.fulfillRequestExternal(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: request.id,
                payload: payload,
                idempotencyKey: idempotencyKey
            )
            idempotencyTracker.finish(with: nil)
            applyUpdatedRequest(response.request)
            feedbackBanner = "Marked \(sortedIDs.count) item(s) externally fulfilled."
            await refreshPageOne(silent: true)
            return .success(response.request)
        } catch {
            idempotencyTracker.finish(with: error)
            if let conflict = RequestConflictKind.classify(error) {
                await handleConflict(conflict, requestID: request.id)
                return .failure(RequestMutationFailure(message: conflict.message, conflictKind: conflict))
            }
            return .failure(RequestMutationFailure(message: error.localizedDescription, conflictKind: nil))
        }
    }

    func declineRequest(
        request: RequestDTO,
        itemIds: [Int],
        reason: String
    ) async -> Result<RequestDTO, RequestMutationFailure> {
        guard let context else {
            return .failure(RequestMutationFailure(message: "Session unavailable.", conflictKind: nil))
        }
        guard !isMutating else {
            return .failure(RequestMutationFailure(message: "Another request action is already in progress.", conflictKind: nil))
        }
        guard !itemIds.isEmpty else {
            return .failure(RequestMutationFailure(message: "Select at least one item.", conflictKind: nil))
        }
        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedReason.isEmpty else {
            return .failure(RequestMutationFailure(message: "A decline reason is required.", conflictKind: nil))
        }

        let sortedIDs = Array(Set(itemIds)).sorted()
        let signature = RequestMutationSignature(
            action: .decline,
            requestId: request.id,
            expectedVersion: request.version,
            sortedItemIds: sortedIDs,
            text: trimmedReason,
            triggerJellyfinRefresh: nil
        )
        let idempotencyKey = idempotencyTracker.key(for: signature)
        let payload = DeclineRequestPayload(
            expectedVersion: request.version,
            requestItemIds: sortedIDs,
            reason: trimmedReason
        )

        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.declineRequest(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: request.id,
                payload: payload,
                idempotencyKey: idempotencyKey
            )
            idempotencyTracker.finish(with: nil)
            applyUpdatedRequest(response.request)
            feedbackBanner = "Declined \(sortedIDs.count) item(s)."
            await refreshPageOne(silent: true)
            return .success(response.request)
        } catch {
            idempotencyTracker.finish(with: error)
            if let conflict = RequestConflictKind.classify(error) {
                await handleConflict(conflict, requestID: request.id)
                return .failure(RequestMutationFailure(message: conflict.message, conflictKind: conflict))
            }
            return .failure(RequestMutationFailure(message: error.localizedDescription, conflictKind: nil))
        }
    }

    func reopenRequest(
        request: RequestDTO,
        itemIds: [Int]? = nil
    ) async -> Result<RequestDTO, RequestMutationFailure> {
        guard let context else {
            return .failure(RequestMutationFailure(message: "Session unavailable.", conflictKind: nil))
        }
        guard !isMutating else {
            return .failure(RequestMutationFailure(message: "Another request action is already in progress.", conflictKind: nil))
        }

        let normalizedIDs: [Int]? = itemIds.flatMap { ids in
            let unique = Array(Set(ids)).sorted()
            return unique.isEmpty ? nil : unique
        }
        let payload = ReopenRequestPayload(
            expectedVersion: request.version,
            requestItemIds: normalizedIDs
        )

        isMutating = true
        clearBanners()
        defer { isMutating = false }

        do {
            let response = try await apiClient.reopenRequest(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: request.id,
                payload: payload
            )
            applyUpdatedRequest(response.request)
            feedbackBanner = "Reopened declined item(s)."
            await refreshPageOne(silent: true)
            return .success(response.request)
        } catch {
            if let conflict = RequestConflictKind.classify(error) {
                await handleConflict(conflict, requestID: request.id)
                return .failure(RequestMutationFailure(message: conflict.message, conflictKind: conflict))
            }
            detailError = error.localizedDescription
            return .failure(RequestMutationFailure(message: error.localizedDescription, conflictKind: nil))
        }
    }

    func applyFulfillResponse(_ response: FulfillRequestResponse) {
        clearBanners()
        applyUpdatedRequest(response.request)
        let queuedCount = response.queuedDownloads.count
        feedbackBanner = queuedCount > 0
            ? "Fulfilled request and queued \(queuedCount) download\(queuedCount == 1 ? "" : "s")."
            : "Applied request fulfillment."
        warningBanner = SubtitlePickerUtils.formatWarningsSummary(response.subtitleWarnings)
        Task { [weak self] in
            await self?.refreshPageOne(silent: true)
        }
    }

    func applyExternalFulfillment(_ summary: ExternalFulfillmentSummary) {
        clearBanners()
        if let response = summary.fulfillResponse {
            applyUpdatedRequest(response.request)
            Task { [weak self] in
                await self?.refreshPageOne(silent: true)
            }
        }
        feedbackBanner = summary.summaryMessage
        warningBanner = SubtitlePickerUtils.formatWarningsSummary(summary.subtitleWarnings)
    }

    func handleExternalVersionConflict(requestID: Int, message: String) async {
        await handleConflict(.versionConflict(message: message), requestID: requestID)
    }

    // MARK: - Private Helpers

    private func fetchPage(
        _ targetPage: Int,
        replace: Bool,
        silent: Bool,
        expectedGeneration gen: Int
    ) async {
        guard let context else { return }
        if !silent {
            isLoading = true
        }
        defer {
            if gen == listGeneration && !silent {
                isLoading = false
            }
        }

        do {
            let requestedVisibility = visibility
            let requestedStatus = requestedVisibility == .hidden ? nil : activeFilter.statusQuery
            let requestedSortBy = sortBy
            let requestedSortDir = sortDir
            let previousCurrentPage = currentPage
            let response = try await apiClient.fetchRequests(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                status: requestedStatus,
                visibility: requestedVisibility,
                sortBy: requestedSortBy,
                sortDir: requestedSortDir,
                page: targetPage,
                pageSize: pageSize
            )
            guard gen == listGeneration else { return }

            hasLoadedOnce = true
            applyStatusCounts(response.statusCounts)
            hiddenCount = max(0, response.hiddenCount)

            if requestedVisibility == .hidden && targetPage == 1 && response.requests.isEmpty && response.hiddenCount == 0 {
                visibility = .active
                if sortBy == .hiddenAt {
                    sortBy = .createdAt
                }
                clearSelection()
                listGeneration += 1
                currentPage = 1
                totalPages = 1
                total = 0
                requests = []
                await fetchPage(1, replace: true, silent: silent, expectedGeneration: listGeneration)
                return
            }

            var merged = RequestUtils.mergePaginatedPreservingOrder(existing: [], incoming: response.requests)
            var loadedPage = response.pagination?.page ?? targetPage
            var nextTotalPages = max(1, response.pagination?.totalPages ?? 1)
            var nextTotal = response.pagination?.total ?? merged.count

            let shouldRefetchLoadedPages = !replace
                && targetPage == 1
                && previousCurrentPage > 1
                && nextTotalPages > 1
                && previousCurrentPage <= Self.maxSilentRefetchPages

            if shouldRefetchLoadedPages {
                let targetMaxPage = min(previousCurrentPage, nextTotalPages)
                if targetMaxPage >= 2 {
                    for page in 2...targetMaxPage {
                        let pageResponse = try await apiClient.fetchRequests(
                            baseURL: context.server.baseURL,
                            token: context.token,
                            serverID: context.server.id,
                            status: requestedStatus,
                            visibility: requestedVisibility,
                            sortBy: requestedSortBy,
                            sortDir: requestedSortDir,
                            page: page,
                            pageSize: pageSize
                        )
                        guard gen == listGeneration else { return }

                        applyStatusCounts(pageResponse.statusCounts)
                        hiddenCount = max(0, pageResponse.hiddenCount)
                        merged = RequestUtils.mergePaginatedPreservingOrder(existing: merged, incoming: pageResponse.requests)
                        if let pagination = pageResponse.pagination {
                            loadedPage = pagination.page
                            nextTotalPages = max(1, pagination.totalPages)
                            nextTotal = pagination.total
                        } else {
                            loadedPage = page
                            nextTotal = merged.count
                        }
                        if pageResponse.requests.isEmpty || loadedPage >= nextTotalPages {
                            break
                        }
                    }
                }
            }

            requests = merged
            currentPage = min(loadedPage, nextTotalPages)
            totalPages = nextTotalPages
            total = nextTotal
            pruneSelectionToSelectableLoaded()
            loadError = nil
        } catch {
            guard gen == listGeneration else { return }
            if !silent {
                loadError = error.localizedDescription
            }
        }
    }

    private func refreshDetail(id: Int, silent: Bool, expectedGeneration gen: Int) async {
        guard let context else { return }
        if !silent {
            isLoadingDetail = true
        }
        defer {
            if gen == detailGeneration && !silent {
                isLoadingDetail = false
            }
        }

        do {
            let response = try await apiClient.fetchRequest(
                baseURL: context.server.baseURL,
                token: context.token,
                serverID: context.server.id,
                id: id
            )
            guard gen == detailGeneration else { return }
            activeDetail = response.request
            detailError = nil
            upsertInListIfMatching(response.request)
        } catch {
            guard gen == detailGeneration else { return }
            if RequestUtils.isMissingRequestError(error) {
                missingDeepLinkRequestID = id
            }
            if !silent {
                detailError = error.localizedDescription
            }
        }
    }

    private func handleConflict(_ conflict: RequestConflictKind, requestID: Int) async {
        lastConflictKind = conflict
        switch conflict {
        case .idempotencyConflict(let message):
            conflictBanner = "Duplicate submission conflict: \(message). Try submitting again."
        case .versionConflict(let message), .transitionConflict(let message):
            conflictBanner = "\(message) Latest request details were reloaded."
            detailGeneration += 1
            let gen = detailGeneration
            await refreshDetail(id: requestID, silent: true, expectedGeneration: gen)
            await refreshPageOne(silent: true)
        }
    }

    private func handleSSEEvent(_ event: SSEEvent) {
        switch event.event {
        case "request.visibility_updated":
            let payload = try? decoder.decode(RequestVisibilitySSEPayload.self, from: Data(event.data.utf8))
            if let targetUserId = payload?.userId, let currentUserID = context?.user.id, targetUserId != currentUserID {
                return
            }
            if let liveStore {
                lastHandledRequestsRevision = liveStore.requestsRevision
            }
            if let nextHiddenCount = payload?.hiddenCount {
                hiddenCount = max(0, nextHiddenCount)
            }
            let affectedIDs = payload?.affectedRequestIDs ?? []
            if !affectedIDs.isEmpty, let hidden = payload?.hidden {
                let affectedSet = Set(affectedIDs)
                if let detail = activeDetail, affectedSet.contains(detail.id) {
                    activeDetail = detail.withHidden(hidden)
                }
                if (visibility == .active && hidden) || (visibility == .hidden && !hidden) {
                    requests.removeAll { affectedSet.contains($0.id) }
                    selectedRequestIDs.subtract(affectedSet)
                }
            }
            scheduleLifecycleRefresh(targetRequestIDs: affectedIDs)

        case "request.created", "request.updated", "request.fulfilled", "request.declined":
            if let liveStore {
                lastHandledRequestsRevision = liveStore.requestsRevision
            }
            let payload = try? decoder.decode(RequestSSEEventPayload.self, from: Data(event.data.utf8))
            scheduleLifecycleRefresh(targetRequestID: payload?.requestId)

        case "download.queued", "download.completed", "download.failed", "download.cancelled":
            guard context?.user.role == .admin else { return }
            if let liveStore {
                lastHandledRequestsRevision = liveStore.requestsRevision
            }
            let payload = try? decoder.decode(RequestSSEEventPayload.self, from: Data(event.data.utf8))
            scheduleLifecycleRefresh(targetRequestID: payload?.requestId)

        case "download.progress":
            guard context?.user.role == .admin else { return }
            let payload = try? decoder.decode(RequestSSEEventPayload.self, from: Data(event.data.utf8))
            guard let requestId = payload?.requestId else { return }
            if let liveStore {
                lastHandledRequestsRevision = liveStore.requestsRevision
            }
            scheduleProgressRefresh(requestId: requestId)

        default:
            break
        }
    }

    private func scheduleLifecycleRefresh(targetRequestID: Int?) {
        scheduleLifecycleRefresh(targetRequestIDs: targetRequestID.map { [$0] } ?? [])
    }

    private func scheduleLifecycleRefresh(targetRequestIDs: [Int]) {
        guard context != nil else { return }
        if targetRequestIDs.isEmpty {
            pendingLifecycleDetailRefreshAll = true
        } else {
            pendingLifecycleDetailIDs.formUnion(targetRequestIDs)
        }
        guard lifecycleRefreshTask == nil else { return }
        let delay = lifecycleDebounceSeconds
        lifecycleRefreshTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard let self, !Task.isCancelled, self.context != nil else { return }
            self.lifecycleRefreshTask = nil
            let refreshAllDetail = self.pendingLifecycleDetailRefreshAll
            let targetIDs = self.pendingLifecycleDetailIDs
            self.pendingLifecycleDetailRefreshAll = false
            self.pendingLifecycleDetailIDs.removeAll()

            await self.refreshPageOne(silent: true)
            if let activeID = self.activeDetail?.id,
               refreshAllDetail || targetIDs.contains(activeID) {
                self.detailGeneration += 1
                let gen = self.detailGeneration
                await self.refreshDetail(id: activeID, silent: true, expectedGeneration: gen)
            }
        }
    }

    private func scheduleProgressRefresh(requestId: Int) {
        guard context != nil else { return }
        pendingProgressDetailIDs.insert(requestId)
        guard progressRefreshTask == nil else { return }
        let delay = progressThrottleSeconds
        progressRefreshTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard let self, !Task.isCancelled, self.context != nil else { return }
            self.progressRefreshTask = nil
            let targetIDs = self.pendingProgressDetailIDs
            self.pendingProgressDetailIDs.removeAll()

            await self.refreshPageOne(silent: true)
            if let activeID = self.activeDetail?.id,
               targetIDs.contains(activeID) {
                self.detailGeneration += 1
                let gen = self.detailGeneration
                await self.refreshDetail(id: activeID, silent: true, expectedGeneration: gen)
            }
        }
    }

    private func cancelPendingRefreshTasks() {
        lifecycleRefreshTask?.cancel()
        lifecycleRefreshTask = nil
        progressRefreshTask?.cancel()
        progressRefreshTask = nil
        pendingLifecycleDetailRefreshAll = false
        pendingLifecycleDetailIDs.removeAll()
        pendingProgressDetailIDs.removeAll()
    }

    private func handleReconnectRefresh() async {
        await refreshPageOne(silent: true)
        if let activeID = activeDetail?.id {
            detailGeneration += 1
            let gen = detailGeneration
            await refreshDetail(id: activeID, silent: true, expectedGeneration: gen)
        }
        if let liveStore {
            lastHandledRequestsRevision = liveStore.requestsRevision
        }
    }

    private func applyStatusCounts(_ counts: RequestStatusCounts?) {
        guard let counts else { return }
        statusCounts = counts
        liveStore?.setPendingRequestCount(counts.pending)
    }

    private func applyUpdatedRequest(_ updated: RequestDTO) {
        if activeDetail == nil || activeDetail?.id == updated.id {
            activeDetail = updated
        }
        upsertInListIfMatching(updated)
        liveStore?.upsertTrackedRequest(updated)
    }

    private func upsertInListIfMatching(_ updated: RequestDTO) {
        switch visibility {
        case .active:
            if !updated.hidden && activeFilter.matches(updated.status) {
                requests = RequestUtils.updateInPlacePreservingOrder(existing: requests, updated: updated)
            } else {
                requests.removeAll { $0.id == updated.id }
            }
        case .hidden:
            if updated.hidden {
                requests = RequestUtils.updateInPlacePreservingOrder(existing: requests, updated: updated)
            } else {
                requests.removeAll { $0.id == updated.id }
            }
        }
        pruneSelectionToSelectableLoaded()
    }

    private func pruneSelectionToSelectableLoaded() {
        guard !selectedRequestIDs.isEmpty else { return }
        let validIDs = Set(selectableLoadedRequestIDs)
        selectedRequestIDs.formIntersection(validIDs)
    }

    private func resetState() {
        cancelPendingRefreshTasks()
        listGeneration += 1
        detailGeneration += 1
        recentlyResolvedDeepLinkID = nil
        activeFilter = .all
        visibility = .active
        sortBy = .createdAt
        sortDir = .desc
        isSelecting = false
        selectedRequestIDs = []
        hiddenCount = 0
        requests = []
        statusCounts = .zero
        currentPage = 1
        totalPages = 1
        total = 0
        isLoading = false
        isLoadingMore = false
        loadError = nil
        missingDeepLinkRequestID = nil
        activeDetail = nil
        isLoadingDetail = false
        detailError = nil
        clearBanners()
        hasLoadedOnce = false
        idempotencyTracker.reset()
    }
}
