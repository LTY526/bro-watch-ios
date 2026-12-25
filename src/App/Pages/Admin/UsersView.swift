import SwiftUI

struct UsersView: View {
    @Environment(AuthSessionStore.self) private var session
    @Environment(LiveSessionStore.self) private var liveStore

    let user: AuthUser
    let server: ServerProfile

    @State private var users: [UserDTO] = []
    @State private var isLoading: Bool = false
    @State private var loadError: String?
    @State private var feedbackMessage: String?

    @State private var showingCreateSheet: Bool = false
    @State private var editingUser: UserDTO?
    @State private var creditsUser: UserDTO?
    @State private var deletingUser: UserDTO?
    @State private var isDeleting: Bool = false

    private var creditsEnabled: Bool {
        liveStore.creditsEnabled
    }

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if let feedbackMessage {
                    feedbackBanner(feedbackMessage)
                }

                if let loadError {
                    errorBanner(loadError)
                }

                if isLoading && users.isEmpty {
                    EditorialCardContainer(title: "Accounts") {
                        HStack {
                            Spacer()
                            ProgressView("Loading users…")
                                .tint(Color.watchAccent)
                            Spacer()
                        }
                        .padding(.vertical, 24)
                    }
                } else if users.isEmpty {
                    EditorialCardContainer(title: "Accounts") {
                        Text("No user accounts found.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .editorialInsetSubCard()
                    }
                } else {
                    EditorialCardContainer(
                        title: "Accounts",
                        trailing: "\(users.count) total",
                        footer: "Password resets and role changes immediately revoke the user's active sessions."
                    ) {
                        VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                            ForEach(users) { account in
                                userRow(account)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
        }
        .background(Color.watchPaper.ignoresSafeArea())
        .navigationTitle("Users")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    AppHaptics.selection()
                    showingCreateSheet = true
                } label: {
                    Label("Add User", systemImage: "plus")
                }
                .accessibilityIdentifier("admin.users.addButton")
            }
        }
        .refreshable {
            await loadUsers()
        }
        .task {
            await loadUsers()
        }
        .onChange(of: liveStore.creditsEnabled) { _, enabled in
            if !enabled {
                creditsUser = nil
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateUserSheet(server: server) { created in
                users.append(created)
                feedbackMessage = "Created user \"\(created.username)\"."
                AppHaptics.success()
            }
        }
        .sheet(item: $editingUser) { target in
            EditUserSheet(
                target: target,
                isSelf: target.id == user.id,
                isSoleAdmin: target.role == .admin && users.filter { $0.role == .admin }.count <= 1,
                server: server
            ) { updated in
                users = users.map { $0.id == updated.id ? updated : $0 }
                feedbackMessage = "Updated \"\(updated.username)\" and revoked active sessions."
                AppHaptics.success()
            }
        }
        .sheet(item: $creditsUser) { target in
            UserCreditsSheet(
                targetUser: target,
                server: server
            ) { updatedSummary in
                users = users.map { $0.id == target.id ? $0.withCredits(updatedSummary) : $0 }
            }
        }
        .confirmationDialog(
            "Delete User?",
            isPresented: Binding(
                get: { deletingUser != nil },
                set: { if !$0 { deletingUser = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = deletingUser {
                Button("Delete \(target.username)", role: .destructive) {
                    Task { await deleteUser(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                deletingUser = nil
            }
        } message: {
            if let target = deletingUser {
                Text("This permanently removes \"\(target.username)\" and revokes all active sessions.")
            }
        }
    }

    private func userRow(_ account: UserDTO) -> some View {
        let isSelf = account.id == user.id
        let canDelete = UserAdminUtils.canDeleteUser(account, currentUserID: user.id, allUsers: users)
        let disabledReason = UserAdminUtils.deleteDisabledReason(account, currentUserID: user.id, allUsers: users)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(String(account.username.prefix(1)).uppercased())
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.watchAccent)
                    .frame(width: 36, height: 36)
                    .background(Color.watchAccent.opacity(0.14), in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(account.username)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if isSelf {
                            Text("YOU")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.watchAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.watchAccent.opacity(0.14), in: Capsule())
                        }
                    }

                    HStack(spacing: 6) {
                        Text(account.role.displayName.uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(account.role == .admin ? Color.watchOnAccent : Color.primary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                account.role == .admin ? Color.watchAccent : Color.primary.opacity(0.08),
                                in: Capsule()
                            )

                        if creditsEnabled, let credits = account.credits {
                            creditBadge(for: account, credits: credits)
                        }
                    }

                    if account.createdAt > 0 {
                        Text("Created \(CreditUtils.formatLedgerTimestamp(epochMs: account.createdAt))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)
            }

            HStack(spacing: 8) {
                if creditsEnabled {
                    Button {
                        AppHaptics.selection()
                        creditsUser = account
                    } label: {
                        Label(
                            account.role == .admin ? "Ledger" : "Credits",
                            systemImage: account.role == .admin ? "clock.arrow.circlepath" : "sparkles"
                        )
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registryOutline)
                    .accessibilityIdentifier("admin.users.credits.\(account.id)")
                }

                Button {
                    AppHaptics.selection()
                    editingUser = account
                } label: {
                    Label("Edit", systemImage: "pencil")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .accessibilityIdentifier("admin.users.edit.\(account.id)")

                Button(role: .destructive) {
                    AppHaptics.warning()
                    deletingUser = account
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .foregroundStyle(canDelete ? Color.red : Color.secondary.opacity(0.45))
                        .background(Color.watchCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .disabled(!canDelete || isDeleting)
                .accessibilityLabel(disabledReason ?? "Delete \(account.username)")
                .accessibilityIdentifier("admin.users.delete.\(account.id)")
            }
        }
        .padding(12)
        .editorialInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.users.row.\(account.id)")
    }

    @ViewBuilder
    private func creditBadge(for account: UserDTO, credits: CreditSummaryDTO) -> some View {
        if account.role == .admin || credits.unlimited {
            Text("∞")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.watchAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.watchAccent.opacity(0.12), in: Capsule())
        } else {
            let balance = credits.balance ?? 0
            let daily = credits.dailyAllowance ?? credits.defaultDailyCredits
            HStack(spacing: 4) {
                Text("\(balance) / \(daily)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(balance == 0 ? Color.red : Color.secondary)

                if credits.dailyAllowanceOverride != nil {
                    Text("OVERRIDE")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.watchAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.watchAccent.opacity(0.12), in: Capsule())
                }
            }
        }
    }

    private func feedbackBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.watchAccent)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                feedbackMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .editorialInsetSubCard(highlighted: true)
        .accessibilityIdentifier("admin.users.feedbackBanner")
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .editorialInsetSubCard()
        .accessibilityIdentifier("admin.users.errorBanner")
    }

    // MARK: - API

    private func loadUsers() async {
        guard let token = session.activeToken else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await session.apiClient.fetchUsers(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id
            )
            users = response.users
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func deleteUser(_ target: UserDTO) async {
        guard let token = session.activeToken else { return }
        isDeleting = true
        defer {
            isDeleting = false
            deletingUser = nil
        }
        do {
            _ = try await session.apiClient.deleteUser(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: target.id
            )
            users.removeAll { $0.id == target.id }
            loadError = nil
            feedbackMessage = "Deleted user \"\(target.username)\"."
            AppHaptics.success()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

// MARK: - Create User Sheet

private struct CreateUserSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthSessionStore.self) private var session

    let server: ServerProfile
    let onCreated: (UserDTO) -> Void

    @State private var username: String = ""
    @State private var password: String = ""
    @State private var role: UserRole = .user
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    EditorialSheetHeader(
                        title: "Create User",
                        confirmTitle: isSaving ? "Creating…" : "Create",
                        confirmEnabled: !isSaving && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty,
                        onCancel: { dismiss() },
                        onConfirm: { Task { await submit() } }
                    )

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.users.create.error")
                    }

                    EditorialCardContainer(
                        title: "Account Details",
                        footer: "Usernames must be 2–64 characters (letters, numbers, ., -, _). Passwords require at least 8 characters."
                    ) {
                        VStack(spacing: 12) {
                            TextField("Username", text: $username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("admin.users.create.usernameField")

                            SecureField("Password (min 8 characters)", text: $password)
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("admin.users.create.passwordField")

                            Picker("Role", selection: $role) {
                                Text("User").tag(UserRole.user)
                                Text("Admin").tag(UserRole.admin)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("admin.users.create.rolePicker")
                        }
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        Text(isSaving ? "Creating…" : "Create User")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .disabled(isSaving)
                    .accessibilityIdentifier("admin.users.create.submitButton")
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func submit() async {
        errorMessage = nil
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if let err = UserAdminUtils.validateUsername(trimmedUsername) {
            errorMessage = err
            return
        }
        if let err = UserAdminUtils.validatePassword(password) {
            errorMessage = err
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        do {
            let response = try await session.apiClient.createUser(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                payload: CreateUserPayload(username: trimmedUsername, password: password, role: role)
            )
            onCreated(response.user)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Edit User Sheet

private struct EditUserSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthSessionStore.self) private var session

    let target: UserDTO
    let isSelf: Bool
    let isSoleAdmin: Bool
    let server: ServerProfile
    let onUpdated: (UserDTO) -> Void

    @State private var role: UserRole
    @State private var newPassword: String = ""
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?

    init(
        target: UserDTO,
        isSelf: Bool,
        isSoleAdmin: Bool,
        server: ServerProfile,
        onUpdated: @escaping (UserDTO) -> Void
    ) {
        self.target = target
        self.isSelf = isSelf
        self.isSoleAdmin = isSoleAdmin
        self.server = server
        self.onUpdated = onUpdated
        _role = State(initialValue: target.role)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    EditorialSheetHeader(
                        title: "Edit \(target.username)",
                        confirmTitle: isSaving ? "Saving…" : "Save",
                        confirmEnabled: !isSaving,
                        onCancel: { dismiss() },
                        onConfirm: { Task { await submit() } }
                    )

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .editorialInsetSubCard()
                            .accessibilityIdentifier("admin.users.edit.error")
                    }

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Active sessions will be revoked")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(
                                isSelf
                                    ? "Changing your own password or role revokes all your active sessions immediately and prompts you to sign in again."
                                    : "Changing this user's role or resetting their password signs them out immediately across all devices."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .editorialInsetSubCard()

                    EditorialCardContainer(
                        title: "Role & Password",
                        footer: isSoleAdmin
                            ? "You are the sole remaining admin and cannot demote yourself."
                            : "Leave password blank to keep the existing password."
                    ) {
                        VStack(spacing: 12) {
                            Picker("Role", selection: $role) {
                                Text("User").tag(UserRole.user)
                                Text("Admin").tag(UserRole.admin)
                            }
                            .pickerStyle(.segmented)
                            .disabled(isSoleAdmin)
                            .accessibilityIdentifier("admin.users.edit.rolePicker")

                            SecureField("New password (optional, min 8 chars)", text: $newPassword)
                                .padding(12)
                                .editorialInsetSubCard()
                                .accessibilityIdentifier("admin.users.edit.passwordField")
                        }
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        Text(isSaving ? "Saving…" : "Save Changes")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .disabled(isSaving)
                    .accessibilityIdentifier("admin.users.edit.submitButton")
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func submit() async {
        errorMessage = nil
        let nextRole: UserRole? = role != target.role ? role : nil
        var nextPassword: String?
        if !newPassword.isEmpty {
            if let err = UserAdminUtils.validatePassword(newPassword) {
                errorMessage = err
                return
            }
            nextPassword = newPassword
        }
        guard nextRole != nil || nextPassword != nil else {
            errorMessage = "Change the role or enter a new password to save."
            return
        }
        guard let token = session.activeToken else { return }

        isSaving = true
        defer { isSaving = false }

        if isSelf {
            session.beginSelfCredentialUpdate(for: server.id)
        }

        do {
            let response = try await session.apiClient.updateUser(
                baseURL: server.baseURL,
                token: token,
                serverID: server.id,
                id: target.id,
                payload: UpdateUserPayload(role: nextRole, password: nextPassword)
            )
            if isSelf {
                dismiss()
                session.completeSelfCredentialUpdate(for: server.id)
                return
            }
            onUpdated(response.user)
            dismiss()
        } catch {
            if isSelf {
                if let apiError = error as? APIError, apiError.isGenuineSessionExpired {
                    dismiss()
                    session.completeSelfCredentialUpdate(for: server.id)
                    return
                }
                session.cancelSelfCredentialUpdate(for: server.id)
            }
            errorMessage = error.localizedDescription
        }
    }
}
