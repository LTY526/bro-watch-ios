import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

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
    @State private var emailsUser: UserDTO?
    @State private var deletingUser: UserDTO?
    @State private var isDeleting: Bool = false

    private var creditsEnabled: Bool {
        liveStore.creditsEnabled
    }

    var body: some View {
        ScrollView {
            VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                if let feedbackMessage {
                    InlineStatusBanner(
                        message: feedbackMessage,
                        style: .success,
                        onDismiss: { self.feedbackMessage = nil }
                    )
                    .accessibilityIdentifier("admin.users.feedbackBanner")
                }

                if let loadError {
                    InlineStatusBanner(message: loadError, style: .error)
                        .accessibilityIdentifier("admin.users.errorBanner")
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
                    EditorialEmptyStateCard(
                        systemImage: "person.2.fill",
                        title: "No User Accounts",
                        subtitle: "Tap the + button in the toolbar to create a user account."
                    )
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
        .navigationBarTitleDisplayMode(.inline)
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
        .sheet(item: $emailsUser) { target in
            UserEmailsSheet(
                account: target,
                emailEnabled: liveStore.emailEnabled
            )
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
                            StatusPillBadge("YOU", tint: Color.watchAccent)
                        }
                    }

                    HStack(spacing: 6) {
                        StatusPillBadge(
                            account.role.displayName.uppercased(),
                            tint: account.role == .admin ? Color.watchAccent : .secondary,
                            filled: account.role == .admin,
                            filledForeground: Color.watchOnAccent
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

            userEmailsRow(account)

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
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registryOutline)
                    .controlSize(.small)
                    .accessibilityIdentifier("admin.users.credits.\(account.id)")
                }

                Button {
                    AppHaptics.selection()
                    editingUser = account
                } label: {
                    Label("Edit", systemImage: "pencil")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.registryOutline)
                .controlSize(.small)
                .accessibilityIdentifier("admin.users.edit.\(account.id)")

                Button(role: .destructive) {
                    AppHaptics.warning()
                    deletingUser = account
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.registryOutline)
                .controlSize(.small)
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
    private func userEmailsRow(_ account: UserDTO) -> some View {
        let emailSummary = UserAdminUtils.summarizeEmails(for: account)
        if let primaryEmail = emailSummary.primaryEmail {
            Button {
                AppHaptics.selection()
                emailsUser = account
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "envelope.fill")
                        .font(.caption)
                        .foregroundStyle(Color.watchAccent)

                    Text(primaryEmail)
                        .font(.caption.monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if emailSummary.extraCount > 0 {
                        StatusPillBadge("+\(emailSummary.extraCount)", tint: Color.watchAccent)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color.watchPaper.opacity(0.6),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                emailSummary.extraCount > 0
                    ? "\(primaryEmail) and \(emailSummary.extraCount) more registered emails"
                    : "Registered email \(primaryEmail)"
            )
            .accessibilityIdentifier("admin.users.emails.\(account.id)")
        } else {
            HStack(spacing: 6) {
                Image(systemName: "envelope")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text("No registered emails")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .accessibilityIdentifier("admin.users.emails.\(account.id)")
        }
    }

    @ViewBuilder
    private func creditBadge(for account: UserDTO, credits: CreditSummaryDTO) -> some View {
        if account.role == .admin || credits.unlimited {
            StatusPillBadge("∞", tint: Color.watchAccent)
        } else {
            let balance = credits.balance ?? 0
            let daily = credits.dailyAllowance ?? credits.defaultDailyCredits
            HStack(spacing: 4) {
                Text("\(balance) / \(daily)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(balance == 0 ? Color.red : Color.secondary)

                if credits.dailyAllowanceOverride != nil {
                    StatusPillBadge("OVERRIDE", tint: Color.watchAccent)
                }
            }
        }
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
            if let currentEmails = emailsUser {
                emailsUser = response.users.first { $0.id == currentEmails.id }
            }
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

    private var canCreate: Bool {
        !isSaving && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        InlineStatusBanner(message: errorMessage, style: .error)
                            .accessibilityIdentifier("admin.users.create.error")
                    }

                    EditorialCardContainer(
                        title: "Account Details",
                        footer: "Usernames must be 2–64 characters (letters, numbers, ., -, _). Passwords require at least 8 characters."
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Username")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("Username", text: $username)
                                    .font(.subheadline)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .editorialInsetSubCard()
                                    .accessibilityIdentifier("admin.users.create.usernameField")
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Password")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                SecureField("Password (min 8 characters)", text: $password)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .editorialInsetSubCard()
                                    .accessibilityIdentifier("admin.users.create.passwordField")
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Role")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Picker("Role", selection: $role) {
                                    Text("User").tag(UserRole.user)
                                    Text("Admin").tag(UserRole.admin)
                                }
                                .pickerStyle(.segmented)
                                .accessibilityIdentifier("admin.users.create.rolePicker")
                            }
                        }
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Create User")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Create")
                        }
                    }
                    .disabled(!canCreate)
                    .accessibilityIdentifier("admin.users.create.submitButton")
                }
            }
        }
        .tint(Color.watchAccent)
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

    private var canSave: Bool {
        !isSaving && (role != target.role || !newPassword.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if let errorMessage {
                        InlineStatusBanner(message: errorMessage, style: .error)
                            .accessibilityIdentifier("admin.users.edit.error")
                    }

                    InlineStatusBanner(
                        title: "Active sessions will be revoked",
                        message: isSelf
                            ? "Changing your own password or role revokes all your active sessions immediately and prompts you to sign in again."
                            : "Changing this user's role or resetting their password signs them out immediately across all devices.",
                        style: .warning
                    )

                    EditorialCardContainer(
                        title: "Role & Password",
                        footer: isSoleAdmin
                            ? "You are the sole remaining admin and cannot demote yourself."
                            : "Leave password blank to keep the existing password."
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Role")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Picker("Role", selection: $role) {
                                    Text("User").tag(UserRole.user)
                                    Text("Admin").tag(UserRole.admin)
                                }
                                .pickerStyle(.segmented)
                                .disabled(isSoleAdmin)
                                .accessibilityIdentifier("admin.users.edit.rolePicker")
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("New Password")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                SecureField("New password (optional, min 8 chars)", text: $newPassword)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .editorialInsetSubCard()
                                    .accessibilityIdentifier("admin.users.edit.passwordField")
                            }
                        }
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Edit \(target.username)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier("admin.users.edit.submitButton")
                }
            }
        }
        .tint(Color.watchAccent)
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

// MARK: - Registered Emails Sheet

private struct UserEmailsSheet: View {
    @Environment(\.dismiss) private var dismiss

    let account: UserDTO
    let emailEnabled: Bool

    @State private var copiedKey: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    if !emailEnabled {
                        InlineStatusBanner(
                            message: "Outbound email notifications are currently disabled in Settings. Saved addresses remain visible here.",
                            style: .warning
                        )
                        .accessibilityIdentifier("admin.userEmails.disabledBanner")
                    }

                    if account.emails.isEmpty {
                        EditorialEmptyStateCard(
                            systemImage: "envelope.badge.shield.half.filled",
                            title: "No Registered Emails",
                            subtitle: "\(account.username) has not saved any notification emails yet."
                        )
                    } else {
                        EditorialCardContainer(
                            title: account.username,
                            trailing: "\(account.emails.count) saved",
                            footer: "Notification emails are managed by each user in their Account settings."
                        ) {
                            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                                ForEach(account.emails) { item in
                                    emailRow(item)
                                }

                                if account.emails.count > 1 {
                                    Button {
                                        copyText(
                                            UserAdminUtils.formatEmailsForCopy(account.emails),
                                            key: "__all__"
                                        )
                                    } label: {
                                        Label(
                                            copiedKey == "__all__" ? "Copied All Emails" : "Copy All Emails",
                                            systemImage: copiedKey == "__all__" ? "checkmark" : "doc.on.doc"
                                        )
                                        .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.registryOutline)
                                    .controlSize(.small)
                                    .accessibilityIdentifier("admin.userEmails.copyAllButton")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("Registered Emails")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("admin.userEmails.doneButton")
                }
            }
        }
        .tint(Color.watchAccent)
    }

    private func emailRow(_ item: UserEmailDTO) -> some View {
        let isCopied = copiedKey == item.email
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.email)
                    .font(.subheadline.monospaced().weight(.medium))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if (item.label?.isEmpty == false) || item.isDefault || (account.role == .admin && item.receiveAdminAlerts) {
                    HStack(spacing: 6) {
                        if let label = item.label, !label.isEmpty {
                            Text(label)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.watchAccent)
                        }
                        if item.isDefault {
                            StatusPillBadge("DEFAULT", tint: Color.watchAccent)
                        }
                        if account.role == .admin && item.receiveAdminAlerts {
                            StatusPillBadge("ADMIN ALERTS", tint: .secondary)
                        }
                    }
                }

                if item.createdAt > 0 {
                    Text("Added \(CreditUtils.formatLedgerTimestamp(epochMs: item.createdAt))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

            Button {
                copyText(item.email, key: item.email)
            } label: {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isCopied ? Color.watchAccent : .secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy \(item.email)")
            .accessibilityIdentifier("admin.userEmails.copy.\(item.id)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .editorialInsetSubCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.userEmails.row.\(item.id)")
    }

    private func copyText(_ text: String, key: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
        AppHaptics.selection()
        copiedKey = key
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if copiedKey == key {
                copiedKey = nil
            }
        }
    }
}
