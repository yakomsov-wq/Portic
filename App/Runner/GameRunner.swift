import PorticCore
import UIKit

/// Всё, что нужно движку для запуска одной игры.
struct GameSession {
    let installed: InstalledGame
    let contentURL: URL
    let saves: SaveStore

    var game: Game { installed.game }
}

/// Движок, который умеет запускать игры одного вида. Экран игры знает только этот протокол.
///
/// Чтобы добавить Godot или Doom:
/// 1. напишите класс с этим протоколом;
/// 2. добавьте его в `GameRunnerFactory`;
/// 3. укажите файл запуска в `GameEngine.entryPoint`.
@MainActor
protocol GameRunner: AnyObject {
    init(session: GameSession)

    /// Вид, который экран игры растянет на весь экран.
    var view: UIView { get }
    var onEvent: ((GameRunnerEvent) -> Void)? { get set }

    func start() async
    /// Приложение свернули или поверх игры что-то открыли.
    func pause()
    func resume()
    /// Последний шанс записать сохранения. После возврата игру закрывают.
    func stop() async
}

enum GameRunnerEvent {
    case ready
    case failed(String)
}

@MainActor
enum GameRunnerFactory {
    private static let runners: [GameEngine: any GameRunner.Type] = [
        .html5: HTML5Runner.self,
    ]

    nonisolated static func canRun(_ engine: GameEngine) -> Bool { engine.entryPoint != nil }

    static func make(_ session: GameSession) -> (any GameRunner)? {
        runners[session.game.engine]?.init(session: session)
    }
}
