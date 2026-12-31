import PorticCore
import SwiftUI

/// Загрузки: активные сверху на стеклянных карточках, ниже установленные игры и свободное место.
struct DownloadsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.sidebarInset) private var sidebar

    private var wide: Bool { sidebar > 0 }

    var body: some View {
        let items = model.downloads.items
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: "Загрузки") { EmptyView() }
                if !items.isEmpty {
                    GlassGroup(spacing: 6) {
                        VStack(spacing: 13) {
                            ForEach(items) { DownloadCard(item: $0) }
                        }
                    }
                    .frame(maxWidth: wide ? 560 : .infinity)
                    .padding(.horizontal, wide ? 20.5 : 14.5)
                    // На макете карточки лежат на обложке, поэтому сверху оставляем место для неё.
                    .padding(.top, 90)
                }
                installedList.padding(.top, items.isEmpty ? 22 : 34)
            }
            .padding(.top, wide ? 16 : 0)
            .padding(.leading, sidebar)
            .padding(.bottom, wide ? 33 : 120)
            .background(alignment: .top) { if let first = items.first { backdrop(first.game) } }
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(.white)
        .onAppear { model.refreshFreeSpace() }
    }

    private func backdrop(_ game: Game) -> some View {
        Cover(game: game, kind: wide ? .wide : .tall, alignment: .top)
            .frame(height: wide ? 620 : 560)
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.25),
                                       .init(color: .clear, location: 0.55), .init(color: .black, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
            .padding(.top, -120)
    }

    @ViewBuilder private var installedList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(UIDevice.current.userInterfaceIdiom == .pad ? "На айпаде" : "На айфоне")
                    .font(20, .bold, relativeTo: .title3)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                Text("Свободно \(Phrases.size(model.freeSpace))").font(15, relativeTo: .subheadline).foregroundStyle(.white.opacity(0.65))
            }
            .padding(.horizontal, 3)

            if model.installed.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Скачанных игр пока нет.").font(17).foregroundStyle(.white.opacity(0.7))
                    if model.downloads.items.isEmpty {
                        Button("Открыть каталог") { navigator.section = .catalog }.buttonStyle(QuietButtonStyle())
                    }
                }
                .padding(.horizontal, 3)
                .padding(.top, 10)
            } else {
                ForEach(model.recent) { InstalledRow(installed: $0) }
            }
        }
        .frame(maxWidth: wide ? 760 : .infinity, alignment: .leading)
        .padding(.leading, 20.5)
        .padding(.trailing, 20.5)
    }
}

private struct DownloadCard: View {
    let item: DownloadManager.Item
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        HStack(spacing: 14) {
            Button { navigator.open(item.id) } label: {
                HStack(spacing: 14) {
                    CoverThumb(game: item.game, width: 64, height: 80, radius: 17)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.game.title).font(17, .semibold).lineLimit(1)
                        Text(item.status).font(14.5, relativeTo: .subheadline).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.75)).lineLimit(2)
                        ProgressLine(value: item.fraction).padding(.top, 3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("active-\(item.id)")

            if item.phase != .installing {
                HStack(spacing: 0) {
                    icon(toggleIcon, toggleName) { model.downloads.toggle(item, latest: model.game(item.id)) }
                        .accessibilityIdentifier("toggle-\(item.id)")
                    icon("xmark", "Отменить загрузку: \(item.game.title)") { model.downloads.cancel(item.id) }
                        .accessibilityIdentifier("cancel-\(item.id)")
                }
            }
        }
        .padding(12)
        .padding(.trailing, 2)
        .frame(minHeight: 104)
        .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private func icon(_ name: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 17, weight: .bold)).frame(width: 42, height: 56).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private var toggleIcon: String {
        switch item.phase {
        case .downloading: "pause.fill"
        case .failed: "arrow.clockwise"
        default: "play.fill"
        }
    }

    private var toggleName: LocalizedStringKey {
        switch item.phase {
        case .downloading: "Пауза: \(item.game.title)"
        case .failed: "Повторить: \(item.game.title)"
        default: "Продолжить: \(item.game.title)"
        }
    }
}

private struct InstalledRow: View {
    let installed: InstalledGame
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        HStack(spacing: 14) {
            Button { navigator.open(installed.id) } label: {
                HStack(spacing: 14) {
                    CoverThumb(game: installed.game)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(installed.game.title).font(17, .semibold)
                        Text(model.hasUpdate(installed.id) ? "\(Phrases.size(installed.diskSize)), есть обновление" : Phrases.size(installed.diskSize))
                            .font(14.5, relativeTo: .subheadline).foregroundStyle(.white.opacity(0.65))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("installed-\(installed.id)")

            Button { model.play(installed.id) } label: {
                Image(systemName: "play.fill").font(.system(size: 20)).frame(width: 48, height: 56).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Играть в \(installed.game.title)")
        }
        .padding(.leading, 6)
        .frame(minHeight: 78)
    }
}
