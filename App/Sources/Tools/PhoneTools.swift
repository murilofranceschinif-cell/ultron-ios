import AVFoundation
import Contacts
import UIKit
import UltronCore

/// O que o iOS deixa um aplicativo comum fazer no próprio aparelho. Tudo por APIs públicas.
enum PhoneTools {
    static func all() -> [any AssistantTool] {
        [
            SimpleTool(ToolSpec("device_info", "Bateria, espaço livre, modelo e versão do iPhone."), status: "Olhando o iPhone") { _ in
                await ToolResult(info())
            },
            SimpleTool(ToolSpec("torch", "Liga ou desliga a lanterna.", ["on": ["type": "boolean", "description": "true liga"]], required: ["on"]),
                       status: "Lanterna") { a in
                let on = a["on"]?.boolValue ?? true
                guard let d = AVCaptureDevice.default(for: .video), d.hasTorch, d.isTorchAvailable else { return .fail("A lanterna não está disponível agora.") }
                try d.lockForConfiguration()
                defer { d.unlockForConfiguration() }
                d.torchMode = on ? .on : .off
                return ToolResult(on ? "Lanterna ligada." : "Lanterna desligada.")
            },
            SimpleTool(ToolSpec("set_brightness", "Muda o brilho da tela.", ["percent": ToolSpec.integer("0 a 100")], required: ["percent"]), status: "Ajustando o brilho") { a in
                let p = min(100, max(1, a["percent"]?.intValue ?? 50))
                await MainActor.run { screen?.brightness = CGFloat(p) / 100 }
                return ToolResult("Brilho em \(p)%.")
            },
            SimpleTool(ToolSpec("open_app", "Abre um aplicativo do iPhone pelo nome. Conhecidos: \(AppCatalog.allNames.joined(separator: ", ")).",
                                ["name": ToolSpec.text("Nome do aplicativo")], required: ["name"]),
                       status: "Abrindo o aplicativo", risk: .act, summary: { "Abrir \($0["name"]?.stringValue ?? "o aplicativo")" }) { a in
                let name = a["name"]?.stringValue ?? ""
                guard let app = AppCatalog.find(name) else {
                    return .fail("Não conheço o endereço de abertura do aplicativo “\(name)”. Dá para criar um Atalho que o abra e me pedir para rodar o Atalho.")
                }
                return await open(app.url) ? ToolResult("Abrindo \(app.name).") : .fail("Não consegui abrir \(app.name). Ele pode não estar instalado.")
            },
            SimpleTool(ToolSpec("open_link", "Abre um endereço https no navegador.", ["url": ToolSpec.text("Endereço completo")], required: ["url"]),
                       status: "Abrindo o endereço", risk: .act, summary: { "Abrir no navegador: \($0["url"]?.stringValue ?? "")" }) { a in
                guard let s = a["url"]?.stringValue, let u = URL(string: s), u.scheme == "https", u.host != nil else { return .fail("Só abro endereços que começam com https.") }
                return await open(s) ? ToolResult("Aberto no navegador.") : .fail("Não consegui abrir.")
            },
            SimpleTool(ToolSpec("open_maps", "Mostra um lugar ou a rota até ele no Mapas.",
                                ["place": ToolSpec.text("Lugar ou endereço"), "route": ["type": "boolean", "description": "true = traçar a rota até lá"]], required: ["place"]),
                       status: "Abrindo o mapa", risk: .act, summary: { "Abrir no Mapas: \($0["place"]?.stringValue ?? "")" }) { a in
                let place = a["place"]?.stringValue ?? ""
                return await open(link("https://maps.apple.com/", [a["route"]?.boolValue == true ? "daddr" : "q": place])) ? ToolResult("Abrindo o Mapas em \(place).") : .fail("Não consegui abrir o Mapas.")
            },
            SimpleTool(ToolSpec("call_phone", "Liga para um número ou para alguém dos contatos. O iPhone ainda pergunta antes de discar.",
                                ["number": ToolSpec.text("Número, ou o nome como está nos contatos")], required: ["number"]),
                       status: "Preparando a ligação", risk: .sensitive, summary: { "Ligar para \($0["number"]?.stringValue ?? "")" }) { a in
                switch await phone(a["number"]?.stringValue ?? "") {
                case .failure(let why): return .fail(why.text)
                case .success(let p): return await open("tel:\(p.digits)") ? ToolResult("Ligando para \(p.name).") : .fail("Este aparelho não faz ligações.")
                }
            },
            SimpleTool(ToolSpec("prepare_message", "Deixa uma mensagem escrita no WhatsApp, no SMS ou no e-mail. NÃO envia: o usuário toca em enviar.",
                                ["app": ToolSpec.choice("Por onde", ["whatsapp", "sms", "email"]), "to": ToolSpec.text("Número, e-mail ou nome nos contatos"), "text": ToolSpec.text("A mensagem")],
                                required: ["app", "to", "text"]),
                       status: "Escrevendo a mensagem", risk: .act,
                       summary: { "Escrever para \($0["to"]?.stringValue ?? ""): “\($0["text"]?.stringValue ?? "")”" }) { a in
                let to = a["to"]?.stringValue ?? "", text = a["text"]?.stringValue ?? "", app = a["app"]?.stringValue ?? "whatsapp"
                if app == "email" {
                    guard to.contains("@"), !to.contains("?"), !to.contains("&") else { return .fail("Preciso do endereço de e-mail.") }
                    return await open(link("mailto:\(to)", ["body": text])) ? ToolResult("O e-mail está escrito. Confira e toque em enviar.") : .fail("Não consegui abrir o e-mail.")
                }
                switch await phone(to) {
                case .failure(let why): return .fail(why.text)
                case .success(let p):
                    let url = app == "sms" ? link("sms:\(p.digits)", ["body": text]).replacingOccurrences(of: "?", with: "&")
                        : link("whatsapp://send", ["phone": p.international, "text": text])
                    return await open(url) ? ToolResult("A mensagem para \(p.name) está escrita. Confira e toque em enviar.")
                        : .fail(app == "sms" ? "Não consegui abrir o Mensagens." : "Não consegui abrir o WhatsApp. Ele está instalado?")
                }
            },
            SimpleTool(ToolSpec("run_shortcut", "Roda um Atalho que o usuário criou no app Atalhos. Serve para músicas, casa, modos de foco e apps que não têm outra integração.",
                                ["name": ToolSpec.text("Nome exato do Atalho"), "input": ToolSpec.text("Texto de entrada, se precisar")], required: ["name"]),
                       status: "Chamando o Atalho", risk: .sensitive,
                       summary: { a in "Rodar o Atalho “\(a["name"]?.stringValue ?? "")”" + (a["input"]?.stringValue.map { $0.isEmpty ? "" : " com “\($0)”" } ?? "") }) { a in
                let name = a["name"]?.stringValue ?? ""
                var q = ["name": name]
                if let i = a["input"]?.stringValue, !i.isEmpty { q["input"] = "text"; q["text"] = i }
                return await open(link("shortcuts://run-shortcut", q)) ? ToolResult("Pedi ao Atalhos para rodar “\(name)”. Não consigo ver se ele terminou.") : .fail("Não consegui abrir o Atalhos.")
            },
            SimpleTool(ToolSpec("read_clipboard", "Lê o texto copiado, quando o usuário pede para usar “o que eu copiei”."), status: "Lendo o que você copiou") { _ in
                // O iOS pergunta antes de entregar o que foi copiado em outro app.
                guard let t = await MainActor.run(body: { UIPasteboard.general.string }), !t.isEmpty else { return .fail("Não há texto copiado, ou a leitura não foi permitida.") }
                return ToolResult(String(t.prefix(6000)), untrusted: true)
            },
        ]
    }

    // MARK: -

    @MainActor private static var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    @MainActor private static func info() -> String {
        let d = UIDevice.current
        d.isBatteryMonitoringEnabled = true
        var parts: [String] = []
        if d.batteryLevel >= 0 {
            let charging = d.batteryState == .charging ? ", carregando" : d.batteryState == .full ? ", carga completa" : ""
            parts.append("A bateria está em \(Int((d.batteryLevel * 100).rounded()))%\(charging)")
        } else { parts.append("Não consegui ler a bateria") }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { parts.append("o modo de pouca energia está ligado") }
        if let free = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage {
            parts.append("há \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) livres")
        }
        parts.append("\(d.model) com \(d.systemName) \(d.systemVersion)")
        return parts.joined(separator: "; ") + "."
    }

    /// Abrir outro app só é possível com o ULTRON na tela.
    @MainActor static func open(_ s: String) async -> Bool {
        guard let u = URL(string: s), UIApplication.shared.applicationState != .background else { return false }
        return await UIApplication.shared.open(u)
    }

    static func link(_ base: String, _ query: [String: String]) -> String {
        var ok = CharacterSet.alphanumerics
        ok.insert(charactersIn: "-._~")
        let q = query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: ok) ?? "")" }
        return base + "?" + q.joined(separator: "&")
    }

    struct Why: Error { let text: String }
    struct Phone: Sendable {
        let name: String, digits: String
        /// Com o código do país; número brasileiro sem ele ganha o 55.
        var international: String {
            let d = digits.filter(\.isNumber)
            if digits.hasPrefix("+") { return d }
            let local = d.hasPrefix("0") ? String(d.dropFirst()) : d
            return (10...11).contains(local.count) ? "55" + local : local
        }
    }

    static func phone(_ who: String) async -> Result<Phone, Why> {
        let digits = who.filter { $0.isNumber || $0 == "+" }
        if digits.count >= 3, !who.contains(where: \.isLetter) { return .success(Phone(name: who, digits: digits)) }
        let store = CNContactStore()
        guard (try? await store.requestAccess(for: .contacts)) == true else { return .failure(Why(text: "Sem acesso aos contatos. Diga o número, ou libere em Ajustes › Apps › ULTRON.")) }
        let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactPhoneNumbersKey as CNKeyDescriptor]
        let found = (try? store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: who), keysToFetch: keys)) ?? []
        let people = found.filter { !$0.phoneNumbers.isEmpty }
        func name(_ c: CNContact) -> String { CNContactFormatter.string(from: c, style: .fullName) ?? who }
        guard let one = people.first else { return .failure(Why(text: "Não achei “\(who)” com telefone nos seus contatos.")) }
        let exact = people.filter { name($0).folded == who.folded }
        guard people.count == 1 || exact.count == 1 else {
            return .failure(Why(text: "Há mais de um: \(people.prefix(5).map(name).joined(separator: ", ")). Qual deles?"))
        }
        let c = exact.first ?? one
        let mobile = c.phoneNumbers.first { $0.label == CNLabelPhoneNumberMobile || $0.label == CNLabelPhoneNumberiPhone } ?? c.phoneNumbers[0]
        return .success(Phone(name: name(c), digits: mobile.value.stringValue.filter { $0.isNumber || $0 == "+" }))
    }
}
