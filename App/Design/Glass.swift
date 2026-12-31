import SwiftUI

/// Единственное место, где решается, как выглядит стекло.
///
/// iOS 26 и новее: настоящий Liquid Glass. iOS 17–25: ultraThinMaterial с тонкой светлой обводкой.
/// При «Уменьшении прозрачности» вместо стекла сплошной тёмный фон.
/// Стекло только для плавающих элементов: таб-бар, круглые кнопки, карточки загрузок, панель игры, сайдбар.
struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive = false
    /// Насколько затемнить стекло. Там, где на нём много текста, нужно больше.
    var dim = 0.12
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(white: 0.12), in: shape)
                .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.8 : 0.35), lineWidth: 1))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(.black.opacity(dim)).interactive(interactive), in: shape)
        } else {
            content
                .background(.black.opacity(dim), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.14), .white.opacity(0.32)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
        }
    }
}

extension View {
    func glass<S: InsettableShape>(_ shape: S, interactive: Bool = false, dim: Double = 0.12) -> some View {
        modifier(GlassSurface(shape: shape, interactive: interactive, dim: dim))
    }
}

/// Соседние стеклянные элементы рисуются вместе, как того требует Liquid Glass.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Круглая стеклянная кнопка с одним значком.
struct GlassCircleButton: View {
    let icon: String
    let label: LocalizedStringKey
    var size: CGFloat = 49
    var iconSize: CGFloat = 18
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            GlassCircleLabel(icon: icon, size: size, iconSize: iconSize)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

struct GlassCircleLabel: View {
    let icon: String
    var size: CGFloat = 49
    var iconSize: CGFloat = 18

    var body: some View {
        Glyph(name: icon, size: iconSize)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .contentShape(Circle())
            .glass(Circle(), interactive: true)
    }
}
