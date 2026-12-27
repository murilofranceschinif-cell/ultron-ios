import Foundation

/// O endereço e a chave do computador, lidos do QR que o OpenUltron mostra em Ajustes › Phone.
public struct PCAddress: Codable, Equatable, Sendable {
    public let base: URL
    /// Segredo: guardado no Keychain, nunca nos ajustes.
    public let key: String

    init(unchecked base: URL, key: String) {
        self.base = base
        self.key = key
    }

    /// `ultron-link:meu-pc.tail1234.ts.net#chave`. Só vale um endereço do Tailscale, sempre com https.
    public init?(code: String) {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("ultron-link:") else { return nil }
        let rest = t.dropFirst("ultron-link:".count)
        guard let hash = rest.firstIndex(of: "#") else { return nil }
        self.init(address: "https://" + rest[..<hash], key: String(rest[rest.index(after: hash)...]))
    }

    /// Digitado à mão: endereço e chave que aparecem embaixo do QR.
    public init?(address: String, key: String) {
        var a = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !a.contains("://") { a = "https://" + a }
        while a.hasSuffix("/") { a.removeLast() }
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = a.match("^https://([a-z0-9-]+(?:\\.[a-z0-9-]+)*\\.ts\\.net)$", options: []), let host = m[1],
              k.matches("^[A-Za-z0-9_-]{16,64}$", options: []), let url = URL(string: "https://\(host)") else { return nil }
        self.init(unchecked: url, key: k)
    }

    public var host: String { base.host ?? "" }
}

public enum PCState: Equatable, Sendable {
    case unlinked
    case checking
    case online(model: String)
    /// Desligado, sem Tailscale ou sem internet.
    case offline
    /// O computador respondeu, mas esta chave não vale mais.
    case unpaired

    public var isOnline: Bool { if case .online = self { return true }; return false }
}

public struct PCReply: Equatable, Sendable {
    public var text: String
    /// O computador está esperando um “sim” para enviar, apagar, publicar…
    public var pending: Bool
}

/// Fala com o servidor do OpenUltron pelos mesmos caminhos que o app Android usa.
public actor PCLink {
    private let http: HTTPTransport
    private var address: PCAddress?
    private let extraHeaders: [String: String]
    public private(set) var state: PCState = .unlinked

    public init(http: HTTPTransport, address: PCAddress? = nil) {
        self.init(http: http, address: address, extraHeaders: [:])
    }

    init(http: HTTPTransport, address: PCAddress?, extraHeaders: [String: String]) {
        self.http = http
        self.address = address
        self.extraHeaders = extraHeaders
        state = address == nil ? .unlinked : .offline
    }

    public func setAddress(_ a: PCAddress?) {
        address = a
        state = a == nil ? .unlinked : .offline
    }

    private func request(_ path: String, body: JSONValue? = nil, timeout: TimeInterval) throws -> HTTPRequest {
        guard let address, let url = URL(string: address.base.absoluteString + path) else { throw URLError(.badURL) }
        let headers = extraHeaders.merging(["X-Ultron-Phone": address.key]) { _, b in b }
        return body.map { .json(url, $0, headers: headers, timeout: timeout) } ?? HTTPRequest(url, headers: headers, timeout: timeout)
    }

    private func json(_ path: String, body: JSONValue? = nil, timeout: TimeInterval = 10) async throws -> JSONValue {
        let d = try await http.data(request(path, body: body, timeout: timeout))
        guard let j = try? JSONDecoder().decode(JSONValue.self, from: d) else { throw HTTPError(status: 502, body: "resposta que não é JSON") }
        return j
    }

    /// O computador está ao alcance agora?
    @discardableResult
    public func check() async -> PCState {
        guard let asked = address else { state = .unlinked; return state }
        var new: PCState
        do {
            let paired = try await json("/v1/ultron/phone", timeout: 5)
            guard paired["paired"] != nil else { throw HTTPError(status: 502) }
            // O modelo configurado no computador vem primeiro na lista.
            let models = try? await json("/v1/models", timeout: 8)
            new = .online(model: models?["data"]?[0]?["id"]?.stringValue ?? "ultron-free")
        } catch let e as HTTPError where e.status == 403 || e.status == 401 {
            new = .unpaired
        } catch { new = .offline }
        // O computador pode ter sido trocado ou esquecido enquanto perguntávamos.
        if address == asked { state = new }
        return state
    }

    /// Um pedido falhou no meio: não espera a próxima verificação para tentar outro caminho.
    public func markOffline() { if state.isOnline { state = .offline } }

    /// O modelo do computador respondendo ao *nosso* agente, com as ferramentas do iPhone.
    public func route() throws -> Route {
        guard case .online(let model) = state, let address else { throw URLError(.cannotConnectToHost) }
        let r = try request("/v1/chat/completions", timeout: 90)
        return Route(name: "seu computador (\(address.host.split(separator: ".").first ?? "PC"))", url: r.url, headers: r.headers, model: model, extras: [:], modernLimits: false, isPC: true)
    }

    /// Pede ao assistente do computador, que usa as ferramentas de lá (e-mail, arquivos, navegador…).
    public func ask(_ text: String, conversation: String, history: [ChatMessage] = []) async throws -> PCReply {
        let messages = history.filter { $0.role == .user || $0.role == .assistant }.suffix(10).map(\.wire) + [ChatMessage(.user, text).wire]
        let j = try await json("/v1/ultron/reply", body: ["conversation_id": .string(conversation), "messages": .array(messages)], timeout: 180)
        return PCReply(text: Self.withoutFrames(j["text"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                       pending: j["draft_pending"]?.boolValue ?? false)
    }

    /// Os quadros de status (0x1E + JSON + quebra de linha) nunca aparecem nem são falados.
    static func withoutFrames(_ s: String) -> String { s.replacing("\u{1e}[^\\n]*(?:\\n|$)", with: "") }

    /// Envia o que falta e traz o que foi falado lá. Quantas falas novas chegaram.
    @discardableResult
    public func sync(_ history: HistoryStore) async throws -> Int {
        let queue = await history.unsent()
        for start in stride(from: 0, to: queue.count, by: 100) {
            let part = queue[start..<min(start + 100, queue.count)]
            let entries = part.map { t -> JSONValue in
                ["id": .string(t.id), "ts": .number(t.date.timeIntervalSince1970), "role": .string(t.speaker == .user ? "user" : "ultron"),
                 "text": .string(t.text), "from": "phone"]
            }
            _ = try await json("/v1/ultron/history", body: ["entries": .array(entries)])
            await history.markSent(Set(part.map(\.id)))
        }
        let got = try await json("/v1/ultron/history?limit=300")
        let turns = (got["entries"]?.arrayValue ?? []).compactMap { e -> Turn? in
            guard let id = e["id"]?.stringValue, let ts = e["ts"]?.numberValue, let role = e["role"]?.stringValue, let text = e["text"]?.stringValue else { return nil }
            return Turn(id: id, date: Date(timeIntervalSince1970: ts), speaker: role == "user" ? .user : .ultron, text: text, from: e["from"]?.stringValue ?? "pc")
        }
        return await history.merge(fromPC: turns)
    }

    /// As chaves de IA gratuitas do computador, para o iPhone funcionar quando ele estiver desligado.
    /// As pagas não são pedidas: ficam no computador.
    public func freeKeys() async throws -> [Provider: String] {
        let j = try await json("/v1/ultron/phone/keys")
        var out: [Provider: String] = [:]
        for p in [Provider.google, .openrouter, .nvidia] {
            if let k = j[p.rawValue]?.stringValue, !k.isEmpty { out[p] = k }
        }
        return out
    }

    /// A voz do ULTRON gerada no computador (WAV).
    public func speech(_ text: String) async throws -> Data {
        try await http.data(request("/v1/ultron/speak", body: ["text": .string(String(text.prefix(1500)))], timeout: 25))
    }

    public struct Tool: Equatable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String, description: String, group: String, on: Bool
    }

    /// As ferramentas que o computador oferece, e se cada uma está ligada lá.
    public func tools() async throws -> [Tool] {
        (try await json("/v1/ultron/tools").arrayValue ?? []).compactMap { t in
            guard let n = t["name"]?.stringValue else { return nil }
            return Tool(name: n, description: t["description"]?.stringValue ?? "", group: t["group"]?.stringValue ?? "", on: t["on"]?.boolValue ?? true)
        }
    }
}
