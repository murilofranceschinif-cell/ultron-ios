import Foundation
import XCTest
@testable import UltronCore

/// Segunda-feira, 28 de dezembro de 2026, 10h00 em São Paulo.
let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    return c
}()
let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 10))!
func stamp(_ d: Date) -> String { Commands.isoLocal(d, cal) }

/// Rede de mentira: responde pela primeira regra que combina e guarda o que foi pedido.
final class FakeHTTP: HTTPTransport, @unchecked Sendable {
    enum Reply { case text(String), status(Int, String), fail(URLError.Code), chunks([String]), hang }
    private let lock = NSLock()
    private var script: [(String, [Reply])] = []
    private var _seen: [HTTPRequest] = []
    var seen: [HTTPRequest] { lock.withLock { _seen } }

    /// Respostas em sequência para endereços que contêm `part`; a última se repete.
    func on(_ part: String, _ replies: Reply...) { lock.withLock { script.insert((part, replies), at: 0) } }

    private func next(_ r: HTTPRequest) -> Reply {
        lock.withLock {
            _seen.append(r)
            guard let i = script.firstIndex(where: { r.url.absoluteString.contains($0.0) }) else { return .fail(.cannotFindHost) }
            return script[i].1.count > 1 ? script[i].1.removeFirst() : script[i].1[0]
        }
    }

    func data(_ r: HTTPRequest) async throws -> Data {
        var out = ""
        for try await c in stream(r) { out += c }
        return Data(out.utf8)
    }

    func stream(_ r: HTTPRequest) -> AsyncThrowingStream<String, Error> {
        let reply = next(r)
        return AsyncThrowingStream { c in
            switch reply {
            case .text(let t): c.yield(t); c.finish()
            case .chunks(let a): a.forEach { c.yield($0) }; c.finish()
            case .status(let s, let b): c.finish(throwing: HTTPError(status: s, body: b))
            case .fail(let e): c.finish(throwing: URLError(e))
            case .hang: break
            }
        }
    }
}

func sse(_ text: String) -> FakeHTTP.Reply {
    .chunks(text.split(separator: " ", omittingEmptySubsequences: false).map { w in
        "data: \(JSONValue.object(["choices": [["delta": ["content": .string(w + " ")]]]]).text)\n\n"
    } + ["data: [DONE]\n\n"])
}

func sseCall(_ name: String, _ args: JSONValue, id: String = "c1") -> FakeHTTP.Reply {
    let a = args.text, half = a.index(a.startIndex, offsetBy: a.count / 2)
    func d(_ v: JSONValue) -> String { "data: \(JSONValue.object(["choices": [["delta": ["tool_calls": [v]]]]]).text)\n\n" }
    return .chunks([d(["index": 0, "id": .string(id), "function": ["name": .string(name), "arguments": .string(String(a[..<half]))]]),
                    d(["index": 0, "function": ["arguments": .string(String(a[half...]))]]), "data: [DONE]\n\n"])
}

actor FakeConfirmer: Confirmer {
    var answer: Bool
    var asked: [ActionRequest] = []
    init(_ answer: Bool) { self.answer = answer }
    func confirm(_ request: ActionRequest) async -> Bool { asked.append(request); return answer }
}

final class Box<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}
