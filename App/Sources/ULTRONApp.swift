import SwiftUI
import UserNotifications

@main
struct ULTRONApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var scene
    @State private var model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(.ultron)
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .onChange(of: scene, initial: true) { _, s in model.scene(s) }
        }
    }
}

final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Com o app aberto o alarme também aparece e toca.
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound, .list] }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        Ringing.silence(r.notification.request.content.threadIdentifier)
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Color.night.ignoresSafeArea()
            if !model.prefs.onboarded { OnboardingView() } else if model.locked { LockView() } else { HomeView() }
        }
        .animation(.easeInOut(duration: 0.35), value: model.prefs.onboarded)
        .animation(.easeInOut(duration: 0.25), value: model.locked)
    }
}
