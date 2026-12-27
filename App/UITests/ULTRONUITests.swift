import XCTest

/// Usa o app de verdade no simulador, tocando na tela. O argumento `-teste` começa do zero, em uma pasta temporária.
final class ULTRONUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-teste"]
        app.launch()
    }

    override func tearDown() { showIfFailed(app) }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func skipIntro(photos: Bool = false) {
        let next = app.buttons["continuar"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        for i in 0..<6 {
            if photos { sleep(2); shot("intro-\(i)") }
            XCTAssertTrue(app.descendants(matching: .any)["passo-\(i)"].firstMatch.waitForExistence(timeout: 10), "passo \(i)")
            next.tap()
        }
        XCTAssertTrue(app.buttons["microfone"].waitForExistence(timeout: 20))
    }

    func ask(_ text: String) {
        let field = app.descendants(matching: .any)["mensagem"].firstMatch
        if !field.exists { app.buttons["escrever"].tap() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text)
        app.buttons["enviar"].tap()
    }

    func said(_ part: String, _ timeout: TimeInterval = 15) -> Bool {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS[cd] %@", part)).firstMatch.waitForExistence(timeout: timeout)
    }

    func testIntroAndHome() {
        skipIntro(photos: true)
        sleep(3)
        XCTAssertTrue(app.staticTexts["ULTRON"].exists)
        XCTAssertTrue(app.staticTexts["Seu assistente pessoal."].exists)
        shot("inicio")
    }

    func testChatWithoutAnyAI() {
        skipIntro()
        ask("Que horas são?")
        XCTAssertTrue(said("São ") || said("É "), "responde a hora sem internet nem chave")
        ask("Me fale sobre a história de Roma")
        XCTAssertTrue(said("adicione uma chave gratuita", 60) || said("Apple Intelligence", 5) || app.staticTexts["resposta"].exists)
        shot("conversa")
        app.buttons["conversas"].tap()
        XCTAssertTrue(said("Que horas são"))
        shot("conversas")
    }

    func testMemory() {
        skipIntro()
        ask("Lembra que meu time é o Santos")
        sleep(2)
        ask("O que você sabe sobre mim?")
        XCTAssertTrue(said("Santos"))
        app.buttons["ajustes"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["memoria"].firstMatch.waitForExistence(timeout: 5))
        shot("ajustes")
        app.descendants(matching: .any)["memoria"].firstMatch.tap()
        XCTAssertTrue(said("Santos"))
        app.buttons["adicionarMemoria"].tap()
        let field = app.descendants(matching: .any)["textoMemoria"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("minha senha do banco é abacaxi123")
        app.buttons["Salvar"].tap()
        XCTAssertTrue(said("Eu não guardo"), "recusa segredos")
        shot("memoria")
    }

    func testReminderAndConfirmation() {
        skipIntro()
        ask("Me lembre de pagar a luz amanhã às 9h")
        allow(until: { self.said("Lembrete criado", 1) }, 40)
        XCTAssertTrue(said("Lembrete criado"))
        ask("Ligue para 11 4002-8922")
        let cancel = app.buttons["cancelar"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "ligar pede confirmação")
        shot("confirmacao")
        cancel.tap()
        XCTAssertTrue(said("Nada foi feito") || said("não autorizou"))
    }

    func testSettingsScreens() {
        skipIntro()
        app.buttons["ajustes"].tap()
        for name in ["Inteligência artificial", "Voz", "Computador", "Permissões", "Registro de ações", "O que o iPhone não permite"] {
            let row = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            if !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.waitForExistence(timeout: 5), name)
            row.tap()
            sleep(1)
            shot("ajustes-\(name)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    /// Fecha à força e abre de novo: não pode travar.
    func testRelaunch() {
        skipIntro()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["continuar"].waitForExistence(timeout: 20))
    }
}

extension XCTestCase {
    /// Responde aos avisos de permissão do iOS, que aparecem por cima do app, quando eles chegarem.
    func allow(until done: () -> Bool, _ seconds: TimeInterval) {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() {
            for name in ["Permitir Acesso Total", "Permitir acesso total", "Allow Full Access", "Permitir", "Allow", "OK"] where board.alerts.buttons[name].exists {
                board.alerts.buttons[name].tap()
                break
            }
            usleep(200_000)
        }
    }

    /// Escreve no registro o que estava na tela quando o teste falhou.
    func showIfFailed(_ app: XCUIApplication?) {
        guard let app, (testRun?.failureCount ?? 0) > 0 else { return }
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if board.exists { print("REGISTRO aviso do iOS\n" + board.debugDescription.split(separator: "\n").prefix(40).map { "  | " + $0.prefix(200) }.joined(separator: "\n")) }
        print("REGISTRO tela de \(name)\n" + app.debugDescription.split(separator: "\n").prefix(90).map { "  | " + $0.prefix(230) }.joined(separator: "\n"))
    }
}
