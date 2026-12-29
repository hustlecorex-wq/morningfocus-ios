import SwiftUI
import FamilyControls

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if AppModel.demo == "editor" {
                RoutineEditor(draft: RoutineRules(), firstRun: true)
            } else if model.routineActive || model.justFinished {
                // Before anything else: the routine holds the phone until it is done.
                RoutineScreen()
                    .transition(.opacity)
            } else {
                HomeScreen()
            }
        }
        .animation(.easeInOut(duration: 0.35), value: model.routineActive || model.justFinished)
    }
}

/// Everything outside the routine: whether it is on, what stays open, and what is wrong.
struct HomeScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "sunrise.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(Palette.sun)
                    Text("Morning Focus")
                        .font(.system(size: 34, weight: .semibold))
                    Text("Your phone stays shut until your morning routine is done. Then it is open for the day.")
                        .font(.body).foregroundStyle(Palette.dim)
                }
                .padding(.top, 12)
                .padding(.bottom, 6)

                warnings

                RoutineCard()

                if let r = model.routine, r.on {
                    Card {
                        Eyebrow("Open during the routine")
                        AppTokenList(selection: r.allowed, empty: "Nothing picked. Every app is shut.")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var warnings: some View {
        if model.routineOn && model.screenTime != .approved {
            WarningCard {
                Text("Screen Time access is off").font(.headline)
                Text("Morning Focus cannot shut anything until you turn it back on.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
                Button("Turn it back on") { model.requestScreenTime() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        if let at = model.selfShieldedAt {
            WarningCard {
                Text("Morning Focus blocked itself").font(.headline)
                Text("\(Format.moment(at)). Tap Change below and add Morning Focus to the apps that stay open, so you can always reach the routine.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
                Button("Dismiss") { model.dismissSelfShieldWarning() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }
}
