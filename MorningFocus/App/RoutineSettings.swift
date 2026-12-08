import SwiftUI
import UIKit
import FamilyControls

/// The routine on the main screen: its state, "Try it now", and the way into its settings.
struct RoutineCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing = false
    @State private var confirmTry = false

    var body: some View {
        Card {
            HStack {
                Eyebrow("Morning routine")
                Spacer()
                if model.routineOn {
                    Text("ON")
                        .font(.system(size: 12, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Palette.green))
                }
            }
            if let r = model.routine, r.on {
                Text(model.today.done ? "Done today" : "From \(DayTime.hhmm(r.startMinute)) until done")
                    .font(.system(size: 22, weight: .semibold))
                Text("Weight, meditation, skincare, hairstyle, creatine. Only the routine apps open until then. If it is still not done at \(DayTime.hhmm(r.endMinute)), the lock lets go anyway.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
                if model.routineStreak > 0 {
                    Text("\(model.routineStreak) \(model.routineStreak == 1 ? "morning" : "mornings") in a row")
                        .font(.subheadline.weight(.medium))
                }
                HStack(spacing: 8) {
                    Button("Change") { editing = true }
                        .buttonStyle(SecondaryButtonStyle())
                    if model.canTry {
                        Button("Try it now") { confirmTry = true }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
            } else {
                Text("Every morning nothing opens until you log your weight, meditate, do your skincare, style your hair and take creatine.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
                Button("Set up the routine") { editing = true }
                    .buttonStyle(PrimaryButtonStyle())
            }
            if let p = model.routinePending {
                Divider().overlay(Palette.line)
                Text(p.rules.on ? "Your weaker routine starts \(Format.moment(p.effectiveAt))." : "The routine turns off \(Format.moment(p.effectiveAt)).")
                    .font(.subheadline)
                Button("Cancel this change") { model.cancelRoutinePending() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .sheet(isPresented: $editing) {
            RoutineEditor(draft: model.routine ?? RoutineRules(), firstRun: !model.routineOn)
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

/// Setting the routine up, and changing it later.
struct RoutineEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: RoutineRules
    let firstRun: Bool

    init(draft: RoutineRules, firstRun: Bool) {
        _draft = State(initialValue: draft)
        self.firstRun = firstRun
    }

    @State private var pickApps = false
    @State private var healthAsked = Vault.healthAsked
    @State private var testNote: String?
    @State private var message: String?
    @State private var confirmOff = false
    @State private var offerTry = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if firstRun {
                        Text("From the start time every app shuts except Morning Focus and Healthy Minds. Five steps open the phone again: weight, meditation, skincare, hairstyle, creatine.")
                            .font(.subheadline).foregroundStyle(Palette.dim)
                    } else {
                        Text("Stricter changes start now. Weaker ones (later start, earlier release, more apps, off) start 24 hours after you save.")
                            .font(.footnote).foregroundStyle(Palette.dim)
                    }
                    access
                    when
                    apps
                    healthyMinds
                    shortcut
                    if !firstRun {
                        Button("Turn the routine off") { confirmOff = true }
                            .buttonStyle(SecondaryButtonStyle())
                            .frame(maxWidth: .infinity)
                            .padding(.top, 6)
                    }
                    if firstRun {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(missing, id: \.self) { m in
                                Label(m, systemImage: "exclamationmark.circle")
                                    .font(.footnote).foregroundStyle(Palette.warn)
                            }
                        }
                        Button("Turn on the routine") { save(on: true) }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(!missing.isEmpty)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .foregroundStyle(.white)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Morning routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if !firstRun {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save(on: true) }.disabled(!missing.isEmpty)
                    }
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil; dismiss() }
            }
            .alert("Try it now?", isPresented: $offerTry) {
                Button("Start now") { model.startTrial(); dismiss() }
                Button("Tomorrow", role: .cancel) { dismiss() }
            } message: {
                Text("The routine is on from \(DayTime.hhmm(draft.startMinute)) every day. Do today's now to try it: every app but the routine apps shuts until you finish, one hour at most.")
            }
            .alert("Turn the routine off?", isPresented: $confirmOff) {
                Button("Turn off in 24 hours", role: .destructive) { save(on: false) }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("It keeps running for the next 24 hours.")
            }
        }
        .preferredColorScheme(.dark)
        .task { await model.refreshNotificationState() }
    }

    // MARK: Cards

    private var access: some View {
        Card {
            Eyebrow("Access")
            accessRow(done: model.screenTime == .approved,
                      title: "Screen Time",
                      note: "Lets the routine shut the other apps.",
                      button: "Allow") { model.requestScreenTime() }
            accessRow(done: healthAsked,
                      title: "Apple Health",
                      note: "The meditation ticks itself when Healthy Minds logs the session. Turn on Apple Health in Healthy Minds' settings too.",
                      button: "Allow") {
                Task {
                    await model.requestHealth()
                    healthAsked = Vault.healthAsked
                }
            }
            accessRow(done: model.notificationsOn,
                      title: "Notifications",
                      note: "A quiet note on the Lock Screen at the start time, and one every minute if you leave the routine before it is done. Tap one and the routine opens.",
                      button: "Allow") {
                Task { await model.requestNotifications() }
            }
        }
    }

    private func accessRow(done: Bool, title: String, note: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            StatusDot(done: done)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(note).font(.subheadline).foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                if !done {
                    Button(button, action: action)
                        .buttonStyle(SecondaryButtonStyle())
                        .padding(.top, 3)
                }
            }
        }
    }

    private var when: some View {
        Card {
            Eyebrow("When")
            DatePicker("Starts", selection: time($draft.startMinute), displayedComponents: .hourAndMinute)
            DatePicker("Lets go at", selection: time($draft.endMinute), displayedComponents: .hourAndMinute)
            Text("The safety release. If the routine is still not done then, the lock comes down anyway, so a bug can never shut your phone all day.")
                .font(.footnote).foregroundStyle(Palette.faint)
            if draft.endMinute - draft.startMinute < 60 {
                Text("Leave at least an hour between the start and the release.")
                    .font(.footnote).foregroundStyle(Palette.warn)
            }
        }
    }

    private var apps: some View {
        Card {
            Eyebrow("Apps that stay open")
            Text("Pick Morning Focus and Healthy Minds. Without Morning Focus you lock yourself out of the routine. Add Phone or Clock only if you truly need them.")
                .font(.subheadline).foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
            AppTokenList(selection: draft.allowed, empty: "Nothing picked yet.")
            Button(draft.allowed.applicationTokens.isEmpty ? "Choose apps" : "Change apps") { pickApps = true }
                .buttonStyle(SecondaryButtonStyle())
                .familyActivityPicker(isPresented: $pickApps, selection: $draft.allowed)
        }
    }

    private var healthyMinds: some View {
        Card {
            Eyebrow("Healthy Minds")
            Text("After your weight, Healthy Minds opens by itself. Check that it does.")
                .font(.subheadline).foregroundStyle(Palette.dim)
            Button("Test: open Healthy Minds") {
                Task {
                    let ok = await HealthyMinds.open()
                    testNote = ok
                        ? "It opened. The routine will open it for you."
                        : "No link opens it. In the routine you tap Healthy Minds on your Home Screen."
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            if let testNote {
                Text(testNote).font(.footnote).foregroundStyle(Palette.dim)
            }
        }
    }

    private var shortcut: some View {
        Card {
            Eyebrow("Open it when you wake")
            Text("Optional. Shortcuts, Automation, New, Alarm, Is Stopped, Run Immediately, then add \"Start morning routine\". Stopping your alarm opens the routine. Put Morning Focus in your dock too.")
                .font(.subheadline).foregroundStyle(Palette.dim)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Shortcuts") {
                if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    // MARK: Saving

    private var missing: [String] {
        var m: [String] = []
        if model.screenTime != .approved { m.append("Allow Screen Time") }
        if draft.allowed.applicationTokens.count < 2 { m.append("Pick Morning Focus and Healthy Minds") }
        if draft.endMinute - draft.startMinute < 60 { m.append("Leave an hour between start and release") }
        return m
    }

    private func save(on: Bool) {
        var d = draft
        d.on = on
        switch model.saveRoutine(d) {
        case .applied:
            if firstRun {
                if model.routineActive { dismiss() } else if model.canTry { offerTry = true } else { dismiss() }
            } else {
                message = "Saved. It applies now."
            }
        case .delayed(let at):
            message = on
                ? "This makes the routine weaker, so it starts \(Format.moment(at))."
                : "The routine turns off \(Format.moment(at))."
        }
    }

    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { DayTime.date(minutes.wrappedValue, on: Date()) },
            set: { minutes.wrappedValue = DayTime.minuteOfDay($0) })
    }
}
