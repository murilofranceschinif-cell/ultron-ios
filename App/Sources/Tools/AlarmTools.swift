import SwiftUI
import UltronCore
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Alarmes e timers. No iOS 26, alarmes de verdade (tocam no silencioso); antes disso, notificações com som.
enum AlarmTools {
    static func all() -> [any AssistantTool] {
        [
            SimpleTool(ToolSpec("set_alarm", "Cria um alarme.", ["when": ToolSpec.text("AAAA-MM-DDTHH:MM"), "label": ToolSpec.text("Nome do alarme")], required: ["when"]),
                       status: "Criando o alarme", risk: .act,
                       summary: { "Alarme \(AgendaTools.when($0["when"]))" + label($0).map { ": \($0)" }.orEmpty }) { a in
                guard let d = a["when"]?.stringValue.flatMap({ PTDate.fromModel($0) }), d.hasTime else { return .fail("Preciso do horário do alarme.") }
                guard d.date > Date() else { return .fail("Esse horário já passou.") }
                return await ring(at: d.date, title: label(a) ?? "Alarme", said: "Alarme criado para \(PTDate.say(d.date)).")
            },
            SimpleTool(ToolSpec("set_timer", "Cria um timer.", ["seconds": ToolSpec.integer("Duração em segundos"), "label": ToolSpec.text("Nome")], required: ["seconds"]),
                       status: "Criando o timer", risk: .act,
                       summary: { "Timer de \(PTDate.sayDuration($0["seconds"]?.intValue ?? 0))" }) { a in
                guard let s = a["seconds"]?.intValue, (1...86_400).contains(s) else { return .fail("O timer vai de 1 segundo a 24 horas.") }
                let time = PTDate.sayDuration(s)
                return await ring(at: Date().addingTimeInterval(Double(s)), title: label(a) ?? "Timer de \(time)", said: "Timer de \(time) começou.")
            },
            SimpleTool(ToolSpec("list_alarms", "Alarmes e timers criados pelo ULTRON que ainda vão tocar."), status: "Vendo os alarmes") { _ in
                let all = await Ringing.pending()
                return ToolResult(all.isEmpty ? "Não há alarmes criados por mim. Os do app Relógio eu não consigo ver."
                                  : "Vão tocar: " + all.map { "\($0.title), \(PTDate.say($0.date))" }.joined(separator: "; ") + ".")
            },
            SimpleTool(ToolSpec("cancel_alarms", "Cancela os alarmes e timers criados pelo ULTRON."), status: "Cancelando os alarmes", risk: .sensitive,
                       summary: { _ in "Cancelar todos os alarmes e timers criados pelo ULTRON" }) { _ in
                let n = await Ringing.cancelAll()
                return ToolResult(n == 0 ? "Não havia nenhum alarme meu." : n == 1 ? "Alarme cancelado." : "\(n) alarmes cancelados.")
            },
        ]
    }

    private static func label(_ a: JSONValue) -> String? { a["label"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } }

    private static func ring(at date: Date, title: String, said: String) async -> ToolResult {
        switch await Ringing.schedule(at: date, title: title) {
        case .alarm: return ToolResult(said)
        case .notification: return ToolResult(said + " Vai chegar como notificação com som, que não toca se o iPhone estiver no silencioso.")
        case .denied: return .fail("Sem permissão para alarmes e notificações. Libere em Ajustes › Apps › ULTRON.")
        case .failed: return .fail("O iPhone não aceitou criar o alarme.")
        }
    }
}

private extension Optional where Wrapped == String {
    var orEmpty: String { self ?? "" }
}

enum Ringing {
    enum Outcome { case alarm, notification, denied, failed }
    struct Entry: Codable, Sendable { let id: UUID, title: String, date: Date }

    private static let key = "alarmes"
    private static let repeats = 5

    private static func entries() -> [Entry] {
        let all = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        return all.filter { $0.date > Date() }
    }
    private static func save(_ e: [Entry]) { UserDefaults.standard.set(try? JSONEncoder().encode(e), forKey: key) }

    static func pending() async -> [Entry] { entries().sorted { $0.date < $1.date } }

    static func schedule(at date: Date, title: String) async -> Outcome {
        let e = Entry(id: UUID(), title: title, date: date)
        #if canImport(AlarmKit)
        if #available(iOS 26, *), await alarm(e) {
            save(entries() + [e])
            return .alarm
        }
        #endif
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return .denied }
        // Uma notificação toca uma vez só e é fácil de perder: insiste até você abrir.
        for i in 0..<repeats {
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = "ULTRON"
            c.sound = .default
            c.threadIdentifier = e.id.uuidString
            let wait = date.addingTimeInterval(Double(i) * 20).timeIntervalSinceNow
            let t = UNTimeIntervalNotificationTrigger(timeInterval: max(1, wait), repeats: false)
            do { try await center.add(UNNotificationRequest(identifier: "\(e.id.uuidString)-\(i)", content: c, trigger: t)) } catch {
                if i == 0 { return .failed }
            }
        }
        save(entries() + [e])
        return .notification
    }

    static func cancelAll() async -> Int {
        let all = entries()
        for e in all {
            silence(e.id.uuidString)
            #if canImport(AlarmKit)
            if #available(iOS 26, *) { try? AlarmManager.shared.cancel(id: e.id) }
            #endif
        }
        save([])
        return all.count
    }

    /// Você viu a primeira: as repetições não tocam mais.
    static func silence(_ id: String) {
        let ids = (0..<repeats).map { "\(id)-\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    #if canImport(AlarmKit)
    @available(iOS 26, *)
    private struct Info: AlarmMetadata {}

    @available(iOS 26, *)
    private static func alarm(_ e: Entry) async -> Bool {
        guard (try? await AlarmManager.shared.requestAuthorization()) == .authorized else { return false }
        let stop = AlarmButton(text: "Parar", textColor: .white, systemImageName: "stop.circle")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: e.title), stopButton: stop)
        let look = AlarmAttributes<Info>(presentation: AlarmPresentation(alert: alert), metadata: Info(), tintColor: .red)
        let config = AlarmManager.AlarmConfiguration<Info>.alarm(schedule: .fixed(e.date), attributes: look)
        return (try? await AlarmManager.shared.schedule(id: e.id, configuration: config)) != nil
    }
    #endif
}
