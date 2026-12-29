import SwiftUI
import UIKit

struct RequestPosterThumbnail: View {
    let posterURL: String?
    let mediaType: RequestMediaType
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ArtworkImageView(
            urlString: posterURL,
            mediaType: mediaType == .series ? .series : .movie,
            cornerRadius: 10
        )
        .frame(width: width, height: height)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
    }
}

struct RequestStatusPill: View {
    let status: RequestStatus
    let fulfillmentMode: FulfillmentMode?
    let isAdmin: Bool
    var isQueuingOnly: Bool = false

    private static var partialAmber: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 250.0 / 255.0, green: 204.0 / 255.0, blue: 21.0 / 255.0, alpha: 1)
                : UIColor(red: 180.0 / 255.0, green: 83.0 / 255.0, blue: 9.0 / 255.0, alpha: 1)
        })
    }

    private var baseLabel: String {
        isQueuingOnly ? "QUEUING" : status.displayLabel.uppercased()
    }

    private var text: String {
        if isAdmin, let suffix = fulfillmentMode?.badgeSuffix {
            return "\(baseLabel) · \(suffix)"
        }
        return baseLabel
    }

    private var tint: Color {
        if isQueuingOnly {
            return .secondary
        }
        return switch status {
        case .available: .green
        case .downloading: Color.watchAccent
        case .pending: .orange
        case .partial: Self.partialAmber
        case .failed, .declined: .red
        case .cancelled, .unknown: .secondary
        }
    }

    var body: some View {
        StatusPillBadge(text, tint: tint)
    }
}

struct RequestItemStatusPill: View {
    let status: RequestItemStatus
    let progress: Double
    let fulfillmentMethod: FulfillmentMethod?
    let isAdmin: Bool

    private var label: String {
        var parts = [status.displayLabel.uppercased()]
        if status == .downloading, progress > 0 {
            parts.append("\(Int(progress.rounded()))%")
        }
        if isAdmin, fulfillmentMethod == .external {
            parts.append("EXT")
        }
        return parts.joined(separator: " · ")
    }

    private var tint: Color {
        switch status {
        case .available: .green
        case .downloading: Color.watchAccent
        case .pending: .orange
        case .failed, .declined: .red
        case .queued, .cancelled, .unknown: .secondary
        }
    }

    var body: some View {
        StatusPillBadge(label, tint: tint)
    }
}

struct RequestCardView: View {
    let request: RequestDTO
    let isAdmin: Bool
    var isSelecting: Bool = false
    var isSelected: Bool = false
    var isSelectable: Bool = true

    private var timeline: [RequestTimelineEvent] {
        RequestUtils.buildTimeline(for: request)
    }

    private var inlineNotes: (fulfillmentNote: String?, declineReason: String?) {
        RequestUtils.inlineNotes(for: request)
    }

    private var requesterNote: String? {
        guard let trimmed = request.note?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func timelineToneColor(_ tone: RequestTimelineEventTone) -> Color {
        switch tone {
        case .neutral, .muted: .secondary
        case .success: .green
        case .destructive: .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if isSelecting {
                    Image(
                        systemName: isSelected
                            ? "checkmark.circle.fill"
                            : (isSelectable ? "circle" : "circle.slash")
                    )
                    .font(.title3)
                    .foregroundStyle(
                        isSelected
                            ? Color.watchAccent
                            : (isSelectable ? Color.secondary : Color.secondary.opacity(0.45))
                    )
                    .padding(.top, 2)
                    .accessibilityIdentifier("requests.card.selectIndicator.\(request.id)")
                }

                RequestPosterThumbnail(
                    posterURL: request.posterUrl,
                    mediaType: request.mediaType,
                    width: 48,
                    height: 70
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(request.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if let year = request.year, !year.isEmpty {
                            Text(year)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        if !isSelecting {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    // Badges row
                    FlowChipsLayout(spacing: 6) {
                        StatusPillBadge(
                            request.mediaType.displayBadge,
                            tint: request.mediaType == .series ? Color.watchAccent : .secondary
                        )

                        RequestStatusPill(
                            status: request.status,
                            fulfillmentMode: request.fulfillmentMode,
                            isAdmin: isAdmin,
                            isQueuingOnly: RequestUtils.isQueuingOnly(request)
                        )

                        if request.origin == .direct {
                            StatusPillBadge(
                                "DIRECT",
                                systemImage: "arrow.down.circle.fill",
                                tint: .indigo
                            )
                            .accessibilityIdentifier("requests.card.direct.\(request.id)")
                        }

                        if isAdmin, request.hasOverlap == true {
                            StatusPillBadge(
                                "OVERLAP",
                                systemImage: "exclamationmark.triangle.fill",
                                tint: .orange
                            )
                            .accessibilityIdentifier("requests.card.overlap.\(request.id)")
                        }

                        if request.hidden {
                            StatusPillBadge(
                                "HIDDEN",
                                systemImage: "eye.slash.fill",
                                tint: .secondary
                            )
                            .accessibilityIdentifier("requests.card.hidden.\(request.id)")
                        }
                    }

                    // Metadata row (requester + counts)
                    if isAdmin, let username = request.username, !username.isEmpty {
                        Label(username, systemImage: "person.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                    }

                    if request.mediaType == .series || request.counts.total > 1 {
                        Text(
                            RequestUtils.formatSummaryCounts(
                                request.counts,
                                progress: request.progress,
                                items: request.items
                            )
                        )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    if !timeline.isEmpty {
                        FlowChipsLayout(spacing: 8) {
                            ForEach(timeline) { event in
                                HStack(spacing: 3) {
                                    Image(systemName: "clock")
                                        .font(.caption2)
                                    Text("\(event.label) \(RequestUtils.formatShortTimestamp(event.epochMs))")
                                        .font(.caption2)
                                }
                                .foregroundStyle(timelineToneColor(event.tone))
                            }
                        }
                    }

                    if let requesterNote {
                        Text("Note: \"\(requesterNote)\"")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    if request.status == .downloading {
                        let queuingOnly = RequestUtils.isQueuingOnly(request)
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: min(max(request.progress, 0), 100), total: 100)
                                .tint(queuingOnly ? .secondary : Color.watchAccent)
                            Text(queuingOnly ? "Queuing…" : "Downloading \(Int(request.progress.rounded()))%")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(queuingOnly ? .secondary : Color.watchAccent)
                                .monospacedDigit()
                        }
                        .padding(.top, 2)
                    }

                    if let decline = inlineNotes.declineReason {
                        Text("Reason: \(decline)")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    }

                    if let fulfillNote = inlineNotes.fulfillmentNote {
                        Text("Fulfillment note: \(fulfillNote)")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(EditorialLayoutMetrics.outerCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .registrySurface()
        .overlay {
            if isSelecting && isSelected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.watchAccent, lineWidth: 1.5)
            }
        }
        .opacity(isSelecting && !isSelectable ? 0.55 : 1)
    }
}
