import SwiftUI

struct RequestPosterThumbnail: View {
    let posterURL: String?
    let mediaType: RequestMediaType
    let width: CGFloat
    let height: CGFloat

    private var url: URL? {
        guard let raw = posterURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = URL(string: raw),
              parsed.scheme == "http" || parsed.scheme == "https" else {
            return nil
        }
        return parsed
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.watchHeroSurface, Color.watchPaper],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: mediaType == .series ? "tv.fill" : "film.fill")
                .font(.headline)
                .foregroundStyle(Color.watchHeroHighlight.opacity(0.85))

            if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                    }
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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

    private var text: String {
        if isAdmin, let suffix = fulfillmentMode?.badgeSuffix {
            return "\(status.displayLabel.uppercased()) · \(suffix)"
        }
        return status.displayLabel.uppercased()
    }

    private var tint: Color {
        switch status {
        case .available: .green
        case .downloading: Color.watchAccent
        case .pending: .orange
        case .partial: .yellow
        case .failed, .declined: .red
        case .cancelled, .unknown: .secondary
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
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
        case .queued, .downloading: Color.watchAccent
        case .pending: .orange
        case .failed, .declined: .red
        case .cancelled, .unknown: .secondary
        }
    }

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

struct RequestCardView: View {
    let request: RequestDTO
    let isAdmin: Bool

    private var createdDate: Date {
        Date(timeIntervalSince1970: TimeInterval(request.createdAt) / 1000.0)
    }

    private var movieNotes: (fulfillmentNote: String?, declineReason: String?) {
        RequestUtils.movieInlineNotes(for: request)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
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

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }

                    // Badges row
                    HStack(spacing: 6) {
                        Text(request.mediaType.displayBadge)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(request.mediaType == .series ? Color.watchAccent : .indigo)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                (request.mediaType == .series ? Color.watchAccent : Color.indigo).opacity(0.12),
                                in: Capsule()
                            )

                        RequestStatusPill(
                            status: request.status,
                            fulfillmentMode: request.fulfillmentMode,
                            isAdmin: isAdmin
                        )

                        if isAdmin, request.hasOverlap == true {
                            HStack(spacing: 3) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9))
                                Text("OVERLAP")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .accessibilityIdentifier("requests.card.overlap.\(request.id)")
                        }
                    }

                    // Metadata row (requester + counts + relative time)
                    HStack(spacing: 6) {
                        if isAdmin, let username = request.username, !username.isEmpty {
                            Label(username, systemImage: "person.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .labelStyle(.titleAndIcon)
                                .lineLimit(1)
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Text(WatchFormatting.relativeTimestamp(createdDate))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if request.mediaType == .series || request.counts.total > 1 {
                        Text(RequestUtils.formatSummaryCounts(request.counts, progress: request.progress))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    if request.status == .downloading {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: min(max(request.progress, 0), 100), total: 100)
                                .tint(Color.watchAccent)
                            Text("Downloading \(Int(request.progress.rounded()))%")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.watchAccent)
                                .monospacedDigit()
                        }
                        .padding(.top, 2)
                    }

                    if let decline = movieNotes.declineReason ?? (request.status == .declined ? request.declineReason : nil) {
                        Text("Reason: \(decline)")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    } else if let note = movieNotes.fulfillmentNote {
                        Text("Note: \(note)")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .registrySurface()
    }
}
