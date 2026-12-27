import XCTest
@testable import UltronCore

final class SafetyTests: XCTestCase {
    func testRedacts() {
        for (raw, gone) in [("chave sk-or-v1-abcdefghijklmnopqrstuvwx fim", "sk-or"), ("nvapi-AbCdEfGhIjKlMnOpQrStUvWx12", "nvapi"),
                            ("AIzaSyA1234567890abcdefghijklmnopqrstu", "AIza"), ("Seu código de verificação é 482913", "482913"), ("código de segurança: 5521", "5521"),
                            ("minha senha é hunter2", "hunter2"), ("a senha do wifi é casa1234", "casa1234"), ("PIN: 4821", "4821"),
                            ("cartão 4111 1111 1111 1111 val", "4111"), ("https://a.com/?token=abc123&x=1", "abc123")] {
            let out = Redactor.redact(raw)
            XCTAssertFalse(out.contains(gone), out)
            XCTAssertTrue(out.contains(Redactor.hidden), out)
        }
        for ok in ["Reunião às 10:30 em 12 de março de 2026", "Pedido 1234567812345678 enviado", "Faz 24 graus em Recife", "Ligar para 11 98765-4321", "comprar alpiste e pinhão"] {
            XCTAssertEqual(Redactor.redact(ok), ok)
        }
    }

    func testSecretsNeverEnterMemory() async {
        let m = MemoryStore(url: nil)
        for s in ["minha senha é girassol", "o PIN do cartão é 4821", "minha conta bancária é 12345-6", "agência 1234 conta 55555", "meu cartão é 4111 1111 1111 1111"] {
            do { try await m.add(s); XCTFail("guardou: \(s)") } catch { XCTAssertEqual(error as? MemoryStore.Failure, .secret, s) }
        }
        for s in ["preciso trocar minha senha do e-mail", "prefiro pagar com cartão", "eu estaciono no piso 3"] { _ = try? await m.add(s) }
        let n = await m.all().count
        XCTAssertEqual(n, 3)
    }

    func testWebGuard() {
        for ok in ["https://g1.globo.com/a", "http://example.com", "https://8.8.8.8/"] { XCTAssertTrue(WebGuard.isPublic(URL(string: ok)!), ok) }
        for no in ["http://localhost:8000", "http://127.0.0.1", "https://192.168.0.1", "http://10.1.2.3", "http://172.20.1.1", "http://169.254.169.254/latest", "file:///etc/passwd",
                   "https://pc.tail1.ts.net", "http://roteador.local", "http://impressora", "http://[::1]/", "http://[fe80::1]/", "http://2130706433/", "http://0x7f.1/", "http://127.1/",
                   "http://010.0.0.1/", "https://user:pw@g1.globo.com", "javascript:alert(1)", "http://100.100.100.100", "http://localhost./", "http://[::ffff:127.0.0.1]/"] {
            guard let u = URL(string: no) else { continue }
            XCTAssertFalse(WebGuard.isPublic(u), no)
        }
    }

    func testPairingCode() {
        let k = "abcDEF_123-456789xyz"
        XCTAssertEqual(PCAddress(code: "ultron-link:meu-pc.tail1234.ts.net#\(k)")?.base.absoluteString, "https://meu-pc.tail1234.ts.net")
        XCTAssertEqual(PCAddress(address: "Meu-PC.tail1234.ts.net/", key: k)?.key, k)
        for bad in ["ultron-link:evil.com#\(k)", "ultron-link:a.ts.net.evil.com#\(k)", "ultron-link:a.ts.net#curta", "https://a.ts.net#\(k)", "ultron-link:a.ts.net", "ultron-link:x@a.ts.net#\(k)",
                    "ultron-link:a.ts.net:8000#\(k)", "ultron-link:a.ts.net/x#\(k)", "ultron-link:a.ts.net#\(k)\n#x"] { XCTAssertNil(PCAddress(code: bad), bad) }
        XCTAssertNil(PCAddress(address: "http://a.ts.net", key: k))
    }

    func testActionLogRedactsAndPersists() async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID()).json")
        let log = ActionLog(url: url)
        await log.add(tool: "x", summary: "minha senha é abc123", result: "ok", outcome: .done)
        let again = await ActionLog(url: url).recent()
        XCTAssertEqual(again.count, 1)
        XCTAssertFalse(again[0].summary.contains("abc123"))
    }
}
