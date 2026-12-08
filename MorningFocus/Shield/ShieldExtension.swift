import ManagedSettings
import ManagedSettingsUI
import UIKit

/// The black "Morning Focus" screen iOS shows over every blocked app and website.
final class ShieldExtension: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        note(application)
        return shield()
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        note(application)
        return shield()
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        shield()
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        shield()
    }

    /// Morning Focus itself got covered: it was not ticked in Allowed apps. The app shows a
    /// warning about it the next time it opens.
    private func note(_ app: Application) {
        if app.bundleIdentifier == "com.mikolas.morningfocus" {
            Vault.selfShieldedAt = Date()
        }
        // Healthy Minds covered during the routine: it was not picked as a routine app.
        if app.bundleIdentifier == Routine.healthyMindsBundle, Routine.activeNow() {
            Vault.healthyMindsShieldedAt = Date()
        }
    }

    private func shield() -> ShieldConfiguration {
        let now = Date()
        if Routine.activeNow(at: now) {
            return routineShield(Routine.today(at: now))
        }
        let rules = Vault.rules
        let subtitle: String
        if let r = rules {
            let end = DayTime.hhmm(r.endMinute)
            subtitle = r.homeOnly && r.home != nil
                ? "Locked until \(end) while you are home."
                : "Locked until \(end)."
        } else {
            subtitle = "Locked this morning."
        }
        let icon = UIImage(systemName: "sunrise.fill")?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        return ShieldConfiguration(
            backgroundBlurStyle: nil,
            backgroundColor: .black,
            icon: icon,
            title: ShieldConfiguration.Label(text: "Morning Focus", color: .white),
            subtitle: ShieldConfiguration.Label(text: subtitle, color: UIColor(white: 0.62, alpha: 1)),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Close", color: .black),
            primaryButtonBackgroundColor: .white,
            secondaryButtonLabel: nil)
    }

    /// While the routine holds the phone: what is left and where to go. A shield button cannot
    /// open an app, so the text points at Morning Focus and the come-back note it posts.
    private func routineShield(_ day: RoutineDay) -> ShieldConfiguration {
        let next = day.current?.title.lowercased() ?? "routine"
        let icon = UIImage(systemName: "sunrise.fill")?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        return ShieldConfiguration(
            backgroundBlurStyle: nil,
            backgroundColor: .black,
            icon: icon,
            title: ShieldConfiguration.Label(text: "Morning routine first", color: .white),
            subtitle: ShieldConfiguration.Label(
                text: "\(day.doneCount) of \(RoutineStep.allCases.count) done. Next: \(next).\nTap the Morning Focus note or open the app to finish it.",
                color: UIColor(white: 0.62, alpha: 1)),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Close", color: .black),
            primaryButtonBackgroundColor: .white,
            secondaryButtonLabel: nil)
    }
}
