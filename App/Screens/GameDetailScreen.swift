import PorticCore
import SwiftUI

/// Страница игры: обложка на весь экран и стеклянная панель снизу.
struct GameDetailScreen: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sidebarInset) private var sidebar
    @State private var confirmsRemoval = false

    private var wide: Bool { sidebar > 0 }

    var body: some View {
        if let game = model.game(id) {
            GeometryReader { proxy in
                let height = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer(minLength: height * (wide ? 0.3 : 0.4))
                        GamePanel(game: game, confirmsRemoval: $confirmsRemoval)
                            .frame(maxWidth: wide ? 480 : 560)
                    }
                    .padding(.leading, sidebar)
                    .padding(.horizontal, wide ? 0 : 13)
                    .padding(.bottom, wide ? WideRoot.sidebarMargin : 27)
                    .frame(maxWidth: .infinity, minHeight: height, alignment: wide ? .leading : .center)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .ignoresSafeArea()
                .background { backdrop(game) }
            }
            .overlay(alignment: .top) {
                HStack {
                    GlassCircleButton(icon: "chevron.left", label: "Назад") { dismiss() }
                        .accessibilityIdentifier("back")
                    Spacer()
                    ShareLink(item: game.sourceURL) { GlassCircleLabel(icon: "square.and.arrow.up") }
                        .accessibilityLabel("Поделиться игрой \(game.title)")
                }
                .padding(.leading, wide ? sidebar : 20.5)
                .padding(.trailing, wide ? 28 : 20.5)
                .padding(.top, wide ? 20 : 8)
            }
            .confirmationDialog("Удалить «\(game.title)»?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                Button("Удалить, сохранения оставить", role: .destructive) { remove(withSaves: false) }
                Button("Удалить вместе с сохранениями", role: .destructive) { remove(withSaves: true) }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Игру можно будет скачать снова.")
            }
        } else {
            VStack(spacing: 16) {
                Text("Этой игры больше нет в каталоге").font(20, .semibold)
                Button("Назад") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
        }
    }

    private func backdrop(_ game: Game) -> some View {
        Cover(game: game, kind: wide ? .wide : .tall, alignment: wide ? .center : .top)
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.2), location: 0), .init(color: .clear, location: 0.18),
                                       .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.75), location: 0.85),
                                       .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
    }

    private func remove(withSaves: Bool) {
        Task { await model.remove(id, withSaves: withSaves) }
    }
}

private struct GamePanel: View {
    let game: Game
    @Binding var confirmsRemoval: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(game.title)
                .font(40, .bold, relativeTo: .largeTitle, limit: 56)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("game-title")
            Text(game.summary)
                .font(17)
                .lineSpacing(3)
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            facts.padding(.top, 20)
            GameActions(game: game, confirmsRemoval: $confirmsRemoval).padding(.top, 22)
        }
        .foregroundStyle(.white)
        .padding(22)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(RoundedRectangle(cornerRadius: 42, style: .continuous), dim: 0.24)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var facts: some View {
        let first = [("Управление", game.controls), ("Интернет", game.needsInternet ? "Нужен" : "Не нужен"), ("Лицензия", game.license)]
        let second = [("Автор", game.author), ("Версия", model.installed(game.id)?.game.version ?? game.version)]
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(first + second, id: \.0) { fact($0.0, $0.1) }
                source
            }
        } else {
            // Обычно каждое значение помещается в одну строку, как на макете. Длинные переносим.
            ViewThatFits(in: .horizontal) {
                factGrid(first, second, oneLine: true)
                factGrid(first, second, oneLine: false)
            }
        }
    }

    private func factGrid(_ first: [(String, String)], _ second: [(String, String)], oneLine: Bool) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 14) {
            GridRow { ForEach(first, id: \.0) { fact($0.0, $0.1).fixedSize(horizontal: oneLine, vertical: false) } }
            GridRow {
                ForEach(second, id: \.0) { fact($0.0, $0.1).fixedSize(horizontal: oneLine, vertical: false) }
                source
            }
        }
    }

    private func fact(_ name: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(14, relativeTo: .footnote).foregroundStyle(.white.opacity(0.65))
            Text(value).font(15, .semibold, relativeTo: .subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func fact(_ name: String, _ value: String) -> some View { fact(LocalizedStringKey(name), value) }

    private var source: some View {
        Link(destination: game.sourceURL) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Исходники").font(14, relativeTo: .footnote).foregroundStyle(.white.opacity(0.65))
                HStack(spacing: 4) {
                    Text("Открыть").font(15, .semibold, relativeTo: .subheadline)
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold))
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Исходники игры, откроются в браузере")
    }
}

/// Кнопка меняется вместе с состоянием: Скачать, прогресс, Играть, Обновить.
private struct GameActions: View {
    let game: Game
    @Binding var confirmsRemoval: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        let installed = model.installed(game.id), item = model.downloads.item(game.id)
        VStack(spacing: 12) {
            if let item {
                DownloadButton(item: item)
                if installed != nil {
                    Button("Играть в старую версию") { model.play(game.id) }.buttonStyle(QuietButtonStyle())
                }
            } else if let installed {
                HStack(spacing: 12) {
                    if model.hasUpdate(game.id) {
                        main("Обновить, \(Phrases.size(game.size))", icon: "arrow.triangle.2.circlepath", id: "update") { model.downloads.start(game) }
                    } else {
                        main("Играть", icon: "play.fill", id: "play") { model.play(game.id) }
                    }
                    Button { confirmsRemoval = true } label: {
                        Image(systemName: "trash").font(.system(size: 18, weight: .semibold))
                            .frame(width: 57, height: 57)
                            .background(.white.opacity(0.14), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Удалить игру, занимает \(Phrases.size(installed.diskSize))")
                    .accessibilityIdentifier("remove")
                }
                if model.hasUpdate(game.id) {
                    Button("Играть") { model.play(game.id) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("play")
                }
            } else if GameRunnerFactory.canRun(game.engine) {
                main("Скачать, \(Phrases.size(game.size))", icon: "arrow.down.to.line", id: "download") { model.downloads.start(game) }
            } else {
                Text("Нужна более новая версия Portic: эта пока не умеет запускать такие игры.")
                    .font(15, relativeTo: .subheadline)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
    }

    private func main(_ title: LocalizedStringKey, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18, weight: .bold))
                Text(title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier(id)
    }
}

/// Ход загрузки в виде кнопки: белая заливка растёт слева направо. Рядом отмена.
private struct DownloadButton: View {
    let item: DownloadManager.Item
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                label.foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 57)
                    .background(.white.opacity(0.16))
                    .overlay {
                        // Та же подпись чёрным по белому, видна только на заполненной части.
                        label.foregroundStyle(.black)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.white)
                            .mask(alignment: .leading) {
                                GeometryReader { proxy in Rectangle().frame(width: proxy.size.width * fraction) }
                            }
                    }
                .clipShape(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .disabled(item.phase == .installing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(actionName)
            .accessibilityValue(item.status)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("download-progress")

            if item.phase != .installing {
                Button { model.downloads.cancel(item.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .semibold))
                        .frame(width: 57, height: 57)
                        .background(.white.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Отменить загрузку")
            }
        }
    }

    private var failed: Bool { if case .failed = item.phase { true } else { false } }
    private var fraction: Double { item.phase == .installing ? 1 : failed ? 0 : item.fraction }

    private var label: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .bold))
            Text(item.status).font(17, .semibold).monospacedDigit().lineLimit(2).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 20)
    }

    private var icon: String {
        switch item.phase {
        case .downloading: "pause.fill"
        case .paused: "play.fill"
        case .installing: "hourglass"
        case .failed: "arrow.clockwise"
        }
    }

    private var actionName: LocalizedStringKey {
        switch item.phase {
        case .downloading: "Поставить загрузку на паузу"
        case .paused: "Продолжить загрузку"
        case .installing: "Установка"
        case .failed: "Повторить загрузку"
        }
    }

    private func toggle() { model.downloads.toggle(item, latest: model.game(item.id)) }
}

extension DownloadManager {
    /// Пауза, продолжение или повтор, смотря что происходит с загрузкой.
    func toggle(_ item: Item, latest: Game?) {
        switch item.phase {
        case .downloading: pause(item.id)
        case .paused: resume(item.id)
        case .failed: start(latest ?? item.game)
        case .installing: break
        }
    }
}
