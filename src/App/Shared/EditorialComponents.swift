import Foundation
import SwiftUI
import UIKit

enum EditorialLayoutMetrics {
    static let screenHorizontalPadding: CGFloat = 16
    static let outerCardPadding: CGFloat = 12
    static let headerHorizontalInset: CGFloat = 6
    static let summaryTileRadius: CGFloat = 16
    static let insetRowHorizontalPadding: CGFloat = 12
    static let insetRowSpacing: CGFloat = 8
    static let sectionSpacing: CGFloat = 16
    static let tabBarScrollClearance: CGFloat = 88

    static func innerCornerRadius(for cardRadius: CGFloat) -> CGFloat {
        max(10, cardRadius - outerCardPadding)
    }
}

@available(*, deprecated, message: "Use native NavigationStack + toolbar")
struct EditorialSheetHeader: View {
    @Environment(\.registryTheme) private var theme

    let title: String
    let confirmTitle: String
    let confirmEnabled: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void

    init(
        title: String,
        confirmTitle: String,
        confirmEnabled: Bool = true,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self.title = title
        self.confirmTitle = confirmTitle
        self.confirmEnabled = confirmEnabled
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .leading) {
                confirmLabel
                    .hidden()
                    .accessibilityHidden(true)

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .background(Color.watchCard, in: Circle())
                        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
            }

            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Button(action: onConfirm) {
                confirmLabel
            }
            .buttonStyle(.plain)
            .disabled(!confirmEnabled)
        }
    }

    private var confirmLabel: some View {
        Text(confirmTitle)
            .font(.subheadline.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(confirmEnabled ? theme.onAccent : Color.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .background(Capsule().fill(confirmEnabled ? Color.watchAccent : Color.watchCard))
            .overlay(
                Capsule().stroke(
                    confirmEnabled ? Color.watchAccent : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
            )
            .contentShape(Capsule())
    }
}

struct EditorialCardContainer<Content: View>: View {
    let title: String
    let trailing: String?
    let trailingColor: Color
    let footer: String?
    private let content: Content

    init(
        title: String,
        trailing: String? = nil,
        trailingColor: Color = Color.watchAccent,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing
        self.trailingColor = trailingColor
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                if let trailing, !trailing.isEmpty {
                    Spacer(minLength: 8)
                    Text(trailing)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(trailingColor)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)
            .padding(.top, 2)

            content

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, EditorialLayoutMetrics.headerHorizontalInset)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EditorialLayoutMetrics.outerCardPadding)
        .registrySurface()
    }
}

struct EditorialInsetSubCardModifier: ViewModifier {
    @Environment(\.registryTheme) private var theme
    let highlighted: Bool

    func body(content: Content) -> some View {
        let radius = EditorialLayoutMetrics.innerCornerRadius(for: theme.metrics.cardRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        content
            .background(Color.watchPaper, in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    highlighted ? Color.watchAccent : Color.primary.opacity(0.08),
                    lineWidth: highlighted ? 1.5 : 1
                )
            }
    }
}

extension View {
    func editorialInsetSubCard(highlighted: Bool = false) -> some View {
        modifier(EditorialInsetSubCardModifier(highlighted: highlighted))
    }

    func keyboardDoneToolbar(title: String = "Done") -> some View {
        modifier(KeyboardDoneToolbar(title: title))
    }
}

// MARK: - Sticky Footer Bar

struct EditorialStickyFooterBar<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            content
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
    }
}

// MARK: - Inline Status Banner

struct InlineStatusBanner: View {
    enum Style: Sendable {
        case info
        case warning
        case error
        case success
    }

    @Environment(\.registryTheme) private var theme

    let title: String?
    let message: String
    let style: Style
    let actionTitle: String?
    let actionAccessibilityIdentifier: String?
    let actionDisabled: Bool
    let onAction: (() -> Void)?
    let onDismiss: (() -> Void)?

    init(
        title: String? = nil,
        message: String,
        style: Style = .info,
        actionTitle: String? = nil,
        actionAccessibilityIdentifier: String? = nil,
        actionDisabled: Bool = false,
        onAction: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.style = style
        self.actionTitle = actionTitle
        self.actionAccessibilityIdentifier = actionAccessibilityIdentifier
        self.actionDisabled = actionDisabled
        self.onAction = onAction
        self.onDismiss = onDismiss
    }

    var body: some View {
        let radius = EditorialLayoutMetrics.innerCornerRadius(for: theme.metrics.cardRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tintColor: Color = switch style {
        case .info: Color.watchAccent
        case .warning: .orange
        case .error: theme.negative
        case .success: .green
        }
        let iconName = switch style {
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        }

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tintColor)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.primary)
                }
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let actionTitle, let onAction {
                actionButton(title: actionTitle, action: onAction)
            }

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(12)
        .background(tintColor.opacity(0.11), in: shape)
        .overlay {
            shape.strokeBorder(tintColor.opacity(0.28), lineWidth: 1)
        }
    }

    @ViewBuilder
    private func actionButton(title: String, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.watchAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(actionDisabled)

        if let actionAccessibilityIdentifier {
            button.accessibilityIdentifier(actionAccessibilityIdentifier)
        } else {
            button
        }
    }
}

// MARK: - Editorial Hero Banner

struct EditorialHeroBanner<Accessory: View>: View {
    @Environment(\.registryTheme) private var theme

    let systemImage: String
    let title: String
    let subtitle: String
    let titleLineLimit: Int?
    let subtitleLineLimit: Int?
    private let accessory: Accessory

    init(
        systemImage: String,
        title: String,
        subtitle: String,
        titleLineLimit: Int? = 1,
        subtitleLineLimit: Int? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.systemImage = systemImage
        self.title = title
        self.subtitle = subtitle
        self.titleLineLimit = titleLineLimit
        self.subtitleLineLimit = subtitleLineLimit
        self.accessory = accessory()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchHeroHighlight)
                .frame(width: 48, height: 48)
                .background(
                    Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(titleLineLimit)
                    accessory
                }

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.watchHeroHighlight.opacity(0.92))
                    .lineLimit(subtitleLineLimit)
                    .fixedSize(horizontal: false, vertical: subtitleLineLimit == nil)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.watchHeroSurface, in: shape)
        .overlay {
            shape.stroke(Color.watchHeroHighlight.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

extension EditorialHeroBanner where Accessory == EmptyView {
    init(
        systemImage: String,
        title: String,
        subtitle: String,
        titleLineLimit: Int? = 1,
        subtitleLineLimit: Int? = nil
    ) {
        self.init(
            systemImage: systemImage,
            title: title,
            subtitle: subtitle,
            titleLineLimit: titleLineLimit,
            subtitleLineLimit: subtitleLineLimit
        ) {
            EmptyView()
        }
    }
}

// MARK: - Editorial Empty State Card

struct EditorialEmptyStateCard: View {
    let systemImage: String
    let title: String
    let subtitle: String
    let inSurface: Bool
    let actionTitle: String?
    let actionSystemImage: String?
    let action: (() -> Void)?

    init(
        systemImage: String,
        title: String,
        subtitle: String,
        inSurface: Bool = true,
        actionTitle: String? = nil,
        actionSystemImage: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.systemImage = systemImage
        self.title = title
        self.subtitle = subtitle
        self.inSurface = inSurface
        self.actionTitle = actionTitle
        self.actionSystemImage = actionSystemImage
        self.action = action
    }

    var body: some View {
        let content = VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchAccent)
                .frame(width: 56, height: 56)
                .background(Color.watchAccent.opacity(0.12), in: Circle())
                .accessibilityHidden(true)

            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 300)

            if let actionTitle, let action {
                Button(action: action) {
                    if let actionSystemImage {
                        Label(actionTitle, systemImage: actionSystemImage)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(actionTitle)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.registry)
                .controlSize(.large)
                .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 18)

        if inSurface {
            content.registrySurface()
        } else {
            content
        }
    }
}

// MARK: - Status Pill Badge & Filter Chip

struct StatusPillBadge: View {
    let text: String
    let systemImage: String?
    let tint: Color

    init(_ text: String, systemImage: String? = nil, tint: Color) {
        self.text = text
        self.systemImage = systemImage
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.13), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(tint.opacity(0.28), lineWidth: 1)
        }
        .fixedSize()
    }
}

struct EditorialFilterChip: View {
    let title: String
    let count: Int?
    let isSelected: Bool
    let action: () -> Void

    init(
        title: String,
        count: Int? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.count = count
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                if let count {
                    Text("\(count)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.watchOnAccent.opacity(0.9) : Color.secondary)
                }
            }
            .foregroundStyle(isSelected ? Color.watchOnAccent : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(
                isSelected ? Color.watchAccent : Color.watchCard,
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        isSelected ? Color.watchAccent : Color.primary.opacity(0.14),
                        lineWidth: 1
                    )
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Credit Ledger Row

struct CreditLedgerRow: View {
    let entry: CreditLedgerEntryDTO
    let serverTimezone: String?
    let identifierPrefix: String?

    init(
        entry: CreditLedgerEntryDTO,
        serverTimezone: String?,
        identifierPrefix: String? = nil
    ) {
        self.entry = entry
        self.serverTimezone = serverTimezone
        self.identifierPrefix = identifierPrefix
    }

    private var isPositive: Bool {
        entry.delta > 0
    }

    private var adminActor: String? {
        guard entry.reason == .adminAdjust,
              let raw = entry.actorUsername?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    var body: some View {
        let deltaColor: Color = isPositive ? Color.watchAccent : Color.red
        let row = HStack(alignment: .top, spacing: 12) {
            Text(CreditUtils.formatDelta(entry.delta))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(deltaColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(deltaColor.opacity(0.12), in: Capsule())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.reason.displayLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    if let requestId = entry.requestId {
                        requestCapsule(requestId)
                    }

                    Spacer(minLength: 4)

                    Text("Balance: \(entry.balanceAfter)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                if let note = entry.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 6) {
                    Text(CreditUtils.formatLedgerTimestamp(
                        epochMs: entry.createdAt,
                        serverTimezone: serverTimezone
                    ))
                    if let actor = adminActor {
                        Text("· by \(actor)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .editorialInsetSubCard()

        if let identifierPrefix {
            row.accessibilityIdentifier("\(identifierPrefix).\(entry.id)")
        } else {
            row
        }
    }

    @ViewBuilder
    private func requestCapsule(_ requestId: Int) -> some View {
        let pill = Text("Request #\(requestId)")
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.07), in: Capsule())

        if let identifierPrefix {
            pill.accessibilityIdentifier("\(identifierPrefix).\(entry.id).requestBadge")
        } else {
            pill
        }
    }
}

// MARK: - Keyboard Done Toolbar

struct KeyboardDoneToolbar: ViewModifier {
    let title: String

    init(title: String = "Done") {
        self.title = title
    }

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(title) {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil,
                        from: nil,
                        for: nil
                    )
                }
                .fontWeight(.semibold)
            }
        }
    }
}

// MARK: - App Version Info

enum AppVersionInfo {
    static func formattedFooter(infoDictionary: [String: Any]?) -> String {
        let shortVersion = (infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let buildString: String? = if let build = infoDictionary?["CFBundleVersion"] as? String {
            build.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let buildNumber = infoDictionary?["CFBundleVersion"] as? NSNumber {
            buildNumber.stringValue
        } else {
            nil
        }

        let version = (shortVersion?.isEmpty == false ? shortVersion : nil) ?? "0.1.0"
        if let build = buildString, !build.isEmpty {
            return "bro-watch v\(version) (\(build))"
        }
        return "bro-watch v\(version)"
    }

    static func formattedFooter(bundle: Bundle = .main) -> String {
        formattedFooter(infoDictionary: bundle.infoDictionary)
    }
}
