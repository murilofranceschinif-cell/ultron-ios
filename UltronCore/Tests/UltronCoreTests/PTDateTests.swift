import XCTest
@testable import UltronCore

final class PTDateTests: XCTestCase {
    func check(_ s: String, _ want: String?, rest: String? = nil, time: Bool = true, line: UInt = #line) {
        let d = PTDate.parse(s, now: monday, calendar: cal)
        XCTAssertEqual(d.map { stamp($0.date) }, want, s, line: line)
        if want != nil { XCTAssertEqual(d?.hasTime, time, s, line: line) }
        if let rest { XCTAssertEqual(d?.rest, rest, s, line: line) }
    }

    func testRelative() {
        check("daqui a 20 minutos", "2026-12-28T10:20")
        check("em meia hora", "2026-12-28T10:30")
        check("em uma hora e meia", "2026-12-28T11:30")
        check("daqui a 2 horas e 15 minutos", "2026-12-28T12:15")
        check("tirar o bolo do forno em vinte minutos", "2026-12-28T10:20", rest: "tirar o bolo do forno")
        check("em 3 dias às 10", "2026-12-31T10:00")
    }

    func testDays() {
        check("amanhã", "2026-12-29T00:00", time: false)
        check("estudar amanhã", "2026-12-29T00:00", rest: "estudar", time: false)
        check("depois de amanhã às 8h", "2026-12-30T08:00")
        check("sexta às 15h30", "2027-01-01T15:30")
        check("na próxima segunda-feira às 9", "2027-01-04T09:00")
        check("terça", "2026-12-29T00:00", time: false)
        check("dia 5 às 14:00", "2027-01-05T14:00")
        check("12 de março às 9h", "2027-03-12T09:00")
        check("dia 28", "2026-12-28T00:00", time: false)
        check("15/02 às 20h", "2027-02-15T20:00")
        check("29/02", "2028-02-29T00:00", time: false)
        check("31/02", nil)
    }

    func testTimes() {
        check("às 7", "2026-12-28T19:00")
        check("às 7 da manhã", "2026-12-29T07:00")
        check("às 3 da tarde", "2026-12-28T15:00")
        check("às 9 e meia da noite", "2026-12-28T21:30")
        check("ao meio-dia", "2026-12-28T12:00")
        check("à meia-noite", "2026-12-29T00:00")
        check("amanhã às 9 e meia", "2026-12-29T09:30")
        check("amanhã às 3", "2026-12-29T15:00")
        check("amanhã de manhã", "2026-12-29T09:00")
        check("hoje à noite", "2026-12-28T20:00")
        check("às dez e quinze", "2026-12-28T10:15")
        check("às 25", nil)
        check("ligar para a Ana amanhã às 15h", "2026-12-29T15:00", rest: "ligar para a Ana")
        check("comprar 3 pães", nil)
        check("bom dia", nil)
        check("estudar a matéria", nil)
    }

    func testModelDates() {
        func m(_ s: String) -> String? { PTDate.fromModel(s, now: monday, calendar: cal).map { stamp($0.date) } }
        XCTAssertEqual(m("2026-12-30T09:00"), "2026-12-30T09:00")
        XCTAssertEqual(m("2026-12-30T09:00:00-03:00"), "2026-12-30T09:00")
        XCTAssertEqual(m("2026-12-30T12:00:00Z"), "2026-12-30T09:00")
        XCTAssertEqual(m("2026-12-30"), "2026-12-30T00:00")
        XCTAssertEqual(m("amanhã às 9"), "2026-12-29T09:00")
        XCTAssertNil(m("2026-02-31"))
        XCTAssertNil(m("2026-13-01"))
        XCTAssertNil(m("sei lá"))
    }

    func testSaying() {
        func at(_ s: String) -> Date { PTDate.fromModel(s, now: monday, calendar: cal)!.date }
        XCTAssertEqual(PTDate.say(at("2026-12-28T15:30"), now: monday, calendar: cal), "hoje às 15h30")
        XCTAssertEqual(PTDate.say(at("2026-12-29T09:00"), now: monday, calendar: cal), "amanhã às 9h")
        XCTAssertEqual(PTDate.say(at("2027-01-01T01:05"), now: monday, calendar: cal), "sexta, 1 de janeiro de 2027, à 1h05")
        XCTAssertEqual(PTDate.sayDuration(5400), "1 hora e 30 minutos")
        XCTAssertEqual(CoreTools.sayNow(at("2026-12-28T00:07"), calendar: cal), "É meia-noite e 7.")
        XCTAssertEqual(CoreTools.sayNow(at("2026-12-28T01:00"), calendar: cal), "É 1h.")
        XCTAssertEqual(CoreTools.sayNow(at("2026-12-28T14:05"), calendar: cal), "São 14h05.")
    }
}
