import Foundation

/// Tudo o que decide o que é ouvido e falado, sem depender do iOS (portado de echo.ts e utterance.ts).
public enum Speech {
    /// Texto de tela → texto de voz: sem marcação, emojis nem endereços.
    public static func speakable(_ text: String) -> String {
        var t = text
        t = t.replacing("```[\\s\\S]*?(```|$)", with: " ")
        t = t.replacing("!?\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1")
        t = t.replacing("https?://(?:www\\.)?([^/\\s)]+)\\S*", with: "$1")
        t = t.replacing("^\\s*(?:[-*•]|#{1,6})\\s+", with: "", options: [.anchorsMatchLines])
        t = t.replacing("[*_#`~|]", with: "")
        t = String(String.UnicodeScalarView(t.unicodeScalars.filter { !($0.properties.isEmojiPresentation || $0.value == 0xFE0F || $0.value == 0x200D) }))
        return t.replacing("[ \\t]+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Corta a resposta em frases conforme chega, para a voz começar logo.
    public struct Sentences: Sendable {
        private var hold = ""
        private var first = true
        public init() {}

        public mutating func add(_ chunk: String) -> [String] {
            hold += chunk
            var out: [String] = []
            while let cut = nextCut() {
                let s = String(hold[..<cut])
                hold = String(hold[cut...])
                emit(s, &out)
            }
            return out
        }

        public mutating func flush() -> String? {
            var out: [String] = []
            emit(hold, &out)
            hold = ""
            first = true
            return out.first
        }

        private mutating func emit(_ s: String, _ out: inout [String]) {
            let clean = Speech.speakable(s)
            guard clean.contains(where: { $0.isLetter || $0.isNumber }) else { return }
            out.append(clean)
            first = false
        }

        private func nextCut() -> String.Index? {
            var i = hold.startIndex
            while i < hold.endIndex {
                let c = hold[i], next = hold.index(after: i)
                if c == "\n" { return next }
                if ".!?…".contains(c), next < hold.endIndex, hold[next].isWhitespace || "\"”)".contains(hold[next]) {
                    let word = hold[..<i].split(whereSeparator: \.isWhitespace).last.map { String($0).folded } ?? ""
                    // “Sr. Silva”, “1. Item”: não acabou a frase
                    let short = c == "." && (["sr", "sra", "dr", "dra", "av", "etc", "ex", "n", "prof"].contains(word) || Int(word) != nil && word.count < 3)
                    if !short { return next }
                }
                // Primeira frase longa: começa a falar na primeira vírgula depois de um bom trecho.
                if first, ",;:".contains(c), next < hold.endIndex, hold[next].isWhitespace, hold.distance(from: hold.startIndex, to: i) >= 32 { return next }
                i = next
            }
            return nil
        }
    }

    static let stopPattern = "^(?:(?:ei|ok|ta|tá|ultron|por favor)\\s+)*(?:para|pare|parar|parou|chega|silencio|quieto|cala a boca|calado|cancela|cancelar|cancele|interrompe|interromper|espera|espere|stop)(?:\\s+(?:de falar|com isso|tudo|agora|ai|ultron|por favor|um pouco|um minuto))*$"

    /// “Pare”, “chega”, “cancela”: sozinhas, interrompem o que estiver acontecendo.
    public static func isStop(_ heard: String) -> Bool {
        heard.words.joined(separator: " ").matches(stopPattern)
    }

    /// Palavras que aparecem em qualquer frase: não dizem quem está falando.
    private static let small: Set<String> = ["a", "o", "e", "as", "os", "de", "do", "da", "dos", "das", "em", "no", "na", "um", "uma", "que", "se", "com", "por",
                                             "ah", "eh", "hum", "uhum", "ta", "ne", "ok", "oi", "sim", "certo", "entao"]

    /// Você falando por cima: 3 palavras ou mais, e menos de 30% das que importam são do que ele está dizendo.
    /// `strict`: havia eco da voz dele junto, então precisa de mais palavras para ter certeza.
    public static func isBargeIn(_ heard: String, speaking: String, strict: Bool = false) -> Bool {
        let all = heard.words, said = speaking.words
        let mine = all.filter { !small.contains($0) }
        guard all.count >= 3, mine.count >= (strict ? 3 : 2) else { return false }
        let his = mine.filter { w in said.contains { $0 == w || w.count > 3 && $0.hasPrefix(w.prefix(4)) } }
        return Double(his.count) < 0.3 * Double(mine.count)
    }

    /// O microfone ouviu a própria voz do ULTRON: 4 palavras ou mais, 70% em sequências que ele acabou de dizer.
    public static func isEcho(_ heard: String, said: [String]) -> Bool { isEcho(heard.words, said.joined(separator: " ").words) }

    private static func isEcho(_ h: [String], _ said: [String]) -> Bool {
        h.count >= 4 && Double(echoed(h, said).filter { $0 }.count) >= 0.7 * Double(h.count)
    }

    /// Quais palavras ouvidas estão em sequências de 3 ou mais que ele também disse.
    private static func echoed(_ h: [String], _ p: [String]) -> [Bool] {
        func same(_ a: String, _ b: String) -> Bool { a == b || (a.count >= 4 && b.hasPrefix(a.prefix(4))) }
        var echo = [Bool](repeating: false, count: h.count)
        for i in h.indices {
            for j in p.indices {
                var k = 0
                while i + k < h.count, j + k < p.count, same(h[i + k], p[j + k]) { k += 1 }
                if k >= 3 { for n in i..<(i + k) { echo[n] = true } }
            }
        }
        return echo
    }

    /// Tira do que foi ouvido o eco do fim da fala dele, deixando só o que você disse.
    public static func withoutEcho(_ heard: String, said: [String]) -> String {
        let h = heard.words, p = said.joined(separator: " ").words
        guard let last = echoed(h, p).lastIndex(of: true), isEcho(Array(h[...last]), p) else { return heard }
        var skip = last + 1
        let rest = heard.split(separator: " ").drop { piece in
            guard skip > 0 else { return false }
            skip -= String(piece).words.count
            return true
        }
        return rest.joined(separator: " ")
    }

    static let wake = "(?:ultron|ultrom|ultrons|ultro|ulton|ultrou|altron|oultron|ul tron|ultra on|ultra um|oultron|hultron|voltron)"

    /// Ouviu “Ultron”? Devolve o que veio depois (vazio = só chamou). nil = não chamou.
    public static func afterWakeWord(_ heard: String) -> String? {
        let clean = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = clean.match("^(?:.{0,40}?\\b)?\(wake)\\b[\\s,.!?:;-]*(.*)$", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        return (m[1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Tira “Ultron,” e “por favor” das pontas: o resto é o pedido.
    public static func stripName(_ said: String) -> String {
        said.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing("^(?:(?:ei|ô|o|oi|ok|hey)\\s+)?\(wake)\\b[\\s,.!:;-]*(?=\\S)", with: "")
            .replacing("^(?:por favor|você (?:pode|poderia)|pode|poderia|dá pra|consegue)[\\s,]+(?=\\S)", with: "")
            .replacing("[\\s,]+(?:\(wake)|por favor|por gentileza)\\s*(?=[.!?]*$)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parece uma frase inteira? Então não precisa esperar a pausa toda.
    public static func soundsFinished(_ text: String) -> Bool {
        let w = text.words
        guard let last = w.last else { return false }
        if ["a", "o", "e", "ou", "mas", "porque", "que", "de", "do", "da", "dos", "das", "para", "pra", "com", "em", "um", "uma", "no", "na", "por", "se",
            "quando", "ao", "as", "os", "meu", "minha", "tipo", "entao", "hum", "ah", "sobre", "ate", "sem"].contains(last) { return false }
        // “Ligue…”, “me lembra…”: falta dizer o quê.
        let orders = "lig(?:a|ue|ar)|abr(?:e|a|ir)|cri(?:a|e|ar)|lembr(?:a|e|ar)|mar(?:ca|que|car)|mand(?:a|e|ar)|envi(?:a|e|ar)|escrev(?:e|a|er)|to(?:ca|que|car)|procur(?:a|e|ar)|pesquis(?:a|e|ar)|apag(?:a|ue|ar)|coloc(?:a|ar)|coloque|adicion(?:a|e|ar)|anot(?:a|e|ar)|telefon(?:a|e|ar)|calcul(?:a|e|ar)|timer|alarme"
        if w.count <= 3, last.matches("^(?:\(orders))$") { return false }
        // Número de telefone dito em blocos: espera os 8 algarismos.
        if last.allSatisfy(\.isNumber), w.contains(where: { $0.matches("^(?:lig(?:a|ue|ar)|telefon(?:a|e|ar)|numero)$") }) {
            return w.joined().filter(\.isNumber).count >= 8
        }
        return true
    }

    /// Resposta a “Confirma?”. Só um sim claro e sozinho vale; qualquer outra coisa é nil.
    public static func yesOrNo(_ said: String) -> Bool? {
        let t = said.words.joined(separator: " ").replacing("^(?:ei )?ultron ", with: "")
        // O não vence: “sim, quer dizer, não”.
        if isStop(said) || t.matches("\\b(nao|cancela|cancelar|cancele|deixa|esquece|nunca|negativo|espera|errado)\\b") { return false }
        let yes = "(?:sim|isso|isso mesmo|confirmo|confirma|confirmar|confirmado|pode|pode sim|pode confirmar|pode (?:fazer|mandar|criar|apagar|enviar)|manda|manda ver|claro|com certeza|positivo|vai|vai em frente|faz isso|faca|ok|beleza|fechado|yes)"
        return t.matches("^\(yes)(?: (?:\(yes)|ultron|por favor|senhor|ai))*$") ? true : nil
    }
}

/// O reconhecedor do iPhone às vezes recomeça o texto do zero depois de uma pausa, sem avisar.
/// Aqui o começo da frase não se perde.
public struct SpokenText: Sendable {
    private var closed = ""
    private var last = ""
    public init() {}

    public mutating func add(_ text: String) -> String {
        let new = text.words, old = last.words
        if !new.isEmpty, old.count >= 2, new.count * 2 <= old.count + 1, new[0] != old[0] {
            closed = closed.isEmpty ? last : closed + " " + last
        } else if !closed.isEmpty, new.count >= closed.words.count, new.starts(with: closed.words.prefix(3)) {
            closed = "" // voltou a mandar o texto inteiro
        }
        if !new.isEmpty { last = text }
        return closed.isEmpty ? text : text.isEmpty ? closed : closed + " " + text
    }
}
