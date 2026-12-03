import AppKit
import SwiftUI

/// Preview-only overrides let the renderer inspect accessibility fallbacks
/// without changing the user's macOS accessibility preferences.
struct CraftPreviewAccessibility {
    var reduceTransparency: Bool? = nil
    var reduceMotion: Bool? = nil
    var increasedContrast: Bool? = nil
}

private struct CraftPreviewAccessibilityKey: EnvironmentKey {
    static let defaultValue = CraftPreviewAccessibility()
}

extension EnvironmentValues {
    var craftPreviewAccessibility: CraftPreviewAccessibility {
        get { self[CraftPreviewAccessibilityKey.self] }
        set { self[CraftPreviewAccessibilityKey.self] = newValue }
    }
}

/// Pearl, cool blue, and lavender surfaces with readable adaptive accents.
enum CraftTheme {
    /// Secondary information on tinted cards must remain readable even when the window is inactive.
    static let detail = adaptiveColor(name: "CraftDetail", light: (0.25, 0.27, 0.34), dark: (0.84, 0.86, 0.92))
    /// Deep indigo in light appearances; luminous periwinkle in dark appearances.
    /// Both retain readable small accent text on the corresponding app surfaces.
    static let accent = Color(nsColor: NSColor(name: "CraftAccent") { appearance in
        switch appearance.bestMatch(from: [.accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua, .darkAqua, .aqua]) {
        case .accessibilityHighContrastDarkAqua:
            return NSColor(srgbRed: 225.0 / 255, green: 212.0 / 255, blue: 255.0 / 255, alpha: 1)
        case .accessibilityHighContrastAqua:
            return NSColor(srgbRed: 45.0 / 255, green: 51.0 / 255, blue: 155.0 / 255, alpha: 1)
        case .darkAqua:
            return NSColor(srgbRed: 184.0 / 255, green: 192.0 / 255, blue: 255.0 / 255, alpha: 1)
        default:
            return NSColor(srgbRed: 78.0 / 255, green: 82.0 / 255, blue: 188.0 / 255, alpha: 1)
        }
    })
    // Keep the daylight swatches stable while adapting decorative fills in dark mode.
    static let peach = adaptiveColor(name: "CraftPeach", light: (1.0, 0.73, 0.54), dark: (0.60, 0.49, 0.95))
    static let rose = adaptiveColor(name: "CraftRose", light: (0.93, 0.57, 0.62), dark: (0.67, 0.44, 0.87))
    static let lilac = adaptiveColor(name: "CraftLilac", light: (0.69, 0.65, 0.90), dark: (0.63, 0.69, 1.0))
    static let mint = Color(red: 0.36, green: 0.66, blue: 0.55)
    static let midnight = Color(red: 16.0 / 255, green: 20.0 / 255, blue: 34.0 / 255)
    static let midnightRaised = Color(red: 27.0 / 255, green: 33.0 / 255, blue: 51.0 / 255)
    static let midnightCard = Color(red: 34.0 / 255, green: 40.0 / 255, blue: 60.0 / 255)
    static let midnightViolet = Color(red: 32.0 / 255, green: 28.0 / 255, blue: 58.0 / 255)
    static let midnightGlow = Color(red: 0.26, green: 0.35, blue: 0.78)
    /// The decorative rose is intentionally pale. Interactive slider tracks
    /// need a stronger foreground against light material surfaces.
    static let warmthControl = Color(nsColor: NSColor(name: "CraftWarmthControl") { appearance in
        switch appearance.bestMatch(from: [.accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua, .darkAqua, .aqua]) {
        case .accessibilityHighContrastAqua:
            return NSColor(srgbRed: 0.52, green: 0.12, blue: 0.23, alpha: 1)
        case .darkAqua, .accessibilityHighContrastDarkAqua:
            return NSColor(srgbRed: 0.96, green: 0.66, blue: 0.72, alpha: 1)
        default:
            return NSColor(srgbRed: 0.66, green: 0.22, blue: 0.34, alpha: 1)
        }
    })

    private static func adaptiveColor(name: String, light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: name) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }
}

enum CraftAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Follow macOS"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// A still, softly colored canvas. Glass is supplied by macOS, not painted here.
struct CraftBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.craftPreviewAccessibility) private var preview

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        ZStack {
            if preview.reduceTransparency ?? reduceTransparency {
                if isDark {
                    CraftTheme.midnight
                } else {
                    Color(nsColor: .windowBackgroundColor)
                }
            } else {
                LinearGradient(
                    colors: isDark
                        ? [CraftTheme.midnightRaised, CraftTheme.midnight, CraftTheme.midnightViolet]
                        : [Color(red: 0.94, green: 0.96, blue: 0.99), Color(red: 0.95, green: 0.94, blue: 0.98)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(colors: [CraftTheme.midnightGlow.opacity(isDark ? 0.32 : 0.16), .clear],
                               center: UnitPoint(x: 0.08, y: 0.12), startRadius: 10, endRadius: 600)
                RadialGradient(colors: [CraftTheme.lilac.opacity(isDark ? 0.17 : 0.28), .clear],
                               center: UnitPoint(x: 0.8, y: 0.12), startRadius: 0, endRadius: 480)
                RadialGradient(colors: [CraftTheme.rose.opacity(isDark ? 0.13 : 0.15), .clear],
                               center: .bottomTrailing, startRadius: 20, endRadius: 620)
                RadialGradient(colors: [CraftTheme.mint.opacity(isDark ? 0.07 : 0.12), .clear],
                               center: .bottomLeading, startRadius: 0, endRadius: 460)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct CraftGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

private struct CraftGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.craftPreviewAccessibility) private var preview
    let cornerRadius: CGFloat
    let interactive: Bool
    let tinted: Bool

    private var isDark: Bool { colorScheme == .dark }
    private var glassTint: Color? {
        if tinted { return CraftTheme.accent.opacity(isDark ? 0.20 : 0.15) }
        return isDark ? CraftTheme.midnightRaised.opacity(0.28) : Color.white.opacity(0.08)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if preview.reduceTransparency ?? reduceTransparency {
            content
                .background(isDark ? CraftTheme.midnightRaised : Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(.primary.opacity((preview.increasedContrast ?? (contrast == .increased)) ? 0.4 : 0.13), lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.tint(glassTint)
                    .interactive(interactive && !(preview.reduceMotion ?? reduceMotion)), in: shape)
                .overlay(shape.strokeBorder((preview.increasedContrast ?? (contrast == .increased)) ? Color.primary.opacity(0.4) : Color.white.opacity(isDark ? 0.10 : 0.5), lineWidth: 0.75))
        } else {
            content
                .background(isDark ? CraftTheme.midnightRaised.opacity(0.25) : .clear, in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity((preview.increasedContrast ?? (contrast == .increased)) ? 0.4 : 0.10), lineWidth: 1))
        }
    }
}

private struct CraftCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.craftPreviewAccessibility) private var preview
    let cornerRadius: CGFloat

    private var opaque: Bool { preview.reduceTransparency ?? reduceTransparency }
    private var highContrast: Bool { preview.increasedContrast ?? (contrast == .increased) }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        surface(content: content)
            .overlay {
                shape.strokeBorder(
                    highContrast
                        ? Color.primary.opacity(0.4)
                        : Color.white.opacity(colorScheme == .dark ? 0.13 : 0.82),
                    lineWidth: highContrast ? 1 : 0.75
                )
            }
            .shadow(color: CraftTheme.midnight.opacity(highContrast || opaque ? 0 : colorScheme == .dark ? 0.12 : 0.055),
                    radius: 22, x: 0, y: 8)
    }

    @ViewBuilder
    private func surface(content: Content) -> some View {
        if opaque {
            content.background(colorScheme == .dark ? CraftTheme.midnightCard : Color(nsColor: .controlBackgroundColor), in: shape)
        } else {
            content
                .background(colorScheme == .dark ? CraftTheme.midnightCard.opacity(0.35) : Color.white.opacity(0.30), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(colorScheme == .dark ? 0.10 : 0.4), .clear],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
    }
}

/// The two mode fields share a large, quiet hit target and a visible focus ring.
struct CraftFieldButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.craftPreviewAccessibility) private var preview

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.08 : 0.035),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.primary.opacity((preview.increasedContrast ?? (contrast == .increased)) ? 0.45 : colorScheme == .dark ? 0.10 : 0.065), lineWidth: 1)
            }
    }
}

struct CraftTag: View {
    let title: String
    var symbol: String? = nil

    init(_ title: String, symbol: String? = nil) { self.title = title; self.symbol = symbol }

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
        }
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(CraftTheme.accent)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(CraftTheme.accent.opacity(0.085), in: Capsule())
        .fixedSize()
    }
}

private struct CraftFrostedButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    let prominent: Bool

    private var verticalPadding: CGFloat {
        switch controlSize { case .large, .extraLarge: return 9; case .small: return 5; case .mini: return 4; default: return 7 }
    }
    private var horizontalPadding: CGFloat {
        switch controlSize { case .large, .extraLarge: return 14; case .small: return 10; case .mini: return 8; default: return 12 }
    }

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if prominent {
                label(configuration).background {
                    Capsule()
                        .fill(LinearGradient(colors: [Color(red: 0.39, green: 0.40, blue: 0.76),
                                                      Color(red: 0.32, green: 0.34, blue: 0.68)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.26), lineWidth: 0.75))
                        .shadow(color: CraftTheme.accent.opacity(0.12), radius: 8, y: 3)
                }
            } else {
                label(configuration).craftGlass(cornerRadius: 40, interactive: true)
            }
        }
            .overlay(Capsule().fill(.black.opacity(configuration.isPressed ? 0.10 : 0)).allowsHitTesting(false))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.38)
    }

    private func label(_ configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: controlSize == .mini ? 10 : controlSize == .small ? 11 : 12, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.82))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
    }
}

private struct CraftButtonModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.craftPreviewAccessibility) private var preview
    let prominent: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if preview.reduceTransparency ?? reduceTransparency {
            if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
        } else if #available(macOS 26.0, *) {
            // Keep native composited glass for the surface, with explicit label
            // contrast across active/inactive windows on newer macOS builds.
            content.buttonStyle(CraftFrostedButtonStyle(prominent: prominent))
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

extension View {
    func craftGlass(cornerRadius: CGFloat = 24, interactive: Bool = false, tinted: Bool = false) -> some View {
        modifier(CraftGlassModifier(cornerRadius: cornerRadius, interactive: interactive, tinted: tinted))
    }

    func craftCard(cornerRadius: CGFloat = 24) -> some View {
        modifier(CraftCardModifier(cornerRadius: cornerRadius))
    }

    func craftButton(prominent: Bool = false) -> some View {
        modifier(CraftButtonModifier(prominent: prominent))
    }
}
