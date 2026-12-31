import PorticCore
import SwiftUI

@main
struct PorticApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        AppModel.resetIfAsked()
        #endif
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(.white)
                .task { await model.reloadCatalog() }
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .background:
                let id = UIApplication.shared.beginBackgroundTask()
                Task {
                    await model.downloads.suspendAll()
                    UIApplication.shared.endBackgroundTask(id)
                }
            case .active:
                model.downloads.resumeSuspended()
                model.refreshFreeSpace()
            default: break
            }
        }
    }
}

/// Следит за поворотом: лаунчер на айфоне вертикальный, а игра просит свою ориентацию из каталога.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static let launcher: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    private static var allowed = launcher

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Self.allowed }

    static func setOrientation(_ mask: UIInterfaceOrientationMask) {
        allowed = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            var controller = scene.keyWindow?.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
            // На айпаде в Split View система может отказать, тогда игра просто займёт своё окно.
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}

extension GameOrientation {
    var mask: UIInterfaceOrientationMask {
        switch self {
        case .any: UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
        case .portrait: UIDevice.current.userInterfaceIdiom == .pad ? [.portrait, .portraitUpsideDown] : .portrait
        case .landscape: .landscape
        }
    }
}
