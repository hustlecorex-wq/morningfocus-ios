import CoreLocation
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
            if newPhase == .active { model.refresh() }
            // The green "Morning done" screen stays until he leaves the app.
            if newPhase == .background { model.leftApp() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        OldHomeCircle.stop()
        Enforcer.sync()
        return true
    }
}

/// The timed lock (removed in 1.2.0) watched a circle around home, and iOS keeps waking the app for
/// it after the update until it is stopped. Nothing here reads or asks for location. Delete this
/// and the two NSLocation strings in project.yml in the version after 1.2.0.
private enum OldHomeCircle {
    private static let manager = CLLocationManager()

    static func stop() {
        guard manager.authorizationStatus != .notDetermined else { return }
        manager.stopMonitoringSignificantLocationChanges()
        for region in manager.monitoredRegions { manager.stopMonitoring(for: region) }
    }
}
