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
            } else if model.blocking {
                FocusScreen()
            } else if model.armed {
                HomeScreen()
            } else {
                SetupScreen()
            }
        }
        .animation(.easeInOut(duration: 0.35), value: model.routineActive || model.justFinished)
    }
}

// MARK: - The lock itself

/// What Morning Focus shows while the morning is locked. Nothing on it changes the rules.
struct FocusScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var routineSetup = false
    @State private var confirmTry = false

    var body: some View {
        let r = model.rules ?? FocusRules()
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "sunrise.fill")
                .font(.system(size: 34))
                .foregroundStyle(Palette.sun)
            Text("Morning Focus")
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 20)
            Text("Until \(DayTime.hhmm(r.endMinute))")
                .font(.system(size: 19))
                .foregroundStyle(Palette.dim)
                .padding(.top, 10)
            Text(Format.left(r.endMinute - DayTime.minuteOfDay(model.now)))
                .font(.system(size: 15, design: .monospaced))
                .foregroundStyle(Palette.faint)
                .padding(.top, 6)
            Spacer()
            if model.screenTime != .approved {
                VStack(spacing: 10) {
                    Text("Screen Time access is off. Nothing is blocked.")
                        .font(.footnote)
                        .foregroundStyle(Palette.warn)
                    Button("Turn it back on") { model.requestScreenTime() }
                        .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.bottom, 20)
            }
            // The routine only ever adds a lock (weaker changes wait 24 hours), so it can be set up
            // and run while the rules are locked.
            if !model.routineOn {
                Button("Set up the morning routine") { routineSetup = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.bottom, 20)
            } else if model.canTry {
                Button("Do today's routine now") { confirmTry = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.bottom, 20)
            }
            VStack(spacing: 6) {
                Text(r.homeOnly && r.home != nil ? "At home. Only your allowed apps open." : "Only your allowed apps open.")
                Text("Rules are locked until \(DayTime.hhmm(r.endMinute)).")
            }
            .font(.footnote)
            .foregroundStyle(Palette.faint)
            .multilineTextAlignment(.center)
            .padding(.bottom, 28)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $routineSetup) {
            RoutineEditor(draft: model.routine ?? RoutineRules(), firstRun: true)
                .environmentObject(model)
        }
        .alert("Start today's routine now?", isPresented: $confirmTry) {
            Button("Start") { model.startTrial() }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Every app but your routine apps shuts until you finish. One hour at most.")
        }
    }
}

// MARK: - Armed, outside the lock

struct HomeScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing = false

    var body: some View {
        let r = model.rules ?? FocusRules()
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Morning Focus")
                        .font(.system(size: 32, weight: .semibold))
                    Spacer()
                    Text("ON")
                        .font(.system(size: 12, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Palette.sun))
                }
                .padding(.top, 8)

                warnings(r)

                RoutineCard()

                Card {
                    Eyebrow(model.pausedAway ? "Right now" : "Next lock")
                    if model.pausedAway {
                        Text("Paused. You are away from home.")
                            .font(.system(size: 22, weight: .semibold))
                        Text("It locks again if you get home before \(DayTime.hhmm(r.endMinute)).")
                            .font(.subheadline).foregroundStyle(Palette.dim)
                    } else if let w = DayTime.nextWindow(r, after: model.now) {
                        Text("\(Format.dayName(w.start)) \(DayTime.hhmm(r.startMinute)) - \(DayTime.hhmm(r.endMinute))")
                            .font(.system(size: 22, weight: .semibold))
                        Text(Format.days(r.days)).font(.subheadline).foregroundStyle(Palette.dim)
                    } else {
                        Text("No days picked").font(.system(size: 22, weight: .semibold))
                    }
                }

                Card {
                    Eyebrow("Where")
                    Text(r.homeOnly ? "Only at home, \(Int(r.home?.radius ?? 0)) m around it" : "Everywhere")
                        .font(.headline)
                    if r.homeOnly {
                        HStack {
                            Text(placeLine).font(.subheadline).foregroundStyle(Palette.dim)
                            Spacer()
                            Button("Check now") { model.checkLocationNow() }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }

                Card {
                    Eyebrow("Allowed during the lock")
                    AppTokenList(selection: r.allowed, empty: "Nothing allowed. Every app is blocked.")
                }

                Card {
                    Eyebrow("Streak")
                    Text("\(model.progress.streak) \(model.progress.streak == 1 ? "morning" : "mornings") kept")
                        .font(.system(size: 22, weight: .semibold))
                    Text("Best \(model.progress.best). Turning off Screen Time access resets it.")
                        .font(.subheadline).foregroundStyle(Palette.dim)
                }

                if let p = model.pending {
                    Card {
                        Eyebrow("Change waiting")
                        Text(p.rules.armed ? "Your weaker rules start \(Format.moment(p.effectiveAt))." : "Morning Focus turns off \(Format.moment(p.effectiveAt)).")
                            .font(.headline)
                        Button("Cancel this change") { model.cancelPending() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }

                Button("Change rules") { editing = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 6)
                Text("Stricter changes start now. Weaker ones wait 24 hours.")
                    .font(.footnote).foregroundStyle(Palette.faint)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .foregroundStyle(.white)
        .sheet(isPresented: $editing) {
            RulesEditor(draft: model.rules ?? FocusRules())
                .environmentObject(model)
        }
    }

    private var placeLine: String {
        let when = model.placeAt.map { " (\(DayTime.hhmm(DayTime.minuteOfDay($0))))" } ?? ""
        switch model.place {
        case .home: return "You are home" + when
        case .away: return "You are away" + when
        case .unknown: return "Not sure where you are. Counts as home."
        }
    }

    @ViewBuilder
    private func warnings(_ r: FocusRules) -> some View {
        if model.screenTime != .approved {
            WarningCard {
                Text("Screen Time access is off").font(.headline)
                Text("Morning Focus cannot block anything until you turn it back on.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
                Button("Turn it back on") { model.requestScreenTime() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        if r.homeOnly && model.location != .authorizedAlways {
            WarningCard {
                Text("Location is not set to Always").font(.headline)
                Text("Morning Focus cannot tell when you leave home, so it locks wherever you are.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
                Button("Fix location") { model.requestLocation() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        if let at = model.selfShieldedAt {
            WarningCard {
                Text("Morning Focus blocked itself").font(.headline)
                Text("\(Format.moment(at)). Add Morning Focus to the allowed apps so you can always open it.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
                HStack {
                    Button("Change rules") { editing = true }.buttonStyle(SecondaryButtonStyle())
                    Button("Dismiss") { model.dismissSelfShieldWarning() }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }
}

// MARK: - First run

struct SetupScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var draft = Vault.rules ?? FocusRules()
    @State private var confirming = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "sunrise.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(Palette.sun)
                    Text("Morning Focus")
                        .font(.system(size: 34, weight: .semibold))
                    Text("Every morning your phone locks until \(DayTime.hhmm(draft.endMinute)). Only the apps you allow open. Everything else shows a black screen.")
                        .font(.body).foregroundStyle(Palette.dim)
                }
                .padding(.top, 12)
                .padding(.bottom, 6)

                RoutineCard()

                Card {
                    HStack(alignment: .top, spacing: 12) {
                        StatusDot(done: model.screenTime == .approved)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Screen Time access").font(.headline)
                            Text("Lets Morning Focus block apps. iOS asks for Face ID.")
                                .font(.subheadline).foregroundStyle(Palette.dim)
                            if model.screenTime != .approved {
                                Button("Allow") { model.requestScreenTime() }
                                    .buttonStyle(SecondaryButtonStyle())
                                    .padding(.top, 4)
                            }
                        }
                    }
                }

                if draft.homeOnly {
                    Card {
                        HStack(alignment: .top, spacing: 12) {
                            StatusDot(done: model.location == .authorizedAlways)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Location: Always").font(.headline)
                                Text("So it knows when you leave home. Without Always it locks wherever you are.")
                                    .font(.subheadline).foregroundStyle(Palette.dim)
                                if model.location != .authorizedAlways {
                                    Button(locationButton) { model.requestLocation() }
                                        .buttonStyle(SecondaryButtonStyle())
                                        .padding(.top, 4)
                                }
                            }
                        }
                    }
                }

                RulesForm(draft: $draft, firstRun: true)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(missing, id: \.self) { m in
                        Label(m, systemImage: "exclamationmark.circle")
                            .font(.footnote).foregroundStyle(Palette.warn)
                    }
                }
                Button("Start Morning Focus") { confirming = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!missing.isEmpty)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .foregroundStyle(.white)
        .alert("Start Morning Focus?", isPresented: $confirming) {
            Button("Start") { model.arm(draft) }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text("From now on the rules are locked during the morning, and any change that makes the lock weaker takes 24 hours to start.")
        }
    }

    private var locationButton: String {
        switch model.location {
        case .notDetermined: return "Allow location"
        case .authorizedWhenInUse: return "Change to Always"
        default: return "Open Settings"
        }
    }

    private var missing: [String] {
        var m: [String] = []
        if model.screenTime != .approved { m.append("Allow Screen Time access") }
        if draft.homeOnly && draft.home == nil { m.append("Set your home") }
        if draft.allowed.applicationTokens.isEmpty { m.append("Pick at least one allowed app (Morning Focus itself)") }
        if draft.days.isEmpty { m.append("Pick at least one day") }
        if draft.endMinute - draft.startMinute < 30 { m.append("The lock needs to run at least 30 minutes") }
        return m
    }
}

// MARK: - Editing after the start

struct RulesEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: FocusRules
    @State private var message: String?
    @State private var confirmOff = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Stricter changes start now. Anything that makes the lock weaker (later start, earlier end, fewer days, more allowed apps, a new home) starts 24 hours after you save.")
                        .font(.footnote).foregroundStyle(Palette.dim)
                    RulesForm(draft: $draft, firstRun: false)
                    Button("Turn Morning Focus off") { confirmOff = true }
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .foregroundStyle(.white)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(draft) }.disabled(!valid)
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil; dismiss() }
            }
            .alert("Turn Morning Focus off?", isPresented: $confirmOff) {
                Button("Turn off in 24 hours", role: .destructive) {
                    var d = draft
                    d.armed = false
                    save(d)
                }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("It stays on for the next 24 hours.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var valid: Bool {
        !draft.days.isEmpty
            && draft.endMinute - draft.startMinute >= 30
            && (!draft.homeOnly || draft.home != nil)
            && !draft.allowed.applicationTokens.isEmpty
    }

    private func save(_ d: FocusRules) {
        switch model.save(d) {
        case .applied:
            message = "Saved. It applies now."
        case .delayed(let at):
            message = d.armed
                ? "This makes the lock weaker, so it starts \(Format.moment(at))."
                : "Morning Focus turns off \(Format.moment(at))."
        case .locked:
            message = "The rules are locked until \(DayTime.hhmm(model.rules?.endMinute ?? d.endMinute))."
        }
    }
}
