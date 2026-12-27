import Foundation
import UltronCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// O modelo da Apple Intelligence, dentro do iPhone: funciona sem internet e nada sai do aparelho.
enum AppleModel {
    static func make() -> LocalModel? {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) { return OnDevice() }
        #endif
        return OldSystem()
    }
}

private struct OldSystem: LocalModel {
    func unavailableReason() async -> String? { "Responder sem internet exige o iOS 26 e um iPhone com Apple Intelligence." }
    func respond(system: String, messages: [ChatMessage], tools: [ToolSpec],
                 call: @escaping @Sendable (ToolCall) async -> String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
private struct OnDevice: LocalModel {
    /// A memória do modelo é pequena (4096 tokens): vão só as ferramentas que funcionam sem internet.
    static let useful = ["remember", "recall", "list_events", "create_event", "create_reminder", "list_reminders", "set_alarm", "set_timer", "open_app", "device_info"]

    func unavailableReason() async -> String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return SystemLanguageModel.default.supportsLocale(Locale(identifier: "pt_BR")) ? nil : "O modelo deste iPhone ainda não fala português."
        case .unavailable(.appleIntelligenceNotEnabled): return "Para responder sem internet, ligue a Apple Intelligence em Ajustes › Apple Intelligence e Siri."
        case .unavailable(.modelNotReady): return "O iPhone ainda está baixando o modelo da Apple Intelligence."
        case .unavailable(.deviceNotEligible): return "Este iPhone não tem Apple Intelligence, então não responde perguntas livres sem internet."
        case .unavailable: return "O modelo do iPhone não está disponível agora."
        }
    }

    func respond(system: String, messages: [ChatMessage], tools: [ToolSpec],
                 call: @escaping @Sendable (ToolCall) async -> String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { out in
            let work = Task {
                do {
                    let bridged = tools.filter { Self.useful.contains($0.name) }.compactMap { try? BridgedTool($0, call: call) }
                    var intro = system
                    let past = messages.dropLast()
                    if !past.isEmpty {
                        intro += "\n\nConversa até aqui:\n" + past.map { ($0.role == .user ? "Usuário: " : "ULTRON: ") + String($0.content.prefix(300)) }.joined(separator: "\n")
                    }
                    let session = LanguageModelSession(tools: bridged, instructions: intro)
                    var sent = ""
                    // Cada parte traz o texto inteiro até ali; aqui sai só o que é novo.
                    for try await part in session.streamResponse(to: messages.last?.content ?? "") {
                        let all = part.content
                        guard all.count > sent.count, all.hasPrefix(sent) else { continue }
                        out.yield(String(all.dropFirst(sent.count)))
                        sent = all
                    }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
}

/// Uma ferramenta do ULTRON no formato da Apple. Risco, confirmação e registro continuam no `Assistant`.
@available(iOS 26, *)
private struct BridgedTool: Tool {
    typealias Arguments = GeneratedContent
    let name: String
    let description: String
    let parameters: GenerationSchema
    let run: @Sendable (ToolCall) async -> String

    init(_ spec: ToolSpec, call: @escaping @Sendable (ToolCall) async -> String) throws {
        name = spec.name
        description = spec.description
        run = call
        let required = Set(spec.parameters["required"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        let fields = (spec.parameters["properties"]?.objectValue ?? [:]).sorted { $0.key < $1.key }.map { key, value -> DynamicGenerationSchema.Property in
            let schema: DynamicGenerationSchema
            if let options = value["enum"]?.arrayValue?.compactMap(\.stringValue), !options.isEmpty {
                schema = DynamicGenerationSchema(name: "\(spec.name)_\(key)", anyOf: options)
            } else {
                switch value["type"]?.stringValue {
                case "integer": schema = DynamicGenerationSchema(type: Int.self)
                case "boolean": schema = DynamicGenerationSchema(type: Bool.self)
                default: schema = DynamicGenerationSchema(type: String.self)
                }
            }
            return .init(name: key, description: value["description"]?.stringValue, schema: schema, isOptional: !required.contains(key))
        }
        parameters = try GenerationSchema(root: DynamicGenerationSchema(name: spec.name, properties: fields), dependencies: [])
    }

    func call(arguments: GeneratedContent) async throws -> String {
        await run(ToolCall(id: UUID().uuidString, name: name, arguments: arguments.jsonString))
    }
}
#endif
