import PorticCore
import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case library, catalog, downloads, search, settings
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .library: "Мои игры"
        case .catalog: "Каталог"
        case .downloads: "Загрузки"
        case .search: "Поиск"
        case .settings: "Настройки"
        }
    }

    var icon: String {
        switch self {
        case .library: "square.grid.2x2"
        case .catalog: Glyph.basket
        case .downloads: "arrow.down.to.line"
        case .search: "magnifyingglass"
        case .settings: Glyph.sliders
        }
    }
}

/// Куда можно перейти внутри раздела.
enum Route: Hashable {
    case game(String)
    case settings
    case licenses
    case license(LicenseText)
}

/// Навигация одна на всё приложение, поэтому при смене ширины окна (Split View) место не теряется.
@MainActor @Observable
final class Navigator {
    var section: Section = .library { didSet { if section != oldValue { path = [] } } }
    var path: [Route] = []

    func open(_ id: String) { path.append(.game(id)) }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @State private var navigator = Navigator()

    var body: some View {
        @Bindable var model = model
        Group {
            if width == .regular { WideRoot() } else { CompactRoot() }
        }
        .environment(navigator)
        .background(.black)
        .fullScreenCover(item: $model.playing) { game in
            GameScreen(installed: game).environment(model)
        }
        .alert("Не получилось", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            Button("Понятно") {}
        } message: {
            Text(model.alert ?? "")
        }
    }
}

/// Раздел со своими переходами. Системную шапку прячем: заголовки и кнопки у нас свои.
struct SectionStack<Overlay: View>: View {
    @Environment(Navigator.self) private var navigator
    @ViewBuilder var overlay: Overlay

    var body: some View {
        @Bindable var navigator = navigator
        NavigationStack(path: $navigator.path) {
            ZStack(alignment: .bottom) {
                Color.black.ignoresSafeArea()
                switch navigator.section {
                case .library: LibraryScreen()
                case .catalog: CatalogScreen(searching: false).id(Section.catalog)
                case .downloads: DownloadsScreen()
                case .search: CatalogScreen(searching: true).id(Section.search)
                case .settings: SettingsScreen(showsBack: false)
                }
                overlay
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                Group {
                    switch route {
                    case .game(let id): GameDetailScreen(id: id)
                    case .settings: SettingsScreen(showsBack: true)
                    case .licenses: LicensesScreen()
                    case .license(let license): LicenseScreen(license: license)
                    }
                }
                .toolbar(.hidden, for: .navigationBar)
            }
        }
    }
}

// MARK: - iPhone и узкое окно iPad

struct CompactRoot: View {
    var body: some View {
        SectionStack { TabBar() }
    }
}

struct TabBar: View {
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    private let tabs: [Section] = [.library, .catalog, .downloads]

    var body: some View {
        GlassGroup(spacing: 6) {
            HStack(spacing: 10) {
                HStack(spacing: 0) {
                    ForEach(tabs) { section in
                        Button { select(section) } label: { label(section) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(section.title)
                            .accessibilityIdentifier("tab-\(section.rawValue)")
                            .accessibilityAddTraits(selected == section ? .isSelected : [])
                    }
                }
                .padding(3)
                .glass(Capsule(), interactive: true)

                Button { select(.search) } label: {
                    Glyph(name: Section.search.icon, size: 20)
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(.white.opacity(navigator.section == .search ? 0.2 : 0), in: Circle().inset(by: 4))
                        .contentShape(Circle())
                        .glass(Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поиск")
                .accessibilityIdentifier("tab-search")
                .accessibilityAddTraits(navigator.section == .search ? .isSelected : [])
            }
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, 20.5)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            // Лёгкое затемнение снизу, чтобы подписи читались на любой обложке.
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .frame(height: 130)
                .allowsHitTesting(false)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private var selected: Section { navigator.section }

    private func select(_ section: Section) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { navigator.section = section }
    }

    private func label(_ section: Section) -> some View {
        VStack(spacing: 4) {
            Glyph(name: section.icon, size: 18).frame(height: 21)
            Text(section.title).font(11, .semibold, relativeTo: .caption2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .background {
            if selected == section {
                Capsule().fill(.white.opacity(0.2))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
                    .matchedGeometryEffect(id: "pill", in: pill)
            }
        }
        .contentShape(Capsule())
    }
}

// MARK: - iPad

struct WideRoot: View {
    static let sidebarWidth: CGFloat = 228
    static let sidebarMargin: CGFloat = 16.5

    var body: some View {
        SectionStack {}
            .environment(\.sidebarInset, Self.sidebarWidth + Self.sidebarMargin * 2)
            // Именно overlay: сайдбар держится за верх, и клавиатура его не сдвигает.
            .overlay(alignment: .topLeading) {
                Sidebar()
                    .frame(width: Self.sidebarWidth)
                    .padding(.leading, Self.sidebarMargin)
                    .padding(.top, 16)
                    .padding(.bottom, Self.sidebarMargin)
                    .ignoresSafeArea(.all, edges: .bottom)
            }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Portic")
                .font(28, .bold, relativeTo: .title, limit: 40)
                .padding(.horizontal, 17)
                .padding(.top, 24)
                .padding(.bottom, 17)
                .accessibilityAddTraits(.isHeader)

            ForEach(Section.allCases) { section in
                Button { navigator.section = section; navigator.path = [] } label: { row(section) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tab-\(section.rawValue)")
                    .accessibilityAddTraits(navigator.section == section ? .isSelected : [])
            }

            Spacer(minLength: 12)

            if let item = model.downloads.items.first, navigator.section != .downloads {
                Button { navigator.section = .downloads } label: { miniDownload(item) }
                    .buttonStyle(PressStyle())
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .glass(RoundedRectangle(cornerRadius: 38, style: .continuous))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func row(_ section: Section) -> some View {
        HStack(spacing: 14) {
            Glyph(name: section.icon, size: 18).frame(width: 24)
            Text(section.title).font(17, .semibold).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 48)
        .background {
            if navigator.section == section {
                Capsule().fill(.white.opacity(0.2))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
            }
        }
        .contentShape(Capsule())
    }

    private func miniDownload(_ item: DownloadManager.Item) -> some View {
        HStack(spacing: 12) {
            CoverThumb(game: item.game, width: 47, height: 59, radius: 12)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.game.title).font(15, .semibold).lineLimit(1)
                Text(item.status).font(13, relativeTo: .footnote).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                ProgressLine(value: item.fraction)
            }
        }
        .padding(10)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Системная шапка скрыта, а вместе с ней iOS выключает жест «назад» от края. Возвращаем его.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}
