import SwiftUI

struct TitleRouteTarget: Hashable, Sendable {
    let mediaType: CatalogMediaType
    let imdbId: String
    let title: String
    let posterUrl: String?
}

struct DiscoverShelfRoute: Hashable, Sendable {
    let shelf: UserCatalogShelf
}

struct DiscoverView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore
    @Environment(\.registryTheme) private var theme

    let user: AuthUser
    let server: ServerProfile

    @State private var store: DiscoverStore
    @State private var showingCustomizeSheet: Bool = false

    init(
        user: AuthUser,
        server: ServerProfile,
        apiClient: BroWatchAPIClient,
        token: String
    ) {
        self.user = user
        self.server = server
        _store = State(initialValue: DiscoverStore(apiClient: apiClient, server: server, token: token))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
                typeFilterHeader

                if let person = store.activePerson {
                    activePersonBanner(person)
                }

                if store.isInSearchMode {
                    searchContent
                } else {
                    discoverContent
                }
            }
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Discover")
        .navigationBarTitleDisplayMode(.large)
        .searchable(
            text: Binding(
                get: { store.searchQuery },
                set: { store.updateSearchQuery($0) }
            ),
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search movies, series, or people"
        )
        .onSubmit(of: .search) {
            Task { await store.submitSearchNow() }
        }
        .refreshable {
            if store.isInSearchMode {
                await store.submitSearchNow()
            } else {
                await store.reloadDiscover(clearAvailabilityCache: true)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    AppHaptics.selection()
                    showingCustomizeSheet = true
                } label: {
                    Label("Customize", systemImage: "slider.horizontal.3")
                }
                .disabled(store.isLoadingPreferences || store.preferences == nil)
                .accessibilityIdentifier("discover.customizeButton")
            }
        }
        .navigationDestination(for: DiscoverShelfRoute.self) { route in
            DiscoverShelfGridView(
                shelf: route.shelf,
                store: store
            )
        }
        .navigationDestination(for: TitleRouteTarget.self) { target in
            TitleDetailView(
                user: user,
                server: server,
                mediaType: target.mediaType,
                imdbId: target.imdbId,
                previewTitle: target.title,
                previewPosterUrl: target.posterUrl,
                onSearchPerson: { personName in
                    store.searchForPerson(personName)
                }
            )
        }
        .sheet(isPresented: $showingCustomizeSheet) {
            CatalogCustomizeSheet(
                server: server,
                initialShelves: store.preferences?.shelves ?? []
            ) { updatedPreferences in
                Task {
                    await store.applyUpdatedPreferences(updatedPreferences)
                }
            }
        }
        .task {
            if let token = session.activeToken {
                store.updateToken(token)
            }
            await store.loadInitialIfNeeded()
        }
        .onChange(of: session.activeToken) { _, nextToken in
            if let nextToken {
                store.updateToken(nextToken)
            }
        }
    }

    // MARK: - Filter & Active Person Header

    private var typeFilterHeader: some View {
        Picker("Filter", selection: Binding(
            get: { store.typeFilter },
            set: { next in
                AppHaptics.selection()
                store.setTypeFilter(next)
            }
        )) {
            ForEach(CatalogSearchType.allCases, id: \.self) { filter in
                Text(filter.displayLabel).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        .accessibilityIdentifier("discover.typeFilter")
    }

    private func activePersonBanner(_ person: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "person.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.watchAccent)
            Text("Credits for \(person)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            Button {
                AppHaptics.selection()
                store.clearActivePersonAndSearch()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear person search")
            .accessibilityIdentifier("discover.clearPersonBanner")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.watchCard, in: Capsule())
        .overlay(Capsule().stroke(Color.watchAccent.opacity(0.35), lineWidth: 1))
        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        .accessibilityIdentifier("discover.personBanner")
    }

    // MARK: - Discover Shelves Mode

    @ViewBuilder
    private var discoverContent: some View {
        if store.isLoadingPreferences && store.preferences == nil {
            VStack(spacing: 16) {
                ForEach(0..<3, id: \.self) { _ in
                    shelfLoadingSkeleton
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        } else if let error = store.preferencesError, store.preferences == nil {
            EditorialCardContainer(title: "Unable to Load Discover") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Try Again") {
                        Task { await store.reloadDiscover(clearAvailabilityCache: false) }
                    }
                    .buttonStyle(.registry)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .accessibilityIdentifier("discover.errorCard")
        } else if store.enabledShelves.isEmpty {
            EditorialCardContainer(title: "No Shelves Enabled") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Enable one or more catalog shelves to browse movies and TV series here, or restore the default shelves.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            showingCustomizeSheet = true
                        } label: {
                            Label("Customize Shelves", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(.registry)
                        .disabled(store.isLoadingPreferences || store.preferences == nil || store.isResettingPreferences)

                        Button {
                            Task { await store.resetPreferencesToDefaults() }
                        } label: {
                            if store.isResettingPreferences {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Label("Restore Default Shelves", systemImage: "arrow.counterclockwise")
                            }
                        }
                        .buttonStyle(.registryOutline)
                        .disabled(store.isResettingPreferences)
                        .accessibilityIdentifier("discover.restoreDefaultsButton")
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .accessibilityIdentifier("discover.noShelvesCard")
        } else if store.visibleShelves.isEmpty {
            EditorialCardContainer(title: "No Matching Shelves") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("None of your enabled shelves match \"\(store.typeFilter.displayLabel)\". Switch to All or customize your shelves.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Show All Shelves") {
                        store.setTypeFilter(.all)
                    }
                    .buttonStyle(.registryOutline)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        } else {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(store.visibleShelves) { shelf in
                    shelfSection(for: shelf)
                }
            }
            .accessibilityIdentifier("discover.shelvesList")
        }
    }

    private func shelfSection(for shelf: UserCatalogShelf) -> some View {
        let state = store.shelfStates[shelf.id] ?? ShelfRuntimeState()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(store.shelfTitle(for: shelf))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(shelf.mediaType.pluralDisplayName)
                    .font(.caption2.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.watchAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.watchAccent.opacity(0.12), in: Capsule())

                Spacer()

                NavigationLink(value: DiscoverShelfRoute(shelf: shelf)) {
                    HStack(spacing: 3) {
                        Text("See all")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.watchAccent)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("discover.seeAll.\(shelf.id)")
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)

            switch state.status {
            case .idle, .loading:
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(0..<5, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.watchCard)
                                .frame(width: 126, height: 189)
                                .redacted(reason: .placeholder)
                        }
                    }
                    .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                }
            case .error(let message):
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button("Retry") {
                        Task { await store.retryShelf(shelf) }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.registryOutline)
                    .controlSize(.small)
                }
                .padding(12)
                .registrySurface()
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            case .loaded:
                if state.items.isEmpty {
                    Text("No titles returned for this shelf.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(state.items) { card in
                                NavigationLink(value: TitleRouteTarget(
                                    mediaType: card.mediaType,
                                    imdbId: card.imdbId,
                                    title: card.title,
                                    posterUrl: card.posterUrl
                                )) {
                                    DiscoverPosterCardView(
                                        card: card,
                                        inLibrary: store.isCardInLibrary(card),
                                        isRequested: liveStore.isImdbRequested(card.imdbId),
                                        width: 126
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("discover.card.\(card.imdbId)")
                            }

                            if state.hasMore {
                                loadMoreCard(for: shelf, state: state)
                            }
                        }
                        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("discover.shelf.\(shelf.id)")
    }

    private func loadMoreCard(for shelf: UserCatalogShelf, state: ShelfRuntimeState) -> some View {
        Button {
            Task { await store.loadMoreForShelf(shelf) }
        } label: {
            VStack(spacing: 8) {
                if state.isLoadingMore {
                    ProgressView()
                        .tint(Color.watchAccent)
                } else if let error = state.loadMoreError {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    Text("Failed")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text("Tap to Retry")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.watchAccent)
                } else {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.watchAccent)
                    Text("Load More")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
            }
            .padding(8)
            .frame(width: 112, height: 189)
            .background(Color.watchCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        state.loadMoreError != nil ? Color.orange.opacity(0.45) : Color.primary.opacity(0.08),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(state.isLoadingMore)
        .onAppear {
            if !state.isLoadingMore && state.loadMoreError == nil {
                Task { await store.loadMoreForShelf(shelf) }
            }
        }
        .accessibilityIdentifier(
            state.loadMoreError != nil ? "discover.loadMoreRetry.\(shelf.id)" : "discover.loadMore.\(shelf.id)"
        )
    }

    private var shelfLoadingSkeleton: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.watchCard)
                .frame(width: 150, height: 20)
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.watchCard)
                        .frame(width: 110, height: 165)
                }
            }
        }
    }

    // MARK: - Search Results Mode

    @ViewBuilder
    private var searchContent: some View {
        let columns = [
            GridItem(.adaptive(minimum: 110, maximum: 140), spacing: 12, alignment: .top),
        ]

        if store.isSearching && store.searchResults.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(Color.watchAccent)
                Text("Searching catalog…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .accessibilityIdentifier("discover.searchLoading")
        } else if let error = store.searchError {
            EditorialCardContainer(title: "Search Error") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Retry Search") {
                        Task { await store.submitSearchNow() }
                    }
                    .buttonStyle(.registry)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .accessibilityIdentifier("discover.searchError")
        } else if store.hasExecutedSearch && store.searchResults.isEmpty {
            let queryText = store.lastExecutedQuery.isEmpty ? store.trimmedSearchQuery : store.lastExecutedQuery
            EditorialCardContainer(title: "No Results") {
                Text("No \(store.typeFilter == .all ? "movies or series" : store.typeFilter.displayLabel.lowercased()) matched \"\(queryText)\".")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .accessibilityIdentifier("discover.searchEmpty")
        } else if !store.searchResults.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(store.searchResults.count) result\(store.searchResults.count == 1 ? "" : "s")")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if store.isSearching {
                        ProgressView()
                            .scaleEffect(0.75)
                    }
                    Spacer()
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)

                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(store.searchResults) { card in
                        NavigationLink(value: TitleRouteTarget(
                            mediaType: card.mediaType,
                            imdbId: card.imdbId,
                            title: card.title,
                            posterUrl: card.posterUrl
                        )) {
                            DiscoverPosterCardView(
                                card: card,
                                inLibrary: store.isCardInLibrary(card),
                                isRequested: liveStore.isImdbRequested(card.imdbId),
                                width: nil
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("discover.searchResult.\(card.imdbId)")
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            }
            .accessibilityIdentifier("discover.searchResultsGrid")
        } else {
            Text("Type at least 2 characters or press Search to query the catalog.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        }
    }
}

// MARK: - Expanded "See All" Shelf Grid View

struct DiscoverShelfGridView: View {
    @Environment(LiveSessionStore.self) private var liveStore

    let shelf: UserCatalogShelf
    let store: DiscoverStore

    private let columns = [
        GridItem(.adaptive(minimum: 110, maximum: 140), spacing: 12, alignment: .top),
    ]

    private var state: ShelfRuntimeState {
        store.shelfStates[shelf.id] ?? ShelfRuntimeState()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: EditorialLayoutMetrics.sectionSpacing) {
                HStack(spacing: 8) {
                    Text(shelf.mediaType.pluralDisplayName)
                        .font(.caption2.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.watchAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.watchAccent.opacity(0.12), in: Capsule())

                    if !state.items.isEmpty {
                        Text("Showing \(state.items.count) title\(state.items.count == 1 ? "" : "s")")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                }

                switch state.status {
                case .idle, .loading:
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(0..<9, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.watchCard)
                                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                                .redacted(reason: .placeholder)
                        }
                    }

                case .error(let message):
                    EditorialCardContainer(title: "Unable to Load Catalog") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(message)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Retry") {
                                Task { await store.retryShelf(shelf) }
                            }
                            .buttonStyle(.registry)
                        }
                    }

                case .loaded:
                    if state.items.isEmpty {
                        EditorialCardContainer(title: "No Titles Found") {
                            Text("No titles returned for this catalog right now.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(state.items) { card in
                                NavigationLink(value: TitleRouteTarget(
                                    mediaType: card.mediaType,
                                    imdbId: card.imdbId,
                                    title: card.title,
                                    posterUrl: card.posterUrl
                                )) {
                                    DiscoverPosterCardView(
                                        card: card,
                                        inLibrary: store.isCardInLibrary(card),
                                        isRequested: liveStore.isImdbRequested(card.imdbId),
                                        width: nil
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("discover.seeAll.card.\(card.imdbId)")
                            }
                        }

                        if let loadMoreError = state.loadMoreError {
                            HStack(spacing: 12) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text(loadMoreError)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                Spacer()
                                Button("Retry") {
                                    Task { await store.loadMoreForShelf(shelf) }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.registryOutline)
                                .controlSize(.small)
                            }
                            .padding(12)
                            .registrySurface()
                            .accessibilityIdentifier("discover.seeAll.loadMoreError")
                        }

                        if state.hasMore {
                            Button {
                                Task { await store.loadMoreForShelf(shelf) }
                            } label: {
                                HStack(spacing: 8) {
                                    if state.isLoadingMore {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                    Text(state.isLoadingMore ? "Loading more…" : "Load more titles")
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.registryOutline)
                            .disabled(state.isLoadingMore)
                            .accessibilityIdentifier("discover.seeAll.loadMoreButton")
                        }
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle(store.shelfTitle(for: shelf))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await store.retryShelf(shelf)
        }
        .task(id: shelf.id) {
            if state.status == .idle {
                await store.retryShelf(shelf)
            } else if state.status == .loaded && !state.items.isEmpty {
                store.enqueueAvailabilityHydration(for: state.items)
            }
        }
        .accessibilityIdentifier("discover.seeAll.view")
    }
}

// MARK: - Reusable Poster Card

struct DiscoverPosterCardView: View {
    let card: CatalogSearchCard
    let inLibrary: Bool
    let isRequested: Bool
    let width: CGFloat?

    init(
        card: CatalogSearchCard,
        inLibrary: Bool,
        isRequested: Bool = false,
        width: CGFloat?
    ) {
        self.card = card
        self.inLibrary = inLibrary
        self.isRequested = isRequested
        self.width = width
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                ArtworkImageView(
                    urlString: card.posterUrl,
                    mediaType: card.mediaType,
                    cornerRadius: 14
                )
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )

                if inLibrary {
                    Text("In Library")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.88), in: Capsule())
                        .padding(6)
                        .accessibilityIdentifier("discover.inLibraryBadge.\(card.imdbId)")
                } else if isRequested {
                    Text("Requested")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.watchOnAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.watchAccent.opacity(0.92), in: Capsule())
                        .padding(6)
                        .accessibilityIdentifier("discover.requestedBadge.\(card.imdbId)")
                }
            }

            Text(card.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 4) {
                if let year = card.year {
                    Text(year)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Text(card.mediaType == .movie ? "Movie" : "Series")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.watchAccent)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}
