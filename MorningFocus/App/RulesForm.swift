import SwiftUI
import MapKit
import FamilyControls

/// When, where and which apps. Used by the first-run screen and the editor.
struct RulesForm: View {
    @Binding var draft: FocusRules
    let firstRun: Bool

    @State private var pickAllowed = false
    @State private var pickHidden = false
    @State private var capturing = false
    @State private var homeNote: String?

    private let dayOrder = [2, 3, 4, 5, 6, 7, 1]
    private let dayNames = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    private let radii: [Double] = [100, 150, 250, 400]

    init(draft: Binding<FocusRules>, firstRun: Bool) {
        _draft = draft
        self.firstRun = firstRun
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            when
            whereCard
            allowedCard
            hiddenCard
        }
    }

    // MARK: When

    private var when: some View {
        Card {
            Eyebrow("When")
            DatePicker("Starts", selection: time($draft.startMinute), displayedComponents: .hourAndMinute)
            DatePicker("Ends", selection: time($draft.endMinute), displayedComponents: .hourAndMinute)
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    let day = dayOrder[i]
                    let on = draft.days.contains(day)
                    Button {
                        if on { draft.days.remove(day) } else { draft.days.insert(day) }
                    } label: {
                        Text(dayNames[i])
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(on ? Color.black : Color.white)
                            .background(Capsule().fill(on ? Color.white : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }
            if draft.endMinute - draft.startMinute < 30 {
                Text("The end has to be at least 30 minutes after the start.")
                    .font(.footnote).foregroundStyle(Palette.warn)
            } else if draft.endMinute > 22 * 60 {
                Text("It has to end by 22:00.")
                    .font(.footnote).foregroundStyle(Palette.warn)
            }
        }
    }

    // MARK: Where

    private var whereCard: some View {
        Card {
            Eyebrow("Where")
            Picker("Where", selection: $draft.homeOnly) {
                Text("Only at home").tag(true)
                Text("Everywhere").tag(false)
            }
            .pickerStyle(.segmented)

            if draft.homeOnly {
                if let home = draft.home {
                    let center = CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude)
                    Map(initialPosition: .region(MKCoordinateRegion(center: center,
                                                                    latitudinalMeters: max(700, home.radius * 5),
                                                                    longitudinalMeters: max(700, home.radius * 5))),
                        interactionModes: []) {
                        MapCircle(center: center, radius: home.radius)
                            .stroke(Palette.sun, lineWidth: 2)
                            .foregroundStyle(Palette.sun.opacity(0.18))
                    }
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .id("\(home.latitude),\(home.longitude),\(home.radius)")

                    HStack(spacing: 6) {
                        ForEach(radii, id: \.self) { r in
                            let on = Int(home.radius) == Int(r)
                            Button {
                                draft.home?.radius = r
                            } label: {
                                Text("\(Int(r)) m")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .foregroundStyle(on ? Color.black : Color.white)
                                    .background(Capsule().fill(on ? Color.white : Color.white.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Text("Stand at home and set it. The lock runs inside the circle and pauses when you leave it.")
                        .font(.subheadline).foregroundStyle(Palette.dim)
                }

                HStack {
                    Button(draft.home == nil ? "I'm home. Set it here" : "Move home to where I am") { captureHome() }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(capturing)
                    if capturing { ProgressView().padding(.leading, 6) }
                }
                if let homeNote {
                    Text(homeNote).font(.footnote).foregroundStyle(Palette.dim)
                }
            } else {
                Text("The lock runs wherever the phone is, school included.")
                    .font(.subheadline).foregroundStyle(Palette.dim)
            }
        }
    }

    // MARK: Apps

    private var allowedCard: some View {
        Card {
            Eyebrow("Allowed apps")
            Text("Everything else is blocked. Pick single apps, not whole categories: Clock, Phone, Messages, anything you truly need. Tick Morning Focus too, or you lock yourself out of it.")
                .font(.subheadline).foregroundStyle(Palette.dim)
            AppTokenList(selection: draft.allowed, empty: "Nothing picked yet.")
            if !draft.allowed.categoryTokens.isEmpty {
                Text("Whole categories do not count as allowed. Open the category and tick the apps inside it.")
                    .font(.footnote).foregroundStyle(Palette.warn)
            }
            Button("Choose allowed apps") { pickAllowed = true }
                .buttonStyle(SecondaryButtonStyle())
                .familyActivityPicker(isPresented: $pickAllowed, selection: $draft.allowed)
        }
    }

    private var hiddenCard: some View {
        Card {
            Eyebrow("Hide from Home Screen")
            Text("Optional. These apps disappear from the Home Screen during the lock and come back after. Pick single apps.")
                .font(.subheadline).foregroundStyle(Palette.dim)
            let count = draft.hidden.applicationTokens.count
            if count > 0 {
                Text("\(count) \(count == 1 ? "app" : "apps") hidden during the lock").font(.headline)
            }
            Button(count == 0 ? "Choose apps to hide" : "Change hidden apps") { pickHidden = true }
                .buttonStyle(SecondaryButtonStyle())
                .familyActivityPicker(isPresented: $pickHidden, selection: $draft.hidden)
        }
    }

    // MARK: Helpers

    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { DayTime.date(minutes.wrappedValue, on: Date()) },
            set: { minutes.wrappedValue = DayTime.minuteOfDay($0) })
    }

    private func captureHome() {
        capturing = true
        homeNote = nil
        LocationService.shared.requestFix { loc in
            capturing = false
            guard let loc else {
                homeNote = "No location. Allow location first, then try again."
                return
            }
            let acc = Int(loc.horizontalAccuracy)
            guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 100 else {
                homeNote = "The signal is too weak (\(acc) m). Try again by a window."
                return
            }
            draft.home = Home(latitude: loc.coordinate.latitude,
                              longitude: loc.coordinate.longitude,
                              radius: draft.home?.radius ?? 150)
            homeNote = "Home set, accurate to \(acc) m."
        }
    }
}

/// The picked apps with their real icons and names (iOS draws them, the app never sees which
/// apps they are).
struct AppTokenList: View {
    let selection: FamilyActivitySelection
    let empty: String

    var body: some View {
        let apps = Array(selection.applicationTokens)
        if apps.isEmpty && selection.webDomainTokens.isEmpty {
            Text(empty).font(.subheadline).foregroundStyle(Palette.faint)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(apps, id: \.self) { token in
                    Label(token)
                        .font(.subheadline)
                }
                if !selection.webDomainTokens.isEmpty {
                    Text("\(selection.webDomainTokens.count) websites")
                        .font(.subheadline).foregroundStyle(Palette.dim)
                }
            }
        }
    }
}
