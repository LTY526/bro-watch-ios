import SwiftUI

struct FulfillExternalSheet: View {
    @Environment(\.dismiss) private var dismiss

    let request: RequestDTO
    let store: RequestsStore

    @State private var selectedItemIDs: Set<Int>
    @State private var noteText: String = ""
    @State private var triggerJellyfinRefresh: Bool = true
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    private var eligibleItems: [RequestItemDTO] {
        RequestUtils.externalEligibleItems(in: request)
    }

    private var canSubmit: Bool {
        !isSubmitting && !selectedItemIDs.isEmpty
    }

    init(request: RequestDTO, store: RequestsStore) {
        self.request = request
        self.store = store
        let initialIDs = Set(RequestUtils.externalEligibleItems(in: request).map(\.id))
        _selectedItemIDs = State(initialValue: initialIDs)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        InlineStatusBanner(message: errorMessage, style: .error)
                            .accessibilityIdentifier("requests.externalSheet.errorBanner")
                    }

                    EditorialCardContainer(
                        title: "Items to Mark Fulfilled",
                        trailing: "\(selectedItemIDs.count)/\(eligibleItems.count) selected",
                        footer: "Select items already added to your library outside the built-in downloader."
                    ) {
                        VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                            if eligibleItems.count > 1 {
                                HStack {
                                    Button(selectedItemIDs.count == eligibleItems.count ? "Deselect All" : "Select All") {
                                        AppHaptics.selection()
                                        if selectedItemIDs.count == eligibleItems.count {
                                            selectedItemIDs.removeAll()
                                        } else {
                                            selectedItemIDs = Set(eligibleItems.map(\.id))
                                        }
                                    }
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.watchAccent)
                                    Spacer()
                                }
                                .padding(.horizontal, 4)
                            }

                            ForEach(eligibleItems) { item in
                                itemToggleRow(item)
                            }
                        }
                    }

                    EditorialCardContainer(
                        title: "Fulfillment Details",
                        footer: "Optional note is shown to the requester."
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Fulfillment Note (Optional)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("e.g. Added manually to Jellyfin", text: $noteText, axis: .vertical)
                                    .font(.subheadline)
                                    .lineLimit(2...4)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .editorialInsetSubCard()
                                    .accessibilityIdentifier("requests.externalSheet.noteField")
                            }

                            Toggle(isOn: $triggerJellyfinRefresh) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Trigger Jellyfin library refresh")
                                        .font(.subheadline.weight(.medium))
                                    Text("Scan libraries after marking items available.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(Color.watchAccent)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("requests.externalSheet.jellyfinToggle")
                        }
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Fulfill Externally")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        store.resetIdempotency()
                        store.clearIdempotencyConflictBanner()
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                EditorialStickyFooterBar {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Marking Fulfilled…")
                            } else {
                                Label("Mark Fulfilled", systemImage: "checkmark.seal.fill")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .controlSize(.large)
                    .disabled(!canSubmit)
                    .accessibilityIdentifier("requests.externalSheet.submitButton")
                }
            }
        }
        .tint(Color.watchAccent)
        .interactiveDismissDisabled(isSubmitting)
        .onDisappear {
            store.clearIdempotencyConflictBanner()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("requests.externalSheet")
    }

    private func itemToggleRow(_ item: RequestItemDTO) -> some View {
        let isSelected = selectedItemIDs.contains(item.id)
        return Button {
            AppHaptics.selection()
            if isSelected {
                selectedItemIDs.remove(item.id)
            } else {
                selectedItemIDs.insert(item.id)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.watchAccent : .secondary)

                Text(WatchFormatting.episodeCode(season: item.season, episode: item.episode))
                    .font(.caption.weight(.bold).monospaced())
                    .foregroundStyle(.secondary)

                Text(item.episodeTitle ?? request.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                RequestItemStatusPill(
                    status: item.status,
                    progress: item.progress,
                    fulfillmentMethod: item.fulfillmentMethod,
                    isAdmin: true
                )
            }
            .padding(12)
            .editorialInsetSubCard(highlighted: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("requests.externalSheet.item.\(item.id)")
    }

    private func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        errorMessage = nil
        let result = await store.fulfillExternal(
            request: request,
            itemIds: Array(selectedItemIDs),
            note: noteText,
            triggerJellyfinRefresh: triggerJellyfinRefresh
        )
        isSubmitting = false

        switch result {
        case .success:
            AppHaptics.success()
            dismiss()
        case .failure(let failure):
            AppHaptics.error()
            if let conflict = failure.conflictKind, conflict.requiresReload {
                // Detail was already reloaded with a prominent conflict banner; dismiss to show updated state.
                dismiss()
            } else {
                errorMessage = failure.message
            }
        }
    }
}
