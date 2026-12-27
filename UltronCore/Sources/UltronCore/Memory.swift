import Foundation

public struct MemoryItem: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable, Identifiable {
        case preference, person, fact, routine
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .preference: return "Preferências"
            case .person: return "Pessoas"
            case .fact: return "Fatos"
            case .routine: return "Rotina"
            }
        }
    }

    public var id: UUID
    public var text: String
    public var kind: Kind
    public var created: Date
    public var updated: Date

    public init(id: UUID = UUID(), text: String, kind: Kind = .fact, created: Date = Date(), updated: Date? = nil) {
        self.id = id
        self.text = text
        self.kind = kind
        self.created = created
        self.updated = updated ?? created
    }
}

/// O que você pediu para lembrar. Fica só no iPhone; vai ao modelo o que importa para a pergunta.
public actor MemoryStore {
    public enum Failure: Error, Equatable, Sendable { case secret, empty, full }
    static let limit = 500

    private let file: JSONFile<[MemoryItem]>
    private var items: [MemoryItem]
    public private(set) var enabled: Bool

    public init(url: URL?, enabled: Bool = true) {
        file = JSONFile(url: url)
        items = file.load() ?? []
        self.enabled = enabled
    }

    public func setEnabled(_ on: Bool) { enabled = on }
    public func all() -> [MemoryItem] { items.sorted { $0.updated > $1.updated } }

    @discardableResult
    public func add(_ text: String, kind: MemoryItem.Kind = .fact, now: Date = Date()) throws -> MemoryItem {
        let clean = try check(text)
        if let i = items.firstIndex(where: { $0.text.folded == clean.folded }) {
            items[i].updated = now
            file.save(items)
            return items[i]
        }
        if items.count >= Self.limit { throw Failure.full }
        let item = MemoryItem(text: clean, kind: kind, created: now)
        items.append(item)
        file.save(items)
        return item
    }

    public func update(_ id: UUID, text: String, kind: MemoryItem.Kind, now: Date = Date()) throws {
        let clean = try check(text)
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].text = clean
        items[i].kind = kind
        items[i].updated = now
        file.save(items)
    }

    public func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        file.save(items)
    }

    public func clear() {
        items = []
        file.save(items)
    }

    /// As lembranças que combinam com o texto, da mais parecida para a menos.
    public func search(_ query: String, limit: Int = 8) -> [MemoryItem] {
        let q = Self.keywords(query)
        guard !q.isEmpty else { return [] }
        return items.map { ($0, Self.score(q, $0.text)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.updated > $1.0.updated }
            .prefix(limit).map(\.0)
    }

    /// O que vai junto da pergunta: o que combina com ela, mais preferências e novidades. Até 24.
    public func relevant(to query: String) -> [MemoryItem] {
        guard enabled else { return [] }
        if items.count <= 24 { return items }
        var out = search(query, limit: 12)
        for m in all() where m.kind == .preference && out.count < 18 && !out.contains(m) { out.append(m) }
        for m in all() where out.count < 24 && !out.contains(m) { out.append(m) }
        return out
    }

    private func check(_ text: String) throws -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).clipped(400)
        if t.isEmpty { throw Failure.empty }
        if Redactor.looksSecret(t) { throw Failure.secret }
        return t
    }

    static let stop: Set<String> = Set("a o as os um uma uns umas de do da dos das em no na nos nas por para pra com sem que e ou se eu voce me meu minha meus minhas seu sua qual quais quem quando onde como e eh esta estao foi ser ter tem ao aos mais muito sobre isso isto lembra lembrar".split(separator: " ").map(String.init))

    static func keywords(_ s: String) -> [String] { s.words.filter { $0.count > 1 && !stop.contains($0) } }

    /// Palavra igual vale 2; mesma raiz ("estacionei" e "estaciono") vale 1.
    static func score(_ query: [String], _ text: String) -> Int {
        let have = text.words
        return query.reduce(0) { sum, w in
            if have.contains(w) { return sum + 2 }
            if w.count >= 5, have.contains(where: { $0.count >= 5 && $0.prefix(5) == w.prefix(5) }) { return sum + 1 }
            return sum
        }
    }
}

// MARK: - Conversas

public struct Turn: Codable, Equatable, Sendable, Identifiable {
    public enum Speaker: String, Codable, Sendable { case user, ultron, note }
    public var id: String
    public var date: Date
    public var speaker: Speaker
    public var text: String
    /// "phone" ou "pc", como no histórico compartilhado do OpenUltron.
    public var from: String

    public init(id: String = "phone-\(UUID().uuidString.lowercased())", date: Date = Date(), speaker: Speaker, text: String, from: String = "phone") {
        self.id = id
        self.date = date
        self.speaker = speaker
        self.text = text
        self.from = from
    }
}

public struct Conversation: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var turns: [Turn]
    public var updated: Date

    public init(id: UUID = UUID(), title: String = "Nova conversa", turns: [Turn] = [], updated: Date = Date()) {
        self.id = id
        self.title = title
        self.turns = turns
        self.updated = updated
    }
}

/// Todas as conversas, e a fila do que o computador ainda não recebeu.
public actor HistoryStore {
    private struct Saved: Codable, Sendable {
        var conversations: [Conversation] = []
        var unsent: [Turn] = []
    }
    public static let pcConversation = UUID(uuidString: "00000000-0000-0000-0000-0000000000AC")!
    static let maxConversations = 300, maxUnsent = 400

    private let file: JSONFile<Saved>
    private var saved: Saved

    public init(url: URL?) {
        file = JSONFile(url: url)
        saved = file.load() ?? Saved()
    }

    public func all() -> [Conversation] { saved.conversations.sorted { $0.updated > $1.updated } }
    public func conversation(_ id: UUID) -> Conversation? { saved.conversations.first { $0.id == id } }

    /// Acrescenta falas. `queue`: também vão para o histórico do computador quando ele estiver ligado.
    public func append(_ turns: [Turn], to id: UUID, queue: Bool) {
        guard !turns.isEmpty else { return }
        let clean = turns.map { t in var t = t; t.text = Redactor.redact(t.text); return t }
        if let i = saved.conversations.firstIndex(where: { $0.id == id }) {
            saved.conversations[i].turns += clean
            saved.conversations[i].updated = clean.last!.date
        } else {
            let title = clean.first { $0.speaker == .user }?.text ?? "Nova conversa"
            saved.conversations.append(Conversation(id: id, title: title.clipped(48), turns: clean, updated: clean.last!.date))
            if saved.conversations.count > Self.maxConversations {
                saved.conversations.sort { $0.updated < $1.updated }
                saved.conversations.removeFirst(saved.conversations.count - Self.maxConversations)
            }
        }
        if queue {
            saved.unsent += clean.filter { $0.speaker != .note }
            if saved.unsent.count > Self.maxUnsent { saved.unsent.removeFirst(saved.unsent.count - Self.maxUnsent) }
        }
        file.save(saved)
    }

    public func rename(_ id: UUID, _ title: String) {
        guard let i = saved.conversations.firstIndex(where: { $0.id == id }), !title.isEmpty else { return }
        saved.conversations[i].title = title.clipped(80)
        file.save(saved)
    }

    public func delete(_ id: UUID) {
        let gone = Set(conversation(id)?.turns.map(\.id) ?? [])
        saved.conversations.removeAll { $0.id == id }
        saved.unsent.removeAll { gone.contains($0.id) }
        file.save(saved)
    }

    public func clear() {
        saved = Saved()
        file.save(saved)
    }

    public func unsent() -> [Turn] { saved.unsent }
    public func markSent(_ ids: Set<String>) {
        saved.unsent.removeAll { ids.contains($0.id) }
        file.save(saved)
    }

    /// Junta o que foi falado no computador em uma conversa própria. Devolve quantas falas eram novas.
    @discardableResult
    public func merge(fromPC turns: [Turn]) -> Int {
        let known = Set(saved.conversations.flatMap { $0.turns.map(\.id) })
        let new = turns.filter { $0.from != "phone" && !known.contains($0.id) }.sorted { $0.date < $1.date }
        guard !new.isEmpty else { return 0 }
        if conversation(Self.pcConversation) == nil {
            saved.conversations.append(Conversation(id: Self.pcConversation, title: "No computador", updated: new.last!.date))
        }
        let i = saved.conversations.firstIndex { $0.id == Self.pcConversation }!
        saved.conversations[i].turns = Array((saved.conversations[i].turns + new).suffix(1000))
        saved.conversations[i].updated = saved.conversations[i].turns.last!.date
        file.save(saved)
        return new.count
    }

    /// Falas antigas que combinam com a busca, para “o que eu te disse sobre…”.
    public func search(_ query: String, excluding: UUID? = nil, limit: Int = 8) -> [(conversation: Conversation, turn: Turn)] {
        let q = MemoryStore.keywords(query)
        guard !q.isEmpty else { return [] }
        var found: [(Conversation, Turn, Int)] = []
        for c in saved.conversations where c.id != excluding {
            for t in c.turns where t.speaker != .note {
                let s = MemoryStore.score(q, t.text)
                if s > 0 { found.append((c, t, s)) }
            }
        }
        return found.sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.1.date > $1.1.date }.prefix(limit).map { ($0.0, $0.1) }
    }
}
