import Foundation

/// Esconde segredos antes de gravar na memória, no registro de ações ou de devolver um
/// resultado de ferramenta ao modelo. Portado de `ultron_safety.py`, com as palavras em português.
/// É baseado em padrões: um formato incomum de segredo ainda pode escapar.
public enum Redactor {
    public static let hidden = "[oculto]"

    private static let tokens = [
        "-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)",
        "\\b(?:sk|rk|pk)-[A-Za-z0-9_-]{16,}",
        "\\bnvapi-[A-Za-z0-9_-]{20,}",
        "\\b(?:ghp|gho|ghu|ghs|github_pat)_[A-Za-z0-9_]{20,}",
        "\\bAKIA[0-9A-Z]{16}\\b",
        "\\bAIza[0-9A-Za-z_-]{30,}",
        "\\bxox[abpr]-[A-Za-z0-9-]{10,}",
        "\\b\\d{8,10}:AA[A-Za-z0-9_-]{30,}",
        "\\beyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}",
    ]
    private static let label =
        "\\b(password|passcode|passwd|senha|pin|cvv|cvc|secret|segredo|api[ _-]?key|chave (?:de |da )?api|(?:access|auth)[ _-]?token|token de acesso)"
    private static let labelled = label + "((?:\\s+(?:do|da|de|dos|das|no|na)\\s+[\\p{L}\\d]+){0,3}\\s*(?:is|é|eh|:|=)\\s*)([^\\s&,;]+)"
    private static let otp =
        "\\b(otp|c[oó]digo (?:de )?(?:verifica[cç][aã]o|seguran[cç]a|acesso|confirma[cç][aã]o)|verification code|security code)\\b([^.\\n\\d]{0,40}?)\\b(\\d{4,8})\\b"

    public static func redact(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var t = text
        for p in tokens { t = t.replacing(p, with: hidden, options: []) }
        t = t.replacing(labelled) { g in "\(g[1] ?? "")\(g[2] ?? "")\(hidden)" }
        t = t.replacing(otp) { g in "\(g[1] ?? "")\(g[2] ?? "")\(hidden)" }
        t = t.replacing("\\b(bearer\\s+)([A-Za-z0-9._~+/=-]{16,})") { g in "\(g[1] ?? "")\(hidden)" }
        t = t.replacing("([?&](?:access_token|refresh_token|id_token|api_key|apikey|key|token|password|senha|secret)=)([^&#\\s]+)") { g in
            "\(g[1] ?? "")\(hidden)"
        }
        return t.replacing("\\b(?:\\d[ -]?){12,18}\\d\\b") { g in
            let digits = (g[0] ?? "").filter(\.isNumber)
            return (13...19).contains(digits.count) && luhn(digits) ? hidden : g[0] ?? ""
        }
    }

    /// O texto contém algo que nunca pode ir para a memória: senha, PIN, cartão, conta, código, chave.
    public static func looksSecret(_ text: String) -> Bool {
        if redact(text) != text { return true }
        let f = text.folded
        let names = "\\b(senhas?|passwords?|passcodes?|pin|cvv|cvc|token|chave (?:pix|privada|de api)|numero do cartao|cartao de credito|cartao de debito|numero da conta|conta bancaria|conta corrente|agencia bancaria|codigo de seguranca|frase de recuperacao|seed phrase)\\b"
        // "tenho que trocar minha senha" não é um segredo; "a senha é..." ou com dígitos é.
        if f.matches(names) && (f.matches("\\d{3,}") || f.matches(names + ".{0,20}[:=]") || text.matches("\\s(é|eh|is|são)\\s")) { return true }
        if f.matches("\\bagencia\\s*:?\\s*\\d{3,}") { return true }
        return false
    }

    static func luhn(_ digits: String) -> Bool {
        var total = 0, alt = false
        for ch in digits.reversed() {
            guard var d = ch.wholeNumberValue else { return false }
            if alt { d = d > 4 ? d * 2 - 9 : d * 2 }
            total += d
            alt.toggle()
        }
        return total % 10 == 0
    }
}
