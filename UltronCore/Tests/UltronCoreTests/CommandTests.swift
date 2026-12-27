import XCTest
@testable import UltronCore

final class CommandTests: XCTestCase {
    func check(_ s: String, _ name: String?, _ args: JSONValue? = nil, line: UInt = #line) {
        let c = Commands.parse(s, now: monday, calendar: cal)
        XCTAssertEqual(c?.name, name, "\(s) → \(c?.arguments ?? "-")", line: line)
        if let args { XCTAssertEqual(c?.args, args, s, line: line) }
    }

    func testClockAndPhone() {
        check("ULTRON, que horas são?", "get_time", ["what": "time"])
        check("Que dia é hoje?", "get_time", ["what": "date"])
        check("como está a bateria", "device_info")
        check("quanto tem de bateria", "device_info")
        check("ligue a lanterna", "torch", ["on": true])
        check("Ultron, apaga a lanterna por favor", "torch", ["on": false])
    }

    func testReminders() {
        check("ULTRON, me lembre de estudar amanhã.", "create_reminder", ["title": "Estudar", "due": "2026-12-29"])
        check("me lembra de ligar para o João às 17h", "create_reminder", ["title": "Ligar para o João", "due": "2026-12-28T17:00"])
        check("me lembre em 20 minutos de tirar o bolo do forno", "create_reminder", ["title": "Tirar o bolo do forno", "due": "2026-12-28T10:20"])
        check("me lembra amanhã às 9 que eu tenho dentista", "create_reminder", ["title": "Dentista", "due": "2026-12-29T09:00"])
        check("cria uma tarefa comprar leite", "create_reminder", ["title": "Comprar leite"])
        check("quais são meus lembretes?", "list_reminders")
    }

    func testAlarms() {
        check("coloca um alarme para as 7 da manhã", "set_alarm", ["when": "2026-12-29T07:00"])
        check("me acorde às 6h30", "set_alarm", ["when": "2026-12-29T06:30"])
        check("me acorde amanhã às 7", "set_alarm", ["when": "2026-12-29T07:00"])
        check("timer de 10 minutos", "set_timer", ["seconds": 600])
        check("coloque um temporizador de uma hora e meia", "set_timer", ["seconds": 5400])
        check("me avisa daqui a 5 minutos", "set_timer", ["seconds": 300])
    }

    func testMemory() {
        check("lembre que eu estaciono no piso 3", "remember", ["text": "eu estaciono no piso 3"])
        check("guarda que meu filho é alérgico a amendoim", "remember", ["text": "meu filho é alérgico a amendoim"])
        check("o que você lembra de mim?", "recall")
        check("esqueça que eu estaciono no piso 3", "forget", ["text": "eu estaciono no piso 3"])
        check("esquece tudo", nil)
    }

    func testCalendarAndApps() {
        check("ULTRON, abra minha agenda.", "open_app", ["name": "calendário"])
        check("o que tenho hoje?", "list_events", ["start": "2026-12-28", "days": 1])
        check("o que eu tenho para amanhã", "list_events", ["start": "2026-12-29", "days": 1])
        check("tenho alguma reunião na sexta?", "list_events", ["start": "2027-01-01", "days": 1])
        check("quais são meus compromissos da semana", "list_events", ["days": 7])
        check("abre o WhatsApp", "open_app", ["name": "whatsapp"])
        check("abra os ajustes", "open_app", ["name": "ajustes"])
        check("abre a porta", nil)
        check("ligue para 11 98765-4321", "call_phone", ["number": "11 98765-4321"])
    }

    func testWeb() {
        check("como está o tempo em Recife?", "get_weather", ["place": "Recife"])
        check("vai chover amanhã?", "get_weather", [:])
        check("previsão do tempo", "get_weather", [:])
        check("quais são as notícias de hoje?", "get_news", [:])
        check("me conta as notícias sobre futebol", "get_news", ["topic": "futebol"])
    }

    /// O que é conversa vai para a IA.
    func testLeavesTheRestToTheModel() {
        for s in ["bom dia", "me explique essa notícia", "marca um almoço com a Ana na sexta às 13h e me lembra de confirmar um dia antes", "lembra que horas eu disse?",
                  "por que o céu é azul?", "escreva um texto sobre lembretes", "", "?", "me lembre", "o que tenho que fazer para tirar passaporte",
                  "qual foi o último alarme falso da história", "liga para a Ana", "abre o jogo que eu estava jogando ontem à noite"] { check(s, nil) }
    }

    func testApps() {
        XCTAssertEqual(AppCatalog.find("Google Maps")?.url, "comgooglemaps://")
        XCTAssertEqual(AppCatalog.find("zap")?.name, "WhatsApp")
        XCTAssertNil(AppCatalog.find("banco"))
        for a in AppCatalog.all { XCTAssertNotNil(URL(string: a.url), a.name) }
    }

    func testSmallTalk() {
        XCTAssertEqual(Commands.smallTalk("ULTRON, bom dia.", name: "Morgan", now: monday, calendar: cal), "Bom dia, Morgan. São 10h. O que posso fazer por você?")
        XCTAssertNil(Commands.smallTalk("bom dia, me explica física quântica", name: "", now: monday, calendar: cal))
    }
}
