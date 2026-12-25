import SwiftUI

struct DeclineRequestSheet: View {
    @Environment(\.dismiss) private var dismiss

    let request: RequestDTO
    let store: RequestsStore

    @State private var selectedItemIDs: Set<Int>
    @State private var reasonText: String = RequestUtils.declinePresets.first ?? ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    private var eligibleItems: [RequestItemDTO] {
        RequestUtils.declineEligibleItems(in: request)
    }

    private var trimmedReason: String {
        reasonText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        !isSubmitting && !selectedItemIDs.isEmpty && !trimmedReason.isEmpty
    }

    init(request: RequestDTO, store: RequestsStore) {
        self.request = request
        self.store = store
        let initialIDs = Set(RequestUtils.declineEligibleItems(in: request).map(\.id))
        _selectedItemIDs = State(initialValue: initialIDs)
    }

    var body: some View {
        VStack(spacing: 0) {
            EditorialSheetHeader(
                title: "Decline Request",
                confirmTitle: isSubmitting ? "Declining…" : "Decline",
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
            .accessibilityIdentifier("requests.declineSheet.header")

            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        errorBanner(errorMessage)
                    }

                    EditorialCardContainer(
                        title: "Items to Decline",
                        trailing: "\(selectedItemIDs.count)/\(eligibleItems.count) selected"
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
                        title: "Reason (Required)",
                        footer: "Shown directly to the requester."
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(RequestUtils.declinePresets, id: \.self) { preset in
                                        let isSelected = trimmedReason == preset
                                        Button {
                                            AppHaptics.selection()
                                            reasonText = preset
                                        } label: {
                                            Text(preset)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(isSelected ? Color.watchOnAccent : .primary)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(
                                                    isSelected ? Color.watchAccent : Color.watchPaper,
                                                    in: Capsule()
                                                )
                                                .overlay {
                                                    Capsule().strokeBorder(
                                                        isSelected ? Color.watchAccent : Color.primary.opacity(0.10),
                                                        lineWidth: 1
                                                    )
                                                }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            TextField("Reason shown to requester…", text: $reasonText, axis: .vertical)
                                .lineLimit(2...4)
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("requests.declineSheet.reasonField")
                        }
                    }

                    Button(role: .destructive) {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(isSubmitting ? "Declining…" : "Decline Selected")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registryDestructive)
                    .disabled(!canSubmit)
                    .accessibilityIdentifier("requests.declineSheet.submitButton")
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
        .accessibilityIdentifier("requests.declineSheet")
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
        .accessibilityIdentifier("requests.declineSheet.item.\(item.id)")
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
        .accessibilityIdentifier("requests.declineSheet.errorBanner")
    }

    private func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        errorMessage = nil
        let result = await store.declineRequest(
            request: request,
            itemIds: Array(selectedItemIDs),
            reason: trimmedReason
        )
        isSubmitting = false

        switch result {
        case .success:
            AppHaptics.success()
            dismiss()
        case .failure(let failure):
            AppHaptics.error()
            if let conflict = failure.conflictKind, conflict.requiresReload {
                dismiss()
            } else {
                errorMessage = failure.message
            }
        }
    }
}
