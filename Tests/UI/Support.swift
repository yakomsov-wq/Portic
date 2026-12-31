import XCTest

/// Общие шаги. Приложение берёт каталог с локального scripts/test_server.py.
class PorticUITestCase: XCTestCase {
    let app = XCUIApplication()
    var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    }

    func launch(catalog: String, reset: Bool, extra: [String] = []) {
        app.launchArguments = ["-catalogURL", "http://localhost:8765/\(catalog)", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
            + (reset ? ["--reset"] : []) + extra
        app.launch()
    }

    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func tap(_ id: String, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id)
        XCTAssertTrue(target.waitForExistence(timeout: timeout), "Нет элемента \(id)", file: file, line: line)
        for _ in 0..<4 where !target.isHittable { app.swipeUp() }
        target.tap()
    }

    func openInCatalog(_ id: String) {
        tap("tab-catalog")
        tap("catalog-\(id)")
        XCTAssertTrue(element("game-title").waitForExistence(timeout: 10))
    }

    func goBack() { tap("back") }

    func install(_ id: String, timeout: TimeInterval = 90) {
        openInCatalog(id)
        tap("download")
        XCTAssertTrue(button("play").waitForExistence(timeout: timeout), "Игра \(id) не установилась")
    }

    /// Кнопка выхода могла свернуться: первое касание её разворачивает, второе выходит.
    func exitGame() {
        let exit = element("exit-game")
        XCTAssertTrue(exit.waitForExistence(timeout: 10))
        for _ in 0..<5 {
            guard exit.exists else { return }
            exit.tap()
            // Кнопка могла свернуться ровно под пальцем. Следующее касание должно успеть, пока она развёрнута.
            if exit.waitForNonExistence(timeout: 1) { return }
        }
        XCTAssertTrue(exit.waitForNonExistence(timeout: 5), "Не получилось выйти из игры")
    }

    func shot(_ name: String, settle: TimeInterval = 1.2) {
        Thread.sleep(forTimeInterval: settle)
        // Симулятор отдаёт кадр в ориентации экрана устройства, поворачиваем его как видит человек.
        var image = XCUIScreen.main.screenshot().image
        let sideways = XCUIDevice.shared.orientation.isLandscape
        if sideways, let pixels = image.cgImage, pixels.height > pixels.width {
            image = UIImage(cgImage: pixels, scale: 1, orientation: .left)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let size = image.size
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        let attachment = XCTAttachment(image: upright, quality: .original)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
