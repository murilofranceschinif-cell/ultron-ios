import XCTest
@testable import UltronCore

final class SpeechTests: XCTestCase {
    func testSentences() {
        var s = Speech.Sentences()
        var out: [String] = []
        for w in "Bom dia. O Dr. Silva chega às 15.30 hoje! **Tudo** certo? Último pedaço".map(String.init) { out += s.add(w) }
        if let l = s.flush() { out.append(l) }
        XCTAssertEqual(out, ["Bom dia.", "O Dr. Silva chega às 15.30 hoje!", "Tudo certo?", "Último pedaço"])
    }

    func testFirstClauseComesEarly() {
        var s = Speech.Sentences()
        XCTAssertEqual(s.add("A previsão para hoje em São Paulo é de chuva, com máxima de 25"), ["A previsão para hoje em São Paulo é de chuva,"])
    }

    func testSpeakable() {
        XCTAssertEqual(Speech.speakable("## Título\n- **um** 🚀\n[site](https://a.com/b) em https://www.g1.globo.com/x?y=1"), "Título\num \nsite em g1.globo.com")
        XCTAssertEqual(Speech.speakable("às 9h, nº 3"), "às 9h, nº 3")
    }

    func testStop() {
        for s in ["pare", "Para!", "chega", "Ultron, pare de falar", "silêncio", "cancela", "ok ultron, para"] { XCTAssertTrue(Speech.isStop(s), s) }
        for s in ["para que serve isso", "pare o carro na esquina", "não para de chover", "cancela a reunião de amanhã"] { XCTAssertFalse(Speech.isStop(s), s) }
    }

    func testBargeInAndEcho() {
        let said = "A reunião de amanhã começa às nove horas na sala principal."
        XCTAssertTrue(Speech.isBargeIn("espera, quero saber sobre futebol agora", speaking: said))
        XCTAssertFalse(Speech.isBargeIn("reunião amanhã começa nove horas", speaking: said))
        XCTAssertFalse(Speech.isBargeIn("ah tá", speaking: said))
        XCTAssertTrue(Speech.isEcho("reunião de amanhã começa às nove horas", said: [said]))
        XCTAssertFalse(Speech.isEcho("a que horas eu tenho que sair de casa", said: [said]))
        XCTAssertEqual(Speech.withoutEcho("começa às nove horas na sala principal e quem vai", said: [said]), "e quem vai")
    }

    func testWakeWord() {
        XCTAssertEqual(Speech.afterWakeWord("Ultron que horas são"), "que horas são")
        XCTAssertEqual(Speech.afterWakeWord("ei ultron, bom dia"), "bom dia")
        XCTAssertEqual(Speech.afterWakeWord("Ultron"), "")
        XCTAssertNil(Speech.afterWakeWord("que horas são"))
        XCTAssertNil(Speech.afterWakeWord("outro dia eu fui"))
        XCTAssertEqual(Speech.stripName("Ultron, você pode abrir o Waze, por favor?"), "abrir o Waze?")
        XCTAssertEqual(Speech.stripName("Ultron"), "Ultron")
    }

    func testFinished() {
        XCTAssertTrue(Speech.soundsFinished("que horas são"))
        XCTAssertFalse(Speech.soundsFinished("me lembre de comprar pão e"))
        XCTAssertFalse(Speech.soundsFinished(""))
    }

    func testYesOrNo() {
        for s in ["sim", "Sim!", "pode", "Confirmo", "isso mesmo", "pode mandar, Ultron", "sim, pode"] { XCTAssertEqual(Speech.yesOrNo(s), true, s) }
        for s in ["não", "cancela", "sim, quer dizer, não", "não confirmo", "deixa pra lá", "pode não"] { XCTAssertEqual(Speech.yesOrNo(s), false, s) }
        for s in ["sim mas muda o horário", "manda para a Ana", "o quê?", "", "sim senhor da guerra", "assim"] { XCTAssertNil(Speech.yesOrNo(s), s) }
    }
}
