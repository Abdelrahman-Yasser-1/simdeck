#if os(macOS)
import AppKit
import SwiftUI

// Liquid Glass helpers.
//
// On macOS 26, when built with Xcode 26 (Swift 6.2), these use Apple's Liquid Glass
// (`glassEffect`, `GlassEffectContainer`, the glass button styles). On macOS 14 and 15,
// or with an older compiler, they fall back to materials with a hairline edge and the
// standard bordered buttons. Sections use these helpers instead of checking versions
// themselves, so the fallback stays in one place.

/// Opaque fallback shared by offscreen renders and the app’s Reduce transparency setting.
private struct SimDeckForceOpaqueKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var simDeckForceOpaque: Bool {
        get { self[SimDeckForceOpaqueKey.self] }
        set { self[SimDeckForceOpaqueKey.self] = newValue }
    }
}

enum SimDeckGlass {
    /// True when the Liquid Glass look is in use.
    static var isAvailable: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }
}

extension View {
    /// The background of a card: glass on macOS 26, a material with a hairline edge before.
    func simDeckCard(cornerRadius: CGFloat = 16, tint: Color? = nil) -> some View {
        modifier(SimDeckSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                                tint: tint, interactive: false, material: .thin))
    }

    /// Glass in any shape, for chips, toasts and round buttons.
    func simDeckGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(SimDeckSurface(shape: shape, tint: tint, interactive: interactive, material: .regular))
    }

    /// Applies chip glass only when `enabled`, so the same content can sit embedded
    /// inside a content card without gaining a nested surface.
    @ViewBuilder
    func simDeckChipChrome(_ enabled: Bool, cornerRadius: CGFloat = 12, interactive: Bool = true) -> some View {
        if enabled {
            simDeckGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                         interactive: interactive)
        } else {
            self
        }
    }

    /// A secondary button: glass on macOS 26, bordered before.
    func simDeckButtonStyle() -> some View {
        modifier(SimDeckButtonModifier(prominent: false))
    }

    /// The main action of a card: tinted glass on macOS 26, bordered prominent before.
    func simDeckProminentButton() -> some View {
        modifier(SimDeckButtonModifier(prominent: true))
    }
}

/// Groups glass shapes so they blend and morph together on macOS 26.
/// Before macOS 26 it just shows its content.
struct SimDeckGlassGroup<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

enum SimDeckFallbackMaterial {
    case thin, regular
}

private struct SimDeckSurface<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let material: SimDeckFallbackMaterial
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.simDeckForceOpaque) private var forceOpaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var opaque: Bool { reduceTransparency || forceOpaque }
    private var increasedContrast: Bool { contrast == .increased }

    private var borderColor: Color {
        Color.primary.opacity(increasedContrast ? 0.35 : 0.10)
    }

    private var borderWidth: CGFloat {
        increasedContrast ? 1 : 0.5
    }

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !opaque {
            content
                .glassEffect(glass, in: shape)
                .overlay {
                    if increasedContrast {
                        shape.stroke(Color.primary.opacity(0.35), lineWidth: 1)
                    }
                }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var glass: Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
    #endif

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    if opaque {
                        shape.fill(Color(nsColor: .controlBackgroundColor))
                    } else {
                        switch material {
                        case .thin: shape.fill(.thinMaterial)
                        case .regular: shape.fill(.regularMaterial)
                        }
                    }
                    if let tint { shape.fill(tint) }
                }
            }
            .overlay {
                shape.stroke(borderColor, lineWidth: borderWidth)
            }
    }
}

private struct SimDeckButtonModifier: ViewModifier {
    let prominent: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.simDeckForceOpaque) private var forceOpaque

    private var opaque: Bool { reduceTransparency || forceOpaque }

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !opaque {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

/// A quiet tinted badge for section headers: the colour hints at the section
/// without competing with the controls. On macOS 26 the surrounding card supplies
/// the glass, so the badge stays flat and legible in every appearance.
struct SimDeckSymbolBadge: View {
    let systemImage: String
    let color: Color
    var size: CGFloat = 20
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
        shape
            .fill(color.opacity(colorScheme == .dark ? 0.24 : 0.14))
            .overlay {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(color)
                    .symbolRenderingMode(.monochrome)
            }
            .overlay {
                shape.strokeBorder(color.opacity(colorScheme == .dark ? 0.30 : 0.20), lineWidth: 0.5)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A small rounded square with a white symbol on a colour, like the rows in System Settings.
struct SimDeckIconTile: View {
    let systemImage: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(color.gradient)
            .overlay {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
                    .symbolRenderingMode(.monochrome)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A round icon button: glass on macOS 26, a material circle before.
struct SimDeckCircleButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
                .simDeckGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
#endif
