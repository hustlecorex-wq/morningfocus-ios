import FamilyControls
import SwiftUI

enum Palette {
    static let sun = Color(red: 0.96, green: 0.80, blue: 0.42)
    static let card = Color.white.opacity(0.06)
    static let line = Color.white.opacity(0.09)
    static let dim = Color.white.opacity(0.55)
    static let faint = Color.white.opacity(0.38)
    static let warn = Color(red: 1.0, green: 0.42, blue: 0.38)
    /// A ticked routine step on black.
    static let green = Color(red: 0.20, green: 0.82, blue: 0.42)
    /// The whole screen once the routine is done. Deep enough for white text.
    static let finish = Color(red: 0.10, green: 0.58, blue: 0.29)
}

struct Card<Content: View>: View {
    private let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.line, lineWidth: 1))
    }
}

struct WarningCard<Content: View>: View {
    private let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.warn.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.warn.opacity(0.5), lineWidth: 1))
    }
}

struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(Palette.faint)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(Color.white.opacity(enabled ? 1 : 0.25)))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.16 : 0.1)))
    }
}

struct StatusDot: View {
    let done: Bool
    var body: some View {
        Image(systemName: done ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 20))
            .foregroundStyle(done ? Palette.sun : Palette.faint)
    }
}

enum Format {
    static func dayName(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        return d.formatted(.dateTime.weekday(.wide))
    }

    static func moment(_ d: Date) -> String {
        "\(dayName(d)) \(DayTime.hhmm(DayTime.minuteOfDay(d)))"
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
