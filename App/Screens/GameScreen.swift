import PorticCore
import SwiftUI

/// Запущенная игра на весь экран. Про движок знает только через GameRunner.
struct GameScreen: View {
    let installed: InstalledGame
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var runner: (any GameRunner)?
    @State private var status: Status = .loading
    @State private var buttonExpanded = true
    @State private var closing = false
    @State private var playedFrom: Date?
    @State private var played: Double = 0

    /// Сколько секунд кнопка выхода остаётся развёрнутой.
    private static var exitDelay: Double {
        #if DEBUG
        // Тяжёлая игра на симуляторе в CI растягивает одно касание до десяти секунд, тесты просят подождать дольше.
        let asked = UserDefaults.standard.double(forKey: "exitDelay")
        if asked > 0 { return asked }
        #endif
        return 4
    }

    private enum Status: Equatable { case loading, running, failed(String) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            if let runner { RunnerView(runner: runner) }
            if status == .loading {
                ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Игра запускается")
            }
            if case .failed(let reason) = status { failure(reason) }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) { exitButton }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .interactiveDismissDisabled()
        .task { await launch() }
        .task(id: buttonExpanded) {
            // Кнопка сама сворачивается через четыре секунды. С VoiceOver остаётся на виду.
            guard buttonExpanded, !voiceOver, (try? await Task.sleep(for: .seconds(Self.exitDelay))) != nil else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { buttonExpanded = false }
        }
        .onChange(of: phase) { _, phase in
            guard !closing else { return }
            if phase == .active {
                runner?.resume()
                playedFrom = .now
            } else {
                runner?.pause()
                countTime()
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            AppDelegate.setOrientation(installed.game.orientation.mask)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            AppDelegate.setOrientation(AppDelegate.launcher)
        }
    }

    private var exitButton: some View {
        Button {
            if buttonExpanded {
                close()
            } else {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { buttonExpanded = true }
            }
        } label: {
            Group {
                if buttonExpanded {
                    GlassCircleLabel(icon: "xmark", size: 44, iconSize: 16)
                } else {
                    // Свёрнутый вид: едва заметная точка, которую легко найти пальцем и трудно задеть взглядом.
                    Circle().fill(.black.opacity(0.35))
                        .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                        .overlay(Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.7)))
                        .frame(width: 22, height: 22)
                        .opacity(0.7)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(closing)
        .padding(.leading, 14)
        .padding(.top, 6)
        .accessibilityLabel(buttonExpanded ? "Выйти из игры" : "Показать кнопку выхода")
        .accessibilityIdentifier("exit-game")
    }

    private func failure(_ reason: String) -> some View {
        VStack(spacing: 14) {
            Text(reason).font(20, .semibold).foregroundStyle(.white).multilineTextAlignment(.center)
            Text("Сохранения на месте.").font(17).foregroundStyle(.white.opacity(0.7))
            Button("Запустить снова") { Task { await relaunch() } }.buttonStyle(PrimaryButtonStyle())
            Button("Выйти") { close() }.buttonStyle(QuietButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }

    private func launch() async {
        guard runner == nil else { return }
        let session = GameSession(installed: installed, contentURL: model.library.contentURL(for: installed.id), saves: model.saves)
        guard let runner = GameRunnerFactory.make(session) else {
            status = .failed(GameLibrary.Failure.unsupportedEngine.localizedDescription)
            return
        }
        runner.onEvent = { event in
            switch event {
            case .ready: status = .running
            case .failed(let reason): status = .failed(reason)
            }
        }
        self.runner = runner
        playedFrom = .now
        await runner.start()
    }

    private func relaunch() async {
        await runner?.stop()
        runner = nil
        status = .loading
        await launch()
    }

    private func countTime() {
        if let playedFrom { played += Date.now.timeIntervalSince(playedFrom) }
        playedFrom = nil
    }

    private func close() {
        guard !closing else { return }
        closing = true
        countTime()
        Task {
            await runner?.stop()
            model.finishedPlaying(installed.id, seconds: played)
        }
    }
}

private struct RunnerView: UIViewRepresentable {
    let runner: any GameRunner
    func makeUIView(context: Context) -> UIView { runner.view }
    func updateUIView(_ view: UIView, context: Context) {}
}
