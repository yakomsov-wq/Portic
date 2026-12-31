import PorticCore
import SwiftUI

/// Обложка игры, заполняет всё отведённое место. Пока грузится, на её месте тёмный фон с первой буквой.
struct Cover: View {
    let game: Game
    var kind: CoverKind = .card
    /// Какая часть картинки должна остаться в кадре, если она не помещается.
    var alignment: Alignment = .center

    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let pixels = max(proxy.size.width, proxy.size.height) * scale
            ZStack(alignment: alignment) {
                Color(white: 0.1)
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
                        .transition(.opacity)
                } else {
                    Text(game.title.prefix(1))
                        .font(.system(size: min(proxy.size.width, proxy.size.height) * 0.4, weight: .bold))
                        .foregroundStyle(.white.opacity(0.15))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .task(id: "\(kind.url(of: game).absoluteString) \(Int(pixels / 200))") {
                let loaded = await model.covers.image(of: game, kind, pixels: pixels)
                withAnimation(reduceMotion || image != nil ? nil : .easeOut(duration: 0.25)) { image = loaded ?? image }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Маленькая обложка в списках.
struct CoverThumb: View {
    let game: Game
    var width: CGFloat = 53
    var height: CGFloat = 65
    var radius: CGFloat = 13

    var body: some View {
        Cover(game: game)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Карточка игры в сетке: обложка и название поверх затемнения.
struct GameCard: View {
    let game: Game
    var status: Status?

    enum Status: Equatable {
        case note(String), installed, update

        var text: String {
            switch self {
            case .note(let text): text
            case .installed: "Скачано"
            case .update: "Есть обновление"
            }
        }

        var icon: String? {
            switch self {
            case .note: nil
            case .installed: "checkmark"
            case .update: "arrow.triangle.2.circlepath"
            }
        }
    }

    var body: some View {
        Cover(game: game)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.35), location: 0.72),
                                       .init(color: .black.opacity(0.8), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title)
                        .font(17, .semibold, relativeTo: .headline)
                        .lineLimit(2)
                    if let status {
                        HStack(spacing: 5) {
                            if let icon = status.icon { Image(systemName: icon).font(.system(size: 11, weight: .bold)) }
                            Text(status.text).font(14, relativeTo: .subheadline)
                        }
                        .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .foregroundStyle(.white)
                .readableOnCover()
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status.map { "\(game.title), \($0.text)" } ?? game.title)
            .accessibilityAddTraits(.isButton)
    }
}
