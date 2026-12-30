import SwiftUI

struct AccountView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(AppearanceStore.self) private var appearance
    @Environment(LiveSessionStore.self) private var liveStore
    @Environment(\.broTheme) private var theme

    let user: AuthUser
    let server: ServerProfile
    let isRootTab: Bool

    init(user: AuthUser, server: ServerProfile, isRootTab: Bool = false) {
        self.user = user
        self.server = server
        self.isRootTab = isRootTab
    }

    @State private var targets: [NotificationTargetDTO] = []
    @State private var maxPerChannel: Int = NotificationUtils.defaultMaxPerChannel
    @State private var isLoadingTargets: Bool = false
    @State private var targetsLoadGeneration: Int = 0
    @State private var hasAttemptedTargetsLoad: Bool = false
    @State private var targetError: String?
    @State private var busyTargetIDs: Set<Int> = []

    @State private var showingAddTargetSheet: Bool = false
    @State private var editingTarget: NotificationTargetDTO?
    @State private var deletingTarget: NotificationTargetDTO?

    private var isAdmin: Bool { user.role == .admin }
    private var isEmailDisabled: Bool { !liveStore.emailEnabled }
    private var canAddMoreTargets: Bool { targets.count < maxPerChannel }

    var body: some View {
        ScrollView {
            VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                sessionCard
                emailTargetsCard
                appearanceCard
                actionsCard
                versionFooter
            }
            .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
            .padding(.top, BroLayoutMetrics.sectionSpacing)
            .padding(
                .bottom,
                isRootTab
                    ? BroLayoutMetrics.tabBarScrollClearance
                    : BroLayoutMetrics.sectionSpacing
            )
        }
        .background(BroColor.paper.ignoresSafeArea())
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
        .onChange(of: liveStore.emailEnabled) { _, enabled in
            if !enabled {
                showingAddTargetSheet = false
                editingTarget = nil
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
        .alert(
            "Delete Email Address?",
            isPresented: Binding(
                get: { deletingTarget != nil },
                set: { if !$0 { deletingTarget = nil } }
            ),
            presenting: deletingTarget
        ) { target in
            Button("Delete", role: .destructive) {
                deletingTarget = nil
                Task { await deleteTarget(target.id) }
            }
            Button("Cancel", role: .cancel) {
                deletingTarget = nil
            }
        } message: { target in
            Text("Remove \(target.target) from your saved notification addresses?")
        }
    }

    // MARK: - Sections

    private var sessionCard: some View {
        BroHeroBanner(
            systemImage: isAdmin ? "shield.lefthalf.filled" : "person.crop.circle.fill",
            title: user.username,
            subtitle: "\(server.name) · \(server.baseURL)",
            subtitleLineLimit: 1
        ) {
            Text(user.role.displayName)
                .font(.caption2.weight(.bold))
                .foregroundStyle(BroColor.heroSurface)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(BroColor.heroHighlight, in: Capsule())
            liveStatusPill
        }
        .accessibilityIdentifier("shell.sessionHero")
    }

    private var liveStatusPill: some View {
        let dotColor: Color = switch liveStore.connectionState {
        case .connected: BroColor.statusPositive
        case .connecting, .reconnecting: BroColor.statusWarning
        case .paused: BroColor.statusWarning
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
        BroCardContainer(
            title: "Email Notifications",
            trailing: "\(targets.count) / \(maxPerChannel)",
            trailingColor: canAddMoreTargets ? BroColor.accent : theme.negative,
            footer: isAdmin
                ? "Saved email addresses for request updates and optional admin alerts."
                : "Saved email addresses you can select when submitting media requests."
        ) {
            VStack(spacing: BroLayoutMetrics.insetRowSpacing) {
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
                        .foregroundStyle(BroColor.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingTargets)
                    .accessibilityIdentifier("account.refreshTargetsButton")
                }

                if isEmailDisabled {
                    BroInlineStatusBanner(
                        title: "Email Notifications Disabled",
                        message: "Outbound email notifications are disabled by your server administrator. Existing addresses are read-only and can still be deleted.",
                        style: .warning
                    )
                    .accessibilityIdentifier("account.emailDisabledBanner")
                }

                if let targetError {
                    BroInlineStatusBanner(
                        message: targetError,
                        style: .warning,
                        actionTitle: "Retry",
                        actionAccessibilityIdentifier: "account.targetsRetryButton",
                        actionDisabled: isLoadingTargets
                    ) {
                        AppHaptics.selection()
                        Task { await loadTargets() }
                    }
                    .accessibilityIdentifier("account.targetsErrorBanner")
                }

                if isLoadingTargets && targets.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView()
                            .tint(BroColor.accent)
                        Spacer()
                    }
                    .padding(.vertical, 12)
                } else if targets.isEmpty {
                    Text("No email addresses saved yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .broInsetSubCard()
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
                        isEmailDisabled
                            ? "Email Notifications Disabled"
                            : (canAddMoreTargets ? "Add Email Address" : "Maximum \(maxPerChannel) Saved"),
                        systemImage: isEmailDisabled ? "envelope.badge.shield.half.filled" : "plus.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .controlSize(.large)
                .disabled(isEmailDisabled || !canAddMoreTargets)
                .accessibilityIdentifier("account.addTargetButton")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.emailTargetsCard")
    }

    private func targetRow(_ target: NotificationTargetDTO) -> some View {
        let isBusy = busyTargetIDs.contains(target.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 4) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(target.target)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let label = target.label, !label.isEmpty {
                        Text(label)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(BroColor.accent)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    AppHaptics.selection()
                    editingTarget = target
                } label: {
                    Image(systemName: "pencil")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .opacity(isEmailDisabled ? 0.35 : 1.0)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBusy || isEmailDisabled)
                .accessibilityLabel("Edit label for \(target.target)")
                .accessibilityIdentifier("account.target.edit.\(target.id)")

                Button(role: .destructive) {
                    AppHaptics.warning()
                    deletingTarget = target
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BroColor.statusNegative)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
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
                    guard !isEmailDisabled else { return }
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
            .tint(BroColor.accent)
            .disabled(isBusy || isEmailDisabled)
            .accessibilityIdentifier("account.target.default.\(target.id)")

            if isAdmin {
                Toggle(isOn: Binding(
                    get: { target.receiveAdminAlerts },
                    set: { newValue in
                        guard !isEmailDisabled else { return }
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
                .tint(BroColor.accent)
                .disabled(isBusy || isEmailDisabled)
                .accessibilityIdentifier("account.target.adminAlerts.\(target.id)")
            }
        }
        .padding(12)
        .broInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.target.\(target.id)")
    }

    private var appearanceCard: some View {
        BroCardContainer(
            title: "Appearance",
            trailing: "\(appearance.preset.displayName) · \(appearance.mode.displayName)",
            footer: "Customize System, Light, or Dark mode and choose from 6 color themes."
        ) {
            NavigationLink {
                AppearanceView()
            } label: {
                HStack(spacing: BroSpacing.md) {
                    BroIconBadge(
                        systemName: "paintpalette.fill",
                        active: false,
                        size: 36,
                        iconFont: .subheadline.weight(.semibold),
                        idleBackground: BroColor.card
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Theme & Mode")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(appearance.preset.displayName) · \(appearance.mode.displayName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: BroSpacing.sm)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(appearance.heroSurfaceColor)
                            .frame(width: 14, height: 14)
                        Circle()
                            .fill(appearance.accentColor)
                            .frame(width: 14, height: 14)
                    }
                    .accessibilityHidden(true)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(BroSpacing.md)
                .broInsetSubCard()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("account.appearanceLink")
        }
    }

    private var actionsCard: some View {
        BroCardContainer(title: "Server & Session") {
            VStack(spacing: 10) {
                Button {
                    AppHaptics.selection()
                    session.changeServer()
                } label: {
                    Text("Switch Server")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.broOutline)
                .controlSize(.large)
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
                .buttonStyle(.broDestructive)
                .controlSize(.large)
                .disabled(session.isWorking)
                .accessibilityIdentifier("shell.signOutButton")
            }
        }
    }

    private var versionFooter: some View {
        Text(AppVersionInfo.formattedFooter())
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .multilineTextAlignment(.center)
            .padding(.top, 4)
            .accessibilityIdentifier("account.versionFooter")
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
            liveStore.applyEmailEnabled(response.emailEnabled)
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

    private var canSave: Bool {
        !isSaving && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        BroInlineStatusBanner(message: errorMessage, style: .error)
                            .accessibilityIdentifier("account.newTarget.error")
                    }

                    BroCardContainer(title: "Destination") {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Email Address")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("you@example.com", text: $email)
                                    .textInputAutocapitalization(.never)
                                    .keyboardType(.emailAddress)
                                    .textContentType(.emailAddress)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .broInsetSubCard()
                                    .accessibilityIdentifier("account.newTarget.emailField")
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Label (Optional)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("e.g. Personal", text: $label)
                                    .padding(12)
                                    .broInsetSubCard()
                                    .accessibilityIdentifier("account.newTarget.labelField")
                            }

                            VStack(spacing: 10) {
                                Toggle("Default for new requests", isOn: $isDefault)
                                    .font(.subheadline.weight(.medium))
                                    .tint(BroColor.accent)

                                if isAdmin {
                                    Divider()
                                    Toggle("Receive admin alerts", isOn: $receiveAdminAlerts)
                                        .font(.subheadline.weight(.medium))
                                        .tint(BroColor.accent)
                                        .accessibilityIdentifier("account.newTarget.adminAlertsToggle")
                                }
                            }
                            .padding(12)
                            .broInsetSubCard()
                        }
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Add Email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") {
                        Task { await save() }
                    }
                    .broConfirmToolbarStyle(enabled: canSave)
                    .disabled(!canSave)
                    .accessibilityIdentifier("account.newTarget.saveButton")
                }
            }
        }
        .tint(BroColor.accent)
        .interactiveDismissDisabled(isSaving)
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

    private var hasLabelChanged: Bool {
        let trimmedCurrent = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedOriginal = (target.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedCurrent != trimmedOriginal
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: BroLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        BroInlineStatusBanner(message: errorMessage, style: .error)
                    }

                    BroCardContainer(title: target.target) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Label (Optional)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("Label (optional)", text: $label)
                                    .padding(12)
                                    .broInsetSubCard()
                                    .accessibilityIdentifier("account.editTarget.labelField")
                            }

                            if target.label != nil {
                                Button(role: .destructive) {
                                    Task { await clearLabel() }
                                } label: {
                                    Text("Clear Label")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.broOutline)
                                .controlSize(.large)
                                .disabled(isSaving)
                                .accessibilityIdentifier("account.editTarget.clearButton")
                            }
                        }
                    }
                }
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, BroLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper.ignoresSafeArea())
            .navigationTitle("Edit Label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") {
                        Task { await saveLabel() }
                    }
                    .broConfirmToolbarStyle(enabled: !isSaving && hasLabelChanged)
                    .disabled(isSaving || !hasLabelChanged)
                }
            }
        }
        .tint(BroColor.accent)
        .interactiveDismissDisabled(isSaving)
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
