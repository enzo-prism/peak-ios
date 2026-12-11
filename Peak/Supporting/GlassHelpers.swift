import SwiftUI

struct GlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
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

extension View {
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = Theme.Radius.card, tint: Color = Theme.glassTint, isInteractive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if isInteractive {
            controlSurface(shape: shape, tint: tint)
        } else {
            background(Theme.paper, in: shape)
                .overlay {
                    shape.strokeBorder(Theme.glassStroke, lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
        }
    }

    @ViewBuilder
    func glassCapsule(tint: Color = Theme.glassTint, isInteractive: Bool = true) -> some View {
        if isInteractive {
            controlSurface(shape: Capsule(), tint: tint)
        } else {
            // Map annotations and badges can sit over photography or map tiles.
            // Keep the lighter tint, with an opaque base for predictable text contrast.
            background(tint, in: Capsule())
                .background(Theme.paper, in: Capsule())
        }
    }

    @ViewBuilder
    private func controlSurface<S: Shape>(shape: S, tint: Color) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            background(GlassFallbackSurface(shape: shape, tint: tint))
        }
        #else
        background(GlassFallbackSurface(shape: shape, tint: tint))
        #endif
    }

    // Prominent buttons fill with the monochrome accent (ink/foam), so the
    // label must use the inverse text color in both color schemes.
    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if prominent {
                    self.buttonStyle(.glassProminent)
                        .foregroundStyle(Theme.textInverse)
                } else {
                    self.buttonStyle(.glass)
                }
            } else {
                if prominent {
                    self.buttonStyle(.borderedProminent)
                        .foregroundStyle(Theme.textInverse)
                } else {
                    self.buttonStyle(.bordered)
                }
            }
        #else
            if prominent {
                self.buttonStyle(.borderedProminent)
                    .foregroundStyle(Theme.textInverse)
            } else {
                self.buttonStyle(.bordered)
            }
        #endif
    }

    @ViewBuilder
    func glassInput(cornerRadius: CGFloat = Theme.Radius.input, tint: Color = Theme.glassDimTint) -> some View {
        self.glassCard(cornerRadius: cornerRadius, tint: tint, isInteractive: true)
    }

    @ViewBuilder
    func glassUnion(id: String, namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                self.glassEffectUnion(id: id, namespace: namespace)
            } else {
                self
            }
        #else
            self
        #endif
    }

    /// Collapses a `.searchable` field into a button that expands on tap (iOS 26
    /// space-saving behavior); no-op on earlier systems. Pass `false` when search
    /// is the screen's primary job (the dedicated Search tab).
    @ViewBuilder
    func searchMinimizeBehavior(_ enabled: Bool = true) -> some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *), enabled {
                self.searchToolbarBehavior(.minimize)
            } else {
                self
            }
        #else
            self
        #endif
    }

    /// Lets the Liquid Glass tab bar recede while scrolling down on iOS 26;
    /// no-op on earlier systems.
    @ViewBuilder
    func tabBarMinimizeOnScroll() -> some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                self.tabBarMinimizeBehavior(.onScrollDown)
            } else {
                self
            }
        #else
            self
        #endif
    }

    /// Inline navigation subtitle (iOS 26 toolbar). No-op on earlier systems so
    /// library detail can name the place/kind under "Spot" / "Gear" / "Buddy".
    @ViewBuilder
    func libraryNavigationSubtitle(_ text: String) -> some View {
        #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                self.navigationSubtitle(text)
            } else {
                self
            }
        #else
            self
        #endif
    }
}

private struct GlassFallbackSurface<S: Shape>: View {
    let shape: S
    let tint: Color

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        shape
            .fill(reduceTransparency ? AnyShapeStyle(Theme.background) : AnyShapeStyle(.ultraThinMaterial))
            .overlay(shape.fill(tint))
            .overlay(
                shape.stroke(Theme.glassStroke, lineWidth: 1)
            )
    }
}
