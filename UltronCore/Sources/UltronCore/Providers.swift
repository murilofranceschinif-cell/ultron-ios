import Foundation

/// Os provedores do OpenUltron (brain.ts e ultron_brain.py). Todos falam o formato OpenAI.
public enum Provider: String, Codable, CaseIterable, Sendable, Identifiable {
    case google, openrouter, nvidia, claude, openai, custom
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .google: return "Google Gemini"
        case .openrouter: return "OpenRouter"
        case .nvidia: return "NVIDIA"
        case .claude: return "Claude"
        case .openai: return "OpenAI"
        case .custom: return "Outro (compatível com OpenAI)"
        }
    }

    public var isPaid: Bool { self == .claude || self == .openai || self == .custom }

    public var baseURL: String {
        switch self {
        case .google: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .nvidia: return "https://integrate.api.nvidia.com/v1"
        case .claude: return "https://api.anthropic.com/v1"
        case .openai: return "https://api.openai.com/v1"
        case .custom: return ""
        }
    }

    /// Modelos padrão, na ordem de tentativa (os mesmos que o OpenUltron usa em dezembro de 2026).
    public var models: [String] {
        switch self {
        case .google: return ["gemini-3.8-flash", "gemini-3.5-flash-lite"]
        case .openrouter: return ["nvidia/nemotron-3.5-lightning:free", "z-ai/glm-5.3:free"]
        case .nvidia: return ["nvidia/nemotron-3.5-lightning-30b-a3b"]
        case .claude: return ["claude-haiku-5-5"]
        case .openai: return ["gpt-6-luna"]
        case .custom: return []
        }
    }

    /// Página onde a chave é criada.
    public var keyPage: URL? {
        switch self {
        case .google: return URL(string: "https://aistudio.google.com/apikey")
        case .openrouter: return URL(string: "https://openrouter.ai/settings/keys")
        case .nvidia: return URL(string: "https://build.nvidia.com/settings/api-keys")
        case .claude: return URL(string: "https://platform.claude.com/settings/keys")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .custom: return nil
        }
    }

    public var note: String {
        switch self {
        case .google: return "Gratuito e sem cartão. No plano grátis, o Google pode usar o que você envia para melhorar os produtos dele."
        case .openrouter: return "Gratuito e sem cartão, com os modelos que terminam em “:free”. Há um limite por dia."
        case .nvidia: return "Gratuito, com limite por minuto. Pode pedir seu telefone no cadastro."
        case .claude: return "Pago por uso na sua conta da Anthropic."
        case .openai: return "Pago por uso na sua conta da OpenAI."
        case .custom: return "Qualquer serviço que fale o formato OpenAI, com endereço https. Pode ser cobrado."
        }
    }

    /// De quem é uma chave colada, para ninguém precisar escolher.
    public static func owner(of key: String) -> Provider? {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if k.matches("^sk-ant-api\\S{20,}$", options: []) { return .claude }
        if k.matches("^sk-(proj|svcacct)-\\S{20,}$", options: []) { return .openai }
        if k.matches("^nvapi-\\S{20,}$", options: []) { return .nvidia }
        if k.matches("^sk-or-\\S{20,}$", options: []) { return .openrouter }
        if k.matches("^(AQ\\.|AIza)\\S{20,}$", options: []) { return .google }
        return nil
    }

    var extras: [String: JSONValue] {
        switch self {
        case .nvidia, .openrouter, .openai: return ["reasoning_effort": "none"]
        case .google: return ["reasoning_effort": "low"]
        case .claude, .custom: return [:]
        }
    }
}

/// Um caminho concreto até um modelo.
public struct Route: Equatable, Sendable {
    public var name: String
    public var url: URL
    public var headers: [String: String]
    public var model: String
    public var extras: [String: JSONValue]
    /// OpenAI e Claude recusam temperatura e contam o raciocínio no limite.
    public var modernLimits: Bool
    /// A resposta sai do computador do usuário, não de uma nuvem.
    public var isPC = false

    func body(messages: [ChatMessage], tools: [ToolSpec], maxTokens: Int) -> JSONValue {
        var b = extras
        b["model"] = .string(model)
        b["stream"] = true
        b["messages"] = .array(messages.map(\.wire))
        if !tools.isEmpty { b["tools"] = .array(tools.map(\.wire)) }
        if modernLimits { b["max_completion_tokens"] = .number(Double(maxTokens)) }
        else {
            b["max_tokens"] = .number(Double(maxTokens))
            b["temperature"] = 0.5
        }
        return .object(b)
    }
}

/// Escolhas de IA. Sem segredos: as chaves ficam no Keychain.
public struct BrainSettings: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable, Identifiable {
        case auto, pc, cloud, device
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .auto: return "Automático"
            case .pc: return "Só o meu computador"
            case .cloud: return "Só a nuvem"
            case .device: return "Só este iPhone"
            }
        }
        public var explanation: String {
            switch self {
            case .auto: return "Usa o computador quando ele responde, depois a nuvem e, sem internet, o modelo da Apple no aparelho."
            case .pc: return "Nada vai para a nuvem a partir do iPhone. Se o computador estiver desligado, o ULTRON avisa."
            case .cloud: return "Usa as chaves salvas neste iPhone, na ordem abaixo."
            case .device: return "Funciona sem internet e nada sai do iPhone. Precisa de um aparelho com Apple Intelligence."
            }
        }
    }

    public var mode: Mode = .auto
    /// Provedores pagos só respondem depois que você liga.
    public var paidEnabled: Set<Provider> = []
    public var disabled: Set<Provider> = []
    public var preferred: Provider?
    public var customBase = ""
    public var customModel = ""
    public var modelOverride: [Provider: String] = [:]

    public init() {}

    public func isUsable(_ p: Provider, key: String?) -> Bool {
        guard let key, !key.isEmpty, !disabled.contains(p) else { return false }
        if p == .custom, Self.customURL(customBase) == nil || customModel.isEmpty { return false }
        return !p.isPaid || paidEnabled.contains(p)
    }

    static func customURL(_ base: String) -> URL? {
        let clean = base.trimmingCharacters(in: .whitespacesAndNewlines).replacing("/+$", with: "").replacing("/chat/completions$", with: "")
        guard let u = URL(string: clean + "/chat/completions"), u.scheme == "https", u.host != nil, u.user == nil else { return nil }
        return u
    }

    /// Todos os caminhos de nuvem, na ordem de tentativa.
    public func cloudRoutes(keys: [Provider: String]) -> [Route] {
        var order: [Provider] = [.google, .openrouter, .nvidia, .claude, .openai, .custom]
        // Um provedor pago que você ligou foi escolhido de propósito: vem antes dos grátis.
        order.sort { a, b in
            let rank = { (p: Provider) in p == preferred ? 0 : p.isPaid ? 1 : 2 }
            return rank(a) < rank(b)
        }
        return order.flatMap { p -> [Route] in
            guard isUsable(p, key: keys[p]), let key = keys[p] else { return [] }
            let url = p == .custom ? Self.customURL(customBase) : URL(string: p.baseURL + "/chat/completions")
            guard let url else { return [] }
            let chosen = modelOverride[p].flatMap { $0.isEmpty ? nil : $0 }
            let models = p == .custom ? [customModel] : chosen.map { [$0] } ?? p.models
            return models.map {
                Route(name: p.name, url: url, headers: ["Authorization": "Bearer \(key)"], model: $0, extras: p.extras,
                      modernLimits: p == .claude || p == .openai)
            }
        }
    }
}

/// Conversa com um modelo e, quando ele falha antes de falar, passa para o próximo.
public struct ModelClient: Sendable {
    let http: HTTPTransport
    /// Um servidor que não diz nada por esse tempo perde a vez.
    var patience: TimeInterval

    public init(http: HTTPTransport, patience: TimeInterval = 25) {
        self.http = http
        self.patience = patience
    }

    struct Slow: Error {}
    static let hurried: TimeInterval = 6

    public func ask(_ route: Route, messages: [ChatMessage], tools: [ToolSpec], maxTokens: Int = 1500, hurry: Bool = false) -> AsyncThrowingStream<ModelEvent, Error> {
        let request = HTTPRequest.json(route.url, route.body(messages: messages, tools: tools, maxTokens: maxTokens),
                                       headers: route.headers.merging(["Accept": "text/event-stream"]) { a, _ in a }, timeout: 90)
        // Com outro modelo na fila, ninguém fica 25 segundos olhando para um servidor lotado.
        let patience = hurry ? min(self.patience, Self.hurried) : self.patience, http = self.http
        return AsyncThrowingStream { out in
            let first = Flag()
            let reader = Task {
                do {
                    var lines = LineBuffer(), sse = SSEAssembler(), think = ThinkFilter()
                    func take(_ line: String) throws {
                        guard let raw = try sse.add(line: line) else { return }
                        first.set()
                        let text = think.add(raw)
                        if !text.isEmpty { out.yield(.text(text)) }
                    }
                    for try await chunk in http.stream(request) {
                        for line in lines.add(chunk) {
                            if line.hasPrefix("data:"), line.contains("tool_calls") { first.set() }
                            try take(line)
                        }
                    }
                    try Task.checkCancellation()
                    if let line = lines.flush() { try take(line) }
                    let tail = think.flush()
                    if !tail.isEmpty { out.yield(.text(tail)) }
                    let calls = sse.finish()
                    if !calls.isEmpty { out.yield(.toolCalls(calls)) }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            let watchdog = Task {
                try? await Task.sleep(nanoseconds: UInt64(patience * 1e9))
                if !Task.isCancelled, !first.value {
                    out.finish(throwing: Slow())
                    reader.cancel()
                }
            }
            out.onTermination = { _ in
                reader.cancel()
                watchdog.cancel()
            }
        }
    }

    /// Testa uma chave com uma pergunta mínima. nil = funciona.
    public func tryRoute(_ route: Route) async -> String? {
        do {
            for try await _ in ask(route, messages: [ChatMessage(.user, "Diga apenas OK.")], tools: [], maxTokens: route.modernLimits ? 64 : 200) { return nil }
            return nil
        } catch let e as HTTPError where e.status == 429 || e.status >= 500 {
            return nil // limite ou servidor cheio: a chave em si está certa
        } catch { return ModelClient.explain(error, name: route.name) }
    }

    /// Por que não respondeu, em palavras que dizem o que fazer.
    public static func explain(_ error: Error, name: String) -> String {
        if error is Slow { return "\(name) está demorando demais para responder." }
        if let e = error as? HTTPError {
            switch e.status {
            case 400 where e.body.matches("api.?key"), 401, 403:
                return "\(name) não aceitou a chave. Copie-a de novo ou crie outra em Ajustes › Inteligência artificial."
            case 402: return "\(name) diz que os créditos desta chave acabaram."
            case 404: return "\(name) não tem mais esse modelo. Escolha outro em Ajustes › Inteligência artificial."
            case 429: return "O limite de uso de \(name) acabou por enquanto. Tente mais tarde ou adicione outra chave gratuita."
            case 500...: return "\(name) está sobrecarregado agora. Tente de novo em instantes."
            default: return "\(name) não entendeu o pedido (erro \(e.status))."
            }
        }
        if let e = error as? URLError {
            switch e.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return "Sem conexão com a internet."
            case .timedOut: return "\(name) está demorando demais para responder."
            default: return "Não consegui chegar até \(name). Verifique a internet."
            }
        }
        return "\(name) não respondeu."
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var value: Bool { lock.withLock { on } }
    func set() { lock.withLock { on = true } }
}
