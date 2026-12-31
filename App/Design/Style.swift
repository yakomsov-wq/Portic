import SwiftUI

/// Системный шрифт нужного размера, который растёт вместе с Dynamic Type.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let limit: CGFloat

    init(size: CGFloat, weight: Font.Weight, relativeTo style: Font.TextStyle, limit: CGFloat) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.limit = limit
    }

    func body(content: Content) -> some View {
        content.font(.system(size: min(size, limit), weight: weight))
    }
}

extension View {
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body, limit: CGFloat = .infinity) -> some View {
        modifier(ScaledFont(size: size, weight: weight, relativeTo: style, limit: limit))
    }

    /// Мягкая тень под белым текстом, который лежит прямо на обложке.
    func readableOnCover() -> some View { shadow(color: .black.opacity(0.45), radius: 10, y: 1) }
}

/// Нажатие чуть уменьшает кнопку. При «Уменьшении движения» меняется только яркость.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Главная белая кнопка.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(17, .semibold)
            .foregroundStyle(.black)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(minHeight: 57)
            .background(.white.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

/// Второстепенная кнопка: тихая заливка, без стекла.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(17, .semibold)
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(.white.opacity(configuration.isPressed ? 0.22 : 0.13), in: Capsule())
            .contentShape(Capsule())
    }
}

/// Тонкая полоска прогресса, как на макете.
struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.white.opacity(0.22))
                .overlay(alignment: .leading) {
                    Capsule().fill(.white).frame(width: max(5, proxy.size.width * min(max(value, 0), 1)))
                }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// Сколько места слева занимает сайдбар. На айфоне ноль.
private struct SidebarInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    var sidebarInset: CGFloat {
        get { self[SidebarInsetKey.self] }
        set { self[SidebarInsetKey.self] = newValue }
    }
}
