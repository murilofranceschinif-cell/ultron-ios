import Foundation

extension String {
    /// Sem acentos, minúsculas, um espaço só: para comparar o que a pessoa falou.
    public var folded: String {
        folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var words: [String] {
        folded.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    func clipped(_ n: Int) -> String { count <= n ? self : String(prefix(n)) + "…" }

    /// Grupos do primeiro casamento da expressão (0 = tudo). Grupo que não participou vira nil.
    func match(_ pattern: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> [String?]? {
        guard let re = RegexCache.shared.get(pattern, options),
              let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: self).map { String(self[$0]) }
        }
    }

    func matches(_ pattern: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> Bool {
        match(pattern, options: options) != nil
    }

    func replacing(_ pattern: String, with template: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> String {
        guard let re = RegexCache.shared.get(pattern, options) else { return self }
        return re.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: template)
    }

    func replacing(_ pattern: String, options: NSRegularExpression.Options = [.caseInsensitive], using f: ([String?]) -> String) -> String {
        guard let re = RegexCache.shared.get(pattern, options) else { return self }
        var out = "", at = startIndex
        for m in re.matches(in: self, range: NSRange(startIndex..., in: self)) {
            guard let r = Range(m.range, in: self) else { continue }
            out += self[at..<r.lowerBound]
            out += f((0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: self).map { String(self[$0]) } })
            at = r.upperBound
        }
        return out + self[at...]
    }

    func allMatches(_ pattern: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> [[String?]] {
        guard let re = RegexCache.shared.get(pattern, options) else { return [] }
        return re.matches(in: self, range: NSRange(startIndex..., in: self)).map { m in
            (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: self).map { String(self[$0]) } }
        }
    }
}

/// Compilar uma expressão regular é caro; as nossas são sempre as mesmas.
final class RegexCache: @unchecked Sendable {
    static let shared = RegexCache()
    private var cache: [String: NSRegularExpression] = [:]
    private let lock = NSLock()

    func get(_ pattern: String, _ options: NSRegularExpression.Options) -> NSRegularExpression? {
        let key = "\(options.rawValue)|\(pattern)"
        lock.lock()
        defer { lock.unlock() }
        if let re = cache[key] { return re }
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else {
            assertionFailure("expressão inválida: \(pattern)")
            return nil
        }
        cache[key] = re
        return re
    }
}
