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
        for s in ["que dia é hoje", "não é isso que eu pedi", "me fala do tempo"] { XCTAssertTrue(Speech.isBargeIn(s, speaking: said), s) }
        for s in ["às nove horas", "ah tá sim", "na sala principal", "que é o"] { XCTAssertFalse(Speech.isBargeIn(s, speaking: said), s) }
        XCTAssertTrue(Speech.isBargeIn("que horas são", speaking: "Você me pediu para lembrar: minha irmã mora em Curitiba"))
        // Ambíguo: “horas” também é dele. Na dúvida, continua falando (o “Para!” sempre funciona).
        XCTAssertFalse(Speech.isBargeIn("que horas são", speaking: said))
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
        for s in ["ligue", "me lembra", "abre", "ligue para 11", "ligue para 11 4002", "um timer"] { XCTAssertFalse(Speech.soundsFinished(s), s) }
        for s in ["ligue para 11 4002 8922", "ligue para a Maria", "timer de 15 segundos", "abre o waze", "acenda a luz do iphone", "que horas toca o alarme"] { XCTAssertTrue(Speech.soundsFinished(s), s) }
    }

    func testYesOrNo() {
        for s in ["sim", "Sim!", "pode", "Confirmo", "isso mesmo", "pode mandar, Ultron", "sim, pode"] { XCTAssertEqual(Speech.yesOrNo(s), true, s) }
        for s in ["não", "cancela", "sim, quer dizer, não", "não confirmo", "deixa pra lá", "pode não"] { XCTAssertEqual(Speech.yesOrNo(s), false, s) }
        for s in ["sim mas muda o horário", "manda para a Ana", "o quê?", "", "sim senhor da guerra", "assim"] { XCTAssertNil(Speech.yesOrNo(s), s) }
    }
}
