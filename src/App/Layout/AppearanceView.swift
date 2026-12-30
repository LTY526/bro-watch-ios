import SwiftUI

struct AppearanceView: View {
    @Environment(AppearanceStore.self) private var appearance

    var body: some View {
        ScrollView {
            BroAppearancePicker(
                mode: Bindable(appearance).mode,
                preset: Bindable(appearance).preset,
                activeAccent: appearance.accentColor,
                onSelectMode: { mode in
                    AppHaptics.selection()
                    appearance.mode = mode
                },
                onSelectPreset: { preset in
                    AppHaptics.selection()
                    appearance.preset = preset
                }
            ) {
                WatchAppearancePreviewCard(
                    preset: appearance.preset,
                    mode: appearance.mode
                )
            }
            .padding(.horizontal, BroSpacing.xl)
            .padding(.top, BroSpacing.md)
            .padding(.bottom, BroLayoutMetrics.tabBarScrollClearance)
        }
        .background(BroColor.paper.ignoresSafeArea())
        .tint(appearance.accentColor)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WatchAppearancePreviewCard: View {
    let preset: BroPreset
    let mode: BroAppearanceMode

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BroRadius.card, style: .continuous)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: BroSpacing.sm) {
                Text("Preview")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
                Spacer(minLength: BroSpacing.xs)
                Text("\(preset.displayName) · \(mode.displayName)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 9)
                    .padding(.vertical, BroSpacing.xs)
                    .background(.white.opacity(0.14), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("bro-watch")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.74))
                Text("Now Streaming")
                    .font(BroTypography.heroValue)
                    .foregroundStyle(preset.heroHighlightColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            Divider().overlay(.white.opacity(0.16))

            HStack(spacing: 10) {
                Label("Request Title", systemImage: "plus.circle.fill")
                    .font(BroTypography.chipLabel)
                    .foregroundStyle(preset.onAccentColor)
                    .padding(.horizontal, BroSpacing.md)
                    .padding(.vertical, 7)
                    .background(preset.accentColor, in: Capsule())

                Spacer(minLength: BroSpacing.xs)

                Text("4K HDR · Ready")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(preset.heroHighlightColor)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, BroSpacing.lg)
        .background {
            ZStack(alignment: .trailing) {
                preset.heroSurfaceColor
                Image(systemName: "film.stack.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.06))
                    .frame(width: 156)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 42)
                    .accessibilityHidden(true)
            }
            .clipShape(shape)
        }
        .overlay {
            shape.stroke(preset.heroHighlightColor.opacity(0.22), lineWidth: BroBorder.standard)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Theme preview: \(preset.displayName), \(mode.displayName) mode")
        .accessibilityIdentifier("appearance.preview")
    }
}
