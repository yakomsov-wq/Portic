import PorticCore
import SwiftUI

struct SettingsScreen: View {
    let showsBack: Bool
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.sidebarInset) private var sidebar

    @State private var address = ""
    @State private var check: Check = .idle
    @State private var cacheSize: Int64 = 0

    private enum Check: Equatable { case idle, running, done(String), failed(String) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                catalog
                cache
                about
            }
            .frame(maxWidth: sidebar > 0 ? 680 : .infinity, alignment: .leading)
            .padding(.leading, sidebar)
            .padding(.top, sidebar > 0 ? 16 : 0)
            .padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            address = model.catalogURL.absoluteString
            measureCache()
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            if showsBack { BackButton() }
            Text("Настройки").font(30, .bold, relativeTo: .largeTitle, limit: 44).accessibilityAddTraits(.isHeader)
        }
        .frame(minHeight: 49)
        .padding(.horizontal, 20.5)
        .padding(.top, 8)
    }

    private var catalog: some View {
        SettingsGroup(title: "Адрес каталога", note: "Portic берёт список игр по этой ссылке. Можно указать свой catalog.json.") {
            VStack(alignment: .leading, spacing: 14) {
                TextField("https://", text: $address, axis: .vertical)
                    .font(16)
                    .lineLimit(1...4)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: address) { _, new in
                        // Многострочное поле: ввод вместо переноса строки проверяет адрес.
                        if new.contains("\n") { address = new.replacingOccurrences(of: "\n", with: ""); save() }
                        else if check != .running { check = .idle }
                    }
                    .accessibilityLabel("Адрес каталога")
                    .accessibilityIdentifier("catalog-address")
                switch check {
                case .idle: EmptyView()
                case .running: ProgressView().tint(.white)
                case .done(let text): Label(text, systemImage: "checkmark").font(15, relativeTo: .subheadline)
                case .failed(let text): Label(text, systemImage: "exclamationmark.triangle").font(15, relativeTo: .subheadline)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { catalogButtons }
                    VStack(alignment: .leading, spacing: 10) { catalogButtons }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder private var catalogButtons: some View {
        Button("Сохранить") { save() }
            .buttonStyle(QuietButtonStyle())
            .disabled(check == .running)
            .accessibilityIdentifier("save-catalog")
        if address != AppModel.defaultCatalogURL.absoluteString {
            Button("Вернуть обычный") {
                address = AppModel.defaultCatalogURL.absoluteString
                save()
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(check == .running)
        }
    }

    private var cache: some View {
        SettingsGroup(title: "Кэш", note: "Картинки из каталога. Игры, их обложки и сохранения не удаляются.") {
            HStack {
                Text(cacheSize == 0 ? "Пусто" : "Занимает \(Phrases.size(cacheSize))").font(17)
                Spacer()
                Button("Очистить") {
                    model.clearCache()
                    measureCache()
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(cacheSize == 0)
                .opacity(cacheSize == 0 ? 0.5 : 1)
                .accessibilityIdentifier("clear-cache")
            }
            .padding(16)
        }
    }

    private var about: some View {
        SettingsGroup(title: "О приложении", note: nil) {
            VStack(spacing: 0) {
                HStack {
                    Text("Версия")
                    Spacer()
                    Text(Bundle.main.versionText).foregroundStyle(.white.opacity(0.65)).accessibilityIdentifier("version")
                }
                .font(17).padding(16)
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.leading, 16)
                NavigationLink(value: Route.licenses) { SettingsRow(title: "Лицензии", icon: "chevron.right") }
                    .accessibilityIdentifier("licenses")
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.leading, 16)
                Link(destination: URL(string: "https://github.com/\(Bundle.main.repository)")!) {
                    SettingsRow(title: "Исходный код", icon: "arrow.up.right")
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func measureCache() {
        Task {
            cacheSize = await Task.detached { GameLibrary.size(of: Storage.cache) }.value
        }
    }

    private func save() {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        address = text
        guard let url = URL(string: text), url.isAllowedForDownload else {
            check = .failed("Адрес должен начинаться с https://")
            return
        }
        check = .running
        Task {
            do {
                try await model.useCatalog(at: url)
                let count = model.catalog.count
                check = .done("Каталог открылся: \(count) \(Phrases.plural(count, "игра", "игры", "игр"))")
            } catch {
                check = .failed(AppModel.explain(error))
            }
        }
    }
}

struct BackButton: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        GlassCircleButton(icon: "chevron.left", label: "Назад") { dismiss() }.accessibilityIdentifier("back")
    }
}

struct SettingsRow: View {
    let title: String
    var detail: String?
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(17)
                if let detail { Text(detail).font(14, relativeTo: .footnote).foregroundStyle(.white.opacity(0.65)) }
            }
            Spacer(minLength: 0)
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .contentShape(Rectangle())
    }
}

struct SettingsGroup<Content: View>: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(20, .bold, relativeTo: .title3).padding(.horizontal, 3).accessibilityAddTraits(.isHeader)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            if let note { Text(note).font(14, relativeTo: .footnote).foregroundStyle(.white.opacity(0.65)).padding(.horizontal, 3) }
        }
        .padding(.horizontal, 20.5)
    }
}

// MARK: - Лицензии

struct LicenseText: Hashable, Identifiable {
    var title: String
    var detail: String
    var text: String
    var link: URL?
    var id: String { title }
}

struct LicensesScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.sidebarInset) private var sidebar

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                HStack(spacing: 14) {
                    BackButton()
                    Text("Лицензии").font(30, .bold, relativeTo: .largeTitle, limit: 44).accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 20.5)
                .padding(.top, 8)
                list("Приложение", app)
                if !games.isEmpty { list("Игры", games) }
            }
            .frame(maxWidth: sidebar > 0 ? 680 : .infinity, alignment: .leading)
            .padding(.leading, sidebar)
            .padding(.top, sidebar > 0 ? 16 : 0)
            .padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
    }

    private func list(_ title: LocalizedStringKey, _ items: [LicenseText]) -> some View {
        SettingsGroup(title: title, note: nil) {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    NavigationLink(value: Route.license(item)) { SettingsRow(title: item.title, detail: item.detail, icon: "chevron.right") }
                        .buttonStyle(.plain)
                    if item != items.last { Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.leading, 16) }
                }
            }
        }
    }

    private var app: [LicenseText] {
        [("Portic", "MIT", "LICENSE-Portic"), ("ZIPFoundation", "MIT, Thomas Zoechling", "LICENSE-ZIPFoundation")].map { title, detail, file in
            let text = Bundle.main.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            return LicenseText(title: title, detail: detail, text: text ?? detail)
        }
    }

    /// У скачанных игр показываем текст из архива, у остальных имя лицензии и ссылку на исходники.
    private var games: [LicenseText] {
        let all = model.catalog + model.installed.map(\.game).filter { game in !model.catalog.contains { $0.id == game.id } }
        return all.map { game in
            let file = model.library.contentURL(for: game.id).appendingPathComponent("LICENSE.txt")
            let text = try? String(contentsOf: file, encoding: .utf8)
            return LicenseText(title: game.title, detail: "\(game.license), \(game.author)",
                               text: text ?? "Лицензия: \(game.license)\nАвтор: \(game.author)\n\nПолный текст лежит внутри архива игры и появится здесь после скачивания.",
                               link: game.sourceURL)
        }
    }
}

struct LicenseScreen: View {
    let license: LicenseText
    @Environment(\.sidebarInset) private var sidebar

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    BackButton()
                    Text(license.title).font(26, .bold, relativeTo: .largeTitle, limit: 40).accessibilityAddTraits(.isHeader)
                }
                if let link = license.link {
                    Link(destination: link) { Label("Исходники", systemImage: "arrow.up.right") }.buttonStyle(QuietButtonStyle())
                }
                Text(license.text).font(15, relativeTo: .subheadline).foregroundStyle(.white.opacity(0.85)).textSelection(.enabled)
            }
            .frame(maxWidth: sidebar > 0 ? 680 : .infinity, alignment: .leading)
            .padding(.horizontal, 20.5)
            .padding(.leading, sidebar)
            .padding(.top, sidebar > 0 ? 24 : 8)
            .padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
    }
}
