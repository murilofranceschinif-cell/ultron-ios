import AVFoundation
import Contacts
import EventKit
import Speech
import SwiftUI
import UserNotifications

enum Permission: String, CaseIterable, Identifiable {
    case voice, calendar, reminders, contacts, notifications
    var id: String { rawValue }

    var title: String {
        switch self {
        case .voice: "Microfone e reconhecimento de fala"
        case .calendar: "Calendário"
        case .reminders: "Lembretes"
        case .contacts: "Contatos"
        case .notifications: "Notificações"
        }
    }
    var icon: String {
        switch self {
        case .voice: "mic"
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .contacts: "person.crop.circle"
        case .notifications: "bell"
        }
    }
    var why: String {
        switch self {
        case .voice: "Para ouvir e entender você. O microfone só liga quando você toca, ou enquanto a ativação por “Ultron” estiver ligada com o app aberto."
        case .calendar: "Para dizer seus compromissos e marcar novos. Apagar sempre pede confirmação."
        case .reminders: "Para criar, listar e concluir lembretes."
        case .contacts: "Para ligar ou escrever para alguém pelo nome. A busca é feita no iPhone."
        case .notifications: "Para alarmes e timers em iPhones sem o iOS 26."
        }
    }

    /// true = liberada, false = negada, nil = ainda não perguntada.
    func state() async -> Bool? {
        switch self {
        case .voice:
            if Listener.allowed { return true }
            return AVAudioApplication.shared.recordPermission == .denied || SFSpeechRecognizer.authorizationStatus() == .denied ? false : nil
        case .calendar: return Self.event(.event)
        case .reminders: return Self.event(.reminder)
        case .contacts:
            let s = CNContactStore.authorizationStatus(for: .contacts)
            return s == .notDetermined ? nil : s != .denied && s != .restricted
        case .notifications:
            let s = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            return s == .notDetermined ? nil : s != .denied
        }
    }

    private static func event(_ t: EKEntityType) -> Bool? {
        let s = EKEventStore.authorizationStatus(for: t)
        return s == .notDetermined ? nil : s == .fullAccess
    }

    func ask() async {
        switch self {
        case .voice: try? await Listener.askPermission()
        case .calendar: _ = try? await EKEventStore().requestFullAccessToEvents()
        case .reminders: _ = try? await EKEventStore().requestFullAccessToReminders()
        case .contacts: _ = try? await CNContactStore().requestAccess(for: .contacts)
        case .notifications: _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }
}

struct PermissionRow: View {
    let permission: Permission
    @State private var state: Bool??
    @Environment(\.scenePhase) private var scene

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(permission.title, systemImage: permission.icon)
                Spacer()
                switch state {
                case .some(.some(true)): Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Liberada")
                case .some(.some(false)): Button("Abrir Ajustes") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.font(.callout)
                case .some(.none): Button("Permitir") { Task { await permission.ask(); state = await permission.state() } }.font(.callout.weight(.semibold))
                case .none: EmptyView()
                }
            }
            Explain(permission.why)
        }
        .buttonStyle(.borderless)
        .task(id: scene) { state = await permission.state() }
    }
}

struct PermissionsView: View {
    var body: some View {
        NightList {
            Section { ForEach(Permission.allCases) { PermissionRow(permission: $0) } }
            Section { Explain("Nada aqui é obrigatório. Se uma permissão faltar, o ULTRON explica na hora e o resto continua funcionando.") }
        }
        .navigationTitle("Permissões").navigationBarTitleDisplayMode(.inline)
    }
}
