import PorticCore
import SwiftUI

/// Каталог. Раздел «Поиск» это тот же каталог с открытой строкой поиска.
struct CatalogScreen: View {
    let searching: Bool
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.sidebarInset) private var sidebar
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @FocusState private var focused: Bool

    private var wide: Bool { sidebar > 0 }

    private var found: [Game] {
        let words = query.split(separator: " ")
        guard !words.isEmpty else { return model.catalog }
        return model.catalog.filter { game in
            words.allSatisfy { word in
                [game.title, game.author, game.summary].contains { $0.localizedStandardContains(word) }
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: searching ? "Поиск" : "Каталог") { EmptyView() }
                searchField
                content
            }
            .padding(.top, wide ? 16 : 0)
            .padding(.leading, sidebar)
            .padding(.trailing, wide ? 8 : 0)
            .padding(.bottom, wide ? 33 : 120)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await model.reloadCatalog() }
        .foregroundStyle(.white)
        .onAppear { if searching && model.catalogState == .ready { focused = true } }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
            TextField("", text: $query, prompt: Text("Название или автор").foregroundStyle(.white.opacity(0.6)))
                .font(17)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityLabel("Поиск по каталогу")
                .accessibilityIdentifier("search-field")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.white.opacity(0.6))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, query.isEmpty ? 18 : 4)
        .frame(minHeight: 50)
        .background(.white.opacity(0.12), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .frame(maxWidth: wide ? 460 : .infinity)
        .padding(.horizontal, 20.5)
    }

    @ViewBuilder private var content: some View {
        switch model.catalogState {
        case .loading:
            ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity).padding(.top, 90)
                .accessibilityLabel("Каталог загружается")
        case .failed(let reason):
            message("Каталог не открылся", reason) {
                Button("Повторить") { Task { await model.reloadCatalog() } }.buttonStyle(PrimaryButtonStyle())
            }
        case .ready where found.isEmpty:
            if query.isEmpty {
                message("В каталоге пока нет игр", "Проверьте адрес каталога в настройках.") { EmptyView() }
            } else {
                message("Ничего не нашлось", "Попробуйте другое слово.") { EmptyView() }
            }
        case .ready:
            LazyVGrid(columns: columns, spacing: wide ? 16.5 : 13) {
                ForEach(found) { game in
                    Button { focused = false; navigator.open(game.id) } label: {
                        GameCard(game: game, status: status(of: game)).aspectRatio(174 / 226, contentMode: .fit)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("catalog-\(game.id)")
                }
            }
            .padding(.horizontal, 20.5)
        }
    }

    private var columns: [GridItem] {
        if wide { return [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 280 : 200, maximum: 300), spacing: 16.5)] }
        return Array(repeating: GridItem(.flexible(), spacing: 13), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    private func status(of game: Game) -> GameCard.Status {
        if let item = model.downloads.item(game.id) { return .note(item.status) }
        if model.hasUpdate(game.id) { return .update }
        return model.installed(game.id) != nil ? .installed : .note(Phrases.size(game.size))
    }

    private func message<Action: View>(_ title: LocalizedStringKey, _ text: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(spacing: 10) {
            Text(title).font(22, .bold, relativeTo: .title2)
            Text(text).font(17).foregroundStyle(.white.opacity(0.7))
            action().padding(.top, 10)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 80)
    }
}
