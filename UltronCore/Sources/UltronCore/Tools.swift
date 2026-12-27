import Foundation

public struct ToolSpec: Equatable, Sendable {
    public var name: String
    public var description: String
    public var parameters: JSONValue

    public init(_ name: String, _ description: String, _ properties: [String: JSONValue] = [:], required: [String] = []) {
        self.name = name
        self.description = description
        parameters = ["type": "object", "properties": .object(properties), "required": .array(required.map { .string($0) })]
    }

    var wire: JSONValue {
        ["type": "function", "function": ["name": .string(name), "description": .string(description), "parameters": parameters]]
    }

    public static func text(_ d: String) -> JSONValue { ["type": "string", "description": .string(d)] }
    public static func integer(_ d: String) -> JSONValue { ["type": "integer", "description": .string(d)] }
    public static func choice(_ d: String, _ values: [String]) -> JSONValue {
        ["type": "string", "description": .string(d), "enum": .array(values.map { .string($0) })]
    }
}

/// O quanto uma ferramenta pode mexer nas coisas do usuário.
public enum Risk: String, Codable, Sendable {
    /// Só lê, ou faz algo inofensivo e fácil de desfazer neste app.
    case safe
    /// Cria ou abre algo que você pediu. Pede confirmação quando a ideia pode ter vindo de fora.
    case act
    /// Apaga, envia, liga ou altera: confirma sempre.
    case sensitive
}

public struct ToolResult: Equatable, Sendable {
    public var text: String
    public var ok: Bool
    /// O texto veio da internet, de um e-mail ou de um convite: é dado, nunca ordem.
    public var untrusted: Bool

    public init(_ text: String, ok: Bool = true, untrusted: Bool = false) {
        self.text = text
        self.ok = ok
        self.untrusted = untrusted
    }

    public static func fail(_ text: String) -> ToolResult { ToolResult(text, ok: false) }
}

public protocol AssistantTool: Sendable {
    var spec: ToolSpec { get }
    /// O que aparece na tela enquanto roda: “Consultando a agenda”.
    var status: String { get }
    func risk(_ args: JSONValue) -> Risk
    /// Exatamente o que vai acontecer, escrito pelo código e não pelo modelo.
    func summary(_ args: JSONValue) -> String
    func run(_ args: JSONValue) async throws -> ToolResult
}

extension AssistantTool {
    public func risk(_ args: JSONValue) -> Risk { .safe }
    public func summary(_ args: JSONValue) -> String { status }
}

/// Uma ferramenta feita com closures.
public struct SimpleTool: AssistantTool {
    public let spec: ToolSpec
    public let status: String
    let riskOf: @Sendable (JSONValue) -> Risk
    let summaryOf: (@Sendable (JSONValue) -> String)?
    let body: @Sendable (JSONValue) async throws -> ToolResult

    public init(_ spec: ToolSpec, status: String, risk: Risk = .safe,
                summary: (@Sendable (JSONValue) -> String)? = nil,
                run: @escaping @Sendable (JSONValue) async throws -> ToolResult) {
        self.spec = spec
        self.status = status
        riskOf = { _ in risk }
        summaryOf = summary
        body = run
    }

    public func risk(_ args: JSONValue) -> Risk { riskOf(args) }
    public func summary(_ args: JSONValue) -> String { summaryOf?(args) ?? status }
    public func run(_ args: JSONValue) async throws -> ToolResult { try await body(args) }
}

/// O pedido que aparece na tela com “Confirmar” e “Cancelar”.
public struct ActionRequest: Equatable, Sendable, Identifiable {
    public let id: UUID
    public var tool: String
    public var summary: String
    /// Há texto de fora nesta conversa: vale olhar com calma antes de aceitar.
    public var warning: String?

    public init(id: UUID = UUID(), tool: String, summary: String, warning: String? = nil) {
        self.id = id
        self.tool = tool
        self.summary = summary
        self.warning = warning
    }
}

/// Quem responde é sempre a pessoa, por toque ou por um “sim” claro; nunca o modelo.
public protocol Confirmer: Sendable {
    func confirm(_ request: ActionRequest) async -> Bool
}

/// Registro do que foi feito (e do que você recusou), com segredos escondidos.
public struct ActionEntry: Codable, Equatable, Sendable, Identifiable {
    public enum Outcome: String, Codable, Sendable { case done, failed, refused, stopped }
    public var id = UUID()
    public var date: Date
    public var tool: String
    public var summary: String
    public var result: String
    public var outcome: Outcome
}

public actor ActionLog {
    private let file: JSONFile<[ActionEntry]>
    private var entries: [ActionEntry]
    static let limit = 1000

    public init(url: URL?) {
        file = JSONFile(url: url)
        entries = file.load() ?? []
    }

    public func add(tool: String, summary: String, result: String, outcome: ActionEntry.Outcome, date: Date = Date()) {
        entries.append(ActionEntry(date: date, tool: tool, summary: Redactor.redact(summary).clipped(500),
                                   result: Redactor.redact(result).clipped(500), outcome: outcome))
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
        file.save(entries)
    }

    /// Mais novas primeiro.
    public func recent(_ limit: Int = 200) -> [ActionEntry] { Array(entries.suffix(limit).reversed()) }

    public func clear() {
        entries = []
        file.save(entries)
    }
}

/// Um valor em um arquivo JSON, gravado de forma atômica e, no iPhone, cifrado
/// enquanto o aparelho não foi desbloqueado nenhuma vez depois de ligar.
struct JSONFile<T: Codable & Sendable>: Sendable {
    let url: URL?

    func load() -> T? {
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        do { return try Self.decoder.decode(T.self, from: d) } catch {
            // Um arquivo ilegível é guardado ao lado, nunca apagado por cima.
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("ilegivel-\(Int(Date().timeIntervalSince1970))"))
            return nil
        }
    }

    @discardableResult
    func save(_ value: T) -> Bool {
        guard let url, let d = try? Self.encoder.encode(value) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        return (try? d.write(to: url, options: options)) != nil
    }

    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .millisecondsSince1970; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .millisecondsSince1970; return d }
}
