import PorticCore
import SwiftUI

/// «Мои игры»: последняя игра на весь верх, остальные ниже.
struct LibraryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        if let last = model.lastGame {
            let others = model.recent.filter { $0.id != last.id }
            if width == .regular {
                WideLibrary(last: last, others: others)
            } else {
                CompactLibrary(last: last, others: others)
            }
        } else {
            EmptyLibrary()
        }
    }
}

private struct EmptyLibrary: View {
    @Environment(Navigator.self) private var navigator
    @Environment(\.sidebarInset) private var sidebar

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.2x2").font(.system(size: 44, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                .accessibilityHidden(true)
            Text("Здесь будут ваши игры").font(26, .bold, relativeTo: .title2)
            Text("Скачайте игру из каталога, и она запустится прямо в Portic, даже без интернета.")
                .font(17).foregroundStyle(.white.opacity(0.7))
            Button("Открыть каталог") { navigator.section = .catalog }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 12)
                .accessibilityIdentifier("open-catalog")
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .frame(maxWidth: 340)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.leading, sidebar)
        .padding(.bottom, sidebar == 0 ? 90 : 0)
        .overlay(alignment: .topLeading) {
            if sidebar == 0 { ScreenHeader(title: "Мои игры") { SettingsButton() } }
        }
    }
}

/// Заголовок экрана на айфоне и кнопка справа.
struct ScreenHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(30, .bold, relativeTo: .largeTitle, limit: 44)
                .foregroundStyle(.white)
                .readableOnCover()
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .frame(minHeight: 49)
        .padding(.leading, 23.5)
        .padding(.trailing, 20.5)
        .padding(.top, 8)
    }
}

struct SettingsButton: View {
    @Environment(Navigator.self) private var navigator
    var body: some View {
        GlassCircleButton(icon: Section.settings.icon, label: "Настройки") { navigator.path.append(.settings) }
            .accessibilityIdentifier("settings")
    }
}

// MARK: - iPhone

private struct CompactLibrary: View {
    let last: InstalledGame
    let others: [InstalledGame]
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            let full = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            // На макете обложка занимает 65% экрана, сетка начинается на 46 точек выше её края.
            let hero = min(max(full * 0.65, 440), 700)
            ScrollView {
                VStack(spacing: 0) {
                    heroView(height: hero, topInset: proxy.safeAreaInsets.top)
                    LazyVGrid(columns: columns, spacing: 13) {
                        ForEach(others) { item in
                            Button { navigator.open(item.id) } label: {
                                GameCard(game: item.game, status: model.hasUpdate(item.id) ? .update : nil)
                                    .aspectRatio(174 / 226, contentMode: .fit)
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityIdentifier("card-\(item.id)")
                        }
                    }
                    .padding(.horizontal, 20.5)
                    .padding(.top, -46)
                    .padding(.bottom, 120)
                }
            }
            .ignoresSafeArea()
            .scrollIndicators(.hidden)
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 13), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    private func heroView(height: CGFloat, topInset: CGFloat) -> some View {
        Button { navigator.open(last.id) } label: {
            Cover(game: last.game, kind: .tall, alignment: .top)
                .frame(height: height)
                .overlay {
                    LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .clear, location: 0.22),
                                           .init(color: .clear, location: 0.42), .init(color: .black.opacity(0.5), location: 0.68),
                                           .init(color: .black.opacity(0.8), location: 0.86), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(last.game.title), подробнее")
        .accessibilityIdentifier("last-game")
        .overlay(alignment: .top) {
            ScreenHeader(title: "Мои игры") { SettingsButton() }.padding(.top, topInset)
        }
        .overlay(alignment: .bottom) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(last.game.title).font(44, .bold, relativeTo: .largeTitle, limit: 60).lineLimit(2).minimumScaleFactor(0.6)
                    Text(Phrases.lastPlayed(model.history[last.id])).font(17).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
                }
                .foregroundStyle(.white)
                .readableOnCover()
                .allowsHitTesting(false)
                Spacer(minLength: 0)
                GlassCircleButton(icon: "play.fill", label: "Играть в \(last.game.title)", size: 75, iconSize: 26) { model.play(last.id) }
                    .accessibilityIdentifier("play-last")
            }
            .padding(.leading, 23.5)
            .padding(.trailing, 20.5)
            .padding(.bottom, 70)
        }
    }
}

// MARK: - iPad

private struct WideLibrary: View {
    let last: InstalledGame
    let others: [InstalledGame]
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.sidebarInset) private var sidebar

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width, height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom)
            ZStack(alignment: .topLeading) {
                backdrop
                if size.width > size.height {
                    landscape
                } else {
                    portrait(size)
                }
            }
            .overlay(alignment: .topTrailing) {
                ShareLink(item: last.game.sourceURL) { GlassCircleLabel(icon: "square.and.arrow.up", size: 49) }
                    .accessibilityLabel("Поделиться игрой \(last.game.title)")
                    .padding(.top, max(proxy.safeAreaInsets.top, 24) + 20)
                    .padding(.trailing, 28)
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
        }
    }

    private var backdrop: some View {
        Cover(game: last.game, kind: .wide, alignment: .top)
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.15), location: 0), .init(color: .clear, location: 0.3),
                                       .init(color: .black.opacity(0.3), location: 0.6), .init(color: .black.opacity(0.9), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay {
                LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .leading, endPoint: .center)
            }
    }

    private var landscape: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            titleRow
            if !others.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 16.5) {
                        ForEach(others) { card($0).frame(width: 217, height: 289) }
                    }
                }
                .contentMargins(.leading, sidebar, for: .scrollContent)
                .contentMargins(.trailing, 28, for: .scrollContent)
                .scrollIndicators(.hidden)
                .frame(height: 289)
            }
        }
        .padding(.bottom, 33)
    }

    private func portrait(_ size: CGSize) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                titleRow.padding(.top, size.height * 0.5)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 280), spacing: 16.5)], spacing: 16.5) {
                    ForEach(others) { card($0).aspectRatio(217 / 289, contentMode: .fit) }
                }
                .padding(.leading, sidebar)
                .padding(.trailing, 28)
            }
            .padding(.bottom, 33)
        }
        .scrollIndicators(.hidden)
    }

    private var titleRow: some View {
        HStack(alignment: .bottom, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Button { navigator.open(last.id) } label: {
                    Text(last.game.title).font(86, .bold, relativeTo: .largeTitle, limit: 110).lineLimit(1).minimumScaleFactor(0.4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("last-game")
                .accessibilityHint("Открыть страницу игры")
                Text(Phrases.lastPlayed(model.history[last.id])).font(19).foregroundStyle(.white.opacity(0.8))
            }
            .foregroundStyle(.white)
            .readableOnCover()
            Spacer(minLength: 0)
            Button { model.play(last.id) } label: {
                Label { Text(model.history[last.id] == nil ? "Играть" : "Продолжить") } icon: { Image(systemName: "play.fill") }
                    .labelStyle(TightLabelStyle())
                    .font(19, .semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 36)
                    .frame(minHeight: 64)
                    .contentShape(Capsule())
                    .glass(Capsule(), interactive: true)
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("play-last")
        }
        .padding(.leading, sidebar + 15)
        .padding(.trailing, 28)
    }

    private func card(_ item: InstalledGame) -> some View {
        Button { navigator.open(item.id) } label: {
            GameCard(game: item.game, status: model.hasUpdate(item.id) ? .update : nil)
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("card-\(item.id)")
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) { configuration.icon; configuration.title }
    }
}
