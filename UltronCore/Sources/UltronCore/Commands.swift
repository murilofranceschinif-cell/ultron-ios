import Foundation

/// Pedidos entendidos na hora, sem IA, sem chave e sem internet. Cada padrão precisa cobrir a
/// frase inteira; o que for mais complicado vai para o modelo. O resultado é uma chamada de
/// ferramenta comum, com as mesmas confirmações e o mesmo registro.
public enum Commands {
    public static func parse(_ said: String, now: Date = Date(), calendar: Calendar = .current) -> ToolCall? {
        let text = Speech.stripName(said).replacing("[\\s.!?]+$", with: "")
        guard !text.isEmpty, text.count < 220 else { return nil }
        let f = text.folded
        func call(_ name: String, _ args: [String: JSONValue] = [:]) -> ToolCall {
            ToolCall(id: "local", name: name, arguments: JSONValue.object(args).text)
        }
        func iso(_ d: Date) -> JSONValue { .string(isoLocal(d, calendar)) }

        // Relógio e aparelho
        if f.matches("^(?:me (?:diz|diga|fala) )?(?:que horas (?:sao|tem)|as horas|qual (?:e )?a hora|horas)(?: agora| ai)?$") { return call("get_time", ["what": "time"]) }
        if f.matches("^(?:que dia (?:e|eh) hoje|qual (?:e |eh )?a data(?: de hoje)?|que dia (?:da semana )?(?:e|eh)(?: hoje)?|data de hoje)$") { return call("get_time", ["what": "date"]) }
        if f.matches("^(?:(?:como|quanto) (?:esta|ta|tem|falta de|tenho de)|qual (?:e )?(?:o nivel d)?)?\\s*(?:a |de |o nivel da )?(?:minha )?bateria(?: do (?:celular|iphone))?(?: (?:tem|esta|resta|falta))?$") { return call("device_info") }
        if let m = f.match("^(liga|ligue|ligar|acende|acenda|acender|desliga|desligue|desligar|apaga|apague|apagar) (?:a |minha )?(?:lanterna|luz do (?:celular|iphone))$") {
            return call("torch", ["on": .bool(!(m[1]!.hasPrefix("des") || m[1]!.hasPrefix("apag")))])
        }

        // Memória
        if let m = text.match("^(?:lembre|lembra|lembrar|guarde|guarda|memorize|memoriza|anote|anota|grave na memória|não (?:se )?esque[cç]a)(?:-se)?(?: de)?(?: que|:)\\s+(.{3,300})$") {
            // “lembra que horas eu…” não é um fato para guardar
            if !m[1]!.folded.matches("^(?:horas|dia|eu te disse|falei)\\b") { return call("remember", ["text": .string(m[1]!)]) }
        }
        if f.matches("^(?:o que (?:voce )?(?:sabe|lembra|se lembra|guardou)(?: sobre| de)? mim|o que (?:voce )?(?:sabe|lembra|se lembra|guardou)|(?:mostra|mostre|lista|liste) (?:as )?(?:suas |minhas )?(?:memorias|lembrancas)|quais (?:sao )?(?:as )?(?:suas |minhas )?(?:memorias|lembrancas))$") { return call("recall") }
        if let m = text.match("^(?:esque[cç]a|esquece|apague da mem[oó]ria|apaga da mem[oó]ria)(?: que| de| sobre| o que (?:eu )?(?:te )?(?:disse|falei) sobre)?\\s+(.{3,200})$"),
           !m[1]!.folded.matches("^(?:isso|tudo|esquece)\\b") { return call("forget", ["text": .string(m[1]!)]) }

        // Temporizador e alarme
        if let m = f.match("^(?:(?:coloca|coloque|cria|crie|inicia|inicie|poe|ponha|bota|marca|marque|ativa|ative|programa|programe|faz|faca) )?(?:um |o )?(?:timer|temporizador|cronometro)(?: de| para| por| pra)? (.+)$"),
           let s = PTDate.duration(m[1]!), (1...86400).contains(s) { return call("set_timer", ["seconds": .number(Double(s))]) }
        if let m = f.match("^(?:me )?avis[ae] (?:em|daqui a) (.+)$"), let s = PTDate.duration(m[1]!), (1...86400).contains(s) { return call("set_timer", ["seconds": .number(Double(s))]) }
        if let m = text.match("^(?:(?:coloca|coloque|cria|crie|põe|poe|ponha|bota|marca|marque|ativa|ative|programa|programe) )?(?:um |o )?(?:alarme|despertador)(?: para| pra)?\\s+(.+)$")
            ?? text.match("^(?:me )?(?:acorda|acorde|desperte|desperta)(?:-me)?\\s+(.+)$"),
           let d = PTDate.parse(m[1]!, now: now, calendar: calendar, morningBias: false), d.hasTime {
            // “me acorde às 7” é sempre de manhã
            var at = d.date
            if f.matches("acord|despert"), !f.matches("tarde|noite"), calendar.component(.hour, from: at) >= 12, let m2 = f.match("(\\d{1,2})"), Int(m2[1]!)! < 12 {
                at = calendar.date(byAdding: .hour, value: -12, to: at) ?? at
                if at <= now { at = calendar.date(byAdding: .day, value: 1, to: at) ?? at }
            }
            let label = d.rest.replacing("^(?:para|pra|de|com o nome(?: de)?)\\s+", with: "")
            // Sobra longa quer dizer que não entendemos tudo: deixa para o modelo
            if label.words.count <= 6 { return call("set_alarm", label.isEmpty ? ["when": iso(at)] : ["when": iso(at), "label": .string(label)]) }
        }

        // Lembretes
        if let m = text.match("^(?:me )?(?:lembre|lembra|lembrar|avise|avisa)(?:-me)?\\s+(.{3,200})$")
            ?? text.match("^(?:(?:cria|crie|adiciona|adicione|coloca|coloque|anota|anote|registra|registre) )(?:um |uma )?(?:lembrete|tarefa)(?: para| pra| de|:)?\\s+(.{3,200})$") {
            let body = m[1]!
            if body.folded.matches("^(?:que (?:horas|dia)|o que|qual|quem|quando|onde|como)\\b") { return nil } // é uma pergunta
            let when = PTDate.parse(body, now: now, calendar: calendar)
            let what = (when?.rest ?? body).replacing("^(?:que (?:eu )?(?:tenho|preciso)(?: que| de)?|de|do|da|para|pra|que|sobre)\\s+", with: "")
                .replacing("\\s+(?:de|para|pra|em|no|na|às|as)$", with: "")
            if what.words.count >= 1, what.count >= 3 {
                var args: [String: JSONValue] = ["title": .string(what.prefix(1).uppercased() + what.dropFirst())]
                if let when { args["due"] = when.hasTime ? iso(when.date) : .string(isoDay(when.date, calendar)) }
                return call("create_reminder", args)
            }
        }
        if f.matches("^(?:quais (?:sao )?(?:os )?meus lembretes|(?:mostra|mostre|lista|liste|le|leia) (?:os )?(?:meus )?lembretes|(?:quais (?:sao )?(?:as )?)?minhas tarefas|o que (?:eu )?tenho (?:que|para|pra) fazer)(?: hoje)?$") { return call("list_reminders") }

        // Agenda
        if f.matches("^(?:abr[ae]|abrir|mostr[ae]) (?:a |o )?(?:minha |meu )?(?:agenda|calendario)$") { return call("open_app", ["name": "calendário"]) }
        if let m = f.match("^(?:o que (?:eu )?tenho|qual (?:e )?(?:a )?minha agenda|(?:como (?:esta|ta) )?(?:a )?minha agenda|(?:quais (?:sao )?)?(?:os )?meus (?:compromissos|eventos)|(?:tenho|tem) (?:algum |alguma )?(?:compromisso|reuniao|evento|coisa)s?)(?: marcad[ao]s?)?(?: (?:na agenda|para|pra|de|do|da))?(?: (.{3,40}))?$") {
            if let day = m[1] {
                if day.matches("^(?:n?essa semana|esta semana|da semana|semana)$") { return call("list_events", ["days": 7]) }
                if let d = PTDate.parse(day, now: now, calendar: calendar), d.rest.isEmpty { return call("list_events", ["start": .string(isoDay(d.date, calendar)), "days": 1]) }
            } else { return call("list_events", ["days": 1]) }
        }

        // Abrir
        if f.matches("^(?:abr[ae]|abrir) (?:os |as )?(?:ajustes|configuracoes)(?: do (?:iphone|celular|ultron|app))?$") { return call("open_app", ["name": "ajustes"]) }
        if let m = f.match("^(?:abr[ae]|abrir|inicia|inicie) (?:o |a |meu |minha )?(?:app(?:licativo)? (?:do |da |de )?)?([\\w .+-]{2,30})$"), AppCatalog.find(m[1]!) != nil {
            return call("open_app", ["name": .string(m[1]!)])
        }
        if let m = f.match("^(?:liga|ligue|ligar|telefona|telefone) para (?:o numero )?(\\+?[\\d ()-]{3,20})$") { return call("call_phone", ["number": .string(m[1]!)]) }

        // Clima e notícias, com internet mas sem IA
        if let m = text.match("^(?:como (?:está|esta|tá|ta|vai estar|fica) o (?:tempo|clima)|(?:qual (?:é |e )?)?a?\\s*previsão do tempo|(?:vai|será que vai) chover|qual (?:é |e )?a temperatura)(?: (hoje|amanhã|agora))?(?: (?:em|no|na|para|pra|de|do|da) ([\\p{L} .'-]{2,50}?))?(?: (?:hoje|amanhã|agora))?$") {
            return call("get_weather", m[2].map { ["place": .string($0)] } ?? [:])
        }
        if let m = text.match("^(?:quais (?:são |sao )?)?(?:me (?:conta|conte|fala|diga|diz) )?(?:as )?(?:últimas |ultimas |principais )?(?:not[ií]cias|manchetes)(?: (?:de hoje|do dia))?(?: (?:sobre|de|do|da) (.{2,60}))?$") {
            return call("get_news", m[1].map { ["topic": .string($0)] } ?? [:])
        }
        return nil
    }

    /// Sem nenhuma IA disponível, ainda dá para ser educado.
    public static func smallTalk(_ said: String, name: String, now: Date = Date(), calendar: Calendar = .current) -> String? {
        let f = Speech.stripName(said).words.joined(separator: " ")
        let who = name.isEmpty ? "" : ", \(name)"
        let h = calendar.component(.hour, from: now)
        let hello = h < 5 ? "Boa noite" : h < 12 ? "Bom dia" : h < 18 ? "Boa tarde" : "Boa noite"
        if f.matches("^(?:oi|ola|e ai|opa|bom dia|boa tarde|boa noite|ultron|tudo bem|oi tudo bem|ola tudo bem)$") {
            return "\(hello)\(who). São \(PTDate.clock(now, calendar: calendar)). O que posso fazer por você?"
        }
        if f.matches("^(?:obrigad[oa]|muito obrigad[oa]|valeu|brigad[oa])$") { return "Às ordens\(who)." }
        if f.matches("^(?:quem e voce|qual (?:e )?(?:o )?seu nome|o que voce e)$") { return "Eu sou o ULTRON, o seu assistente pessoal." }
        if f.matches("^(?:o que voce (?:sabe|pode|consegue) fazer|ajuda|me ajuda)$") {
            return "Eu respondo por voz ou texto, crio lembretes, alarmes e eventos, consulto sua agenda, a previsão do tempo e as notícias, abro aplicativos e guardo o que você me pedir para lembrar."
        }
        return nil
    }

    static func isoLocal(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        return String(format: "%04d-%02d-%02dT%02d:%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!)
    }

    static func isoDay(_ d: Date, _ cal: Calendar) -> String { String(isoLocal(d, cal).prefix(10)) }
}

/// Aplicativos que o iOS deixa abrir de fora, pelo endereço que cada um publica.
public struct AppCatalog: Sendable {
    public let name: String
    public let names: [String]
    public let url: String

    static let all: [AppCatalog] = [
        .init(name: "Calendário", names: ["calendario", "agenda"], url: "calshow://"),
        .init(name: "Lembretes", names: ["lembretes"], url: "x-apple-reminderkit://"),
        .init(name: "Ajustes", names: ["ajustes", "configuracoes"], url: "app-settings:"),
        .init(name: "Mapas", names: ["mapas", "mapa"], url: "maps://"),
        .init(name: "Google Maps", names: ["google maps", "maps"], url: "comgooglemaps://"),
        .init(name: "Waze", names: ["waze"], url: "waze://"),
        .init(name: "WhatsApp", names: ["whatsapp", "whats", "zap", "zapzap", "wpp"], url: "whatsapp://"),
        .init(name: "WhatsApp Business", names: ["whatsapp business"], url: "whatsapp-smb://"),
        .init(name: "Telegram", names: ["telegram"], url: "tg://"),
        .init(name: "Instagram", names: ["instagram", "insta"], url: "instagram://app"),
        .init(name: "Facebook", names: ["facebook", "face"], url: "fb://"),
        .init(name: "Messenger", names: ["messenger"], url: "fb-messenger://"),
        .init(name: "TikTok", names: ["tiktok", "tik tok"], url: "snssdk1233://"),
        .init(name: "YouTube", names: ["youtube"], url: "youtube://"),
        .init(name: "YouTube Music", names: ["youtube music"], url: "youtubemusic://"),
        .init(name: "Spotify", names: ["spotify"], url: "spotify://"),
        .init(name: "Música", names: ["musica", "apple music"], url: "music://"),
        .init(name: "Netflix", names: ["netflix"], url: "nflx://"),
        .init(name: "X", names: ["x", "twitter"], url: "twitter://"),
        .init(name: "Uber", names: ["uber"], url: "uber://"),
        .init(name: "iFood", names: ["ifood", "i food"], url: "ifood://"),
        .init(name: "Gmail", names: ["gmail"], url: "googlegmail://"),
        .init(name: "Mail", names: ["mail", "email", "e mail", "e-mail"], url: "message://"),
        .init(name: "Mensagens", names: ["mensagens", "imessage", "sms"], url: "messages://"),
        .init(name: "Telefone", names: ["telefone"], url: "mobilephone://"),
        .init(name: "Chrome", names: ["chrome", "google chrome"], url: "googlechrome://"),
        .init(name: "Google", names: ["google"], url: "google://"),
        .init(name: "Google Drive", names: ["google drive", "drive"], url: "googledrive://"),
        .init(name: "Google Agenda", names: ["google agenda", "google calendar"], url: "googlecalendar://"),
        .init(name: "Fotos", names: ["fotos", "galeria"], url: "photos-redirect://"),
        .init(name: "Notas", names: ["notas"], url: "mobilenotes://"),
        .init(name: "Arquivos", names: ["arquivos"], url: "shareddocuments://"),
        .init(name: "Atalhos", names: ["atalhos"], url: "shortcuts://"),
        .init(name: "Podcasts", names: ["podcasts", "podcast"], url: "podcasts://"),
        .init(name: "Livros", names: ["livros"], url: "ibooks://"),
        .init(name: "App Store", names: ["app store", "loja de aplicativos"], url: "itms-apps://"),
        .init(name: "FaceTime", names: ["facetime"], url: "facetime://"),
        .init(name: "Notion", names: ["notion"], url: "notion://"),
        .init(name: "Slack", names: ["slack"], url: "slack://"),
        .init(name: "Discord", names: ["discord"], url: "discord://"),
        .init(name: "Zoom", names: ["zoom"], url: "zoomus://"),
        .init(name: "LinkedIn", names: ["linkedin"], url: "linkedin://"),
        .init(name: "Pinterest", names: ["pinterest"], url: "pinterest://"),
        .init(name: "Tailscale", names: ["tailscale"], url: "tailscale://"),
    ]

    public static func find(_ name: String) -> AppCatalog? {
        let n = name.words.joined(separator: " ")
        return all.first { $0.names.contains(n) || $0.name.words.joined(separator: " ") == n }
    }

    public static var allNames: [String] { all.map(\.name) }
}
