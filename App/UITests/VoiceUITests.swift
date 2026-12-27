import XCTest

/// Conversa por voz com o app de verdade: gravações em português no lugar do microfone. Só com `ULTRON_FALAS`.
final class VoiceUITests: XCTestCase {
    var app: XCUIApplication!
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var folder: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let f = ProcessInfo.processInfo.environment["ULTRON_FALAS"] else { throw XCTSkip("sem gravações") }
        folder = URL(fileURLWithPath: f)
        try Data().write(to: folder.appending(path: "registro.txt"))
        try? FileManager.default.removeItem(at: folder.appending(path: "tocar.txt"))
        app = XCUIApplication()
        app.launchArguments = ["-teste"]
        app.launchEnvironment = ["ULTRON_FALAS": f]
        app.launch()
        let next = app.buttons["continuar"]
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        for _ in 0..<6 { next.tap() }
        XCTAssertTrue(app.buttons["microfone"].waitForExistence(timeout: 10))
    }

    override func tearDown() {
        guard folder != nil else { return }
        let a = XCTAttachment(string: log)
        a.name = "registro-\(name)"
        a.lifetime = .keepAlways
        add(a)
        print("REGISTRO \(name)\n" + log.split(separator: "\n").map { "  | " + $0 }.joined(separator: "\n"))
    }

    var log: String { (try? String(contentsOf: folder.appending(path: "registro.txt"), encoding: .utf8)) ?? "" }
    var lines: [String] { log.components(separatedBy: "\n") }

    /// Espera uma linha nova no registro que combine, a partir da linha `from`. Devolve o índice.
    @discardableResult
    func wait(_ pattern: String, from: Int = 0, _ timeout: TimeInterval = 20, file: StaticString = #filePath, at line: UInt = #line) -> Int {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if let i = lines.indices.first(where: { $0 >= from && lines[$0].range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }) { return i }
            usleep(100_000)
        }
        XCTFail("não aconteceu em \(Int(timeout)) s: \(pattern)", file: file, line: line)
        return 0
    }

    func time(_ i: Int) -> Double { Double(lines[i].split(separator: " ").first ?? "") ?? 0 }
    func play(_ name: String) { try? Data(name.utf8).write(to: folder.appending(path: "tocar.txt")) }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func allow(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            for b in ["Permitir", "Allow", "OK"] where springboard.alerts.buttons[b].exists { springboard.alerts.buttons[b].tap() }
            usleep(200_000)
        }
    }

    /// Toca no microfone e responde às permissões na primeira vez.
    func openMic() {
        app.buttons["microfone"].tap()
        let end = Date().addingTimeInterval(20)
        while Date() < end, !log.contains("fase listening") { allow(0.5) }
        wait("fase listening", 2)
    }

    func type(_ text: String) {
        let field = app.descendants(matching: .any)["mensagem"].firstMatch
        if !field.exists { app.buttons["escrever"].tap() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text)
        app.buttons["enviar"].tap()
        sleep(1)
    }

    /// Três memórias compridas, para ele ter o que falar por uns 15 segundos.
    func fillMemory() {
        type("Lembra que meu time do coração é o Santos Futebol Clube desde pequeno")
        type("Lembra que eu gosto de café forte sem açúcar logo depois de acordar")
        type("Lembra que minha irmã mora em Curitiba e trabalha em um hospital")
        app.buttons["voz"].tap()
    }

    func testAskByVoice() {
        openMic()
        play("horas")
        wait("você: .*horas")
        let i = wait("ultron: ")
        wait("voz: .* pt-BR", from: 0)
        let done = wait("falou: ", from: 0)
        wait("fase listening", from: done) // volta a ouvir sozinho
        shot("voz-pergunta")
        XCTAssertGreaterThan(i, 0)
        play("dia") // segunda pergunta, sem tocar em nada
        wait("você: .*dia", from: done)
        wait("ultron: .*dezembro|ultron: .*janeiro|ultron: .*20\\d\\d", from: done)
    }

    func testInterrupt() {
        fillMemory()
        openMic()
        play("sabe")
        let talking = wait("fase speaking")
        sleep(2)
        shot("voz-falando")
        play("dia")
        let start = wait("toca dia", from: talking), quiet = wait("calou", from: start)
        print("MEDIDA interrupção: \(String(format: "%.2f", time(quiet) - time(start))) s depois do começo da fala")
        wait("você: .*dia", from: quiet)
        wait("ultron: ", from: quiet)
    }

    func testStopByVoice() {
        fillMemory()
        openMic()
        play("sabe")
        let talking = wait("fase speaking")
        sleep(2)
        play("para")
        let start = wait("toca para", from: talking), quiet = wait("calou", from: start)
        print("MEDIDA parar: \(String(format: "%.2f", time(quiet) - time(start))) s depois do começo da fala")
        wait("fase idle", from: quiet, 5)
    }

    /// O microfone ouve a própria voz dele: não pode se interromper.
    func testOwnVoice() {
        fillMemory()
        openMic()
        play("sabe")
        let talking = wait("fase speaking")
        play("eco")
        wait("ouviu .*(santos|caf|curitiba)", from: talking, 25)
        let done = wait("fase listening", from: talking, 60)
        XCTAssertFalse(lines[talking..<done].contains { $0.contains("calou") }, "interrompeu a si mesmo")
    }

    func testConfirmByVoice() {
        openMic()
        play("ligar")
        let first = wait("vai falar: Posso fazer")
        shot("voz-confirmar")
        let asked = wait("falou: Posso fazer", from: first)
        sleep(1)
        play("nao")
        let no = wait("ultron: .*(nada foi feito|não autorizou|cancel)", from: asked)
        wait("fase listening", from: no)
        sleep(1)
        play("ligar")
        let again = wait("falou: Posso fazer", from: no, 25)
        sleep(1)
        play("sim")
        // O simulador não faz ligações: o pedido chega até o iOS, que recusa, e ele diz a verdade.
        wait("ultron: .*(não faz ligações|Ligando)", from: again)
    }

    func testTimerRings() {
        openMic()
        play("timer")
        let end = Date().addingTimeInterval(20)
        while Date() < end, !log.contains("ultron: ") { allow(0.5) }
        let i = wait("ultron: .*timer", 5)
        print("MEDIDA timer: \(lines[i])")
        XCUIDevice.shared.press(.home) // com o app fora da tela
        let ring = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[cd] 'Timer de' OR label CONTAINS[cd] 'Parar'")).firstMatch
        let rang = ring.waitForExistence(timeout: 40)
        shot("timer-tocando")
        XCTAssertTrue(rang, "o timer não apareceu na tela")
    }

    /// Só uma referência: a bateria de verdade depende do aparelho.
    func testIdleCost() {
        let o = XCTMeasureOptions()
        o.iterationCount = 3
        measure(metrics: [XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: o) { sleep(10) }
    }
}
