import SwiftUI

struct AccountView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(AppearanceStore.self) private var appearance
    @Environment(LiveSessionStore.self) private var liveStore
    @Environment(\.registryTheme) private var theme

    let user: AuthUser
    let server: ServerProfile

    @State private var targets: [NotificationTargetDTO] = []
    @State private var maxPerChannel: Int = NotificationUtils.defaultMaxPerChannel
    @State private var isLoadingTargets: Bool = false
    @State private var targetsLoadGeneration: Int = 0
    @State private var hasAttemptedTargetsLoad: Bool = false
    @State private var targetError: String?
    @State private var busyTargetIDs: Set<Int> = []

    @State private var showingAddTargetSheet: Bool = false
    @State private var editingTarget: NotificationTargetDTO?

    private var isAdmin: Bool { user.role == .admin }
    private var canAddMoreTargets: Bool { targets.count < maxPerChannel }

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                sessionCard
                emailTargetsCard
                appearanceCard
                actionsCard
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .refreshable {
            await loadTargets()
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await loadTargets()
        }
        .onAppear {
            if hasAttemptedTargetsLoad, (targets.isEmpty || targetError != nil), !isLoadingTargets {
                Task { await loadTargets() }
            }
        }
        .sheet(isPresented: $showingAddTargetSheet) {
            AddNotificationTargetSheet(
                isAdmin: isAdmin,
                existingTargets: targets,
                maxPerChannel: maxPerChannel
            ) { payload in
                try await createTarget(payload)
            }
        }
        .sheet(item: $editingTarget) { target in
            EditNotificationTargetLabelSheet(target: target) { labelPatch in
                try await updateTarget(
                    id: target.id,
                    payload: .make(label: labelPatch, isAdmin: isAdmin)
                )
            }
        }
    }

    // MARK: - Sections

    private var sessionCard: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: isAdmin ? "shield.lefthalf.filled" : "person.crop.circle.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchHeroHighlight)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(user.username)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(user.role.displayName)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.watchHeroSurface)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.watchHeroHighlight, in: Capsule())
                    liveStatusPill
                }
                Text("\(server.name) · \(server.baseURL)")
                    .font(.caption)
                    .foregroundStyle(Color.watchHeroHighlight.opacity(0.92))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.watchHeroSurface, in: shape)
        .overlay {
            shape.stroke(Color.watchHeroHighlight.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shell.sessionHero")
    }

    private var liveStatusPill: some View {
        let dotColor: Color = switch liveStore.connectionState {
        case .connected: .green
        case .connecting, .reconnecting: .orange
        case .paused: .yellow
        case .disconnected: .secondary
        }
        return HStack(spacing: 4) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(liveStore.connectionState.statusLabel)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.white.opacity(0.12), in: Capsule())
    }

    private var emailTargetsCard: some View {
        EditorialCardContainer(
            title: "Email Notifications",
            trailing: "\(targets.count) / \(maxPerChannel)",
            trailingColor: canAddMoreTargets ? Color.watchAccent : theme.negative,
            footer: isAdmin
                ? "Saved email addresses for request updates and optional admin alerts."
                : "Saved email addresses you can select when submitting media requests."
        ) {
            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                HStack {
                    Text("Saved addresses")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        Task { await loadTargets() }
                    } label: {
                        HStack(spacing: 4) {
                            if isLoadingTargets {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption2.weight(.semibold))
                            }
                            Text(isLoadingTargets ? "Refreshing…" : "Refresh")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Color.watchAccent)
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingTargets)
                    .accessibilityIdentifier("account.refreshTargetsButton")
                }

                if let targetError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(targetError)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Retry") {
                            AppHaptics.selection()
                            Task { await loadTargets() }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.watchAccent)
                        .disabled(isLoadingTargets)
                        .accessibilityIdentifier("account.targetsRetryButton")
                    }
                    .padding(10)
                    .editorialInsetSubCard()
                    .accessibilityIdentifier("account.targetsErrorBanner")
                }

                if isLoadingTargets && targets.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView()
                            .tint(Color.watchAccent)
                        Spacer()
                    }
                    .padding(.vertical, 12)
                } else if targets.isEmpty {
                    Text("No email addresses saved yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .editorialInsetSubCard()
                        .accessibilityIdentifier("account.targetsEmptyState")
                } else {
                    ForEach(targets) { target in
                        targetRow(target)
                    }
                }

                Button {
                    AppHaptics.selection()
                    targetError = nil
                    showingAddTargetSheet = true
                } label: {
                    Label(
                        canAddMoreTargets ? "Add Email Address" : "Maximum \(maxPerChannel) Saved",
                        systemImage: "plus.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .disabled(!canAddMoreTargets)
                .accessibilityIdentifier("account.addTargetButton")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.emailTargetsCard")
    }

    private func targetRow(_ target: NotificationTargetDTO) -> some View {
        let isBusy = busyTargetIDs.contains(target.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(target.target)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let label = target.label, !label.isEmpty {
                        Text(label)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.watchAccent)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    editingTarget = target
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .accessibilityLabel("Edit label for \(target.target)")
                .accessibilityIdentifier("account.target.edit.\(target.id)")

                Button(role: .destructive) {
                    Task { await deleteTarget(target.id) }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .accessibilityLabel("Delete \(target.target)")
                .accessibilityIdentifier("account.target.delete.\(target.id)")
            }

            Divider()

            Toggle(isOn: Binding(
                get: { target.isDefault },
                set: { newValue in
                    Task {
                        try? await updateTarget(
                            id: target.id,
                            payload: .make(isDefault: newValue, isAdmin: isAdmin)
                        )
                    }
                }
            )) {
                Text("Default for new requests")
                    .font(.caption.weight(.medium))
            }
            .tint(Color.watchAccent)
            .disabled(isBusy)
            .accessibilityIdentifier("account.target.default.\(target.id)")

            if isAdmin {
                Toggle(isOn: Binding(
                    get: { target.receiveAdminAlerts },
                    set: { newValue in
                        Task {
                            try? await updateTarget(
                                id: target.id,
                                payload: .make(receiveAdminAlerts: newValue, isAdmin: true)
                            )
                        }
                    }
                )) {
                    Text("Receive admin alerts")
                        .font(.caption.weight(.medium))
                }
                .tint(Color.watchAccent)
                .disabled(isBusy)
                .accessibilityIdentifier("account.target.adminAlerts.\(target.id)")
            }
        }
        .padding(12)
        .editorialInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.target.\(target.id)")
    }

    private var appearanceCard: some View {
        EditorialCardContainer(
            title: "Appearance",
            trailing: appearance.mode.displayName,
            footer: "Switches between System, Light, and Dark palettes."
        ) {
            HStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                ForEach(AppearanceMode.allCases) { mode in
                    let isSelected = appearance.mode == mode
                    Button {
                        AppHaptics.selection()
                        appearance.mode = mode
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: mode.systemImage)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isSelected ? Color.watchAccent : Color.secondary)
                            Text(mode.displayName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .editorialInsetSubCard(highlighted: isSelected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("shell.appearance.\(mode.rawValue)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var actionsCard: some View {
        EditorialCardContainer(title: "Server & Session") {
            VStack(spacing: 10) {
                Button {
                    AppHaptics.selection()
                    session.changeServer()
                } label: {
                    Text("Switch Server")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .disabled(session.isWorking)
                .accessibilityIdentifier("shell.switchServerButton")

                Button(role: .destructive) {
                    AppHaptics.warning()
                    Task {
                        await session.signOut()
                    }
                } label: {
                    Text(session.isWorking ? "Signing Out…" : "Sign Out")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryDestructive)
                .disabled(session.isWorking)
                .accessibilityIdentifier("shell.signOutButton")
            }
        }
    }

    // MARK: - API Operations

    private func loadTargets() async {
        guard let token = session.activeToken else { return }
        targetsLoadGeneration += 1
        let gen = targetsLoadGeneration
        isLoadingTargets = true
        defer {
            if gen == targetsLoadGeneration {
                isLoadingTargets = false
                hasAttemptedTargetsLoad = true
            }
        }

        do {
            let response = try await session.apiClient.fetchNotificationTargets(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                channel: "email"
            )
            guard gen == targetsLoadGeneration else { return }
            targets = response.targets
            maxPerChannel = max(1, response.maxPerChannel)
            targetError = nil
        } catch {
            guard gen == targetsLoadGeneration else { return }
            targetError = error.localizedDescription
        }
    }

    private func createTarget(_ payload: CreateNotificationTargetPayload) async throws {
        guard let token = session.activeToken else { return }
        let response = try await session.apiClient.createNotificationTarget(
            baseURL: server.baseURL,
            token: token,
            serverID: server.id,
            payload: payload
        )
        targets.append(response.target)
        targetError = nil
        AppHaptics.success()
    }

    private func updateTarget(id: Int, payload: UpdateNotificationTargetPayload) async throws {
        guard let token = session.activeToken else { return }
        busyTargetIDs.insert(id)
        defer { busyTargetIDs.remove(id) }

        do {
            let response = try await session.apiClient.updateNotificationTarget(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: id,
                payload: payload
            )
            targets = targets.map { $0.id == id ? response.target : $0 }
            targetError = nil
            AppHaptics.selection()
        } catch {
            targetError = error.localizedDescription
            throw error
        }
    }

    private func deleteTarget(_ id: Int) async {
        guard let token = session.activeToken else { return }
        busyTargetIDs.insert(id)
        defer { busyTargetIDs.remove(id) }

        do {
            _ = try await session.apiClient.deleteNotificationTarget(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: id
            )
            targets.removeAll { $0.id == id }
            targetError = nil
            AppHaptics.selection()
        } catch {
            targetError = error.localizedDescription
        }
    }
}

// MARK: - Add & Edit Target Sheets

private struct AddNotificationTargetSheet: View {
    @Environment(\.dismiss) private var dismiss

    let isAdmin: Bool
    let existingTargets: [NotificationTargetDTO]
    let maxPerChannel: Int
    let onSubmit: (CreateNotificationTargetPayload) async throws -> Void

    @State private var email: String = ""
    @State private var label: String = ""
    @State private var isDefault: Bool = true
    @State private var receiveAdminAlerts: Bool = false
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    EditorialSheetHeader(
                        title: "Add Email",
                        confirmTitle: isSaving ? "Saving…" : "Save",
                        confirmEnabled: !isSaving && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        onCancel: { dismiss() },
                        onConfirm: { Task { await save() } }
                    )

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("account.newTarget.error")
                    }

                    EditorialCardContainer(title: "Destination") {
                        VStack(spacing: 12) {
                            TextField("you@example.com", text: $email)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.emailAddress)
                                .autocorrectionDisabled()
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("account.newTarget.emailField")

                            TextField("Optional label (e.g. Personal)", text: $label)
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("account.newTarget.labelField")

                            Toggle("Default for new requests", isOn: $isDefault)
                                .tint(Color.watchAccent)
                                .padding(.horizontal, 4)

                            if isAdmin {
                                Toggle("Receive admin alerts", isOn: $receiveAdminAlerts)
                                    .tint(Color.watchAccent)
                                    .padding(.horizontal, 4)
                                    .accessibilityIdentifier("account.newTarget.adminAlertsToggle")
                            }
                        }
                    }

                    Button {
                        Task { await save() }
                    } label: {
                        Text(isSaving ? "Saving…" : "Save Email Address")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .disabled(isSaving || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("account.newTarget.saveButton")
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
        }
    }

    private func save() async {
        errorMessage = nil
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedLabel.count > NotificationUtils.maxLabelLength {
            errorMessage = "Label must be at most \(NotificationUtils.maxLabelLength) characters."
            return
        }

        switch NotificationUtils.validateEmailTargetInput(
            email,
            existingTargets: existingTargets,
            maxPerChannel: maxPerChannel
        ) {
        case .failure(let validationError):
            errorMessage = validationError.localizedDescription
            return
        case .success(let normalizedEmail):
            isSaving = true
            defer { isSaving = false }
            let payload = CreateNotificationTargetPayload.email(
                target: normalizedEmail,
                label: trimmedLabel.isEmpty ? nil : trimmedLabel,
                isDefault: isDefault,
                receiveAdminAlerts: isAdmin ? receiveAdminAlerts : nil,
                isAdmin: isAdmin
            )
            do {
                try await onSubmit(payload)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct EditNotificationTargetLabelSheet: View {
    @Environment(\.dismiss) private var dismiss

    let target: NotificationTargetDTO
    let onSave: (NullablePatch<String>) async throws -> Void

    @State private var label: String
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?

    init(
        target: NotificationTargetDTO,
        onSave: @escaping (NullablePatch<String>) async throws -> Void
    ) {
        self.target = target
        self.onSave = onSave
        _label = State(initialValue: target.label ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    EditorialSheetHeader(
                        title: "Edit Label",
                        confirmTitle: isSaving ? "Saving…" : "Save",
                        confirmEnabled: !isSaving,
                        onCancel: { dismiss() },
                        onConfirm: { Task { await saveLabel() } }
                    )

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .editorialInsetSubCard()
                    }

                    EditorialCardContainer(title: target.target) {
                        VStack(spacing: 12) {
                            TextField("Label (optional)", text: $label)
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("account.editTarget.labelField")

                            if target.label != nil {
                                Button(role: .destructive) {
                                    Task { await clearLabel() }
                                } label: {
                                    Text("Clear Label")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.registryOutline)
                                .disabled(isSaving)
                                .accessibilityIdentifier("account.editTarget.clearButton")
                            }
                        }
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
        }
    }

    private func saveLabel() async {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > NotificationUtils.maxLabelLength {
            errorMessage = "Label must be at most \(NotificationUtils.maxLabelLength) characters."
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(trimmed.isEmpty ? .clear : .value(trimmed))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearLabel() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(.clear)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
