#if os(macOS)
import SwiftUI

// Liquid Glass helpers.
//
// On macOS 26, when built with Xcode 26 (Swift 6.2), these use Apple's Liquid Glass
// (`glassEffect`, `GlassEffectContainer`, the glass button styles). On macOS 14 and 15,
// or with an older compiler, they fall back to materials with a hairline edge and the
// standard bordered buttons. Sections use these helpers instead of checking versions
// themselves, so the fallback stays in one place.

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

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(glass, in: shape)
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

    private func fallback(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    switch material {
                    case .thin: shape.fill(.thinMaterial)
                    case .regular: shape.fill(.regularMaterial)
                    }
                    if let tint { shape.fill(tint) }
                }
            }
            .overlay {
                shape.stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
    }
}

private struct SimDeckButtonModifier: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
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
