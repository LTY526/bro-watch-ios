import Foundation
import Observation

enum ShelfLoadStatus: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case error(String)
}

struct ShelfRuntimeState: Equatable, Sendable {
    var status: ShelfLoadStatus = .idle
    var items: [CatalogSearchCard] = []
    var resolvedGenre: String?
    var nextSkip: Int = 0
    var hasMore: Bool = false
    var isLoadingMore: Bool = false
}

@MainActor
@Observable
final class DiscoverStore {
    static let maxConcurrentShelfLoads = 3
    static let maxConcurrentAvailabilityChecks = 4
    static let defaultSearchDebounceNanoseconds: UInt64 = 300_000_000

    let apiClient: BroWatchAPIClient
    let server: ServerProfile
    private(set) var token: String
    @ObservationIgnored private let searchDebounceNanoseconds: UInt64

    // Preferences & Discover Shelves
    private(set) var preferences: UserCatalogPreferences?
    private(set) var isLoadingPreferences: Bool = false
    private(set) var preferencesError: String?
    private(set) var shelfStates: [String: ShelfRuntimeState] = [:]

    // Session-scoped Jellyfin Availability cache keyed by lowercased IMDb ID
    private(set) var availabilityByImdbID: [String: LibraryAvailabilityResult] = [:]
    @ObservationIgnored private var inFlightAvailabilityIDs: Set<String> = []

    // Persistent Search State
    var searchQuery: String = ""
    private(set) var typeFilter: CatalogSearchType = .all
    private(set) var activePerson: String?
    private(set) var searchResults: [CatalogSearchCard] = []
    private(set) var isSearching: Bool = false
    private(set) var hasExecutedSearch: Bool = false
    private(set) var searchError: String?

    @ObservationIgnored private var hasLoadedInitial: Bool = false
    @ObservationIgnored private var searchGeneration: Int = 0
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var discoverGeneration: Int = 0
    @ObservationIgnored private var availabilityTask: Task<Void, Never>?

    init(
        apiClient: BroWatchAPIClient,
        server: ServerProfile,
        token: String,
        searchDebounceNanoseconds: UInt64 = defaultSearchDebounceNanoseconds
    ) {
        self.apiClient = apiClient
        self.server = server
        self.token = token
        self.searchDebounceNanoseconds = searchDebounceNanoseconds
    }

    var isInSearchMode: Bool {
        !trimmedSearchQuery.isEmpty
    }

    var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var enabledShelves: [UserCatalogShelf] {
        CatalogShelfUtils.enabledShelves(preferences?.shelves ?? [])
    }

    var visibleShelves: [UserCatalogShelf] {
        CatalogShelfUtils.filterShelves(enabledShelves, by: typeFilter)
    }

    func updateToken(_ newToken: String) {
        guard !newToken.isEmpty else { return }
        token = newToken
    }

    func isCardInLibrary(_ card: CatalogSearchCard) -> Bool {
        guard let avail = availabilityByImdbID[card.imdbId.lowercased()] else { return false }
        return card.mediaType == .movie ? avail.movieAvailable : avail.inLibrary
    }

    func shelfTitle(for shelf: UserCatalogShelf) -> String {
        let resolvedYear = shelfStates[shelf.id]?.resolvedGenre
        return CatalogShelfUtils.resolveShelfTitle(shelf, resolvedYear: resolvedYear)
    }

    // MARK: - Discover Loading & Pagination

    func loadInitialIfNeeded() async {
        guard !hasLoadedInitial else { return }
        hasLoadedInitial = true
        await reloadDiscover(clearAvailabilityCache: false)
    }

    func reloadDiscover(clearAvailabilityCache: Bool = true) async {
        discoverGeneration += 1
        let gen = discoverGeneration
        isLoadingPreferences = true
        preferencesError = nil
        if clearAvailabilityCache {
            availabilityByImdbID.removeAll()
            inFlightAvailabilityIDs.removeAll()
        }

        do {
            let response = try await apiClient.fetchCatalogPreferences(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id
            )
            guard gen == discoverGeneration else { return }
            preferences = response.preferences
            isLoadingPreferences = false
            await loadEnabledShelves(generation: gen, forceReload: true)
        } catch {
            guard gen == discoverGeneration else { return }
            isLoadingPreferences = false
            preferencesError = error.localizedDescription
        }
    }

    func applyUpdatedPreferences(_ updated: UserCatalogPreferences) async {
        discoverGeneration += 1
        let gen = discoverGeneration
        preferences = updated
        preferencesError = nil

        let validIDs = Set(updated.shelves.map(\.id))
        shelfStates = shelfStates.filter { validIDs.contains($0.key) }
        await loadEnabledShelves(generation: gen, forceReload: false)
    }

    func loadEnabledShelves(generation gen: Int, forceReload: Bool) async {
        let targets = enabledShelves
        guard !targets.isEmpty else { return }

        var toFetch: [UserCatalogShelf] = []
        for shelf in targets {
            let existing = shelfStates[shelf.id]
            if forceReload || existing == nil || existing?.status == .idle {
                shelfStates[shelf.id] = ShelfRuntimeState(status: .loading)
                toFetch.append(shelf)
            } else if case .error = existing?.status {
                shelfStates[shelf.id] = ShelfRuntimeState(status: .loading)
                toFetch.append(shelf)
            }
        }

        guard !toFetch.isEmpty else { return }

        let apiClient = self.apiClient
        let baseURL = self.server.baseURL
        let serverID = self.server.id
        let token = self.token

        var nextIndex = 0
        await withTaskGroup(of: (String, Result<DiscoverBrowseResponse, Error>).self) { group in
            let initialBatch = min(Self.maxConcurrentShelfLoads, toFetch.count)
            for _ in 0..<initialBatch {
                let shelf = toFetch[nextIndex]
                nextIndex += 1
                group.addTask {
                    do {
                        let result = try await apiClient.browseDiscoverCatalog(
                            baseURL: baseURL,
                            token: token,
                            serverID: serverID,
                            mediaType: shelf.mediaType,
                            catalogId: shelf.catalogId,
                            genre: shelf.genre,
                            skip: 0
                        )
                        return (shelf.id, .success(result))
                    } catch {
                        return (shelf.id, .failure(error))
                    }
                }
            }

            while let (shelfID, outcome) = await group.next() {
                guard gen == discoverGeneration else {
                    group.cancelAll()
                    return
                }
                switch outcome {
                case .success(let response):
                    let merged = CatalogShelfUtils.mergeBrowseItems(existing: [], incoming: response.items)
                    shelfStates[shelfID] = ShelfRuntimeState(
                        status: .loaded,
                        items: merged.items,
                        resolvedGenre: response.genre,
                        nextSkip: response.skip + response.items.count,
                        hasMore: response.hasMore && !response.items.isEmpty,
                        isLoadingMore: false
                    )
                    scheduleAvailabilityCheck(for: merged.items)
                case .failure(let error):
                    shelfStates[shelfID] = ShelfRuntimeState(
                        status: .error(error.localizedDescription),
                        items: [],
                        resolvedGenre: nil,
                        nextSkip: 0,
                        hasMore: false,
                        isLoadingMore: false
                    )
                }

                if nextIndex < toFetch.count {
                    let shelf = toFetch[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        do {
                            let result = try await apiClient.browseDiscoverCatalog(
                                baseURL: baseURL,
                                token: token,
                                serverID: serverID,
                                mediaType: shelf.mediaType,
                                catalogId: shelf.catalogId,
                                genre: shelf.genre,
                                skip: 0
                            )
                            return (shelf.id, .success(result))
                        } catch {
                            return (shelf.id, .failure(error))
                        }
                    }
                }
            }
        }
    }

    func retryShelf(_ shelf: UserCatalogShelf) async {
        let gen = discoverGeneration
        shelfStates[shelf.id] = ShelfRuntimeState(status: .loading)
        do {
            let response = try await apiClient.browseDiscoverCatalog(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                mediaType: shelf.mediaType,
                catalogId: shelf.catalogId,
                genre: shelf.genre,
                skip: 0
            )
            guard gen == discoverGeneration else { return }
            let merged = CatalogShelfUtils.mergeBrowseItems(existing: [], incoming: response.items)
            shelfStates[shelf.id] = ShelfRuntimeState(
                status: .loaded,
                items: merged.items,
                resolvedGenre: response.genre,
                nextSkip: response.skip + response.items.count,
                hasMore: response.hasMore && !response.items.isEmpty,
                isLoadingMore: false
            )
            scheduleAvailabilityCheck(for: merged.items)
        } catch {
            guard gen == discoverGeneration else { return }
            shelfStates[shelf.id] = ShelfRuntimeState(status: .error(error.localizedDescription))
        }
    }

    func loadMoreForShelf(_ shelf: UserCatalogShelf) async {
        guard var current = shelfStates[shelf.id],
              current.status == .loaded,
              current.hasMore,
              !current.isLoadingMore else {
            return
        }
        let gen = discoverGeneration
        current.isLoadingMore = true
        shelfStates[shelf.id] = current

        let skip = max(current.nextSkip, current.items.count)
        do {
            let response = try await apiClient.browseDiscoverCatalog(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                mediaType: shelf.mediaType,
                catalogId: shelf.catalogId,
                genre: shelf.genre,
                skip: skip
            )
            guard gen == discoverGeneration, var latest = shelfStates[shelf.id] else { return }
            let merged = CatalogShelfUtils.mergeBrowseItems(existing: latest.items, incoming: response.items)
            latest.items = merged.items
            latest.resolvedGenre = response.genre ?? latest.resolvedGenre
            latest.nextSkip = skip + response.items.count
            latest.hasMore = response.hasMore && merged.addedCount > 0
            latest.isLoadingMore = false
            shelfStates[shelf.id] = latest
            scheduleAvailabilityCheck(for: response.items)
        } catch {
            guard gen == discoverGeneration, var latest = shelfStates[shelf.id] else { return }
            latest.isLoadingMore = false
            shelfStates[shelf.id] = latest
        }
    }

    // MARK: - Search State & Latest-Request-Wins Execution

    func updateSearchQuery(_ newValue: String) {
        guard newValue != searchQuery else { return }
        searchQuery = newValue
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)

        if let person = activePerson, trimmed.lowercased() != person.lowercased() {
            activePerson = nil
        }

        if trimmed.isEmpty {
            cancelPendingSearchAndResetResults()
            return
        }

        // Mirror web search.component.ts: ignore auto-debounce under 2 chars; explicit submit allows >= 1.
        guard trimmed.count >= 2 else {
            searchTask?.cancel()
            searchTask = nil
            isSearching = false
            return
        }

        scheduleDebouncedSearch(query: trimmed, type: typeFilter)
    }

    func setTypeFilter(_ next: CatalogSearchType) {
        guard typeFilter != next else { return }
        typeFilter = next
        let trimmed = trimmedSearchQuery
        guard !trimmed.isEmpty else { return }
        searchTask?.cancel()
        searchGeneration += 1
        let gen = searchGeneration
        searchTask = Task { [weak self] in
            await self?.executeSearch(query: trimmed, type: next, generation: gen)
        }
    }

    func submitSearchNow() async {
        let trimmed = trimmedSearchQuery
        guard !trimmed.isEmpty else {
            cancelPendingSearchAndResetResults()
            return
        }
        searchTask?.cancel()
        searchGeneration += 1
        let gen = searchGeneration
        await executeSearch(query: trimmed, type: typeFilter, generation: gen)
    }

    func searchForPerson(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        activePerson = trimmed
        typeFilter = .all
        searchQuery = trimmed
        searchTask?.cancel()
        searchGeneration += 1
        let gen = searchGeneration
        searchTask = Task { [weak self] in
            await self?.executeSearch(query: trimmed, type: .all, generation: gen)
        }
    }

    func clearActivePersonAndSearch() {
        activePerson = nil
        searchQuery = ""
        cancelPendingSearchAndResetResults()
    }

    private func cancelPendingSearchAndResetResults() {
        searchTask?.cancel()
        searchTask = nil
        searchGeneration += 1
        searchResults = []
        isSearching = false
        hasExecutedSearch = false
        searchError = nil
    }

    private func scheduleDebouncedSearch(query: String, type: CatalogSearchType) {
        searchTask?.cancel()
        searchGeneration += 1
        let gen = searchGeneration
        let delay = searchDebounceNanoseconds

        searchTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.executeSearch(query: query, type: type, generation: gen)
        }
    }

    private func executeSearch(query: String, type: CatalogSearchType, generation gen: Int) async {
        guard gen == searchGeneration else { return }
        isSearching = true
        searchError = nil

        do {
            let response = try await apiClient.searchCatalog(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                query: query,
                type: type
            )
            guard !Task.isCancelled, gen == searchGeneration else { return }
            searchResults = response.results
            hasExecutedSearch = true
            isSearching = false
            searchError = nil
            scheduleAvailabilityCheck(for: response.results)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, gen == searchGeneration else { return }
            isSearching = false
            hasExecutedSearch = true
            searchError = error.localizedDescription
        }
    }

    // MARK: - Bounded Session-Cached Jellyfin Availability Checks

    private func scheduleAvailabilityCheck(for cards: [CatalogSearchCard]) {
        var missingIDs: [String] = []
        var seen = Set<String>()
        for card in cards {
            let key = card.imdbId.lowercased()
            guard !key.isEmpty,
                  seen.insert(key).inserted,
                  availabilityByImdbID[key] == nil,
                  !inFlightAvailabilityIDs.contains(key) else {
                continue
            }
            inFlightAvailabilityIDs.insert(key)
            missingIDs.append(card.imdbId)
        }

        guard !missingIDs.isEmpty else { return }

        let apiClient = self.apiClient
        let baseURL = self.server.baseURL
        let serverID = self.server.id
        let token = self.token
        let gen = self.discoverGeneration

        Task { [weak self] in
            var nextIdx = 0
            await withTaskGroup(of: (String, LibraryAvailabilityResult?).self) { group in
                let initial = min(Self.maxConcurrentAvailabilityChecks, missingIDs.count)
                for _ in 0..<initial {
                    let imdbId = missingIDs[nextIdx]
                    nextIdx += 1
                    group.addTask {
                        let result = try? await apiClient.fetchLibraryAvailability(
                            baseURL: baseURL,
                            token: token,
                            serverID: serverID,
                            imdbId: imdbId
                        )
                        return (imdbId, result)
                    }
                }

                while let (imdbId, result) = await group.next() {
                    await MainActor.run {
                        guard let self else { return }
                        let key = imdbId.lowercased()
                        self.inFlightAvailabilityIDs.remove(key)
                        if gen == self.discoverGeneration, let result {
                            self.availabilityByImdbID[key] = result
                        }
                    }

                    if nextIdx < missingIDs.count {
                        let imdbId = missingIDs[nextIdx]
                        nextIdx += 1
                        group.addTask {
                            let result = try? await apiClient.fetchLibraryAvailability(
                                baseURL: baseURL,
                                token: token,
                                serverID: serverID,
                                imdbId: imdbId
                            )
                            return (imdbId, result)
                        }
                    }
                }
            }
        }
    }
}
