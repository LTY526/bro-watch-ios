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
        VStack(spacing: 0) {
            EditorialSheetHeader(
                title: "Fulfill Externally",
                confirmTitle: isSubmitting ? "Saving…" : "Mark Fulfilled",
                confirmEnabled: canSubmit,
                onCancel: {
                    store.resetIdempotency()
                    store.clearIdempotencyConflictBanner()
                    dismiss()
                },
                onConfirm: {
                    Task { await submit() }
                }
            )
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .accessibilityIdentifier("requests.externalSheet.header")

            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        errorBanner(errorMessage)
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
                        VStack(spacing: 12) {
                            TextField("e.g. Added manually to Jellyfin", text: $noteText, axis: .vertical)
                                .lineLimit(2...4)
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("requests.externalSheet.noteField")

                            Toggle(isOn: $triggerJellyfinRefresh) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Trigger Jellyfin library refresh")
                                        .font(.subheadline.weight(.semibold))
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

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(isSubmitting ? "Marking Fulfilled…" : "Mark Fulfilled")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .disabled(!canSubmit)
                    .accessibilityIdentifier("requests.externalSheet.submitButton")
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.bottom, 28)
            }
        }
        .background(Color.watchPaper.ignoresSafeArea())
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

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .editorialInsetSubCard()
        .accessibilityIdentifier("requests.externalSheet.errorBanner")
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
