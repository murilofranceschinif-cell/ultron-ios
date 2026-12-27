import Foundation

public enum Role: String, Codable, Sendable { case system, user, assistant, tool }

public struct ToolCall: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var arguments: String
    /// O Gemini 3 exige de volta a assinatura que mandou junto da chamada.
    public var extra: JSONValue?

    public init(id: String, name: String, arguments: String, extra: JSONValue? = nil) {
        self.id = id
        self.name = name
        self.arguments = arguments
        self.extra = extra
    }

    /// Argumentos já lidos. JSON quebrado vira objeto vazio: a ferramenta reclama do que falta.
    public var args: JSONValue { arguments.isEmpty ? .object([:]) : JSONValue.parse(arguments) ?? .object([:]) }
}

public struct ChatMessage: Codable, Equatable, Sendable {
    public var role: Role
    public var content: String
    public var toolCalls: [ToolCall]
    public var toolCallID: String?

    public init(_ role: Role, _ content: String, toolCalls: [ToolCall] = [], toolCallID: String? = nil) {
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
    }

    /// Formato OpenAI, o que todos os provedores do OpenUltron entendem.
    var wire: JSONValue {
        var o: [String: JSONValue] = ["role": .string(role.rawValue), "content": .string(content)]
        if !toolCalls.isEmpty {
            o["tool_calls"] = .array(toolCalls.map { c in
                var call: [String: JSONValue] = ["id": .string(c.id), "type": "function",
                                                 "function": ["name": .string(c.name), "arguments": .string(c.arguments.isEmpty ? "{}" : c.arguments)]]
                if let extra = c.extra { call["extra_content"] = extra }
                return .object(call)
            })
        }
        if let toolCallID { o["tool_call_id"] = .string(toolCallID) }
        return .object(o)
    }
}

/// O que chega de um modelo enquanto responde.
public enum ModelEvent: Equatable, Sendable {
    case text(String)
    case toolCalls([ToolCall])
}

/// Lê o fluxo SSE no formato OpenAI: texto na hora, chamadas de ferramenta montadas até o fim.
struct SSEAssembler {
    private struct Partial { var id = "", name = "", args = "", extra: JSONValue? }
    private var calls: [Int: Partial] = [:]
    private var slot: [Int: Int] = [:] // índice do servidor → nossa chamada

    mutating func add(line: String) throws -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard payload != "[DONE]", let j = JSONValue.parse(payload) else { return nil }
        if let error = j["error"], !error.isNull {
            throw HTTPError(status: error["code"]?.intValue ?? error["status"]?.intValue ?? 500,
                            body: error["message"]?.stringValue ?? error.stringValue ?? "erro no fluxo")
        }
        guard let choice = j["choices"]?[0] else { return nil }
        let delta = choice["delta"] ?? choice["message"]
        for (n, c) in (delta?["tool_calls"]?.arrayValue ?? []).enumerated() {
            let i = c["index"]?.intValue ?? n
            let id = c["id"]?.stringValue ?? ""
            // Alguns servidores repetem o índice 0 para chamadas diferentes: um id novo é outra chamada.
            if let old = slot[i].flatMap({ calls[$0] }), !id.isEmpty, !old.id.isEmpty, old.id != id { slot[i] = nil }
            let key = slot[i] ?? calls.count
            slot[i] = key
            var p = calls[key] ?? Partial()
            if !id.isEmpty { p.id = id }
            if let name = c["function"]?["name"]?.stringValue, !name.isEmpty { p.name = name }
            switch c["function"]?["arguments"] {
            case .string(let s)?: p.args += s
            case .object(let o)?: p.args = JSONValue.object(o).text // Ollama manda o objeto pronto
            default: break
            }
            if let extra = c["extra_content"] { p.extra = extra }
            calls[key] = p
        }
        guard case .string(let text)? = delta?["content"], !text.isEmpty else { return nil }
        return text
    }

    func finish() -> [ToolCall] {
        calls.sorted { $0.key < $1.key }.compactMap { i, p in
            p.name.isEmpty ? nil : ToolCall(id: p.id.isEmpty ? "call_\(i)" : p.id, name: p.name, arguments: p.args, extra: p.extra)
        }
    }
}

/// Tira do texto o raciocínio `<think>…</think>` que alguns modelos abertos deixam escapar,
/// mesmo com a marca partida entre dois pedaços.
struct ThinkFilter {
    private var hold = ""
    private var inside = false

    mutating func add(_ s: String) -> String {
        hold += s
        var out = ""
        while true {
            let mark = inside ? "</think>" : "<think>"
            if let r = hold.range(of: mark) {
                if !inside { out += hold[..<r.lowerBound] }
                hold = String(hold[r.upperBound...])
                inside.toggle()
                continue
            }
            let keep = (1..<mark.count).reversed().first { hold.hasSuffix(String(mark.prefix($0))) } ?? 0
            if !inside { out += hold.dropLast(keep) }
            hold = String(hold.suffix(keep))
            return out
        }
    }

    mutating func flush() -> String {
        defer { hold = "" }
        return inside ? "" : hold
    }
}
