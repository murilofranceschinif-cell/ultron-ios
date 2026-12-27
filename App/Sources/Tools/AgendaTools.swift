import EventKit
import UltronCore

/// Calendário e Lembretes da Apple. Contas do Google e do Outlook aparecem se estiverem no app Calendário.
enum AgendaTools {
    static func all() -> [any AssistantTool] {
        let agenda = Agenda()
        return [
            SimpleTool(ToolSpec("list_events", "Compromissos da agenda.",
                                ["start": ToolSpec.text("Primeiro dia, AAAA-MM-DD. Vazio = hoje"), "days": ToolSpec.integer("Quantos dias, 1 a 31")]),
                       status: "Consultando a agenda") { a in
                try await agenda.events(from: a["start"]?.stringValue, days: a["days"]?.intValue ?? 1)
            },
            SimpleTool(ToolSpec("create_event", "Cria um compromisso na agenda.",
                                ["title": ToolSpec.text("Título"), "start": ToolSpec.text("Início, AAAA-MM-DDTHH:MM; só a data = dia inteiro"),
                                 "minutes": ToolSpec.integer("Duração em minutos (padrão 60)"), "place": ToolSpec.text("Local"),
                                 "alert_minutes": ToolSpec.integer("Avisar quantos minutos antes")], required: ["title", "start"]),
                       status: "Marcando na agenda", risk: .act,
                       summary: { "Marcar “\($0["title"]?.stringValue ?? "")”, \(when($0["start"]))" }) { try await agenda.create($0) },
            SimpleTool(ToolSpec("delete_event", "Apaga um compromisso da agenda. Use o título e o dia que apareceram em list_events.",
                                ["title": ToolSpec.text("Título"), "day": ToolSpec.text("Dia, AAAA-MM-DD")], required: ["title", "day"]),
                       status: "Apagando da agenda", risk: .sensitive,
                       summary: { "Apagar da agenda “\($0["title"]?.stringValue ?? "")”, \(when($0["day"]))" }) { try await agenda.delete($0) },
            SimpleTool(ToolSpec("create_reminder", "Cria um lembrete.",
                                ["title": ToolSpec.text("O que lembrar"), "due": ToolSpec.text("Quando, AAAA-MM-DDTHH:MM ou só a data")], required: ["title"]),
                       status: "Criando o lembrete", risk: .act,
                       summary: { a in "Criar o lembrete “\(a["title"]?.stringValue ?? "")”" + (a["due"]?.stringValue.map { $0.isEmpty ? "" : ", \(when(.string($0)))" } ?? "") }) { try await agenda.remind($0) },
            SimpleTool(ToolSpec("list_reminders", "Lembretes ainda não concluídos."), status: "Consultando os lembretes") { _ in try await agenda.reminders() },
            SimpleTool(ToolSpec("complete_reminder", "Marca um lembrete como concluído.", ["title": ToolSpec.text("O lembrete")], required: ["title"]),
                       status: "Concluindo o lembrete", risk: .act, summary: { "Concluir o lembrete “\($0["title"]?.stringValue ?? "")”" }) { try await agenda.complete($0["title"]?.stringValue ?? "") },
        ]
    }

    static func when(_ v: JSONValue?) -> String {
        guard let s = v?.stringValue, let d = PTDate.fromModel(s) else { return "sem data" }
        return PTDate.say(d.date, time: d.hasTime)
    }
}

private actor Agenda {
    private let store = EKEventStore()
    private let noCalendar = "Sem acesso à agenda. Libere em Ajustes › Apps › ULTRON › Calendários."
    private let noReminders = "Sem acesso aos lembretes. Libere em Ajustes › Apps › ULTRON › Lembretes."

    private func calendarAllowed() async -> Bool { (try? await store.requestFullAccessToEvents()) ?? false }
    private func remindersAllowed() async -> Bool { (try? await store.requestFullAccessToReminders()) ?? false }

    private func find(_ from: Date, _ days: Int) -> [EKEvent] {
        let start = Calendar.current.startOfDay(for: from)
        guard let end = Calendar.current.date(byAdding: .day, value: days, to: start) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).sorted { $0.startDate < $1.startDate }
    }

    func events(from: String?, days: Int) async throws -> ToolResult {
        guard await calendarAllowed() else { return .fail(noCalendar) }
        let asked = from.flatMap { PTDate.fromModel($0) }
        let start = asked?.date ?? Date()
        let n = min(31, max(1, days))
        var found = find(start, n)
        // “O que tenho hoje?” à tarde não precisa repetir a manhã.
        let today = n == 1 && Calendar.current.isDateInToday(start)
        if today { found = found.filter { $0.isAllDay || $0.endDate > Date() } }
        let span = n == 1 ? PTDate.say(start, time: false) : "nos próximos \(n) dias"
        guard !found.isEmpty else { return ToolResult(today ? "Não há mais nada na sua agenda hoje." : "Sua agenda está livre \(span).") }
        let lines = found.prefix(25).map { e in
            let t = e.isAllDay ? (n == 1 ? "dia inteiro" : PTDate.say(e.startDate, time: false)) : (n == 1 ? PTDate.sayTime(e.startDate) : PTDate.say(e.startDate))
            return "\(t): \(e.title ?? "sem título")" + ((e.location ?? "").isEmpty ? "" : " (\(e.location!))")
        }
        return ToolResult("Na sua agenda \(span): " + lines.joined(separator: "; ") + (found.count > 25 ? "; e mais \(found.count - 25)" : "") + ".", untrusted: true)
    }

    func create(_ a: JSONValue) async throws -> ToolResult {
        guard let when = a["start"]?.stringValue.flatMap({ PTDate.fromModel($0) }) else { return .fail("Não entendi a data. Use AAAA-MM-DDTHH:MM.") }
        guard await calendarAllowed() else { return .fail(noCalendar) }
        guard let calendar = store.defaultCalendarForNewEvents else { return .fail("Não há um calendário onde eu possa escrever.") }
        let e = EKEvent(eventStore: store)
        e.calendar = calendar
        e.title = a["title"]?.stringValue
        e.isAllDay = !when.hasTime
        e.startDate = when.date
        e.endDate = when.hasTime ? when.date.addingTimeInterval(Double(min(10_080, max(5, a["minutes"]?.intValue ?? 60))) * 60) : when.date
        if let p = a["place"]?.stringValue, !p.isEmpty { e.location = p }
        if let m = a["alert_minutes"]?.intValue, m >= 0 { e.addAlarm(EKAlarm(relativeOffset: Double(-m) * 60)) }
        // Só conta o que ficou mesmo gravado.
        let clash = when.hasTime ? find(when.date, 1).first { !$0.isAllDay && $0.startDate < e.endDate && $0.endDate > e.startDate } : nil
        try store.save(e, span: .thisEvent)
        return ToolResult("Marcado: \(e.title ?? ""), \(PTDate.say(when.date, time: when.hasTime))." + (clash.map { " Atenção: no mesmo horário há “\($0.title ?? "")”." } ?? ""))
    }

    func delete(_ a: JSONValue) async throws -> ToolResult {
        guard let day = a["day"]?.stringValue.flatMap({ PTDate.fromModel($0) }) else { return .fail("Não entendi o dia.") }
        guard await calendarAllowed() else { return .fail(noCalendar) }
        let title = a["title"]?.stringValue ?? ""
        let all = find(day.date, 1).filter { ($0.title ?? "").folded == title.folded }
        guard let e = all.first else { return .fail("Não achei “\(title)” nesse dia.") }
        guard all.count == 1 else { return .fail("Há \(all.count) compromissos com esse nome nesse dia. Apague pelo app Calendário para não errar.") }
        guard e.calendar.allowsContentModifications else { return .fail("Esse compromisso está em um calendário que só permite leitura.") }
        try store.remove(e, span: .thisEvent) // em um que se repete, só o deste dia
        return ToolResult("Apagado: \(title).")
    }

    func remind(_ a: JSONValue) async throws -> ToolResult {
        guard await remindersAllowed() else { return .fail(noReminders) }
        guard let list = store.defaultCalendarForNewReminders() else { return .fail("Não há uma lista de lembretes onde eu possa escrever.") }
        let r = EKReminder(eventStore: store)
        r.calendar = list
        r.title = a["title"]?.stringValue
        var said = ""
        if let due = a["due"]?.stringValue, !due.isEmpty {
            guard let d = PTDate.fromModel(due) else { return .fail("Não entendi a data. Use AAAA-MM-DDTHH:MM.") }
            r.dueDateComponents = Calendar.current.dateComponents(d.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: d.date)
            if d.hasTime { r.addAlarm(EKAlarm(absoluteDate: d.date)) }
            said = ", \(PTDate.say(d.date, time: d.hasTime))"
        }
        try store.save(r, commit: true)
        return ToolResult("Lembrete criado: \(r.title ?? "")\(said).")
    }

    private struct Open: Sendable { let id: String, title: String, due: Date? }

    private func open() async -> [Open] {
        let p = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { c in
            store.fetchReminders(matching: p) { found in
                c.resume(returning: (found ?? []).map {
                    Open(id: $0.calendarItemIdentifier, title: $0.title ?? "", due: $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) })
            }
        }
    }

    func reminders() async throws -> ToolResult {
        guard await remindersAllowed() else { return .fail(noReminders) }
        let all = await open()
        guard !all.isEmpty else { return ToolResult("Você não tem lembretes pendentes.") }
        let lines = all.prefix(20).map { $0.title + ($0.due.map { " (\(PTDate.say($0, time: Calendar.current.component(.hour, from: $0) != 0)))" } ?? "") }
        return ToolResult("Lembretes pendentes: " + lines.joined(separator: "; ") + (all.count > 20 ? "; e mais \(all.count - 20)" : "") + ".", untrusted: true)
    }

    func complete(_ title: String) async throws -> ToolResult {
        guard await remindersAllowed() else { return .fail(noReminders) }
        let all = await open()
        let exact = all.filter { $0.title.folded == title.folded }
        let hits = exact.isEmpty ? all.filter { $0.title.folded.contains(title.folded) } : exact
        guard hits.count == 1, let r = store.calendarItem(withIdentifier: hits[0].id) as? EKReminder else {
            return .fail(hits.isEmpty ? "Não achei o lembrete “\(title)”." : "Há mais de um parecido: \(hits.prefix(5).map(\.title).joined(separator: "; ")).")
        }
        r.isCompleted = true
        try store.save(r, commit: true)
        return ToolResult("Concluído: \(r.title ?? title).")
    }
}
