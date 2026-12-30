import Foundation
import SwiftUI

// MARK: - Credit Ledger Row

struct CreditLedgerRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.broListDensity) private var density

    let entry: CreditLedgerEntryDTO
    let serverTimezone: String?
    let identifierPrefix: String?
    let inTable: Bool

    init(
        entry: CreditLedgerEntryDTO,
        serverTimezone: String?,
        identifierPrefix: String? = nil,
        inTable: Bool = true
    ) {
        self.entry = entry
        self.serverTimezone = serverTimezone
        self.identifierPrefix = identifierPrefix
        self.inTable = inTable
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
        let deltaColor: Color = isPositive ? BroColor.accent : BroColor.statusNegative
        let row = HStack(alignment: .top, spacing: BroSpacing.md) {
            Text(CreditUtils.formatDelta(entry.delta))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(
                    BroColor.statusPillForeground(
                        for: deltaColor,
                        colorScheme: colorScheme,
                        palette: BroActivePalette.shared.palette
                    )
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    BroColor.statusPillFill(for: deltaColor, colorScheme: colorScheme),
                    in: Capsule()
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.reason.displayLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    if let requestId = entry.requestId {
                        requestCapsule(requestId)
                    }

                    Spacer(minLength: BroSpacing.xs)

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
        .padding(.vertical, inTable ? density.verticalPadding : BroSpacing.md)
        .padding(.horizontal, inTable ? density.horizontalPadding : BroSpacing.md)
        .modifier(CreditLedgerContainerModifier(inTable: inTable))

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
            .background(BroColor.surfaceSubtle, in: Capsule())

        if let identifierPrefix {
            pill.accessibilityIdentifier("\(identifierPrefix).\(entry.id).requestBadge")
        } else {
            pill
        }
    }
}

// MARK: - App Version Info

private struct CreditLedgerContainerModifier: ViewModifier {
    let inTable: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if inTable {
            content
        } else {
            content.broInsetSubCard()
        }
    }
}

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
