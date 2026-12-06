import SwiftUI
import UIKit

@main
struct MorningFocusApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active { model.refresh(checkLocation: true) }
            // The green "Morning done" screen stays until he leaves the app.
            if newPhase == .background { model.leftApp() }
        }
    }
}

/// Location events (left home, came home) relaunch the app in the background. The location
/// manager has to exist by the end of launch for iOS to hand it the event.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        LocationService.shared.boot()
        Enforcer.sync()
        return true
    }
}
