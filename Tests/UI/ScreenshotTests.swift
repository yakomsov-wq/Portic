import XCTest

/// Скриншоты всех экранов. demo-* сравниваем с макетом, app-* идут в README и источник AltStore.
final class ScreenshotTests: PorticUITestCase {
    func testDemoScreens() {
        launch(catalog: "demo/catalog.json", reset: true, extra: ["-exitDelay", "60"])
        XCTAssertTrue(button("open-catalog").waitForExistence(timeout: 20))
        shot("demo-00-empty")
        for id in ["balance", "gambit", "lighthouse"] {
            install(id)
            goBack()
        }
        openInCatalog("orbit")
        shot("demo-01-detail")
        tap("download")
        shot("demo-02-detail-progress", settle: 4)
        goBack()
        openInCatalog("dunes")
        tap("download")
        goBack()
        shot("demo-03-catalog", settle: 2)
        tap("tab-downloads")
        shot("demo-04-downloads", settle: 3)
        tap("tab-library")
        tap("last-game")
        tap("play")
        Thread.sleep(forTimeInterval: 2)
        exitGame()
        shot("demo-05-detail-installed")
        goBack()
        shot("demo-06-library")
        tap("tab-search")
        let field = element("search-field")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let menuTop = element("tab-library").frame.minY
        field.tap()
        field.typeText("Дюны")
        shot("demo-07-search")
        if isPad { XCTAssertEqual(element("tab-library").frame.minY, menuTop, accuracy: 1, "Клавиатура сдвинула сайдбар") }
        if isPad {
            tap("tab-settings")
            shot("demo-08-settings")
            tap("licenses")
            shot("demo-09-licenses")
            tap("tab-library")
            XCUIDevice.shared.orientation = .portrait
            shot("demo-10-library-portrait", settle: 2.5)
            tap("tab-downloads")
            shot("demo-11-downloads-portrait")
            openInCatalog("lighthouse")
            shot("demo-12-detail-portrait")
            XCUIDevice.shared.orientation = .landscapeLeft
        } else {
            tap("tab-library")
            tap("settings")
            shot("demo-08-settings")
            tap("licenses")
            shot("demo-09-licenses")
        }
    }

    func testRealGames() {
        // Кнопку выхода, которая прячется сама, проверяет FullPathTests. Здесь она ждёт дольше.
        launch(catalog: "catalog.json", reset: true, extra: ["-exitDelay", "60"])
        for id in ["radius-raid", "breaklock", "2048"] {
            install(id)
            goBack()
        }
        shot("app-01-catalog")
        openInCatalog("2048")
        shot("app-02-detail")
        tap("play")
        for (x, y) in [(-120.0, 0.0), (0, 120), (120, 0), (0, 120), (-120, 0), (0, 120), (120, 0), (0, 120)] {
            let from = app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: x, dy: y)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        shot("app-03-game-2048", settle: 4)
        exitGame()
        goBack()
        openInCatalog("breaklock")
        tap("play")
        shot("app-04-game-breaklock", settle: 3)
        exitGame()
        goBack()
        openInCatalog("radius-raid")
        tap("play")
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("app-05-game-radius", settle: 5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("app-06-game-radius-tap", settle: 2)
        exitGame()
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        goBack()
        tap("tab-library")
        shot("app-07-library", settle: 2.5)
        tap("tab-downloads")
        shot("app-08-downloads")
    }

    /// Крупный текст из настроек «Универсального доступа».
    func testLargeText() {
        launch(catalog: "catalog.json", reset: true, extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(button("open-catalog").waitForExistence(timeout: 20))
        shot("big-01-empty")
        tap("tab-catalog")
        shot("big-02-catalog", settle: 2)
        tap("catalog-2048")
        shot("big-03-detail")
        tap("download")
        XCTAssertTrue(button("play").waitForExistence(timeout: 30))
        goBack()
        tap("tab-library")
        shot("big-04-library")
        tap("tab-downloads")
        shot("big-05-downloads")
    }
}
