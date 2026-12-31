import XCTest

/// Полный путь: каталог, скачать, запустить, выйти, открыть снова, сохранение на месте.
final class FullPathTests: PorticUITestCase {
    private func label(_ word: String) -> XCUIElement {
        app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", word + " ")).firstMatch
    }

    private func number(_ word: String) -> Int {
        let element = label(word)
        guard element.waitForExistence(timeout: 30) else { return -1 }
        return Int(element.label.dropFirst(word.count + 1)) ?? -1
    }

    private func swipe(_ x: CGFloat, _ y: CGFloat) {
        let web = app.webViews.firstMatch
        let from = web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: x * 120, dy: y * 120)), withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func playUntilScore() -> Int {
        XCTAssertEqual(number("Счёт"), 0)
        for round in 0..<12 {
            swipe(-1, 0); swipe(0, 1); swipe(1, 0); swipe(0, 1)
            if round > 1, number("Счёт") >= 8 { break }
        }
        Thread.sleep(forTimeInterval: 0.6)
        let score = number("Счёт")
        XCTAssertGreaterThan(score, 0, "Свайпы не дошли до игры")
        return score
    }

    func testDownloadPlayExitAndReturnToSave() {
        launch(catalog: "catalog.json", reset: true)
        XCTAssertTrue(button("open-catalog").waitForExistence(timeout: 20), "Без игр должен быть пустой экран")
        tap("open-catalog")
        tap("catalog-2048")
        tap("download")
        XCTAssertTrue(button("play").waitForExistence(timeout: 30))
        tap("play")
        let score = playUntilScore()
        exitGame()

        // Открыть снова.
        tap("play")
        XCTAssertEqual(number("Счёт"), score)
        exitGame()

        // Перезапуск приложения. Теперь игра последняя и открывается с главного экрана.
        app.terminate()
        launch(catalog: "catalog.json", reset: false)
        tap("play-last")
        XCTAssertEqual(number("Счёт"), score)
        exitGame()

        // Обновление игры не трогает сохранение.
        app.terminate()
        launch(catalog: "update/catalog.json", reset: false)
        tap("tab-catalog")
        let card = element("catalog-2048")
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "label CONTAINS 'обновление'"), evaluatedWith: card)
        waitForExpectations(timeout: 15)
        card.tap()
        tap("update")
        XCTAssertTrue(button("update").waitForNonExistence(timeout: 30))
        tap("play")
        XCTAssertEqual(number("Счёт"), score)
        exitGame()

        // Удаление с подтверждением, сохранения оставляем. После новой установки счёт тот же.
        tap("remove")
        app.buttons["Удалить, сохранения оставить"].firstMatch.tap()
        XCTAssertTrue(button("download").waitForExistence(timeout: 10))
        tap("download")
        XCTAssertTrue(button("play").waitForExistence(timeout: 30))
        tap("play")
        XCTAssertEqual(number("Счёт"), score)
        exitGame()
    }

    func testPauseAndCancelDownload() {
        launch(catalog: "demo/catalog.json", reset: true)
        openInCatalog("dunes")
        tap("download")
        goBack()
        tap("tab-downloads")
        let card = element("active-dunes")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        tap("toggle-dunes")
        expectation(for: NSPredicate(format: "label CONTAINS 'Пауза'"), evaluatedWith: card)
        waitForExpectations(timeout: 10)
        tap("toggle-dunes")
        expectation(for: NSPredicate(format: "NOT label CONTAINS 'Пауза'"), evaluatedWith: card)
        waitForExpectations(timeout: 10)
        tap("cancel-dunes")
        XCTAssertTrue(card.waitForNonExistence(timeout: 10))
    }

    func testSettingsRejectBadCatalogAndKeepOldOne() {
        launch(catalog: "catalog.json", reset: true)
        XCTAssertTrue(button("open-catalog").waitForExistence(timeout: 20))
        tap(isPad ? "tab-settings" : "settings")
        let field = element("catalog-address")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("нет")
        tap("save-catalog")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'сервер' OR label CONTAINS[c] 'каталог' OR label CONTAINS 'https'")).firstMatch
            .waitForExistence(timeout: 10))
        if isPad { tap("tab-catalog") } else { goBack(); tap("tab-catalog") }
        XCTAssertTrue(element("catalog-2048").waitForExistence(timeout: 10), "Старый каталог остаётся")
    }

    func testEveryButtonHasName() throws {
        launch(catalog: "catalog.json", reset: true)
        XCTAssertTrue(button("open-catalog").waitForExistence(timeout: 20))
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        openInCatalog("2048")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        goBack()
        tap("tab-downloads")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
    }
}
