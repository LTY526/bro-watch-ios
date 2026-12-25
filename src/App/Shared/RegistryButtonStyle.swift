import SwiftUI

struct RegistryButtonStyle: ButtonStyle {
    enum Variant: Sendable {
        case primary
        case destructive
        case outline
        case secondary
        case ghost
    }

    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.registryTheme) private var theme

    private let variant: Variant

    init(_ variant: Variant = .primary) {
        self.variant = variant
    }

    func makeBody(configuration: Configuration) -> some View {
        let resolved = (variant == .primary && configuration.role == .destructive) ? .destructive : variant
        let isDestructiveRole = configuration.role == .destructive
        let shape = RoundedRectangle(cornerRadius: theme.metrics.controlRadius, style: .continuous)

        configuration.label
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minHeight: visualMinimumHeight)
            .foregroundStyle(foregroundStyle(for: resolved, isDestructiveRole: isDestructiveRole))
            .background(backgroundStyle(for: resolved, isPressed: configuration.isPressed), in: shape)
            .overlay {
                shape.stroke(
                    borderStyle(for: resolved, isDestructiveRole: isDestructiveRole),
                    lineWidth: resolved == .outline ? theme.metrics.borderWidth : 0
                )
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 1)
            .frame(minWidth: RegistryMetrics.minimumHitSize, minHeight: RegistryMetrics.minimumHitSize)
            .contentShape(Rectangle())
            .hoverEffect()
    }

    private var font: Font {
        switch controlSize {
        case .mini: .caption2.weight(.medium)
        case .small: .caption.weight(.medium)
        case .regular: .subheadline.weight(.semibold)
        case .large, .extraLarge: .body.weight(.semibold)
        @unknown default: .subheadline.weight(.semibold)
        }
    }

    private var horizontalPadding: CGFloat {
        switch controlSize {
        case .mini: 8
        case .small: 12
        case .regular: 16
        case .large: 20
        case .extraLarge: 24
        @unknown default: 16
        }
    }

    private var verticalPadding: CGFloat {
        switch controlSize {
        case .mini: 4
        case .small: 6
        case .regular: 8
        case .large: 10
        case .extraLarge: 12
        @unknown default: 8
        }
    }

    private var visualMinimumHeight: CGFloat {
        switch controlSize {
        case .mini: 24
        case .small: 32
        case .regular: 36
        case .large: 40
        case .extraLarge: 44
        @unknown default: 36
        }
    }

    private func foregroundStyle(for variant: Variant, isDestructiveRole: Bool) -> AnyShapeStyle {
        if !isEnabled {
            switch variant {
            case .primary, .destructive:
                return AnyShapeStyle(Color.secondary)
            case .outline, .secondary, .ghost:
                return AnyShapeStyle(Color.secondary.opacity(0.75))
            }
        }
        switch variant {
        case .primary: return AnyShapeStyle(theme.onAccent)
        case .destructive: return AnyShapeStyle(Color.white)
        case .outline, .secondary, .ghost:
            return AnyShapeStyle(isDestructiveRole ? theme.negative : Color.primary)
        }
    }

    private func backgroundStyle(for variant: Variant, isPressed: Bool) -> AnyShapeStyle {
        if !isEnabled {
            switch variant {
            case .primary, .destructive:
                return AnyShapeStyle(Color.primary.opacity(0.10))
            case .secondary:
                return AnyShapeStyle(Color.primary.opacity(0.06))
            case .outline, .ghost:
                return AnyShapeStyle(Color.clear)
            }
        }
        switch variant {
        case .primary: return AnyShapeStyle(TintShapeStyle())
        case .destructive: return AnyShapeStyle(theme.negative)
        case .secondary: return AnyShapeStyle(Color.primary.opacity(0.08))
        case .outline, .ghost: return AnyShapeStyle(isPressed ? Color.primary.opacity(0.08) : Color.clear)
        }
    }

    private func borderStyle(for variant: Variant, isDestructiveRole: Bool) -> Color {
        guard variant == .outline else { return .clear }
        if !isEnabled {
            return Color.primary.opacity(0.12)
        }
        return isDestructiveRole ? theme.negative : Color.primary.opacity(0.16)
    }
}

extension ButtonStyle where Self == RegistryButtonStyle {
    static var registry: RegistryButtonStyle { RegistryButtonStyle() }
    static var registryDestructive: RegistryButtonStyle { RegistryButtonStyle(.destructive) }
    static var registryOutline: RegistryButtonStyle { RegistryButtonStyle(.outline) }
    static var registrySecondary: RegistryButtonStyle { RegistryButtonStyle(.secondary) }
    static var registryGhost: RegistryButtonStyle { RegistryButtonStyle(.ghost) }
}
