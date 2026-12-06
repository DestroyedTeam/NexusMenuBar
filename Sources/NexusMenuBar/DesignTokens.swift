import AppKit
import SwiftUI

/// Visual tokens aligned with `.ui-os/tokens.dtcg.json` and `.ui-os/DESIGN.md`
/// for macOS Tahoe Liquid Glass aesthetics across System, Light, Dark, and High Contrast modes.
enum NexusTokens {
    // MARK: - Brand & Semantic Palette
    static let brandPrimary = Color(red: 8.0 / 255.0, green: 145.0 / 255.0, blue: 178.0 / 255.0)       // #0891B2
    static let brandPrimaryHover = Color(red: 6.0 / 255.0, green: 182.0 / 255.0, blue: 212.0 / 255.0)  // #06B6D4
    static let brandDeepTeal = Color(red: 14.0 / 255.0, green: 116.0 / 255.0, blue: 144.0 / 255.0)     // #0E7490
    static let brandAccentSurface = Color(red: 8.0 / 255.0, green: 145.0 / 255.0, blue: 178.0 / 255.0).opacity(0.14)

    static let live = Color(red: 34.0 / 255.0, green: 197.0 / 255.0, blue: 94.0 / 255.0)               // #22C55E
    static let offline = Color(red: 148.0 / 255.0, green: 163.0 / 255.0, blue: 184.0 / 255.0)          // #94A3B8
    static let warning = Color(red: 245.0 / 255.0, green: 158.0 / 255.0, blue: 11.0 / 255.0)           // #F59E0B
    static let danger = Color(red: 239.0 / 255.0, green: 68.0 / 255.0, blue: 68.0 / 255.0)             // #EF4444

    static func glassRim(for scheme: ColorScheme, highContrast: Bool = false) -> Color {
        if highContrast {
            return scheme == .dark ? Color.white.opacity(0.42) : Color.black.opacity(0.28)
        }
        return scheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.55)
    }

    static func subtleStroke(for scheme: ColorScheme, highContrast: Bool = false) -> Color {
        if highContrast {
            return scheme == .dark ? Color.white.opacity(0.32) : Color.black.opacity(0.24)
        }
        return scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    static func controlStroke(for scheme: ColorScheme, highContrast: Bool = false) -> Color {
        if highContrast {
            return scheme == .dark ? Color.white.opacity(0.38) : Color.black.opacity(0.30)
        }
        return scheme == .dark ? Color.primary.opacity(0.16) : Color.primary.opacity(0.12)
    }

    static func accentForeground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? brandPrimaryHover : brandDeepTeal
    }

    static func warningForeground(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 252.0 / 255.0, green: 211.0 / 255.0, blue: 77.0 / 255.0)
            : Color(red: 180.0 / 255.0, green: 83.0 / 255.0, blue: 9.0 / 255.0)
    }

    static func liveForeground(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 74.0 / 255.0, green: 222.0 / 255.0, blue: 128.0 / 255.0)
            : Color(red: 21.0 / 255.0, green: 128.0 / 255.0, blue: 61.0 / 255.0)
    }

    static func dangerForeground(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 248.0 / 255.0, green: 113.0 / 255.0, blue: 113.0 / 255.0)
            : Color(red: 185.0 / 255.0, green: 28.0 / 255.0, blue: 28.0 / 255.0)
    }

    // MARK: - Radii
    static let radiusPanel: CGFloat = 14
    static let radiusCard: CGFloat = 10
    static let radiusTile: CGFloat = 7
    static let radiusPill: CGFloat = 999

    // MARK: - Spacing
    static let spaceXS: CGFloat = 4
    static let spaceSM: CGFloat = 8
    static let spaceMD: CGFloat = 12
    static let spaceLG: CGFloat = 16
    static let spaceXL: CGFloat = 24

    // MARK: - Motion
    static let springResponse: Double = 0.24
    static let springDamping: Double = 0.86
    static let reducedDuration: Double = 0.12

    static func animation(reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: reducedDuration)
        }
        return .spring(response: springResponse, dampingFraction: springDamping)
    }
}

/// Native NSVisualEffectView wrapper for macOS Tahoe Liquid Glass surfaces.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.wantsLayer = true
        if cornerRadius > 0 {
            view.layer?.cornerRadius = cornerRadius
            view.layer?.cornerCurve = .continuous
            view.layer?.masksToBounds = true
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
        if cornerRadius > 0 {
            nsView.layer?.cornerRadius = cornerRadius
            nsView.layer?.cornerCurve = .continuous
            nsView.layer?.masksToBounds = true
        } else {
            nsView.layer?.cornerRadius = 0
            nsView.layer?.masksToBounds = false
        }
    }
}

/// Liquid Glass elevated card with Reduce Transparency and High Contrast support.
struct LiquidGlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var cornerRadius: CGFloat = NexusTokens.radiusCard
    var padding: CGFloat = NexusTokens.spaceMD
    var isHighlighted: Bool = false
    var highlightColor: Color = NexusTokens.brandPrimary
    @ViewBuilder var content: () -> Content

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    var body: some View {
        content()
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(cardFill)
                    .overlay {
                        if !reduceTransparency {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(colorScheme == .dark ? 0.06 : 0.32),
                                            Color.clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .allowsHitTesting(false)
                        }
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHighlighted
                            ? highlightColor.opacity(0.75)
                            : NexusTokens.subtleStroke(for: colorScheme, highContrast: isHighContrast),
                        lineWidth: isHighlighted ? 1.5 : 1
                    )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.06),
                radius: isHighlighted ? 10 : 6,
                x: 0,
                y: 2
            )
    }

    private var cardFill: AnyShapeStyle {
        if reduceTransparency {
            return AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
        }
        return AnyShapeStyle(.regularMaterial)
    }
}

/// Compact pill badge used across Layout, Diagnostics, and Floating Panel.
struct NexusBadgePill: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = .secondary
    var filled: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(filled ? Color.white : tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(filled ? tint : tint.opacity(0.14))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(tint.opacity(filled ? 0.0 : 0.28), lineWidth: 0.75)
        )
    }
}

// MARK: - Unified UIOS Control Chrome System (macOS Tahoe Liquid Glass)

enum NexusButtonVariant: Sendable {
    case primary
    case secondary
    case subtleWarning
    case subtleLive
    case destructive
}

enum NexusButtonSize: Sendable {
    case mini
    case compact
    case regular

    var height: CGFloat {
        switch self {
        case .mini: return 22
        case .compact: return 26
        case .regular: return 30
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .mini: return 7
        case .compact: return 10
        case .regular: return 12
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .mini: return 10.5
        case .compact: return 11.5
        case .regular: return 12
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .mini: return 10
        case .compact: return 11
        case .regular: return 11.5
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .mini: return 6.5
        case .compact, .regular: return 8
        }
    }
}

enum NexusButtonShape: Sendable {
    case roundedRect
    case capsule
}

/// Tactile pointer-down scale with Reduce Motion opacity fallback.
struct NexusInteractiveButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    var pressedScale: CGFloat = 0.975

    func makeBody(configuration: Configuration) -> some View {
        let isActivePress = configuration.isPressed && isEnabled
        configuration.label
            .scaleEffect(isActivePress ? (reduceMotion ? 1.0 : pressedScale) : 1.0)
            .opacity(isActivePress && reduceMotion ? 0.85 : 1.0)
            .animation(
                reduceMotion ? .easeOut(duration: 0.08) : .spring(response: 0.18, dampingFraction: 0.82),
                value: configuration.isPressed
            )
    }
}

struct NexusActionButtonDefaultLabel: View {
    let title: String
    let systemImage: String?
    let size: NexusButtonSize
    let weight: Font.Weight

    var body: some View {
        HStack(spacing: size == .mini ? 4 : 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: size.iconSize, weight: .semibold))
            }
            Text(title)
                .font(.system(size: size.fontSize, weight: weight))
                .lineLimit(1)
        }
    }
}

/// Unified Tahoe Liquid Glass action button replacing raw `.bordered` / `.borderedProminent` buttons.
struct NexusActionButton<Label: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    let variant: NexusButtonVariant
    let size: NexusButtonSize
    let shape: NexusButtonShape
    let isGlowing: Bool
    let fullWidth: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var isHovered: Bool = false

    init(
        variant: NexusButtonVariant = .secondary,
        size: NexusButtonSize = .compact,
        shape: NexusButtonShape = .roundedRect,
        isGlowing: Bool = false,
        fullWidth: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.variant = variant
        self.size = size
        self.shape = shape
        self.isGlowing = isGlowing
        self.fullWidth = fullWidth
        self.action = action
        self.label = label
    }

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var activeHover: Bool {
        isHovered && isEnabled
    }

    private var buttonShape: RoundedRectangle {
        switch shape {
        case .roundedRect:
            return RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        case .capsule:
            return RoundedRectangle(cornerRadius: NexusTokens.radiusPill, style: .continuous)
        }
    }

    var body: some View {
        Button(action: action) {
            label()
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, size.horizontalPadding)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: size.height)
                .background {
                    backgroundSurface
                }
                .overlay {
                    buttonShape
                        .strokeBorder(borderStyle, lineWidth: isHighContrast ? 1.0 : 0.75)
                }
                .shadow(
                    color: shadowColor,
                    radius: isGlowing && isEnabled ? 7 : 0,
                    x: 0,
                    y: 0
                )
                .contentShape(buttonShape)
        }
        .buttonStyle(NexusInteractiveButtonStyle())
        .opacity(isEnabled ? 1.0 : 0.48)
        .onHover { hovering in
            withAnimation(reduceMotion ? .easeOut(duration: 0.08) : .easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private var backgroundSurface: some View {
        if !isEnabled {
            buttonShape
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
        } else {
            switch variant {
            case .primary:
                buttonShape
                    .fill(
                        LinearGradient(
                            colors: [
                                NexusTokens.brandPrimaryHover,
                                NexusTokens.brandPrimary
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay {
                        if activeHover {
                            buttonShape
                                .fill(Color.white.opacity(0.12))
                        }
                    }
            case .secondary:
                buttonShape
                    .fill(
                        Color.primary.opacity(
                            colorScheme == .dark
                                ? (activeHover ? 0.16 : 0.10)
                                : (activeHover ? 0.10 : 0.06)
                        )
                    )
            case .subtleWarning:
                buttonShape
                    .fill(
                        NexusTokens.warning.opacity(
                            colorScheme == .dark
                                ? (activeHover ? 0.25 : 0.18)
                                : (activeHover ? 0.20 : 0.14)
                        )
                    )
            case .subtleLive:
                buttonShape
                    .fill(
                        NexusTokens.live.opacity(
                            colorScheme == .dark
                                ? (activeHover ? 0.25 : 0.18)
                                : (activeHover ? 0.20 : 0.14)
                        )
                    )
            case .destructive:
                buttonShape
                    .fill(
                        NexusTokens.danger.opacity(
                            colorScheme == .dark
                                ? (activeHover ? 0.23 : 0.15)
                                : (activeHover ? 0.18 : 0.12)
                        )
                    )
            }
        }
    }

    private var borderStyle: AnyShapeStyle {
        if !isEnabled {
            return AnyShapeStyle(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08))
        }
        switch variant {
        case .primary:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.white.opacity(activeHover ? 0.42 : 0.30),
                        Color.white.opacity(0.08)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        case .secondary:
            let base = NexusTokens.controlStroke(for: colorScheme, highContrast: isHighContrast)
            return AnyShapeStyle(
                activeHover
                    ? Color.primary.opacity(colorScheme == .dark ? 0.24 : 0.18)
                    : base
            )
        case .subtleWarning:
            return AnyShapeStyle(NexusTokens.warning.opacity(activeHover ? 0.54 : 0.38))
        case .subtleLive:
            return AnyShapeStyle(NexusTokens.live.opacity(activeHover ? 0.54 : 0.38))
        case .destructive:
            return AnyShapeStyle(NexusTokens.danger.opacity(activeHover ? 0.52 : 0.35))
        }
    }

    private var foregroundColor: Color {
        if !isEnabled {
            return Color.secondary
        }
        switch variant {
        case .primary:
            return Color.white
        case .secondary:
            return Color.primary
        case .subtleWarning:
            return NexusTokens.warningForeground(for: colorScheme)
        case .subtleLive:
            return NexusTokens.liveForeground(for: colorScheme)
        case .destructive:
            return NexusTokens.dangerForeground(for: colorScheme)
        }
    }

    private var shadowColor: Color {
        guard isGlowing && isEnabled else { return .clear }
        switch variant {
        case .primary:
            return NexusTokens.brandPrimaryHover.opacity(0.55)
        case .subtleWarning:
            return NexusTokens.warning.opacity(0.40)
        case .subtleLive:
            return NexusTokens.live.opacity(0.40)
        case .destructive:
            return NexusTokens.danger.opacity(0.40)
        case .secondary:
            return .clear
        }
    }
}

extension NexusActionButton where Label == NexusActionButtonDefaultLabel {
    init(
        _ title: String,
        systemImage: String? = nil,
        variant: NexusButtonVariant = .secondary,
        size: NexusButtonSize = .compact,
        shape: NexusButtonShape = .roundedRect,
        isGlowing: Bool = false,
        fullWidth: Bool = false,
        action: @escaping () -> Void
    ) {
        let weight: Font.Weight = (variant == .primary || variant == .subtleWarning || variant == .subtleLive) ? .semibold : .medium
        self.init(
            variant: variant,
            size: size,
            shape: shape,
            isGlowing: isGlowing,
            fullWidth: fullWidth,
            action: action
        ) {
            NexusActionButtonDefaultLabel(
                title: title,
                systemImage: systemImage,
                size: size,
                weight: weight
            )
        }
    }
}

/// Compact frosted glass icon-only button matching `NexusActionButton(.secondary)`.
struct NexusIconButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    let systemImage: String
    var dimension: CGFloat = 26
    var iconSize: CGFloat = 12
    var isActive: Bool = false
    var shape: NexusButtonShape = .roundedRect
    let action: () -> Void

    @State private var isHovered: Bool = false

    private var buttonShape: RoundedRectangle {
        switch shape {
        case .roundedRect:
            return RoundedRectangle(cornerRadius: 8, style: .continuous)
        case .capsule:
            return RoundedRectangle(cornerRadius: NexusTokens.radiusPill, style: .continuous)
        }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .frame(width: dimension, height: dimension)
                .background(
                    buttonShape.fill(fillColor)
                )
                .overlay(
                    buttonShape.strokeBorder(borderColor, lineWidth: 0.75)
                )
                .contentShape(buttonShape)
        }
        .buttonStyle(NexusInteractiveButtonStyle())
        .opacity(isEnabled ? 1.0 : 0.45)
        .onHover { hovering in
            withAnimation(reduceMotion ? .easeOut(duration: 0.08) : .easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return NexusTokens.accentForeground(for: colorScheme)
        }
        return isHovered ? .primary : .secondary
    }

    private var fillColor: Color {
        if isActive {
            return NexusTokens.brandPrimary.opacity(colorScheme == .dark ? 0.22 : 0.14)
        }
        return Color.primary.opacity(
            colorScheme == .dark
                ? (isHovered ? 0.16 : 0.10)
                : (isHovered ? 0.10 : 0.06)
        )
    }

    private var borderColor: Color {
        if isActive {
            return NexusTokens.brandPrimaryHover.opacity(0.48)
        }
        return NexusTokens.controlStroke(for: colorScheme, highContrast: colorSchemeContrast == .increased)
    }
}

/// Interactive frosted capsule toggle chip replacing raw checkboxes and mismatched toggle pills.
struct NexusChipToggle: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    let title: String
    let activeIcon: String
    let inactiveIcon: String
    let isOn: Bool
    var iconRotationWhenOff: Double = 0
    let onToggle: () -> Void

    @State private var isHovered: Bool = false

    init(
        title: String,
        activeIcon: String,
        inactiveIcon: String? = nil,
        isOn: Binding<Bool>,
        iconRotationWhenOff: Double = 0
    ) {
        self.title = title
        self.activeIcon = activeIcon
        self.inactiveIcon = inactiveIcon ?? activeIcon
        self.isOn = isOn.wrappedValue
        self.iconRotationWhenOff = iconRotationWhenOff
        self.onToggle = {
            isOn.wrappedValue.toggle()
        }
    }

    init(
        title: String,
        activeIcon: String,
        inactiveIcon: String? = nil,
        isOn: Bool,
        iconRotationWhenOff: Double = 0,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.activeIcon = activeIcon
        self.inactiveIcon = inactiveIcon ?? activeIcon
        self.isOn = isOn
        self.iconRotationWhenOff = iconRotationWhenOff
        self.onToggle = action
    }

    var body: some View {
        Button {
            withAnimation(NexusTokens.animation(reduceMotion: reduceMotion)) {
                onToggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isOn ? activeIcon : inactiveIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(isOn ? 0 : iconRotationWhenOff))
                Text(title)
                    .font(.system(size: 11.5, weight: isOn ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                Capsule(style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.75)
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(NexusInteractiveButtonStyle())
        .opacity(isEnabled ? 1.0 : 0.45)
        .onHover { hovering in
            withAnimation(reduceMotion ? .easeOut(duration: 0.08) : .easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    private var foregroundColor: Color {
        if isOn {
            return NexusTokens.accentForeground(for: colorScheme)
        }
        return isHovered ? Color.primary : Color.secondary
    }

    private var fillColor: Color {
        if isOn {
            return NexusTokens.brandPrimary.opacity(
                colorScheme == .dark
                    ? (isHovered ? 0.28 : 0.20)
                    : (isHovered ? 0.19 : 0.13)
            )
        }
        return Color.primary.opacity(
            colorScheme == .dark
                ? (isHovered ? 0.15 : 0.09)
                : (isHovered ? 0.10 : 0.055)
        )
    }

    private var borderColor: Color {
        if isOn {
            return NexusTokens.brandPrimaryHover.opacity(isHovered ? 0.62 : 0.46)
        }
        return NexusTokens.controlStroke(for: colorScheme, highContrast: colorSchemeContrast == .increased)
    }
}

/// Unified dropdown label chrome for SwiftUI `Menu` triggers sharing exact height, radius, glass fill,
/// border, and subtle chevron with `NexusActionButton(.secondary)`.
struct NexusMenuLabel: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    var systemImage: String? = nil
    var size: NexusButtonSize = .compact
    var shape: NexusButtonShape = .roundedRect
    var isAccent: Bool = false
    var minWidth: CGFloat? = nil

    @State private var isHovered: Bool = false

    private var menuShape: RoundedRectangle {
        switch shape {
        case .roundedRect:
            return RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        case .capsule:
            return RoundedRectangle(cornerRadius: NexusTokens.radiusPill, style: .continuous)
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: size.iconSize, weight: .semibold))
                    .foregroundStyle(iconForeground)
            }
            Text(title)
                .font(.system(size: size.fontSize, weight: isAccent ? .semibold : .medium))
                .foregroundStyle(textForeground)
                .lineLimit(1)

            if minWidth != nil {
                Spacer(minLength: 4)
            }

            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(isAccent ? iconForeground.opacity(0.85) : Color.secondary.opacity(0.85))
        }
        .padding(.horizontal, size.horizontalPadding)
        .frame(minWidth: minWidth, minHeight: size.height, maxHeight: size.height)
        .background(
            menuShape.fill(fillColor)
        )
        .overlay(
            menuShape.strokeBorder(borderColor, lineWidth: 0.75)
        )
        .contentShape(menuShape)
        .onHover { hovering in
            withAnimation(reduceMotion ? .easeOut(duration: 0.08) : .easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    private var textForeground: Color {
        isAccent ? NexusTokens.accentForeground(for: colorScheme) : Color.primary
    }

    private var iconForeground: Color {
        isAccent ? NexusTokens.accentForeground(for: colorScheme) : Color.secondary
    }

    private var fillColor: Color {
        if isAccent {
            return NexusTokens.brandPrimary.opacity(
                colorScheme == .dark
                    ? (isHovered ? 0.26 : 0.18)
                    : (isHovered ? 0.18 : 0.12)
            )
        }
        return Color.primary.opacity(
            colorScheme == .dark
                ? (isHovered ? 0.16 : 0.10)
                : (isHovered ? 0.10 : 0.06)
        )
    }

    private var borderColor: Color {
        if isAccent {
            return NexusTokens.brandPrimaryHover.opacity(isHovered ? 0.58 : 0.42)
        }
        let base = NexusTokens.controlStroke(for: colorScheme, highContrast: colorSchemeContrast == .increased)
        return isHovered
            ? Color.primary.opacity(colorScheme == .dark ? 0.24 : 0.18)
            : base
    }
}

/// Compact 32x18pt macOS Tahoe cyan-tinted capsule ToggleStyle.
struct NexusSwitchStyle: ToggleStyle {
    var activeTint: Color = NexusTokens.brandPrimary
    var activeHighlight: Color = NexusTokens.brandPrimaryHover
    var showsLabel: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        NexusSwitchBody(
            configuration: configuration,
            activeTint: activeTint,
            activeHighlight: activeHighlight,
            showsLabel: showsLabel
        )
    }
}

private struct NexusSwitchBody: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    let configuration: ToggleStyleConfiguration
    let activeTint: Color
    let activeHighlight: Color
    let showsLabel: Bool

    @State private var isHovered: Bool = false

    private let trackWidth: CGFloat = 32
    private let trackHeight: CGFloat = 18
    private let knobSize: CGFloat = 14

    var body: some View {
        HStack(spacing: showsLabel ? 6 : 0) {
            if showsLabel {
                configuration.label
            }

            Button {
                withAnimation(
                    reduceMotion
                        ? .easeOut(duration: NexusTokens.reducedDuration)
                        : .spring(response: 0.22, dampingFraction: 0.82)
                ) {
                    configuration.isOn.toggle()
                }
            } label: {
                ZStack {
                    Capsule(style: .continuous)
                        .fill(trackFill)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(trackBorder, lineWidth: 0.75)
                        )

                    Circle()
                        .fill(Color.white)
                        .frame(width: knobSize, height: knobSize)
                        .shadow(color: Color.black.opacity(0.24), radius: 1.5, x: 0, y: 0.75)
                        .offset(x: configuration.isOn ? 7 : -7)
                }
                .frame(width: trackWidth, height: trackHeight)
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovered = hovering
            }
            .accessibilityAddTraits(.isToggle)
        }
        .opacity(isEnabled ? 1.0 : 0.45)
    }

    private var trackFill: AnyShapeStyle {
        if configuration.isOn {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [activeHighlight, activeTint],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        return AnyShapeStyle(
            Color.primary.opacity(
                colorScheme == .dark
                    ? (isHovered ? 0.22 : 0.16)
                    : (isHovered ? 0.18 : 0.13)
            )
        )
    }

    private var trackBorder: Color {
        if configuration.isOn {
            return Color.white.opacity(0.24)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.14)
    }
}

/// Unified Tahoe Liquid Glass capsule segmented control matching `SettingsWindowView` and `LayoutBoardView`.
struct NexusSegmentedControl<Option: Identifiable & Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var badgeCount: ((Option) -> Int?)? = nil

    @State private var hoveredID: Option.ID? = nil

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { option in
                let isSelected = selection == option
                let isHovered = hoveredID == option.id && !isSelected

                Button {
                    withAnimation(NexusTokens.animation(reduceMotion: reduceMotion)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(title(option))
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                        if let count = badgeCount?(option) {
                            Text("\(count)")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .opacity(isSelected ? 0.88 : 0.62)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .foregroundStyle(isSelected ? Color.white : (isHovered ? Color.primary : Color.primary.opacity(0.86)))
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [NexusTokens.brandPrimaryHover, NexusTokens.brandPrimary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                                )
                        } else if isHovered {
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(NexusInteractiveButtonStyle(pressedScale: 0.97))
                .onHover { hovering in
                    hoveredID = hovering ? option.id : (hoveredID == option.id ? nil : hoveredID)
                }
            }
        }
        .padding(2.5)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(NexusTokens.subtleStroke(for: colorScheme), lineWidth: 0.75)
        )
    }
}
