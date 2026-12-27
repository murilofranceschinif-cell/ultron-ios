import XCTest
@testable import UltronCore

final class VoiceFlowTests: XCTestCase {
    func flow(wake: Bool = false, continuous: Bool = true, bargeIn: Bool = true) -> VoiceFlow {
        var o = VoiceFlow.Options()
        o.wakeWord = wake
        o.continuous = continuous
        o.bargeIn = bargeIn
        return VoiceFlow(options: o)
    }

    func testWholeTurn() {
        var f = flow()
        XCTAssertFalse(f.wantsMic)
        XCTAssertEqual(f.tap(0), [.fresh])
        XCTAssertTrue(f.wantsMic)
        XCTAssertEqual(f.heard("que horas", final: false, said: [], 1), [])
        XCTAssertEqual(f.tick(1.5), [])
        _ = f.heard("que horas são", final: false, said: [], 1.6)
        XCTAssertEqual(f.transcript, "que horas são")
        XCTAssertEqual(f.tick(4), [.send("que horas são"), .fresh])
        XCTAssertEqual(f.phase, .thinking)
        f.startedSpeaking()
        XCTAssertEqual(f.phase, .speaking)
        XCTAssertEqual(f.finished(6), [.fresh])
        XCTAssertEqual(f.phase, .listening, "volta a ouvir")
        XCTAssertEqual(f.tick(14), [.gaveUp])
        XCTAssertEqual(f.phase, .idle)
    }

    func testBargeInKeepsWhatWasSaid() {
        var f = flow()
        _ = f.tap(0)
        _ = f.heard("me conta uma história", final: false, said: [], 1)
        _ = f.tick(5)
        f.startedSpeaking()
        let said = ["Era uma vez um reino distante."]
        XCTAssertEqual(f.heard("era uma vez um reino", final: false, said: said, 6), [], "eco não interrompe")
        XCTAssertEqual(f.phase, .speaking)
        XCTAssertEqual(f.heard("era uma vez um reino qual é a previsão de amanhã", final: false, said: said, 7), [.stopAnswer])
        XCTAssertEqual(f.phase, .listening)
        XCTAssertTrue(f.transcript.contains("previsão de amanhã"), f.transcript)
        XCTAssertFalse(f.transcript.contains("reino"), f.transcript)
    }

    func testStopWord() {
        var f = flow()
        _ = f.tap(0)
        _ = f.heard("conte até mil", final: false, said: [], 1)
        _ = f.tick(5)
        f.startedSpeaking()
        XCTAssertEqual(f.heard("para", final: false, said: ["Um, dois, três."], 6), [.stopAnswer])
        XCTAssertEqual(f.phase, .idle)
    }

    func testBargeInOffClosesTheMic() {
        var f = flow(bargeIn: false)
        _ = f.tap(0)
        _ = f.heard("oi", final: false, said: [], 1)
        _ = f.tick(5)
        XCTAssertFalse(f.wantsMic)
    }

    func testWakeWord() {
        var f = flow(wake: true)
        XCTAssertFalse(f.wantsMic)
        XCTAssertEqual(f.setVisible(true, 0), [.fresh])
        XCTAssertEqual(f.phase, .waiting)
        XCTAssertEqual(f.heard("a televisão está ligada", final: false, said: [], 1), [])
        XCTAssertEqual(f.heard("Ultron que horas", final: false, said: [], 2), [.woke])
        XCTAssertEqual(f.transcript.folded, "que horas")
        _ = f.heard("Ultron que horas são", final: false, said: [], 2.5)
        XCTAssertEqual(f.transcript.folded, "que horas sao")
        XCTAssertEqual(f.tick(5).count, 2)
        _ = f.stop(6)
        XCTAssertEqual(f.phase, .waiting, "volta a esperar o nome")
        _ = f.setVisible(false, 7)
        XCTAssertFalse(f.wantsMic, "com o app fechado, microfone desligado")
    }

    func testConfirmation() {
        var f = flow()
        _ = f.tap(0)
        _ = f.heard("apague a reunião", final: false, said: [], 1)
        _ = f.tick(5)
        f.askConfirmation()
        XCTAssertEqual(f.heard("sim", final: false, said: [], 6), [])
        XCTAssertEqual(f.tick(6.2), [], "espera meio segundo")
        XCTAssertEqual(f.heard("não", final: false, said: [], 6.4), [.confirm(false), .fresh])
        f.askConfirmation()
        _ = f.heard("pode", final: false, said: [], 8)
        XCTAssertEqual(f.tick(9), [.confirm(true), .fresh])
        XCTAssertFalse(f.confirming)
        XCTAssertEqual(f.phase, .thinking)
    }

    func testRecognizerRestartsWithoutLosingWords() {
        var f = flow()
        _ = f.tap(0)
        XCTAssertEqual(f.heard("anote que amanhã", final: true, said: [], 1), [.fresh])
        _ = f.heard("eu viajo cedo", final: false, said: [], 1.5)
        XCTAssertEqual(f.transcript, "anote que amanhã eu viajo cedo")
        XCTAssertEqual(f.micLost(2), [.send("anote que amanhã eu viajo cedo"), .fresh])
    }

    func testTypedTurnNeverOpensTheMic() {
        var f = flow()
        XCTAssertEqual(f.typed(), [])
        XCTAssertFalse(f.wantsMic)
        XCTAssertEqual(f.typed(), [.stopAnswer], "uma nova mensagem cancela a anterior")
        XCTAssertEqual(f.finished(3), [])
        XCTAssertEqual(f.phase, .idle)
    }

    func testTextThatRestartsMidSentence() {
        var t = SpokenText()
        XCTAssertEqual(t.add("me lembre de"), "me lembre de")
        XCTAssertEqual(t.add("me lembre de comprar pão"), "me lembre de comprar pão")
        XCTAssertEqual(t.add("amanhã"), "me lembre de comprar pão amanhã")
        XCTAssertEqual(t.add("amanhã às nove"), "me lembre de comprar pão amanhã às nove")
        XCTAssertEqual(t.add("me lembre de comprar pão amanhã às nove"), "me lembre de comprar pão amanhã às nove")
    }

    func testOrbMovesWithoutBreaking() {
        let o = OrbEngine(grains: 2400)
        XCTAssertEqual(o.grainData().count, 7200)
        for s in OrbState.allCases {
            for _ in 0..<60 { o.step(s, dt: 1 / 60, size: 600, amp: 0.4, listen: 0.4, sinceWake: 0.2, sinceDone: 0.3) }
            XCTAssertGreaterThan(o.points.count, 1000)
            XCTAssertLessThanOrEqual(o.points.count, o.maxPoints)
            XCTAssertTrue(o.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite }, s.rawValue)
        }
        XCTAssertEqual(MemoryLayout<OrbUniforms>.size, 32 * 4)
    }
}
