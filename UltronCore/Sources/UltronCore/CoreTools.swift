import Foundation

/// As ferramentas que não dependem do iOS: hora, memória, conversas antigas, clima, notícias, web e o computador.
public enum CoreTools {
    public static func all(http: HTTPTransport, memory: MemoryStore, history: HistoryStore, homeCity: @escaping @Sendable () -> String) -> [any AssistantTool] {
        [clock, remember(memory), recall(memory), forget(memory), oldChats(history), weather(http, homeCity), news(http), search(http), ReadPage(http: http)]
    }

    static let clock = SimpleTool(
        ToolSpec("get_time", "Data e hora atuais do iPhone.", ["what": ToolSpec.choice("O que dizer", ["time", "date"])]), status: "Vendo a hora"
    ) { args in
        let now = Date()
        if args["what"]?.stringValue == "date" {
            let f = DateFormatter()
            f.locale = Locale(identifier: "pt_BR")
            f.dateFormat = "EEEE, d 'de' MMMM 'de' yyyy"
            return ToolResult("Hoje é \(f.string(from: now)).")
        }
        return ToolResult(sayNow(now))
    }

    static func sayNow(_ now: Date, calendar: Calendar = .current) -> String {
        let h = calendar.component(.hour, from: now), m = calendar.component(.minute, from: now)
        if h == 0 { return m == 0 ? "É meia-noite." : "É meia-noite e \(m)." }
        if h == 12, m == 0 { return "É meio-dia." }
        return (h == 1 ? "É " : "São ") + PTDate.clock(now, calendar: calendar) + "."
    }

    static func remember(_ store: MemoryStore) -> SimpleTool {
        SimpleTool(ToolSpec("remember", "Guarda na memória permanente algo que o usuário pediu para lembrar ou uma preferência que ele afirmou. Nunca senhas, PINs, cartões ou dados bancários.",
                            ["text": ToolSpec.text("O fato, em uma frase curta, na terceira pessoa ou como o usuário disse"),
                             "kind": ToolSpec.choice("Tipo", MemoryItem.Kind.allCases.map(\.rawValue))], required: ["text"]),
                   status: "Guardando na memória", risk: .act,
                   summary: { "Guardar na memória: “\($0["text"]?.stringValue ?? "")”" }) { args in
            guard await store.enabled else { return .fail("A memória está desligada. Ligue em Ajustes › Memória.") }
            do {
                let item = try await store.add(args["text"]?.stringValue ?? "", kind: args["kind"]?.stringValue.flatMap(MemoryItem.Kind.init) ?? .fact)
                return ToolResult("Vou lembrar: \(item.text.replacing("[.!]+$", with: "")).")
            } catch MemoryStore.Failure.secret { return .fail("Eu não guardo senhas, PINs, cartões nem dados bancários.") }
            catch MemoryStore.Failure.full { return .fail("A memória está cheia. Apague algo em Memória.") }
            catch { return .fail("Não entendi o que devo lembrar.") }
        }
    }

    static func recall(_ store: MemoryStore) -> SimpleTool {
        SimpleTool(ToolSpec("recall", "Procura na memória permanente. Sem busca, lista o que está guardado.", ["query": ToolSpec.text("Palavras para procurar")]), status: "Consultando a memória") { args in
            guard await store.enabled else { return .fail("A memória está desligada. Ligue em Ajustes › Memória.") }
            let q = args["query"]?.stringValue ?? ""
            let found = q.isEmpty ? Array(await store.all().prefix(15)) : await store.search(q)
            if found.isEmpty { return ToolResult(q.isEmpty ? "Você ainda não me pediu para lembrar de nada." : "Não encontrei nada na memória sobre isso.") }
            return ToolResult("Você me pediu para lembrar: " + found.map { $0.text.replacing("[.;]+$", with: "") }.joined(separator: "; ") + ".")
        }
    }

    static func forget(_ store: MemoryStore) -> SimpleTool {
        SimpleTool(ToolSpec("forget", "Apaga uma lembrança da memória permanente.", ["text": ToolSpec.text("A lembrança a apagar, ou palavras dela")], required: ["text"]),
                   status: "Apagando da memória", risk: .sensitive,
                   summary: { "Apagar da memória: “\($0["text"]?.stringValue ?? "")”" }) { args in
            let q = MemoryStore.keywords(args["text"]?.stringValue ?? "")
            guard !q.isEmpty else { return .fail("Diga o que devo esquecer.") }
            let found = await store.all().filter { m in q.allSatisfy { MemoryStore.score([$0], m.text) > 0 } }
            if found.isEmpty { return .fail("Não encontrei essa lembrança.") }
            if found.count > 1 { return .fail("Encontrei \(found.count) lembranças parecidas: \(found.prefix(5).map(\.text).joined(separator: "; ")). Qual delas?") }
            await store.delete(found[0].id)
            return ToolResult("Pronto, esqueci: \(found[0].text).")
        }
    }

    static func oldChats(_ history: HistoryStore) -> SimpleTool {
        SimpleTool(ToolSpec("search_conversations", "Procura em conversas anteriores com o usuário, neste iPhone e no computador.", ["query": ToolSpec.text("Palavras para procurar")], required: ["query"]),
                   status: "Procurando em conversas antigas") { args in
            let found = await history.search(args["query"]?.stringValue ?? "")
            if found.isEmpty { return ToolResult("Não encontrei nada sobre isso nas conversas anteriores.") }
            // O que está no histórico pode ter citado uma página ou um e-mail.
            return ToolResult(found.map { "[\(PTDate.say($0.turn.date))] \($0.turn.speaker == .user ? "Usuário" : "ULTRON"): \($0.turn.text.clipped(300))" }.joined(separator: "\n"), untrusted: true)
        }
    }

    // MARK: web

    static func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }

    static let sky: [Int: String] = [0: "céu limpo", 1: "quase sem nuvens", 2: "parcialmente nublado", 3: "nublado", 45: "neblina", 48: "neblina", 51: "garoa fraca", 53: "garoa", 55: "garoa forte",
        61: "chuva fraca", 63: "chuva", 65: "chuva forte", 71: "neve fraca", 73: "neve", 75: "neve forte", 80: "pancadas de chuva", 81: "pancadas de chuva", 82: "pancadas fortes de chuva",
        95: "trovoadas", 96: "trovoadas com granizo", 99: "trovoadas com granizo"]

    static func weather(_ http: HTTPTransport, _ homeCity: @escaping @Sendable () -> String) -> SimpleTool {
        SimpleTool(ToolSpec("get_weather", "Tempo agora e previsão de hoje e amanhã em uma cidade.", ["place": ToolSpec.text("Cidade. Vazio = a cidade do usuário")]), status: "Vendo a previsão do tempo") { args in
            let asked = (args["place"]?.stringValue ?? "").trimmingCharacters(in: .whitespaces)
            let city = asked.isEmpty ? homeCity() : asked
            guard !city.isEmpty else { return .fail("Qual é a cidade? Você também pode deixar a sua salva em Ajustes › Você.") }
            let geo = try await getJSON(http, "https://geocoding-api.open-meteo.com/v1/search?count=1&language=pt&name=\(enc(city))")
            guard let at = geo["results"]?[0], let lat = at["latitude"]?.numberValue, let lon = at["longitude"]?.numberValue else { return .fail("Não encontrei a cidade \(city).") }
            let w = try await getJSON(http, "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code&timezone=auto&forecast_days=2")
            func n(_ v: JSONValue?) -> String { v?.numberValue.map { String(Int($0.rounded())) } ?? "?" }
            func day(_ i: Int) -> String {
                let d = w["daily"]
                return "\(sky[d?["weather_code"]?[i]?.intValue ?? -1] ?? "tempo variável"), de \(n(d?["temperature_2m_min"]?[i])) a \(n(d?["temperature_2m_max"]?[i])) graus, \(n(d?["precipitation_probability_max"]?[i]))% de chance de chuva"
            }
            let c = w["current"]
            let name = at["name"]?.stringValue ?? city
            return ToolResult("Em \(name) faz \(n(c?["temperature_2m"])) graus agora, com \(sky[c?["weather_code"]?.intValue ?? -1] ?? "tempo variável") e sensação de \(n(c?["apparent_temperature"])). Hoje: \(day(0)). Amanhã: \(day(1)).")
        }
    }

    static func news(_ http: HTTPTransport) -> SimpleTool {
        SimpleTool(ToolSpec("get_news", "Manchetes de agora no Brasil, ou sobre um assunto.", ["topic": ToolSpec.text("Assunto. Vazio = principais notícias")]), status: "Buscando notícias") { args in
            let topic = (args["topic"]?.stringValue ?? "").trimmingCharacters(in: .whitespaces)
            let tail = "hl=pt-BR&gl=BR&ceid=BR:pt-419"
            let page = try await getText(http, topic.isEmpty ? "https://news.google.com/rss?\(tail)" : "https://news.google.com/rss/search?q=\(enc(topic))&\(tail)")
            let items = page.components(separatedBy: "<item>").dropFirst().prefix(6).compactMap { part -> String? in
                part.match("<title>([\\s\\S]*?)</title>")?[1].map { Web.plain($0).clipped(220) }
            }
            if items.isEmpty { return .fail("Não encontrei notícias sobre isso agora.") }
            return ToolResult((topic.isEmpty ? "Principais notícias: " : "Notícias sobre \(topic): ") + items.joined(separator: "; ") + ".", untrusted: true)
        }
    }

    static func search(_ http: HTTPTransport) -> SimpleTool {
        SimpleTool(ToolSpec("web_search", "Pesquisa na internet: fatos atuais, preços, resultados, horários. Devolve títulos, endereços e trechos.", ["query": ToolSpec.text("O que pesquisar")], required: ["query"]),
                   status: "Pesquisando na internet") { args in
            let q = (args["query"]?.stringValue ?? "").trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { return .fail("O que devo pesquisar?") }
            var found: [String] = []
            if let html = try? await getText(http, "https://html.duckduckgo.com/html/?kl=br-pt&q=\(enc(q))") { found = Web.results(html) }
            if found.isEmpty { // o DuckDuckGo às vezes pede um humano; a Wikipédia nunca
                let j = try await getJSON(http, "https://pt.wikipedia.org/w/api.php?action=query&list=search&srlimit=5&format=json&srsearch=\(enc(q))")
                found = (j["query"]?["search"]?.arrayValue ?? []).compactMap { s in
                    s["title"]?.stringValue.map { "\($0) (https://pt.wikipedia.org/wiki/\(enc($0.replacingOccurrences(of: " ", with: "_")))): \(Web.plain(s["snippet"]?.stringValue ?? ""))" }
                }
            }
            if found.isEmpty { return .fail("A pesquisa não trouxe resultados.") }
            return ToolResult(found.joined(separator: "\n"), untrusted: true)
        }
    }

    static func getText(_ http: HTTPTransport, _ url: String) async throws -> String {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = HTTPRequest(u, headers: ["User-Agent": Web.agent, "Accept-Language": "pt-BR,pt;q=0.9"], timeout: 12)
        r.publicHostsOnly = true
        return String(decoding: try await http.data(r), as: UTF8.self)
    }

    static func getJSON(_ http: HTTPTransport, _ url: String) async throws -> JSONValue {
        JSONValue.parse(try await getText(http, url)) ?? .null
    }
}

/// Lê uma página pública. Nunca a rede local, nunca com cookies ou credenciais.
struct ReadPage: AssistantTool {
    let http: HTTPTransport
    let spec = ToolSpec("read_page", "Abre uma página pública da internet e devolve o texto, para explicar ou resumir.", ["url": ToolSpec.text("Endereço completo, com https://")], required: ["url"])
    let status = "Lendo a página"
    func summary(_ args: JSONValue) -> String { "Abrir a página \(args["url"]?.stringValue ?? "")" }

    func run(_ args: JSONValue) async throws -> ToolResult {
        var s = (args["url"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        guard let u = URL(string: s), WebGuard.isPublic(u) else { return .fail("Esse endereço não pode ser aberto.") }
        var r = HTTPRequest(u, headers: ["User-Agent": Web.agent, "Accept": "text/html,text/plain", "Accept-Language": "pt-BR,pt;q=0.9"], timeout: 15)
        r.publicHostsOnly = true
        var page = ""
        for try await chunk in http.stream(r) {
            page += chunk
            if page.utf8.count > 1_500_000 { break }
        }
        let title = page.match("<title[^>]*>([\\s\\S]*?)</title>")?[1].map(Web.plain) ?? ""
        let text = Web.article(page)
        if text.count < 40 { return .fail("Não consegui ler o texto dessa página.") }
        return ToolResult((title.isEmpty ? "" : "Título: \(title)\n") + text.clipped(9000), untrusted: true)
    }
}

enum Web {
    /// Genérico de propósito: nada que identifique o usuário.
    static let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    static func plain(_ html: String) -> String {
        var t = html.replacing("<!\\[CDATA\\[|\\]\\]>", with: "").replacing("<[^>]*>", with: " ")
        for (a, b) in [("&nbsp;", " "), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&#x27;", "'"), ("&lt;", "<"), ("&gt;", ">")] { t = t.replacingOccurrences(of: a, with: b) }
        t = t.replacing("&#(x?)([0-9a-f]{2,6});") { g in
            UInt32(g[2] ?? "", radix: g[1]?.isEmpty == false ? 16 : 10).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
        }
        return t.replacingOccurrences(of: "&amp;", with: "&").replacing("\\s+", with: " ").trimmingCharacters(in: .whitespaces)
    }

    static func article(_ html: String) -> String {
        var t = html.replacing("<(script|style|noscript|svg|nav|footer|header|form|aside|iframe|template)\\b[\\s\\S]*?</\\1>", with: " ").replacing("<!--[\\s\\S]*?-->", with: " ")
        if let main = t.match("<article\\b[^>]*>([\\s\\S]*)</article>")?[1] ?? t.match("<main\\b[^>]*>([\\s\\S]*)</main>")?[1], plain(main).count > 300 { t = main }
        return t.replacing("</(p|div|h[1-6]|li|tr)>|<br\\s*/?>", with: "\n").components(separatedBy: "\n").map(plain).filter { $0.count > 2 }.joined(separator: "\n")
    }

    /// A página simples do DuckDuckGo: título, endereço e trecho dos primeiros.
    static func results(_ html: String) -> [String] {
        html.components(separatedBy: "class=\"result__a\"").dropFirst().compactMap { part -> String? in
            guard let enc = part.match("uddg=([^&\"]+)")?[1], let url = enc.removingPercentEncoding, !url.contains("duckduckgo.com"),
                  let text = part.match("class=\"result__snippet\"[^>]*>([\\s\\S]*?)</a>")?[1].map(plain), !text.isEmpty else { return nil }
            let title = part.match("^[^>]*>([\\s\\S]*?)</a>")?[1].map(plain) ?? ""
            return "\(title) (\(url)): \(text)".clipped(600)
        }.prefix(5).map { $0 }
    }
}
