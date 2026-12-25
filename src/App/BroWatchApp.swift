import SwiftUI

@main
struct BroWatchApp: App {
    @State private var appearance: AppearanceStore

    init() {
        let env = ProcessInfo.processInfo.environment
        let appearanceStore = AppearanceStore(environment: env)
        #if DEBUG
        if env["BRO_WATCH_TEST_STORE"] != nil,
           let rawMode = env["BRO_WATCH_APPEARANCE"],
           let overrideMode = AppearanceMode(rawValue: rawMode) {
            appearanceStore.mode = overrideMode
        }
        #endif
        _appearance = State(initialValue: appearanceStore)
    }

    var body: some Scene {
        WindowGroup {
            BootstrapShellView()
                .environment(appearance)
                .preferredColorScheme(appearance.mode.colorScheme)
                .registryTheme(.watch)
                .tint(Color.watchAccent)
        }
    }
}

private struct BootstrapShellView: View {
    @Environment(AppearanceStore.self) private var appearance
    @Environment(\.registryTheme) private var theme
    @State private var showingSheet = false

    private let paletteSwatches: [(name: String, color: Color)] = [
        ("Accent", .watchAccent),
        ("Hero", .watchHeroSurface),
        ("Highlight", .watchHeroHighlight),
        ("Paper", .watchPaper),
        ("Card", .watchCard),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    heroBanner
                    appearanceCard
                    designTokensCard
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, EditorialLayoutMetrics.sectionSpacing)
            }
            .background(Color.watchPaper.ignoresSafeArea())
            .navigationTitle("bro-watch")
            .navigationBarTitleDisplayMode(.large)
        }
        .sheet(isPresented: $showingSheet) {
            BootstrapPreviewSheet(onDismiss: { showingSheet = false })
                .presentationDetents([.medium])
        }
    }

    private var heroBanner: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: "play.tv.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.watchHeroHighlight)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("bro-watch")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                Text("Ocean Teal iOS foundation ready for server sign-in.")
                    .font(.subheadline)
                    .foregroundStyle(Color.watchHeroHighlight.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.watchHeroSurface, in: shape)
        .overlay {
            shape.stroke(Color.watchHeroHighlight.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bootstrap.hero")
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
                    .accessibilityIdentifier("bootstrap.appearance.\(mode.rawValue)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var designTokensCard: some View {
        EditorialCardContainer(
            title: "Ocean Teal Tokens",
            trailing: "v0.1.0",
            footer: "Shared Bro Apps rounded typography, 24pt cards, and 15pt controls."
        ) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(paletteSwatches, id: \.name) { swatch in
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(swatch.color)
                                .frame(height: 36)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                                }
                            Text(swatch.name)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(10)
                .editorialInsetSubCard()

                HStack(spacing: 10) {
                    Button("Preview Sheet") {
                        AppHaptics.selection()
                        showingSheet = true
                    }
                    .buttonStyle(.registry)
                    .accessibilityIdentifier("bootstrap.previewSheet")

                    Button("Outline") {
                        AppHaptics.impact(.light)
                    }
                    .buttonStyle(.registryOutline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct BootstrapPreviewSheet: View {
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
            EditorialSheetHeader(
                title: "Design System",
                confirmTitle: "Done",
                onCancel: onDismiss,
                onConfirm: {
                    AppHaptics.success()
                    onDismiss()
                }
            )

            EditorialCardContainer(title: "Bootstrap Status") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Target: iOS 26.0 · Swift 6.0 · iPhone")
                        .font(.subheadline.weight(.semibold))
                    Text("Networking, server profiles, and feature tabs arrive in T03–T08.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .editorialInsetSubCard()
            }

            Spacer(minLength: 0)
        }
        .padding(EditorialLayoutMetrics.screenHorizontalPadding)
        .background(Color.watchPaper.ignoresSafeArea())
    }
}
