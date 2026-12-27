import Foundation
import XCTest
@testable import UltronCore

/// Contra um servidor OpenUltron de verdade (veja docs/TESTES.md). Sem `ULTRON_PC_URL`, são pulados.
final class RealServerTests: XCTestCase {
    let env = ProcessInfo.processInfo.environment
    let http = URLSessionTransport()
    var link: PCLink!

    func makeLink(key: String? = nil) throws -> PCLink {
        guard let u = env["ULTRON_PC_URL"].flatMap(URL.init), let k = env["ULTRON_PC_KEY"] else { throw XCTSkip("sem servidor") }
        // O mesmo cabeçalho que o `tailscale serve` acrescenta: o servidor trata como pedido de fora.
        return PCLink(http: http, address: PCAddress(unchecked: u, key: key ?? k), extraHeaders: ["X-Forwarded-For": "100.64.0.9"])
    }

    override func setUp() async throws { link = try makeLink() }

    func testPairing() async throws {
        let ok = await link.check()
        XCTAssertEqual(ok, .online(model: "ultron-free"))
        let bad = await (try makeLink(key: "chave-errada-1234567890")).check()
        XCTAssertEqual(bad, .unpaired)
    }

    func run(_ said: String, confirm: Bool) async throws -> (text: String, by: String?, asked: [ActionRequest], created: [String]) {
        await link.check()
        let confirmer = FakeConfirmer(confirm), created = Box<[String]>([])
        let tools: [any AssistantTool] = [
            SimpleTool(ToolSpec("create_event", "Cria um evento na agenda do iPhone", ["title": ToolSpec.text("t")], required: ["title"]), status: "Criando evento", risk: .act) {
                created.value.append($0["title"]!.stringValue!)
                return ToolResult("Evento Dentista criado.")
            }, AskPC(pc: link, confirmer: confirmer),
        ]
        let a = Assistant(http: http, tools: tools, memory: MemoryStore(url: nil), log: ActionLog(url: nil), pc: link, local: nil, confirmer: confirmer) {
            .init(brain: BrainSettings(), persona: Persona(), keys: [:])
        }
        var text = "", by: String?
        for await e in a.respond(to: said, history: [], conversation: UUID(), spoken: false) {
            if case .text(let t) = e { text += t }
            if case .note(let t) = e { text += "NOTA: " + t }
            if case .answeredBy(let b) = e { by = b }
        }
        return (text, by, await confirmer.asked, created.value)
    }

    func testPCThinksAndPhoneActs() async throws {
        let r = try await run("marca dentista para mim", confirm: true)
        XCTAssertEqual(r.created, ["Dentista"])
        XCTAssertTrue(r.text.contains("Evento Dentista criado"), r.text)
        XCTAssertEqual(r.by?.hasPrefix("seu computador"), true)
    }

    func testAccentsSurviveTheStream() async throws {
        let r = try await run("diga algo", confirm: true)
        XCTAssertTrue(r.text.contains("acentuação: ação, maçã, você."), r.text)
    }

    /// O e-mail só segue depois do “sim”. Aqui o servidor não tem Gmail, então o sim chega e ele diz que falhou.
    func testPCDraftNeedsYes() async throws {
        let yes = try await run("prepare um e-mail para a Ana", confirm: true)
        XCTAssertEqual(yes.asked.count, 1)
        XCTAssertTrue(yes.asked.first?.summary.contains("ana@empresa.com") ?? false)
        XCTAssertTrue(yes.text.contains("couldn't send"), yes.text)
        let no = try await run("prepare um e-mail para a Ana", confirm: false)
        XCTAssertTrue(no.text.contains("não autorizou"), no.text)
    }

    func testHistorySyncBothWaysOnce() async throws {
        await link.check()
        let phone = HistoryStore(url: nil), mark = UUID().uuidString
        await phone.append([Turn(speaker: .user, text: "do iPhone \(mark)"), Turn(speaker: .ultron, text: "ok")], to: UUID(), queue: true)
        try await link.sync(phone)
        let left = await phone.unsent()
        XCTAssertTrue(left.isEmpty)
        // Outro aparelho não recebe como “do computador” o que saiu de um telefone.
        let other = HistoryStore(url: nil)
        try await link.sync(other)
        let c = await other.all()
        XCTAssertFalse(c.flatMap(\.turns).contains { $0.text.contains(mark) })
        // O que foi falado no computador chega uma vez só.
        var r = HTTPRequest.json(URL(string: env["ULTRON_PC_URL"]! + "/v1/ultron/history")!,
                                 ["entries": [["id": .string("pc-\(mark)"), "ts": .number(Date().timeIntervalSince1970), "role": "user", "text": .string("do PC \(mark)"), "from": "pc"]]])
        r.headers["X-Ultron-Phone"] = env["ULTRON_PC_KEY"]!
        _ = try await http.data(r)
        let first = try await link.sync(other), second = try await link.sync(other)
        XCTAssertGreaterThanOrEqual(first, 1)
        XCTAssertEqual(second, 0)
    }

    func testOnlyFreeKeysAreCopied() async throws {
        let k = try await link.freeKeys()
        XCTAssertEqual(Array(k.keys), [.nvidia])
    }

    func testToolList() async throws {
        let t = try await link.tools()
        XCTAssertTrue(t.contains { $0.name == "draft_email" && $0.on })
    }

    /// O servidor cai e volta: o iPhone percebe os dois sem reiniciar.
    func testReconnects() async throws {
        guard let flag = env["ULTRON_RESTART_FLAG"] else { throw XCTSkip("só com o roteiro de queda") }
        await link.check()
        FileManager.default.createFile(atPath: flag, contents: nil)
        var seen: [Bool] = []
        for _ in 0..<80 where !(seen.contains(false) && seen.last == true) {
            seen.append(await link.check().isOnline)
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTAssertTrue(seen.contains(false), "não percebeu a queda")
        XCTAssertEqual(seen.last, true, "não voltou")
    }
}

/// Contra a internet de verdade. Só com `ULTRON_NET=1`.
final class RealInternetTests: XCTestCase {
    func testGoogleExplainsABadKey() async throws {
        guard ProcessInfo.processInfo.environment["ULTRON_NET"] != nil else { throw XCTSkip("sem internet") }
        let route = BrainSettings().cloudRoutes(keys: [.google: "AIzaSy_chave_que_nao_existe_0000000000"])[0]
        let why = await ModelClient(http: URLSessionTransport()).tryRoute(route)
        XCTAssertTrue(why?.contains("não aceitou a chave") ?? false, why ?? "nil")
    }

    func use(_ t: SimpleTool, _ args: JSONValue) async throws -> String {
        guard ProcessInfo.processInfo.environment["ULTRON_NET"] != nil else { throw XCTSkip("sem internet") }
        let r = try await t.run(args)
        print("INTERNET \(t.spec.name): \(r.text.prefix(300))")
        XCTAssertTrue(r.ok, r.text)
        return r.text
    }
    func testWeather() async throws {
        let t = try await use(CoreTools.weather(URLSessionTransport()) { "" }, ["place": "Santos"])
        XCTAssertTrue(t.contains("grau") || t.contains("°"), t)
    }
    func testNews() async throws {
        let t = try await use(CoreTools.news(URLSessionTransport()), [:])
        XCTAssertGreaterThan(t.count, 80)
    }
    func testSearch() async throws {
        let t = try await use(CoreTools.search(URLSessionTransport()), ["query": "população de Salvador Bahia"])
        XCTAssertTrue(t.contains("Salvador"), t)
    }
}
