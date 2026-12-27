import Foundation

/// Datas e horas como se fala no Brasil: “amanhã às 9 e meia”, “sexta às 15h”, “daqui a 20 minutos”.
public struct PTDate: Equatable, Sendable {
    public var date: Date
    /// Falso em “amanhã”: há o dia, mas não a hora.
    public var hasTime: Bool
    public var hasDay: Bool
    /// O que sobrou da frase, sem a data.
    public var rest: String

    static let numbers: [String: Int] = ["um": 1, "uma": 1, "dois": 2, "duas": 2, "tres": 3, "quatro": 4, "cinco": 5, "seis": 6, "sete": 7,
        "oito": 8, "nove": 9, "dez": 10, "onze": 11, "doze": 12, "quinze": 15, "vinte": 20, "trinta": 30, "quarenta": 40, "cinquenta": 50]
    static let num = "(\\d{1,4}|" + numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
    static let months = ["janeiro", "fevereiro", "marco", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]
    static let weekdays = ["domingo", "segunda", "terca", "quarta", "quinta", "sexta", "sabado"]

    static func value(_ s: String?) -> Int? { s.flatMap { Int($0) ?? numbers[$0] } }

    /// Duração em segundos: “10 minutos”, “meia hora”, “uma hora e meia”, “1h30”, “2 dias”.
    static let span = "(?:meia hora|\(num)\\s*(segundos?|seg|minutos?|min|horas?|h|dias?|semanas?)\\b(?:\\s+e\\s+(meia|\(num)(?:\\s*(?:minutos?|min|segundos?|seg))?)\\b)?)"

    static func seconds(_ m: [String?], from i: Int) -> Int? {
        guard let n = value(m[i]), let unit = m[i + 1] else { return m[0]?.contains("meia hora") == true ? 1800 : nil }
        let size = unit.hasPrefix("s") && unit.hasPrefix("se") && !unit.hasPrefix("sem") ? 1 : unit.hasPrefix("m") ? 60 : unit.hasPrefix("h") ? 3600 : unit.hasPrefix("d") ? 86400 : 604800
        var total = n * size
        if let more = m[i + 2] {
            if more == "meia" { total += size / 2 }
            else if let x = value(m[i + 3]) { total += x * (size == 3600 ? 60 : size == 60 ? 1 : 0) }
        }
        return total
    }

    /// `text` inteiro é uma duração?
    public static func duration(_ text: String) -> Int? {
        text.folded.match("^\(span)$").flatMap { seconds($0, from: 1) }
    }

    public static func parse(_ original: String, now: Date = Date(), calendar cal: Calendar = .current, morningBias: Bool = false) -> PTDate? {
        // O texto sem acentos tem os mesmos caracteres, um a um: o que sai de um sai do outro.
        var chars = Array(original.precomposedStringWithCanonicalMapping.replacing("\\s+", with: " "))
        var f = chars.map { c -> Character in
            let s = String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            return s.count == 1 ? s.first! : c == " " ? " " : "·"
        }
        func take(_ pattern: String) -> [String?]? {
            let s = String(f)
            guard let re = RegexCache.shared.get(pattern, []),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
            let groups = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
            let a = s.distance(from: s.startIndex, to: r.lowerBound), b = s.distance(from: s.startIndex, to: r.upperBound)
            f.replaceSubrange(a..<b, with: [" "])
            chars.replaceSubrange(a..<b, with: [" "])
            return groups
        }
        func rest() -> String {
            String(chars).replacing("\\s+", with: " ").replacing("\\s+([,.!?])", with: "$1")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?"))
        }

        if let m = take("\\b(?:daqui a|daqui|dentro de|em)\\s+\(span)(?!\\w)"), let s = seconds(m, from: 1) {
            // "em 2 dias às 10": o dia vem da soma, a hora vem depois.
            if s % 86400 == 0, let t = takeTime(take, morningBias: morningBias) {
                let day = cal.startOfDay(for: now.addingTimeInterval(TimeInterval(s)))
                if let d = cal.date(bySettingHour: t.h, minute: t.m, second: 0, of: day) { return PTDate(date: d, hasTime: true, hasDay: true, rest: rest()) }
            }
            return PTDate(date: now.addingTimeInterval(TimeInterval(s)), hasTime: s % 86400 != 0, hasDay: true, rest: rest())
        }

        let today = cal.startOfDay(for: now)
        var day: Date?
        if take("\\bdepois de amanha\\b") != nil { day = cal.date(byAdding: .day, value: 2, to: today) }
        else if take("\\bamanha\\b") != nil { day = cal.date(byAdding: .day, value: 1, to: today) }
        else if take("\\bhoje\\b") != nil { day = today }
        else if let m = take("\\b(?:n?o )?(?:dia )?(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?\\b"), let d = Int(m[1]!), let mo = Int(m[2]!) {
            day = date(d, mo, m[3].flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }, now: today, cal)
            if day == nil { return nil }
        } else if let m = take("\\b(?:n?o )?(?:dia )?(\\d{1,2}|primeiro) de (\(months.joined(separator: "|")))(?: de (\\d{4}))?\\b") {
            day = date(Int(m[1]!) ?? 1, months.firstIndex(of: m[2]!)! + 1, m[3].flatMap { Int($0) }, now: today, cal)
            if day == nil { return nil }
        } else if let m = take("\\b(?:n?o )?dia (\\d{1,2}|primeiro)\\b") {
            let d = Int(m[1]!) ?? 1
            guard (1...31).contains(d) else { return nil }
            // o próximo mês que tem esse dia
            for add in 0...3 {
                guard let base = cal.date(byAdding: .month, value: add, to: today), let len = cal.range(of: .day, in: .month, for: base)?.count, d <= len else { continue }
                var c = cal.dateComponents([.year, .month], from: base)
                c.day = d
                if let x = cal.date(from: c), x >= today { day = x; break }
            }
        } else if let m = take("\\b(?:n[ao] )?(?:proxim[ao] )?(\(weekdays.joined(separator: "|")))(?:[- ]feira)?(?: que vem)?\\b") {
            let want = weekdays.firstIndex(of: m[1]!)! + 1
            var add = (want - cal.component(.weekday, from: today) + 7) % 7
            if add == 0 { add = 7 } // “na sexta”, dita numa sexta, é a próxima
            day = cal.date(byAdding: .day, value: add, to: today)
        } else if take("\\b(?:n?a )?semana que vem\\b") != nil { day = cal.date(byAdding: .day, value: 7, to: today) }

        let time = takeTime(take, morningBias: morningBias || day != nil)
        if day == nil && time == nil { return nil }
        guard let time else { return PTDate(date: day!, hasTime: false, hasDay: true, rest: rest()) }

        var d = cal.date(bySettingHour: time.h, minute: time.m, second: 0, of: day ?? today) ?? now
        if day == nil {
            if d <= now, time.vague, time.h < 12, let later = cal.date(byAdding: .hour, value: 12, to: d), later > now { d = later } // “às 7”, dito às 9h, é 19h
            if d <= now { d = cal.date(byAdding: .day, value: 1, to: d) ?? d }
        } else if d <= now, day == today, time.vague, time.h < 12 {
            d = cal.date(byAdding: .hour, value: 12, to: d) ?? d
        }
        return PTDate(date: d, hasTime: true, hasDay: day != nil, rest: rest())
    }

    private static func date(_ d: Int, _ m: Int, _ y: Int?, now: Date, _ cal: Calendar) -> Date? {
        guard (1...12).contains(m), (1...31).contains(d) else { return nil }
        let year = y ?? cal.component(.year, from: now)
        for add in 0...(y == nil ? 4 : 0) { // 29/02 pode levar alguns anos
            guard let x = cal.date(from: DateComponents(year: year + add, month: m, day: d)), cal.component(.day, from: x) == d else { continue }
            if y != nil || x >= now { return x }
        }
        return nil
    }

    private static func takeTime(_ take: (String) -> [String?]?, morningBias: Bool) -> (h: Int, m: Int, vague: Bool)? {
        if take("\\b(?:a[os]? )?(?:meio[- ]dia e meia)\\b") != nil { return (12, 30, false) }
        if take("\\b(?:a[os]? )?meio[- ]dia\\b") != nil { return (12, 0, false) }
        if take("\\b(?:a )?meia[- ]noite\\b") != nil { return (0, 0, false) }
        let part = "(?:\\s*(?:horas?|hrs?|h))?(?:\\s*(?:da|de|na|a)\\s+(manha|tarde|noite|madrugada))?"
        let minute = "(?:\\s*(?::|h)\\s*(\\d{2})|\\s*(?:horas?\\s*)?e\\s+(meia|\(num)))"
        // "às 9", "às 9h30", "às 9 e meia da noite"; sem o "às", só com h, dois-pontos ou o período
        let m = take("(?:\\b(?:as|a|para as|pras|pelas|umas|la pelas)\\s+)\(num)\(minute)?\(part)(?![\\w/])")
            ?? take("\\b\(num)\(minute)\(part)(?![\\w/])")
            ?? take("\\b\(num)()()()\\s*(?:horas?|hrs?|h)(?:\\s*(?:da|de|na|a)\\s+(manha|tarde|noite|madrugada))?(?![\\w/])")
            ?? take("\\b\(num)()()()\\s*(?:da|de|na|a)\\s+(manha|tarde|noite|madrugada)\\b")
        if let m, var h = value(m[1]) {
            let mi = m[2].flatMap { Int($0) } ?? (m[3] == "meia" ? 30 : value(m[4]) ?? 0)
            guard h < 24, mi < 60 else { return nil }
            var vague = h >= 1 && h <= 12 && !morningBias
            switch m[5] {
            case "tarde"?, "noite"?: if h < 12 { h += 12 }; vague = false
            case "manha"?, "madrugada"?: if h == 12 { h = 0 }; vague = false
            // sem período, compromisso às 1–6 costuma ser à tarde
            default: if morningBias, m[1]!.count == 1 || numbers[m[1]!] != nil, (1...6).contains(h) { h += 12; vague = false }
            }
            return (h, mi, vague)
        }
        if take("\\b(?:de|pela|na) manha\\b|\\bcedo\\b") != nil { return (9, 0, false) }
        if take("\\b(?:a|de|na) tarde\\b") != nil { return (15, 0, false) }
        if take("\\b(?:a|de|na) noite\\b") != nil { return (20, 0, false) }
        return nil
    }

    // MARK: falar datas

    /// “hoje às 15h30”, “amanhã às 9h”, “sexta, 12 de março, às 8h”.
    public static func say(_ d: Date, time: Bool = true, now: Date = Date(), calendar cal: Calendar = .current) -> String {
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
        let names = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"]
        let monthNames = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]
        let c = cal.dateComponents([.day, .month, .year, .weekday], from: d)
        var s: String
        switch days {
        case 0: s = "hoje"
        case 1: s = "amanhã"
        case -1: s = "ontem"
        default:
            s = "\(names[c.weekday! - 1]), \(c.day!) de \(monthNames[c.month! - 1])"
            if c.year != cal.component(.year, from: now) { s += " de \(c.year!)" }
        }
        return time ? s + (abs(days) <= 1 ? " " : ", ") + sayTime(d, calendar: cal) : s
    }

    /// “às 15h30”, “à 1h”, “ao meio-dia”.
    public static func sayTime(_ d: Date, calendar cal: Calendar = .current) -> String {
        let h = cal.component(.hour, from: d), m = cal.component(.minute, from: d)
        if m == 0, h == 12 { return "ao meio-dia" }
        if m == 0, h == 0 { return "à meia-noite" }
        return (h == 1 || h == 0 ? "à " : "às ") + clock(d, calendar: cal)
    }

    /// “15h30”, “9h”.
    public static func clock(_ d: Date, calendar cal: Calendar = .current) -> String {
        let h = cal.component(.hour, from: d), m = cal.component(.minute, from: d)
        return m == 0 ? "\(h)h" : "\(h)h\(m < 10 ? "0" : "")\(m)"
    }

    public static func sayDuration(_ s: Int) -> String {
        func n(_ v: Int, _ one: String, _ many: String) -> String { "\(v) \(v == 1 ? one : many)" }
        let h = s / 3600, m = s % 3600 / 60, x = s % 60
        let parts = [h > 0 ? n(h, "hora", "horas") : nil, m > 0 ? n(m, "minuto", "minutos") : nil, x > 0 ? n(x, "segundo", "segundos") : nil].compactMap { $0 }
        return parts.isEmpty ? "0 segundos" : parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " e " + parts.last!
    }

    /// O que um modelo manda: “2026-12-28T09:00”, com ou sem fuso, ou o próprio português.
    public static func fromModel(_ s: String, now: Date = Date(), calendar cal: Calendar = .current) -> PTDate? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = t.match("^(\\d{4})-(\\d{2})-(\\d{2})(?:[T ](\\d{2}):(\\d{2})(?::\\d{2}(?:\\.\\d+)?)?(Z|[+-]\\d{2}:?\\d{2})?)?$") {
            func n(_ i: Int) -> Int? { m[i].flatMap { Int($0) } }
            var c = DateComponents(year: n(1), month: n(2), day: n(3), hour: n(4), minute: n(5))
            if let z = m[6]?.uppercased() { // com fuso, vale o instante exato
                let digits = z.dropFirst().replacingOccurrences(of: ":", with: "")
                let secs = z == "Z" ? 0 : (Int(digits.prefix(2))! * 3600 + Int(digits.suffix(2))! * 60) * (z.hasPrefix("-") ? -1 : 1)
                c.timeZone = TimeZone(secondsFromGMT: secs)
            }
            guard (1...12).contains(c.month!), (1...31).contains(c.day!), (c.hour ?? 0) < 24, (c.minute ?? 0) < 60,
                  let d = cal.date(from: c) else { return nil }
            if m[6] == nil, cal.component(.day, from: d) != c.day { return nil } // 31 de fevereiro
            return PTDate(date: d, hasTime: m[4] != nil, hasDay: true, rest: "")
        }
        return parse(t, now: now, calendar: cal)
    }
}
