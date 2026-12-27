import XCTest
@testable import UltronCore

final class WireTests: XCTestCase {
    func calls(_ lines: [String]) throws -> [ToolCall] {
        var s = SSEAssembler()
        for l in lines { _ = try s.add(line: l) }
        return s.finish()
    }

    func testParallelCallsWithDistinctIndexes() throws {
        let c = try calls([
            #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","function":{"name":"x","arguments":"{\"q\":"}},{"index":1,"id":"b","function":{"name":"y","arguments":""}}]}}]}"#,
            #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"1}"}},{"index":1,"function":{"arguments":"{}"}}]}}]}"#])
        XCTAssertEqual(c.map(\.name), ["x", "y"])
        XCTAssertEqual(c[0].args["q"]?.intValue, 1)
    }

    func testServerThatRepeatsIndexZero() throws {
        let c = try calls([
            #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","function":{"name":"x","arguments":"{\"q\":1}"}}]}}]}"#,
            #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"b","function":{"name":"y","arguments":"{\"q\":2"}}]}}]}"#,
            #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"}"}}]}}]}"#])
        XCTAssertEqual(c.map { $0.args["q"]?.intValue }, [1, 2])
    }

    func testGeminiSignatureComesBack() throws {
        let c = try calls([#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"a","extra_content":{"google":{"thought_signature":"SIG"}},"function":{"name":"x","arguments":"{}"}}]}}]}"#])
        XCTAssertTrue(ChatMessage(.assistant, "", toolCalls: c).wire.text.contains("SIG"))
    }

    func testErrorInsideTheStream() {
        XCTAssertThrowsError(try calls([#"data: {"error":{"code":429,"message":"limite"}}"#])) { XCTAssertEqual(($0 as? HTTPError)?.status, 429) }
        XCTAssertNoThrow(try calls([": keepalive", "data: [DONE]", "data: {quebrado"]))
    }

    func testThinkFilter() {
        var t = ThinkFilter()
        var out = ""
        for c in "Oi <think>segredo</think>tudo < bem" { out += t.add(String(c)) }
        out += t.flush()
        XCTAssertEqual(out, "Oi tudo < bem")
    }

    func testUTF8Split() {
        let all = Array("maçã🔴".utf8)
        for cut in 0...all.count {
            let d = Data(all[..<cut])
            let n = URLSessionTransport.completeUTF8(d)
            XCTAssertNotNil(String(bytes: d.prefix(n), encoding: .utf8), "corte em \(cut)")
            XCTAssertLessThan(cut - n, 4)
        }
    }

    func testKeyOwner() {
        XCTAssertEqual(Provider.owner(of: " sk-or-v1-aaaaaaaaaaaaaaaaaaaaaaaa\n"), .openrouter)
        XCTAssertEqual(Provider.owner(of: "nvapi-aaaaaaaaaaaaaaaaaaaaaaaa"), .nvidia)
        XCTAssertEqual(Provider.owner(of: "AIzaaaaaaaaaaaaaaaaaaaaaaaaaaa"), .google)
        XCTAssertEqual(Provider.owner(of: "sk-ant-api03-aaaaaaaaaaaaaaaaaaaaa"), .claude)
        XCTAssertNil(Provider.owner(of: "minha senha"))
    }

    func testSearchPages() {
        let html = #"<a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fg1.globo.com%2Fa&rut=1">Título &amp; tal</a><a class="result__snippet" href="x">Um <b>trecho</b></a>"#
        XCTAssertEqual(Web.results(html), ["Título & tal (https://g1.globo.com/a): Um trecho"])
        XCTAssertEqual(Web.article("<nav>menu</nav><script>x()</script><p>Olá&nbsp;mundo</p><p>&#231;edilha</p>"), "Olá mundo\nçedilha")
    }

    func testFramesAreHidden() {
        XCTAssertEqual(PCLink.withoutFrames("Oi\u{1e}{\"type\":\"effort\"}\n mundo"), "Oi mundo")
    }
}
